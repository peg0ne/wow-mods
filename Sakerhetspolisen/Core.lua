-- Säkerhetspolisen: keeps an eye on your combo points. When you have as many
-- as you can hold, your finishers on the action bars (Eviscerate, Slice and
-- Dice, Ferocious Bite, ...) glow and pulse, so the finisher is hard to miss.
-- The target's and your own portrait can glow too, each with its own switch
-- (/sapo knappar, /sapo mål, /sapo spelare).
--
-- Forever runs a retail engine, where combo points are the player's power
-- (UnitPower "player", ComboPoints) and UNIT_POWER_FREQUENT says when they
-- change; GetComboPoints("player", "target") is read too, for a client that
-- keeps them on the target. The glow is our own frame, a child of the button
-- or unit frame (so it hides with it); Blizzard's frames are only read.

local ADDON, ns = ...

local PULSE = 0.45          -- seconds from dim to bright
local COLOR = { 1, 0.6, 0.15 }

local db
local glows = {}            -- "target"/"player" -> frame
local testUntil = 0

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffff7733Säkerhetspolisen:|r " .. text)
end

local function Number(v)
	if issecretvalue and issecretvalue(v) then return nil end
	if type(v) == "number" then return v end
end

local COMBO = Enum and Enum.PowerType and Enum.PowerType.ComboPoints or 4

-- What you have now and the most you can have.
local function Points()
	local have, most = 0, 5
	if UnitPower then
		local ok, v = pcall(UnitPower, "player", COMBO)
		have = ok and Number(v) or 0
		local okMax, m = pcall(UnitPowerMax, "player", COMBO)
		m = okMax and Number(m)
		if m and m > 0 then most = m end
	end
	if GetComboPoints and UnitExists("target") then
		local ok, v = pcall(GetComboPoints, "player", "target")
		v = ok and Number(v)
		if v and v > have then have = v end
	end
	return have, most
end
ns.Points = Points

local function Portrait(which)
	if which == "player" then
		return PlayerFrame, (PlayerFrame and PlayerFrame.portrait) or _G.PlayerPortrait
	end
	return TargetFrame, (TargetFrame and TargetFrame.portrait) or _G.TargetFramePortrait
end

-- Finishers, by a spell ID of each (any rank: the name is what counts, so
-- every rank matches) and by English name for a client that lacks the ID.
local FINISHER_IDS = {
	2098, 5171, 1943, 408, 8647, -- Eviscerate, Slice and Dice, Rupture, Kidney Shot, Expose Armor
	32645, 399963, 26679,       -- Envenom (TBC, Season of Discovery), Deadly Throw
	22568, 1079, 22570, 52610, 407988, -- Ferocious Bite, Rip, Maim, Savage Roar (Wrath, SoD)
}
local FINISHER_NAMES = {
	"Eviscerate", "Slice and Dice", "Rupture", "Kidney Shot", "Expose Armor", "Envenom",
	"Deadly Throw", "Ferocious Bite", "Rip", "Maim", "Savage Roar",
}

local function SpellName(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		if ok and type(name) == "string" then return name end
	end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, id)
		if ok and type(info) == "table" and type(info.name) == "string" then return info.name end
	end
end

local finisherNames     -- name -> true, built on first use (spell data loads late)
local function IsFinisherName(name)
	if not finisherNames then
		finisherNames = {}
		for _, n in ipairs(FINISHER_NAMES) do finisherNames[n] = true end
		for _, id in ipairs(FINISHER_IDS) do
			local n = SpellName(id)
			if n then finisherNames[n] = true end
		end
	end
	return name and finisherNames[name] or false
end

-- The spell an action slot casts: a spell, or a macro's spell.
local function SlotSpellName(slot)
	if not slot or not GetActionInfo then return nil end
	local ok, kind, id = pcall(GetActionInfo, slot)
	if not ok then return nil end
	if kind == "macro" and GetMacroSpell then
		local okM, spell = pcall(GetMacroSpell, id)
		id = okM and spell or nil
	elseif kind ~= "spell" then
		return nil
	end
	if Number(id) then return SpellName(id) end
end

-- The game's action bars (third-party bars aren't looked at).
local BARS = {
	"ActionButton", "BonusActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
	"MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button",
}

local function ButtonSlot(button)
	local slot = Number(button.action)
	if slot then return slot end
	if button.CalculateAction then
		local ok, v = pcall(button.CalculateAction, button)
		if ok then return Number(v) end
	end
end

local SOFT = "Interface\\GLUES\\Models\\UI_Draenei\\GenericGlow64"
local RING = "Interface\\Buttons\\UI-ActionButton-Border"
local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"  -- a white circle

local function Layer(frame, layer, file, size, alpha)
	local t = frame:CreateTexture(nil, layer)
	-- The soft round glow Lantmäteriet also uses; the action button's
	-- glow is the fallback for a client without it.
	if not t:SetTexture(file) then t:SetTexture(RING) end
	t:SetBlendMode("ADD")
	t:SetVertexColor(COLOR[1], COLOR[2], COLOR[3])
	t:SetPoint("CENTER")
	t:SetSize(size, size)
	t:SetAlpha(alpha)
	return t
end

-- How strong (/sapo styrka 1-3): additive layers add up, so the stronger
-- steps show more copies of the same halo and core.
local function ApplyStrength(g)
	local n = db and db.strength or 2
	for _, t in ipairs(g.layers) do
		if t.step <= n then t:Show() else t:Hide() end
	end
end

-- A glow frame on a parent, centered on anchor. Nothing bright lies over
-- the icon or the face: the soft halo is in a frame behind the button or
-- unit frame (it covers the middle, so only the outer glow shows), and on
-- top there is only the button glow's ring, which is hollow.
local function Build(parent, anchor, size, button)
	local g = CreateFrame("Frame", nil, parent)
	g:SetPoint("CENTER", anchor, "CENTER")
	g:SetSize(size, size)
	g:SetFrameStrata(parent:GetFrameStrata())
	g:SetFrameLevel(parent:GetFrameLevel() + 10)
	local back = CreateFrame("Frame", nil, g)
	back:SetAllPoints(g)
	back:SetFrameLevel(math.max(0, parent:GetFrameLevel() - 1))
	g.layers = {}
	local function Add(step, frame, layer, file, scale, alpha)
		local t = Layer(frame, layer, file, size * scale, alpha)
		t.step = step
		table.insert(g.layers, t)
	end
	if button then
		Add(1, g, "BORDER", RING, 1.8, 1)
		Add(1, back, "BACKGROUND", SOFT, 2.1, 1)
		Add(2, g, "BORDER", RING, 1.8, 1)
		Add(2, back, "BACKGROUND", SOFT, 2.3, 1)
		Add(3, g, "BORDER", RING, 1.85, 1)
		Add(3, back, "BACKGROUND", SOFT, 2.5, 1)
	else
		-- Portraits are round: the round portrait mask, behind the frame,
		-- stacked outwards, each wider one fainter, so the steps blend into
		-- a round halo around the frame's ring.
		Add(1, back, "BACKGROUND", ROUND, 1.3, 0.7)
		Add(1, back, "BACKGROUND", ROUND, 1.45, 0.45)
		Add(1, back, "BACKGROUND", ROUND, 1.65, 0.25)
		Add(1, back, "BACKGROUND", ROUND, 1.9, 0.12)
		Add(2, back, "BORDER", ROUND, 1.35, 0.6)
		Add(2, back, "BORDER", ROUND, 1.6, 0.3)
		Add(2, back, "BORDER", ROUND, 2.1, 0.1)
		Add(3, back, "ARTWORK", ROUND, 1.4, 0.6)
		Add(3, back, "ARTWORK", ROUND, 1.8, 0.3)
	end
	ApplyStrength(g)
	g:Hide()

	local pulse = g:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.6)
	fade:SetToAlpha(1)
	fade:SetDuration(PULSE)
	fade:SetSmoothing("IN_OUT")
	local grow = pulse:CreateAnimation("Scale")
	if grow.SetScaleFrom then
		grow:SetScaleFrom(1, 1)
		grow:SetScaleTo(1.12, 1.12)
	else
		grow:SetScale(1.12, 1.12)
	end
	grow:SetDuration(PULSE)
	grow:SetSmoothing("IN_OUT")
	g.pulse = pulse
	g:SetScript("OnShow", function(self) self.pulse:Play() end)
	g:SetScript("OnHide", function(self) self.pulse:Stop() end)
	return g
end

local function Glow(which)
	if glows[which] ~= nil then return glows[which] or nil end
	local unitFrame, portrait = Portrait(which)
	if not unitFrame or not portrait then
		glows[which] = false
		return nil
	end
	glows[which] = Build(unitFrame, portrait, math.max(portrait:GetWidth() or 64, 40))
	return glows[which]
end

-- Buttons: which ones hold a finisher now (rescanned when the bars change:
-- stealth and cat form swap the main bar's page).
local buttonGlows = {}  -- button -> glow frame
local finisherButtons = {}  -- button -> true

local function ScanButtons()
	wipe(finisherButtons)
	for _, prefix in ipairs(BARS) do
		for i = 1, 12 do
			local b = _G[prefix .. i]
			if b and IsFinisherName(SlotSpellName(ButtonSlot(b))) then finisherButtons[b] = true end
		end
	end
end

local function ButtonGlow(b)
	local g = buttonGlows[b]
	if not g then
		g = Build(b, b, math.max(b:GetWidth() or 36, 20), true)
		buttonGlows[b] = g
	end
	return g
end

local function SetShown(which, on)
	local g = Glow(which)
	if not g then return end
	if on then g:Show() else g:Hide() end
end

local function Update()
	if not db then return end
	local full = false
	if db.on then
		local have, most = Points()
		full = have > 0 and have >= most
	end
	if GetTime() < testUntil then full = true end
	SetShown("target", full and db.target and UnitExists("target"))
	SetShown("player", full and db.player)
	for b, g in pairs(buttonGlows) do
		if not (full and db.buttons and finisherButtons[b]) then g:Hide() end
	end
	if full and db.buttons then
		for b in pairs(finisherButtons) do ButtonGlow(b):Show() end
	end
end

local scanQueued
local function Rescan()
	-- The game sets a button's slot in its own handler for the same event.
	if scanQueued then return end
	scanQueued = true
	C_Timer.After(0, function()
		scanQueued = nil
		ScanButtons()
		Update()
	end)
end

-- Where the glow is, for chat.
local function Where()
	local parts = {}
	if db.buttons then table.insert(parts, "avslutarna på aktionsfälten") end
	if db.target then table.insert(parts, "målets porträtt") end
	if db.player then table.insert(parts, "ditt porträtt") end
	if #parts == 0 then return "ingenting (/sapo knappar, /sapo mål eller /sapo spelare)" end
	return table.concat(parts, " och ")
end

-- "mål", "mål på", "mål av": the first toggles. Gildepanel sends the last two.
local function Switch(key, arg)
	if arg == "på" or arg == "pa" then db[key] = true
	elseif arg == "av" then db[key] = false
	else db[key] = not db[key] end
	Print("glöden visas på " .. Where() .. ".")
end

SLASH_SAKERHETSPOLISEN1 = "/sapo"
SLASH_SAKERHETSPOLISEN2 = "/sakerhetspolisen"
SlashCmdList.SAKERHETSPOLISEN = function(msg)
	msg = strtrim(msg or ""):lower()
	local cmd, arg = msg:match("^(%S*)%s*(.-)$")
	if msg == "på" or msg == "pa" or msg == "av" or msg == "" then
		if msg == "" then db.on = not db.on else db.on = (msg ~= "av") end
		Print(db.on and ("glöder på " .. Where() .. " vid fulla kombopoäng.") or "glöden är avstängd.")
	elseif cmd == "knappar" or cmd == "avslutare" then
		Switch("buttons", arg)
	elseif cmd == "mål" or cmd == "mal" then
		Switch("target", arg)
	elseif cmd == "spelare" or cmd == "jag" then
		Switch("player", arg)
	elseif msg == "båda" or msg == "bada" then
		db.target, db.player = true, true
		Print("glöden visas på " .. Where() .. ".")
	elseif cmd == "dottar" or cmd == "dots" then
		-- Dots.lua was new in 0.5: a /reload doesn't load a new file.
		Print(ns.DotsCommand and ns.DotsCommand(arg) or "starta om WoW för att få dottarna.")
		return
	elseif cmd == "styrka" then
		local n = tonumber(arg)
		if n and n >= 1 and n <= 3 then
			db.strength = math.floor(n)
			for _, g in pairs(glows) do if g then ApplyStrength(g) end end
		for _, g in pairs(buttonGlows) do ApplyStrength(g) end
		end
		-- Show what it looks like now.
		testUntil = GetTime() + 5
		C_Timer.After(5.05, Update)
		ScanButtons()
		Print("styrka " .. db.strength .. " av 3 (/sapo styrka 1, 2 eller 3), visas i 5 sekunder.")
	elseif msg == "test" then
		testUntil = GetTime() + 5
		C_Timer.After(5.05, Update)
		ScanButtons()
		local have, most = Points()
		local count = 0
		for _ in pairs(finisherButtons) do count = count + 1 end
		Print(string.format("visar glöden i 5 sekunder på %s. Kombopoäng nu: %d av %d. Avslutare på aktionsfälten: %d.%s", Where(), have, most, count,
			(db.target and not UnitExists("target")) and " Välj ett mål för att se den på målets porträtt." or ""))
	else
		Print("/sapo slår på eller av glöden (/sapo på, /sapo av); /sapo knappar, /sapo mål och /sapo spelare slår på eller av glöden på avslutarna, målets och ditt porträtt, /sapo båda båda porträtten; /sapo styrka 1-3 hur stark den är; /sapo test visar den. /sapo dottar visar dina dottar på målet (rogue).")
		return
	end
	Update()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		self:UnregisterEvent("ADDON_LOADED")
		if type(SakerhetspolisenDB) ~= "table" then SakerhetspolisenDB = {} end
		db = SakerhetspolisenDB
		if db.on == nil then db.on = true end
		-- 0.1 saved one choice (db.where); 0.2 has a switch per portrait.
		if db.target == nil then db.target = db.where ~= "player" end
		if db.player == nil then db.player = db.where == "player" or db.where == "both" end
		db.where = nil
		if not tonumber(db.strength) then db.strength = 2 end
		-- 0.4 glows on the finishers; the target's portrait goes off once.
		if not db.v4 then
			db.v4 = true
			db.buttons = true
			db.target = false
		end
		if ns.DotsInit then ns.DotsInit(db) end
		self:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
		self:RegisterUnitEvent("UNIT_MAXPOWER", "player")
		self:RegisterEvent("PLAYER_TARGET_CHANGED")
		self:RegisterEvent("PLAYER_ENTERING_WORLD")
		self:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
		for _, e in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
			"UPDATE_SHAPESHIFT_FORM", "SPELLS_CHANGED" }) do
			pcall(self.RegisterEvent, self, e)
		end
		return
	end
	if event:sub(1, 5) == "UNIT_" and arg1 ~= "player" then return end
	if event == "SPELLS_CHANGED" then finisherNames = nil end
	if event == "UNIT_POWER_FREQUENT" or event == "PLAYER_TARGET_CHANGED" then
		Update()
	else
		Rescan()
	end
end)
