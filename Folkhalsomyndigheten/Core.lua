-- Folkhälsomyndigheten: health reminders while you play, after the desktop
-- "Healthy HUD" (~/git/health). A small bar of icons fills up towards each
-- reminder; when one is due a panel asks you to act on it:
--   Stå     for a standing desk: after sitting a while, raise the desk and
--           play standing; after standing a while, sit down again
--   Paus    stand up and stretch, then look about 6 m away for 20 seconds
--           (20-20-20); one break for the eyes and the body
--   Vatten  drink some water (glasses counted towards a daily goal)
--   Andas   a minute of box breathing (off by default)
--
-- It knows what you are doing in game. Nothing pops up while you are in
-- combat or a boss encounter, and an alert that is up hides when a fight
-- starts and comes back after it. In the open world it waits a few seconds
-- after combat; in dungeons and raids the quick ones (stand, water) come
-- between pulls and the breaks (the pause, breathe) after a minute
-- without combat, or while you are dead; in battlegrounds and arenas the
-- breaks wait until you leave. A flight path is a good moment: on taking
-- off, the reminder furthest along comes early, if it is a quarter there.
--
-- Timers run on real time (time()), account-wide, so they carry over
-- reloads, logouts and character switches. Time spent AFK or logged out:
-- water and the stand timer stop, and a long enough absence counts as a
-- break (the pause and breathe timers start over).

local ADDON = ...

local DAY_KEEP = 35            -- days of counts to keep
local CALM_WORLD = 5           -- seconds after combat before an alert in the open world
local CALM_QUICK = 10          -- ... before stand/water in an instance or battleground
local CALM_BREAK = 60          -- ... before a break in a dungeon or raid
local FLIGHT_SHARE = 0.25      -- on a flight, a reminder this far along comes early
local STRETCH_AWAY = 5 * 60    -- away this long counts as a pause (stretch and eyes)

local DEFAULTS = {
	on = true, bar = true, sound = true, locked = false,
	stand = true, eyes = true, water = true, breathe = false,
	instBreaks = true, flight = true, drinkAlong = true,
	-- Twice the desktop HUD's times: players in the middle of something
	-- would skip most reminders otherwise. Standing is the exception: an
	-- hour on your feet is long, so it keeps the HUD's 30 min.
	-- The pause (eyes and stretch together) keeps the eye break's 40 min.
	sitMin = 80, standMin = 30, eyesMin = 40, waterMin = 60, breatheMin = 120,
	eyesSec = 20, breatheCycles = 4, breathePhase = 4,
	snoozeMin = 5, awayMin = 15, waterGoal = 8, standGoal = 120,
}

-- In priority order: when several are due, the first wins.
local REMINDERS = {
	{ key = "stand", label = "Stå", color = { 1, 0.82, 0.25 },
		icon = "Interface\\Icons\\Ability_Warrior_DefensiveStance" },
	-- Eyes and stretch are one break; the key stays "eyes" for the saved timer.
	{ key = "eyes", label = "Paus", every = "eyesMin", brk = true, color = { 0.51, 0.78, 0.52 },
		icon = "Interface\\Icons\\Ability_Rogue_Sprint" },
	{ key = "water", label = "Vatten", every = "waterMin", color = { 0.31, 0.76, 0.97 },
		icon = "Interface\\Icons\\INV_Drink_07" },
	{ key = "breathe", label = "Andas", every = "breatheMin", brk = true, color = { 0.81, 0.58, 0.85 },
		icon = "Interface\\Icons\\Spell_Nature_Sleep" },
}
local BY_KEY = {}
for _, r in ipairs(REMINDERS) do BY_KEY[r.key] = r end

-- Slash names of the reminders.
local NAMES = {
	["stå"] = "stand", sta = "stand", ["ögon"] = "eyes", ogon = "eyes", vatten = "water",
	["sträck"] = "eyes", streck = "eyes", strack = "eyes", andas = "breathe",
}
-- "/fhm tid <name> <min>": which setting.
local TIMES = {
	sitt = "sitMin", ["stå"] = "standMin", sta = "standMin", ["ögon"] = "eyesMin", ogon = "eyesMin",
	paus = "eyesMin", vatten = "waterMin", ["sträck"] = "eyesMin", strack = "eyesMin", andas = "breatheMin", snooza = "snoozeMin",
}

local STRETCHES = {
	"Rulla axlarna bakåt tio gånger och sträck armarna över huvudet.",
	"Res dig, gå en vända och fyll på vattenglaset.",
	"Luta huvudet mot ena axeln, sedan den andra. Andas lugnt.",
	"Knäpp händerna bakom ryggen och öppna upp bröstet.",
	"Sträck ut handlederna och fingrarna, de har jobbat hårt.",
}

local db
local active               -- the reminder that is due (shown or held back)
local activeWhy            -- "flight" or "drink" when it came early
local session              -- { key, started } during an eye or breathing break
local combatEnd = 0        -- time() combat last ended
local encounter = false
local afkSince
local flightUsed = false   -- one early reminder per flight
local lastDrinkAlong = 0
local lastTick

local Bar, Panel, UpdateBar, ShowPanel, HidePanel, StartSession, UpdateSession

-- ------------------------------------------------------------------ utils

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccaaFolkhälsomyndigheten:|r " .. text)
end

local function Today()
	return date("%Y-%m-%d")
end

local function Day()
	local d = Today()
	db.days[d] = db.days[d] or {}
	return db.days[d], d
end

local function Minutes(sec)
	sec = math.max(0, math.floor(sec + 0.5))
	if sec < 60 then return sec .. " s" end
	local m = math.floor(sec / 60 + 0.5)
	if m < 60 then return m .. " min" end
	return string.format("%d h %d min", math.floor(m / 60), m % 60)
end

-- Whether a game function says yes. Called safely, and a hidden (secret)
-- answer, which the client may give in instances and boss fights and which
-- can't even be tested, counts as no. This runs every second.
local function Yes(fn, ...)
	if not fn then return false end
	local ok, v = pcall(fn, ...)
	if not ok or (issecretvalue and issecretvalue(v)) then return false end
	return v and true or false
end

local function Plain(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function InCombat()
	return Yes(InCombatLockdown) or Yes(UnitAffectingCombat, "player")
end

local function Enabled(key)
	return db.on and db[key] and true or false
end

local function Interval(key)
	if key == "stand" then
		return (db.posture == "stand" and db.standMin or db.sitMin) * 60
	end
	return db[BY_KEY[key].every] * 60
end

local function Due(key)
	return db.snooze[key] or (db.start[key] + Interval(key))
end

local function Progress(key, now)
	if db.snooze[key] then return 1 end
	return math.min(1, math.max(0, ((now or time()) - db.start[key]) / Interval(key)))
end

local function Restart(key, now)
	db.start[key] = now or time()
	db.snooze[key] = nil
end

local function Chime(done)
	if not db.sound or not PlaySound or not SOUNDKIT then return end
	-- Done is a soft click: the quest-complete jingle sounded like a level-up.
	local id
	if done then
		id = SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
	else
		id = SOUNDKIT.ALARM_CLOCK_WARNING_3 or SOUNDKIT.TELL_MESSAGE
	end
	if id then pcall(PlaySound, id, "Master") end
	if not done and FlashClientIcon then pcall(FlashClientIcon) end
end

-- Whether now is a good moment for this reminder; the reason when not.
local function Moment(r)
	if not db.on or db.paused then return false, "pausad" end
	if InCombat() then return false, "väntar tills striden är över" end
	if encounter then return false, "väntar tills bossen är klar" end
	local calm = time() - combatEnd
	local inInstance, kind = IsInInstance()
	inInstance, kind = Plain(inInstance), Plain(kind)
	local dead = Yes(UnitIsDeadOrGhost, "player")
	if kind == "pvp" or kind == "arena" then
		if r.brk then return false, "väntar tills du har lämnat slagfältet" end
		if dead then return true end
		return calm >= CALM_QUICK, "väntar på ett lugnt ögonblick"
	end
	if inInstance then
		if dead then return true end
		if r.brk then
			if not db.instBreaks then return false, "väntar tills du har lämnat instansen" end
			return calm >= CALM_BREAK, "väntar på en minut utan strid"
		end
		return calm >= CALM_QUICK, "väntar till efter dragningen"
	end
	return calm >= CALM_WORLD, "väntar ett ögonblick efter striden"
end

-- -------------------------------------------------------------- actions

local function Count(key, n)
	local day = Day()
	day[key] = (day[key] or 0) + (n or 1)
	if key == "water" and day.water == db.waterGoal then
		Print(string.format("%d glas vatten idag. Dagens mål är nått!", day.water))
	end
end

local function Clear(key)
	if active and (not key or active.key == key) then
		active, activeWhy, session = nil, nil, nil
		HidePanel()
	end
end

local function Done(key)
	local now = time()
	Count(key)
	Restart(key, now)
	-- A breathing break rests the eyes too.
	if key == "breathe" then Restart("eyes", now) end
	Clear(key)
	UpdateBar()
end

local function Skip(key)
	Restart(key)
	Clear(key)
	UpdateBar()
end

local function Snooze(key)
	db.snooze[key] = time() + db.snoozeMin * 60
	Clear(key)
	UpdateBar()
end

local function SetPosture(p, quiet)
	if p ~= "stand" then p = "sit" end
	if p ~= db.posture then
		db.posture = p
		if p == "stand" then Count("standUps") end
	end
	Restart("stand")
	Clear("stand")
	UpdateBar()
	if not quiet then
		Print(p == "stand" and string.format("du står. Om %d min föreslår jag att du sätter dig.", db.standMin)
			or string.format("du sitter. Om %d min är det dags att resa sig.", db.sitMin))
	end
end

-- Time away from the keyboard (AFK or logged out), in seconds.
local function ComeBack(away)
	local now = time()
	if away >= STRETCH_AWAY then
		Restart("eyes", now)
		Clear("eyes")
	end
	if away >= db.awayMin * 60 then
		for _, key in ipairs({ "breathe", "stand" }) do
			Restart(key, now)
			Clear(key)
		end
	end
	UpdateBar()
end

local function AddStand(dt)
	local day = Day()
	local before = day.stand or 0
	day.stand = before + dt
	local goal = db.standGoal * 60
	if before < goal and day.stand >= goal then
		Print(string.format("du har stått %s idag. Dagens mål är nått!", Minutes(day.stand)))
		Chime(true)
	end
end

-- ------------------------------------------------------------------ text

local function AlertText(r, now)
	local key = r.key
	if key == "stand" then
		local since = Minutes(now - db.start.stand)
		if db.posture == "stand" then
			return "Dags att sitta en stund?",
				"Du har stått i " .. since .. ". Sänk bordet och vila benen.",
				{ { "Nu sitter jag", function() SetPosture("sit") end }, { "Snooza" }, { "Står kvar", function() Skip("stand") end } }
		end
		local stood = Day().stand or 0
		return "Res dig upp",
			"Du har suttit i " .. since .. ". Höj bordet och spela stående en stund."
				.. (stood > 0 and ("\nIdag har du stått " .. Minutes(stood) .. ".") or ""),
			{ { "Nu står jag", function() SetPosture("stand") end }, { "Snooza" }, { "Hoppa över" } }
	elseif key == "eyes" then
		local idx = (math.floor(now / 60) % #STRETCHES) + 1
		return "Sträck på dig och vila ögonen",
			STRETCHES[idx] .. string.format("\nTitta sedan på något minst 6 meter bort i %d sekunder.", db.eyesSec)
				.. "\nGår du ifrån en stund räknas det av sig självt.",
			{ { "Starta", function() StartSession("eyes") end }, { "Snooza" }, { "Hoppa över" } }
	elseif key == "water" then
		local day = Day()
		local body = activeWhy == "drink" and "Din gubbe dricker. Ta några klunkar du också."
			or "Ta några ordentliga klunkar. Fyll på glaset medan du ändå är igång."
		return "Drick lite vatten",
			body .. string.format("\nIdag: %d av %d glas.", day.water or 0, db.waterGoal),
			{ { "Drack", function() Done("water") end }, { "Snooza" }, { "Hoppa över" } }
	end
	return "Andningspaus",
		string.format("Ungefär en minut fyrkantsandning, %d sekunder per steg. Luta dig bakåt och sänk axlarna.", db.breathePhase),
		{ { "Starta", function() StartSession("breathe") end }, { "Snooza" }, { "Hoppa över" } }
end

-- ---------------------------------------------------------------- panel

-- The game's own looks: the dialog frame (stone border, a gold header),
-- tooltip borders, action-button slots and glows, the status-bar texture.
local DIALOG = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true, tileSize = 32, edgeSize = 32,
	insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
local TOOLTIP = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 14,
	insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local BAR_TEX = "Interface\\TargetingFrame\\UI-StatusBar"
local SLOT = "Interface\\Buttons\\UI-Quickslot2"          -- an action button's frame
local GLOW = "Interface\\Buttons\\UI-ActionButton-Border"  -- its glow
local SLOT_SCALE = 64 / 36   -- the slot and glow textures around a 36 px icon are 64 px

local PAD = 20          -- inside the dialog border
local TOP = 26          -- below the header
local ICON_P = 40       -- the panel's icon
local BODY_W = 280

-- An icon with an action button's frame around it.
local function Slotted(parent, size, layer)
	local tex = parent:CreateTexture(nil, layer or "ARTWORK")
	tex:SetSize(size, size)
	tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local slot = parent:CreateTexture(nil, "OVERLAY")
	slot:SetTexture(SLOT)
	slot:SetSize(size * SLOT_SCALE, size * SLOT_SCALE)
	slot:SetPoint("CENTER", tex, "CENTER", 0, -1)
	return tex, slot
end

local function MakePanel()
	local p = CreateFrame("Frame", "FolkhalsomyndighetenPanel", UIParent, "BackdropTemplate")
	p:SetSize(BODY_W + 2 * PAD, 150)
	p:SetFrameStrata("HIGH")
	p:SetClampedToScreen(true)
	p:Hide()
	p:SetBackdrop(DIALOG)

	p.header = p:CreateTexture(nil, "ARTWORK")
	p.header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
	p.header:SetSize(290, 64)
	p.header:SetPoint("TOP", 0, 12)
	p.headerText = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	p.headerText:SetPoint("TOP", p.header, "TOP", 0, -14)
	p.headerText:SetText("Folkhälsomyndigheten")

	p.icon = Slotted(p, ICON_P)
	p.icon:SetPoint("TOPLEFT", PAD + 2, -TOP - 4)

	p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	p.title:SetPoint("TOPLEFT", p.icon, "TOPRIGHT", 14, -2)
	p.title:SetPoint("RIGHT", -PAD, 0)
	p.title:SetJustifyH("LEFT")

	p.note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	p.note:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -3)
	p.note:SetPoint("RIGHT", -PAD, 0)
	p.note:SetJustifyH("LEFT")

	p.body = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	p.body:SetPoint("TOPLEFT", PAD, -TOP - ICON_P - 18)
	p.body:SetWidth(BODY_W)
	p.body:SetJustifyH("LEFT")
	p.body:SetJustifyV("TOP")
	p.body:SetSpacing(2)

	-- Eye break: a bar that runs down, in a tooltip border.
	p.timerBox = CreateFrame("Frame", nil, p, "BackdropTemplate")
	p.timerBox:SetBackdrop(TOOLTIP)
	p.timerBox:SetBackdropColor(0, 0, 0, 0.6)
	p.timerBox:SetHeight(22)
	p.timerBox:Hide()
	p.timer = CreateFrame("StatusBar", nil, p.timerBox)
	p.timer:SetStatusBarTexture(BAR_TEX)
	p.timer:SetPoint("TOPLEFT", 4, -4)
	p.timer:SetPoint("BOTTOMRIGHT", -4, 4)

	-- Breathing: a round icon that grows and shrinks.
	p.breath = CreateFrame("Frame", nil, p)
	p.breath:SetSize(120, 120)
	p.breath:Hide()
	p.circle = p.breath:CreateTexture(nil, "ARTWORK")
	p.circle:SetPoint("CENTER")
	p.circle:SetTexture(BY_KEY.breathe.icon)
	p.circle:SetSize(44, 44)
	local mask = p.breath:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(p.circle)
	p.circle:AddMaskTexture(mask)
	p.phase = p.breath:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	p.phase:SetPoint("TOP", p.breath, "BOTTOM", 0, -2)

	p.buttons = {}
	for i = 1, 3 do
		local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
		b:SetSize(92, 22)
		b:SetPoint("BOTTOMLEFT", PAD + (i - 1) * 94, 16)
		p.buttons[i] = b
	end

	-- The border glows in the reminder's color while it waits for you.
	p:SetScript("OnUpdate", function(self, elapsed)
		self.t = (self.t or 0) + elapsed
		local c = self.color or { 1, 1, 1 }
		local a = session and 0 or (0.5 + 0.5 * math.sin(self.t * 3.2))
		self:SetBackdropBorderColor(1 + (c[1] - 1) * a, 1 + (c[2] - 1) * a, 1 + (c[3] - 1) * a, 1)
		if session then UpdateSession(self) end
	end)
	return p
end

-- The panel's height with this much body text and extra (timer, circle).
local function PanelHeight(extra)
	return TOP + ICON_P + 18 + Panel.body:GetStringHeight() + (extra or 0) + 12 + 22 + 16
end

local function PlacePanel()
	Panel:ClearAllPoints()
	if Bar and Bar:IsShown() then
		local _, y = Bar:GetCenter()
		if y and y < UIParent:GetHeight() / 2 then
			Panel:SetPoint("BOTTOM", Bar, "TOP", 0, 6)
		else
			Panel:SetPoint("TOP", Bar, "BOTTOM", 0, -20)  -- room for the header
		end
	else
		Panel:SetPoint("TOP", UIParent, "TOP", 0, -140)
	end
end

local function SetButtons(specs, key)
	for i, b in ipairs(Panel.buttons) do
		local s = specs[i]
		if s then
			local label, fn = s[1], s[2]
			if label == "Snooza" then
				label = "Snooza " .. db.snoozeMin .. " min"
				fn = function() Snooze(key) end
			elseif not fn then
				fn = function() Skip(key) end
			end
			b:SetText(label)
			b:SetScript("OnClick", fn)
			b:Show()
		else
			b:Hide()
		end
	end
end

function ShowPanel(r)
	Panel = Panel or MakePanel()
	local now = time()
	local title, body, specs = AlertText(r, now)
	Panel.color = r.color
	Panel.icon:SetTexture(r.icon)
	Panel.title:SetText(title)
	Panel.note:SetText(activeWhy == "flight" and "Du flyger, så passa på." or "")
	Panel.body:SetText(body)
	Panel.timerBox:Hide()
	Panel.breath:Hide()
	SetButtons(specs, r.key)
	Panel:SetHeight(math.max(150, PanelHeight()))
	PlacePanel()
	if not Panel:IsShown() then
		Panel:Show()
		if not active.chimed then
			active.chimed = true
			Chime()
		end
	end
end

function HidePanel()
	if Panel then Panel:Hide() end
end

-- -------------------------------------------------------------- sessions

function StartSession(key)
	if not Panel or not active then return end
	session = { key = key, started = GetTime() }
	local r = BY_KEY[key]
	for _, b in ipairs(Panel.buttons) do b:Hide() end
	local stop = Panel.buttons[3]
	stop:SetText("Avbryt")
	stop:SetScript("OnClick", function()
		session = nil
		ShowPanel(r)
	end)
	stop:Show()
	if key == "eyes" then
		Panel.body:SetText("Stå upp och sträck på dig. Titta bort, ut genom ett fönster om du kan. Blinka några gånger.")
		Panel.timerBox:ClearAllPoints()
		Panel.timerBox:SetPoint("TOPLEFT", Panel.body, "BOTTOMLEFT", 0, -10)
		Panel.timerBox:SetWidth(BODY_W)
		Panel.timer:SetStatusBarColor(r.color[1], r.color[2], r.color[3])
		Panel.timer:SetMinMaxValues(0, db.eyesSec)
		Panel.timerBox:Show()
		Panel:SetHeight(PanelHeight(10 + 22))
	else
		Panel.body:SetText("")
		Panel.breath:ClearAllPoints()
		Panel.breath:SetPoint("TOP", Panel, "TOP", 0, -TOP - ICON_P - 8)
		Panel.breath:Show()
		Panel:SetHeight(PanelHeight(150))
	end
end

local PHASES = { "Andas in", "Håll", "Andas ut", "Håll" }

function UpdateSession(p)
	local t = GetTime() - session.started
	if session.key == "eyes" then
		local left = db.eyesSec - t
		p.timer:SetValue(math.max(0, left))
		p.title:SetText(string.format("Paus: %d s", math.ceil(math.max(0, left))))
		if left <= 0 then
			Chime(true)
			Done("eyes")
		end
		return
	end
	local phase = db.breathePhase
	local total = db.breatheCycles * 4 * phase
	if t >= total then
		Chime(true)
		Done("breathe")
		return
	end
	local step = math.floor(t / phase) % 4 + 1
	local within = (t % phase) / phase
	local ease = 0.5 - 0.5 * math.cos(math.pi * within)
	local size
	if step == 1 then size = 0.4 + 0.6 * ease
	elseif step == 2 then size = 1
	elseif step == 3 then size = 1 - 0.6 * ease
	else size = 0.4 end
	p.circle:SetSize(110 * size, 110 * size)
	p.phase:SetText(string.format("%s  %d", PHASES[step], math.ceil(phase - within * phase)))
	p.title:SetText(string.format("Andningspaus: varv %d av %d", math.floor(t / (4 * phase)) + 1, db.breatheCycles))
end

-- ------------------------------------------------------------------ bar

local ICON, GAP, EDGE = 28, 9, 10

local function IconTip(self)
	local r = self.r
	local now = time()
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:AddLine(r.label, r.color[1], r.color[2], r.color[3])
	local day = Day()
	if r.key == "stand" then
		GameTooltip:AddLine((db.posture == "stand" and "Du står" or "Du sitter") .. " sedan " .. Minutes(now - db.start.stand) .. ".", 1, 1, 1)
		GameTooltip:AddLine(string.format("Idag: stått %s av %s, rest dig %d gånger.",
			Minutes(day.stand or 0), Minutes(db.standGoal * 60), day.standUps or 0), 0.8, 0.8, 0.8)
	elseif r.key == "water" then
		GameTooltip:AddLine(string.format("Idag: %d av %d glas.", day.water or 0, db.waterGoal), 1, 1, 1)
	else
		GameTooltip:AddLine("Idag: " .. (day[r.key] or 0) .. " gånger.", 1, 1, 1)
	end
	if db.paused then
		GameTooltip:AddLine("Pausad.", 1, 0.5, 0.5)
	else
		local due = Due(r.key)
		if db.snooze[r.key] and due > now then
			GameTooltip:AddLine("Snoozad, " .. Minutes(due - now) .. " kvar.", 0.8, 0.8, 0.8)
		elseif due > now then
			GameTooltip:AddLine("Om " .. Minutes(due - now) .. ".", 0.8, 0.8, 0.8)
		else
			local ok, why = Moment(r)
			GameTooltip:AddLine("Nu" .. ((not ok and why) and (", " .. why) or "") .. ".", 1, 0.82, 0)
		end
	end
	GameTooltip:AddLine(r.key == "stand" and "Klicka när du byter: står/sitter." or "Klicka när du har gjort det.", 0.5, 0.8, 1)
	GameTooltip:AddLine("Högerklicka: pausa. Dra för att flytta.", 0.5, 0.8, 1)
	GameTooltip:Show()
end

local function IconClick(self, button)
	if button == "RightButton" then
		SlashCmdList.FOLKHALSOMYNDIGHETEN("paus")
		return
	end
	if self.r.key == "stand" then
		SetPosture(db.posture == "stand" and "sit" or "stand")
	else
		Done(self.r.key)
		Print(self.r.label:lower() .. ": noterat.")
	end
	IconTip(self)
end

local function MakeBar()
	local b = CreateFrame("Frame", "FolkhalsomyndighetenBar", UIParent, "BackdropTemplate")
	b:SetFrameStrata("MEDIUM")
	b:SetClampedToScreen(true)
	b:SetMovable(true)
	b:SetBackdrop(TOOLTIP)
	b:SetBackdropColor(0, 0, 0, 0.75)
	b:SetBackdropBorderColor(0.75, 0.75, 0.75, 1)
	b.icons = {}
	for _, r in ipairs(REMINDERS) do
		local ic = CreateFrame("Button", nil, b)
		ic:SetSize(ICON, ICON + 9)
		ic.r = r
		ic.tex = Slotted(ic, ICON)
		ic.tex:SetPoint("TOP")
		ic.tex:SetTexture(r.icon)
		-- A due reminder held back: the action button's glow, pulsing.
		ic.glow = ic:CreateTexture(nil, "OVERLAY", nil, 2)
		ic.glow:SetTexture(GLOW)
		ic.glow:SetBlendMode("ADD")
		ic.glow:SetSize(ICON * SLOT_SCALE, ICON * SLOT_SCALE)
		ic.glow:SetPoint("CENTER", ic.tex, "CENTER")
		ic.glow:SetVertexColor(r.color[1], r.color[2], r.color[3])
		ic.glow:Hide()
		ic.fill = CreateFrame("StatusBar", nil, ic)
		ic.fill:SetStatusBarTexture(BAR_TEX)
		ic.fill:SetStatusBarColor(r.color[1], r.color[2], r.color[3])
		ic.fill:SetMinMaxValues(0, 1)
		ic.fill:SetHeight(4)
		ic.fill:SetPoint("BOTTOMLEFT")
		ic.fill:SetPoint("BOTTOMRIGHT")
		local bg = ic.fill:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, 0.7)
		ic.text = ic:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
		ic.text:SetPoint("BOTTOMRIGHT", ic.tex, "BOTTOMRIGHT", 2, -1)
		ic:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		ic:GetHighlightTexture():SetAllPoints(ic.tex)
		ic:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		ic:RegisterForDrag("LeftButton")
		ic:SetScript("OnClick", IconClick)
		ic:SetScript("OnEnter", IconTip)
		ic:SetScript("OnLeave", function() GameTooltip:Hide() end)
		ic:SetScript("OnDragStart", function() if not db.locked then b:StartMoving() end end)
		ic:SetScript("OnDragStop", function()
			b:StopMovingOrSizing()
			local point, _, rel, x, y = b:GetPoint()
			db.pos = { point, rel, x, y }
			if Panel and Panel:IsShown() then PlacePanel() end
		end)
		b.icons[r.key] = ic
	end
	b.paused = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.paused:SetPoint("CENTER")
	b.paused:SetText("Paus")
	b:ClearAllPoints()
	if db.pos then
		b:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
	else
		b:SetPoint("TOP", UIParent, "TOP", 0, -64)
	end
	b:SetScript("OnUpdate", function(self, elapsed)
		self.t = (self.t or 0) + elapsed
		local a = 0.45 + 0.55 * math.abs(math.sin(self.t * 2.2))
		for _, ic in pairs(self.icons) do
			ic.glow:SetShown(ic.waiting and true or false)
			if ic.waiting then ic.glow:SetAlpha(a) end
		end
	end)
	return b
end

function UpdateBar()
	if not db then return end
	if not db.bar or not db.on then
		if Bar then Bar:Hide() end
		return
	end
	Bar = Bar or MakeBar()
	local now = time()
	local x, shown = EDGE, 0
	local day = Day()
	for _, r in ipairs(REMINDERS) do
		local ic = Bar.icons[r.key]
		if db[r.key] then
			ic:ClearAllPoints()
			ic:SetPoint("TOPLEFT", x, -EDGE)
			x = x + ICON + GAP
			shown = shown + 1
			ic:Show()
			ic.fill:SetValue(Progress(r.key, now))
			ic.waiting = not db.paused and now >= Due(r.key)
			if r.key == "stand" then
				ic.tex:SetDesaturated(db.posture ~= "stand")
				ic.text:SetText(db.posture == "stand" and "S" or "")
			elseif r.key == "water" then
				ic.tex:SetDesaturated(false)
				ic.text:SetText(day.water and day.water > 0 and day.water or "")
			else
				ic.tex:SetDesaturated(false)
				ic.text:SetText("")
			end
		else
			ic:Hide()
			ic.waiting = false
		end
	end
	if shown == 0 then Bar:Hide() return end
	Bar:SetSize(x - GAP + EDGE, ICON + 9 + 2 * EDGE)
	Bar.paused:SetShown(db.paused and true or false)
	for _, ic in pairs(Bar.icons) do
		if db.paused then ic:SetAlpha(0.25) else ic:SetAlpha(1) end
	end
	-- Faint during a fight.
	Bar:SetAlpha(InCombat() and 0.35 or 1)
	Bar:Show()
end

-- ------------------------------------------------------------------ tick

local function Tick()
	local now = time()
	local dt = lastTick and (now - lastTick) or 0
	lastTick = now
	if dt < 0 or dt > 30 then dt = 0 end
	db.lastSeen = now

	-- AFK: water and the stand timer stop; coming back may count as a break.
	local afk = Yes(UnitIsAFK, "player")
	if afk and not afkSince then
		afkSince = now
	elseif not afk and afkSince then
		-- The game marks you AFK after five minutes without input.
		ComeBack(now - afkSince + 300)
		afkSince = nil
	end
	if afkSince or db.paused then
		for _, r in ipairs(REMINDERS) do
			if db.paused or r.key == "water" or r.key == "stand" then
				db.start[r.key] = db.start[r.key] + dt
				if db.snooze[r.key] then db.snooze[r.key] = db.snooze[r.key] + dt end
			end
		end
	elseif db.posture == "stand" then
		AddStand(dt)
	end

	-- A switched-off reminder starts fresh when it is switched on again.
	for _, r in ipairs(REMINDERS) do
		if not Enabled(r.key) and r.key ~= "stand" then Restart(r.key, now) end
	end
	if not Enabled("stand") then db.snooze.stand = nil end

	local flying = db.flight and Yes(UnitOnTaxi, "player")
	if not flying then flightUsed = false end

	if active then
		if not Enabled(active.key) then
			Clear()
		elseif Moment(active) then
			if not session and not (Panel and Panel:IsShown()) then ShowPanel(active) end
		else
			session = nil
			HidePanel()
		end
	elseif not db.paused and not afkSince then
		local pick, early
		for _, r in ipairs(REMINDERS) do
			if Enabled(r.key) and now >= Due(r.key) and Moment(r) then
				pick = r
				break
			end
		end
		-- On a flight, the one furthest along, if it is FLIGHT_SHARE there.
		if not pick and flying and not flightUsed then
			local best = FLIGHT_SHARE
			for _, r in ipairs(REMINDERS) do
				if Enabled(r.key) and not db.snooze[r.key] and Moment(r) then
					local share = Progress(r.key, now)
					if share >= best then pick, best, early = r, share, true end
				end
			end
		end
		if pick then
			active, activeWhy = pick, early and "flight" or nil
			if early then flightUsed = true end
			ShowPanel(pick)
		end
	end
	UpdateBar()
end

-- -------------------------------------------------------------- commands

local pendingSay
local function SayLater(text)
	-- Gildepanel's sliders send a command per step; only the last is said.
	pendingSay = text
	C_Timer.After(0.8, function()
		if pendingSay == text then
			Print(text)
			pendingSay = nil
		end
	end)
end

local function OnOff(v) return v and "på" or "av" end

local function TodayText(day)
	-- Days from before 0.2 counted stretches apart; they are pauses too.
	return string.format("vatten %d av %d glas, stått %s av %s (rest dig %d gånger), pauser %d, andningspauser %d",
		day.water or 0, db.waterGoal, Minutes(day.stand or 0), Minutes(db.standGoal * 60), day.standUps or 0,
		(day.eyes or 0) + (day.stretch or 0), day.breathe or 0)
end

local function Status()
	local now = time()
	local parts = {}
	for _, r in ipairs(REMINDERS) do
		if Enabled(r.key) then
			local left = Due(r.key) - now
			table.insert(parts, r.label .. " " .. (left > 0 and ("om " .. Minutes(left)) or "nu"))
		end
	end
	if not db.on then
		Print("påminnelserna är avstängda (/fhm på).")
	elseif db.paused then
		Print("pausad (/fhm paus för att fortsätta).")
	else
		Print((db.posture == "stand" and "du står. " or "du sitter. ") .. (#parts > 0 and table.concat(parts, ", ") or "inga påminnelser på") .. ".")
	end
	Print("idag: " .. TodayText(Day()) .. ".")
end

local HELP = "/fhm visar läget; /fhm står och /fhm sitter när du byter; /fhm drack räknar ett glas vatten; "
	.. "/fhm paus pausar; /fhm på, /fhm av; /fhm idag, /fhm vecka; /fhm stå, ögon (eller sträck), vatten, andas slår på eller av "
	.. "var och en; /fhm tid sitt 80 (och stå, paus, vatten, andas, snooza) ställer in minuterna; "
	.. "/fhm mål vatten 8, /fhm mål stå 120; /fhm instans, /fhm flyg, /fhm ljud, /fhm rad, /fhm lås; /fhm test ögon visar en påminnelse."

SLASH_FOLKHALSOMYNDIGHETEN1 = "/fhm"
SLASH_FOLKHALSOMYNDIGHETEN2 = "/folkhalsa"
SlashCmdList.FOLKHALSOMYNDIGHETEN = function(msg)
	msg = strtrim(msg or ""):lower()
	local cmd, arg = msg:match("^(%S*)%s*(.-)$")
	local now = time()
	local function Flag(key, label)
		if arg == "på" or arg == "pa" then db[key] = true
		elseif arg == "av" then db[key] = false
		else db[key] = not db[key] end
		SayLater(label .. ": " .. OnOff(db[key]) .. ".")
	end
	if msg == "" then
		Status()
	elseif msg == "på" or msg == "pa" then
		db.on = true
		Print("påminnelserna är på.")
	elseif msg == "av" then
		db.on = false
		Clear()
		Print("påminnelserna är avstängda.")
	elseif msg == "paus" then
		db.paused = not db.paused
		if db.paused then Clear() end
		Print(db.paused and "pausad. Timrarna står still tills du skriver /fhm paus igen." or "igång igen.")
	elseif msg == "står" or msg == "star" or msg == "stå upp" then
		SetPosture("stand")
	elseif msg == "sitter" or msg == "sitt" or msg == "sätter mig" then
		SetPosture("sit")
	elseif msg == "drack" or msg == "vatten+" or msg == "glas" then
		Done("water")
		Print(string.format("ett glas till. Idag: %d av %d.", Day().water, db.waterGoal))
	elseif NAMES[cmd] then
		local key = NAMES[cmd]
		Flag(key, BY_KEY[key].label)
		if not db[key] then Clear(key) end
	elseif cmd == "tid" then
		local name, n = arg:match("^(%S+)%s+(%d+)$")
		local key = name and TIMES[name]
		n = tonumber(n)
		if not key or not n or n < 1 or n > 600 then
			Print("/fhm tid <sitt|stå|paus|vatten|andas|snooza> <minuter>, till exempel /fhm tid sitt 80.")
			return
		end
		db[key] = n
		local what = {
			sitMin = "res dig efter %d min sittande", standMin = "sätt dig efter %d min stående",
			eyesMin = "paus (sträck och ögon) var %d:e min", waterMin = "vatten var %d:e min",
			breatheMin = "andningspaus var %d:e min", snoozeMin = "snooza %d min",
		}
		SayLater(string.format(what[key], n) .. ".")
	elseif cmd == "mål" or cmd == "mal" then
		local name, n = arg:match("^(%S+)%s+(%d+)$")
		n = tonumber(n)
		if name == "vatten" and n then
			db.waterGoal = n
			Print("mål: " .. n .. " glas vatten om dagen.")
		elseif (name == "stå" or name == "sta") and n then
			db.standGoal = n
			Print("mål: stå " .. Minutes(n * 60) .. " om dagen.")
		else
			Print("/fhm mål vatten 8 (glas) eller /fhm mål stå 120 (minuter).")
		end
		return
	elseif cmd == "instans" then
		Flag("instBreaks", "pauser i instanser när det är lugnt")
	elseif cmd == "flyg" then
		Flag("flight", "passa på under flygturer")
	elseif cmd == "ljud" then
		Flag("sound", "ljud")
	elseif cmd == "drick" or cmd == "dricker" then
		Flag("drinkAlong", "drick när din gubbe dricker")
	elseif cmd == "rad" then
		Flag("bar", "raden med ikonerna")
	elseif cmd == "lås" or cmd == "las" then
		Flag("locked", "raden låst")
	elseif msg == "idag" then
		Print("idag: " .. TodayText(Day()) .. ".")
	elseif msg == "vecka" then
		for i = 6, 0, -1 do
			local d = date("%Y-%m-%d", now - i * 86400)
			local day = db.days[d]
			Print(d .. ": " .. (day and TodayText(day) or "inget"))
		end
	elseif cmd == "test" then
		local key = NAMES[arg] or "eyes"
		Clear()
		active, activeWhy = BY_KEY[key], nil
		ShowPanel(active)
	elseif msg == "nollställ" or msg == "nollstall" then
		for _, r in ipairs(REMINDERS) do Restart(r.key, now) end
		Clear()
		Print("alla timrar börjar om.")
	else
		Print(HELP)
		return
	end
	UpdateBar()
end

-- ---------------------------------------------------------------- events

local DRINK = { Drink = true, Food = true, Refreshment = true, ["Food & Drink"] = true }

local function SpellName(id)
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		if ok and type(name) == "string" and not (issecretvalue and issecretvalue(name)) then return name end
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, arg1, _, arg3)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		self:UnregisterEvent("ADDON_LOADED")
		if type(FolkhalsomyndighetenDB) ~= "table" then FolkhalsomyndighetenDB = {} end
		db = FolkhalsomyndighetenDB
		-- The first build saved the HUD's times; any still at those go to the new ones.
		if not db.times2 then
			db.times2 = true
			local old = { sitMin = 40, standMin = 30, eyesMin = 20, waterMin = 30, stretchMin = 50, breatheMin = 60 }
			for k, v in pairs(old) do
				if db[k] == v then db[k] = DEFAULTS[k] end
			end
		end
		-- 0.2 made stretch and eyes one pause: on if either was on.
		if not db.pause1 then
			db.pause1 = true
			if db.stretch then db.eyes = true end
			db.stretch, db.stretchMin = nil, nil
			if db.snooze then db.snooze.stretch = nil end
			if db.start then db.start.stretch = nil end
		end
		-- 0.1.2 halved the standing time; a saved 60 was the old default.
		if not db.stand30 then
			db.stand30 = true
			if db.standMin == 60 then db.standMin = DEFAULTS.standMin end
		end
		for k, v in pairs(DEFAULTS) do
			if db[k] == nil then db[k] = v end
		end
		db.days = type(db.days) == "table" and db.days or {}
		db.start = type(db.start) == "table" and db.start or {}
		db.snooze = type(db.snooze) == "table" and db.snooze or {}
		if db.posture ~= "stand" then db.posture = "sit" end
		local now = time()
		local first = not db.lastSeen
		for _, r in ipairs(REMINDERS) do
			if type(db.start[r.key]) ~= "number" then db.start[r.key] = now end
		end
		-- Away since the last session: water and the stand timer stood still.
		local gap = first and 0 or math.max(0, now - db.lastSeen)
		if gap > 0 then
			if gap < 6 * 3600 then
				db.start.water = db.start.water + gap
				db.start.stand = db.start.stand + gap
				for _, key in ipairs({ "water", "stand" }) do
					if db.snooze[key] then db.snooze[key] = db.snooze[key] + gap end
				end
			else
				Restart("water", now)
				Restart("stand", now)
			end
		end
		db.lastSeen = now
		-- Old days go.
		local cutoff = date("%Y-%m-%d", now - DAY_KEEP * 86400)
		for d in pairs(db.days) do
			if d < cutoff then db.days[d] = nil end
		end
		if gap >= STRETCH_AWAY then ComeBack(gap) end
		if first then
			Print("håller koll på hälsan medan du spelar. Klicka på stå-ikonen (eller /fhm står) när du höjer bordet. /fhm hjälp för kommandona.")
		end
		self:RegisterEvent("PLAYER_REGEN_DISABLED")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		pcall(self.RegisterEvent, self, "ENCOUNTER_START")
		pcall(self.RegisterEvent, self, "ENCOUNTER_END")
		self:RegisterEvent("PLAYER_ENTERING_WORLD")
		self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
		C_Timer.NewTicker(1, Tick)
		return
	end
	if event == "PLAYER_REGEN_DISABLED" then
		-- A fight: put the alert away (it comes back afterwards) and stop a break.
		session = nil
		HidePanel()
		UpdateBar()
	elseif event == "PLAYER_REGEN_ENABLED" then
		combatEnd = time()
		UpdateBar()
	elseif event == "ENCOUNTER_START" then
		encounter = true
		session = nil
		HidePanel()
	elseif event == "ENCOUNTER_END" then
		encounter = false
		combatEnd = time()
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- Not after a loading screen in the middle of a boss.
		encounter = false
		UpdateBar()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		-- Your character sits down to drink: so can you.
		if not db.drinkAlong or active or not Enabled("water") then return end
		local name = SpellName(arg3)
		local now = time()
		if name and DRINK[name] and now - lastDrinkAlong > 600 and Progress("water", now) >= 0.5 then
			if Moment(BY_KEY.water) then
				lastDrinkAlong = now
				active, activeWhy = BY_KEY.water, "drink"
				ShowPanel(active)
			end
		end
	end
end)
