-- Säkerhetspolisen: keeps an eye on your combo points. When you have as many
-- as you can hold, the target's portrait (where Classic's frame shows them)
-- glows and pulses, so the finisher is hard to miss. Your own portrait can
-- glow too: each has its own switch (/sapo mål, /sapo spelare).
--
-- Forever runs a retail engine, where combo points are the player's power
-- (UnitPower "player", ComboPoints) and UNIT_POWER_FREQUENT says when they
-- change; GetComboPoints("player", "target") is read too, for a client that
-- keeps them on the target. The glow is our own frame, a child of the unit
-- frame (so it hides with it), and never touches Blizzard's frames.

local ADDON = ...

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

local function Portrait(which)
	if which == "player" then
		return PlayerFrame, (PlayerFrame and PlayerFrame.portrait) or _G.PlayerPortrait
	end
	return TargetFrame, (TargetFrame and TargetFrame.portrait) or _G.TargetFramePortrait
end

local SOFT = "Interface\\GLUES\\Models\\UI_Draenei\\GenericGlow64"
local RING = "Interface\\Buttons\\UI-ActionButton-Border"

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

local function Glow(which)
	if glows[which] ~= nil then return glows[which] or nil end
	local unitFrame, portrait = Portrait(which)
	if not unitFrame or not portrait then
		glows[which] = false
		return nil
	end
	local size = math.max(portrait:GetWidth() or 64, 40)
	local g = CreateFrame("Frame", nil, unitFrame)
	g:SetPoint("CENTER", portrait, "CENTER")
	g:SetSize(size, size)
	g:SetFrameStrata(unitFrame:GetFrameStrata())
	g:SetFrameLevel(unitFrame:GetFrameLevel() + 10)
	-- A wide halo, a glowing ring at the portrait's edge and a bright core,
	-- all above the frame's border art.
	g.layers = {}
	local function Add(step, layer, file, scale, alpha)
		local t = Layer(g, layer, file, size * scale, alpha)
		t.step = step
		table.insert(g.layers, t)
	end
	Add(1, "BACKGROUND", SOFT, 2.4, 1)
	Add(1, "BORDER", RING, 1.95, 1)
	Add(1, "ARTWORK", SOFT, 1.5, 0.8)
	Add(2, "BACKGROUND", SOFT, 2.2, 1)
	Add(2, "BORDER", RING, 1.95, 1)
	Add(2, "ARTWORK", SOFT, 1.4, 0.8)
	Add(3, "BACKGROUND", SOFT, 2.6, 1)
	Add(3, "ARTWORK", SOFT, 1.3, 1)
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

	glows[which] = g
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
end

-- Where the glow is, for chat.
local function Where()
	if db.target and db.player then return "båda porträtten" end
	if db.target then return "målets porträtt" end
	if db.player then return "ditt porträtt" end
	return "inget porträtt (/sapo mål eller /sapo spelare)"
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
	elseif cmd == "mål" or cmd == "mal" then
		Switch("target", arg)
	elseif cmd == "spelare" or cmd == "jag" then
		Switch("player", arg)
	elseif msg == "båda" or msg == "bada" then
		db.target, db.player = true, true
		Print("glöden visas på " .. Where() .. ".")
	elseif cmd == "styrka" then
		local n = tonumber(arg)
		if n and n >= 1 and n <= 3 then
			db.strength = math.floor(n)
			for _, g in pairs(glows) do if g then ApplyStrength(g) end end
		end
		Print("styrka " .. db.strength .. " av 3 (/sapo styrka 1, 2 eller 3; /sapo test visar den).")
	elseif msg == "test" then
		testUntil = GetTime() + 5
		C_Timer.After(5.05, Update)
		local have, most = Points()
		Print(string.format("visar glöden i 5 sekunder på %s. Kombopoäng nu: %d av %d.%s", Where(), have, most,
			(db.target and not UnitExists("target")) and " Välj ett mål för att se den på målets porträtt." or ""))
	else
		Print("/sapo slår på eller av glöden (/sapo på, /sapo av); /sapo mål och /sapo spelare slår på eller av glöden på målets och ditt porträtt, /sapo båda båda; /sapo styrka 1-3 hur stark den är; /sapo test visar den.")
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
		self:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
		self:RegisterUnitEvent("UNIT_MAXPOWER", "player")
		self:RegisterEvent("PLAYER_TARGET_CHANGED")
		self:RegisterEvent("PLAYER_ENTERING_WORLD")
		self:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
		return
	end
	if event:sub(1, 5) == "UNIT_" and arg1 ~= "player" then return end
	Update()
end)
