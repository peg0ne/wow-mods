-- Säkerhetspolisen's dot view, for rogues: how long your Garrote, Rupture,
-- Hemorrhage and Expose Armor have left on the target and Slice and Dice on
-- you, and how much of the fight the last three have been up (/sapo dottar).
--
-- Forever hides the target's debuffs from addons in combat and closes the
-- combat log, so nothing here reads auras. A timer starts when your own cast
-- goes through, with the length from the spell's description, and is taken
-- back when UNIT_COMBAT says the target dodged, parried or was missed right
-- after. So a debuff removed early (a dispel, a bandage) isn't noticed.

local _, ns = ...

local ROW, WIDTH = 22, 190
local ENDING = 4            -- seconds left when the bar turns red
local LINGER = 10           -- seconds the view stays after a fight
local OUTCOME = 0.4         -- an avoid this soon after a cast is taken as the cast's
local SETTLE = 0.5          -- combo points have changed by then

-- fallback and perPoint: the length when the description can't be read.
-- own: a buff on you, whatever the target. uptime: shows its share of the fight.
local SPELLS = {
	{ key = "garrote", id = 703, name = "Garrote", color = { 0.85, 0.45, 0.2 }, fallback = 18 },
	{ key = "rupture", id = 1943, name = "Rupture", color = { 0.75, 0.15, 0.3 }, finisher = true, fallback = 6, perPoint = 2 },
	{ key = "hemo", id = 16511, name = "Hemorrhage", color = { 0.6, 0.3, 0.8 }, fallback = 15, uptime = true },
	{ key = "expose", id = 8647, name = "Expose Armor", color = { 0.45, 0.55, 0.65 }, finisher = true, fallback = 30, uptime = true },
	{ key = "slice", id = 5171, name = "Slice and Dice", color = { 0.85, 0.7, 0.15 }, finisher = true, fallback = 6, perPoint = 3, own = true, uptime = true },
}

local AVOIDED = {
	MISS = true, DODGE = true, PARRY = true, EVADE = true, IMMUNE = true, DEFLECT = true, RESIST = true, REFLECT = true,
}

local db
local frame, rows
local states = {}           -- mob key -> { [spell key] = { ends, length } }
local current               -- the target's key
local sent = {}             -- cast GUID -> { key, points, at }
local pending               -- the latest cast, until its outcome is known
local inCombat = false
local fightTime, fightUp = 0, {}  -- seconds fought; spell key -> seconds up
local own = {}              -- buffs on you: spell key -> { ends, length }
local lingerUntil = 0
local moving = false

local function Plain(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function Ask(func, ...)
	if not func then return nil end
	local ok, v = pcall(func, ...)
	if ok then return Plain(v) end
end

---------------------------------------------------------------------------
-- Which mob: its GUID, or where that is hidden (dungeons) its nameplate, or
-- without a nameplate just "target", which lasts until you change target.

local function TargetKey(noPlate)
	if Ask(UnitExists, "target") == false then return nil end
	local guid = Ask(UnitGUID, "target")
	if guid then return guid end
	if not noPlate and C_NamePlate then
		local plate = Ask(C_NamePlate.GetNamePlateForUnit, "target")
		local token = type(plate) == "table" and Plain(plate.namePlateUnitToken)
		if token then return "plate:" .. token end
	end
	return "target"
end

-- The same target under another key: its plate came or went.
local function Rekey(noPlate)
	local key = TargetKey(noPlate)
	if key == current or not key or not current then return end
	states[key], states[current] = states[current], nil
	if pending and pending.key == current then pending.key = key end
	for _, s in pairs(sent) do
		if s.key == current then s.key = key end
	end
	current = key
end

local function Fightable()
	if not current then return false end
	return Ask(UnitCanAttack, "player", "target") ~= false and Ask(UnitIsDeadOrGhost, "target") ~= true
end

---------------------------------------------------------------------------
-- Casts.

local function SpellFor(spellID)
	spellID = Plain(spellID)
	if not spellID or not C_Spell then return nil end
	local name = Ask(C_Spell.GetSpellName, spellID)
	for _, s in ipairs(SPELLS) do
		-- The name covers every rank; the base ID's name, other languages.
		if spellID == s.id or (name and (name == s.name or name == Ask(C_Spell.GetSpellName, s.id))) then return s end
	end
end

-- How long a cast lasts: "... over 27 sec", "5 points: 812 damage over 20
-- secs", "5 points: 21 seconds", "... for 15 sec". Talents are already in the description.
local function Length(spell, spellID, points)
	local desc = Ask(C_Spell.GetSpellDescription, spellID)
	if type(desc) ~= "string" then desc = "" end
	if spell.finisher then
		points = math.max(1, math.min(5, points or 1))
		local _, from = desc:find("%f[%d]" .. points .. " points?%s*:")
		if from then
			-- This point count's own part, up to the next one's.
			local to = desc:find("%d+ points?%s*:", from + 1)
			local secs = desc:sub(from + 1, to and to - 1):match("(%d+%.?%d*) sec")
			if secs then return tonumber(secs) end
		end
		if spell.perPoint then return spell.fallback + spell.perPoint * points end
	end
	local secs = desc:match("over (%d+) sec")
	if spell.uptime then secs = desc:match("for (%d+) sec") or desc:match("[Ll]asts (%d+) sec") or secs end
	return tonumber(secs) or spell.fallback
end

local function OnSent(castGUID, spellID)
	castGUID = Plain(castGUID)
	if not castGUID or not SpellFor(spellID) then return end
	local now = GetTime()
	for guid, s in pairs(sent) do
		if now - s.at > 10 then sent[guid] = nil end
	end
	sent[castGUID] = { key = current, points = ns.Points(), at = now }
end

local function OnCast(castGUID, spellID)
	local spell = SpellFor(spellID)
	if not spell then return end
	castGUID = Plain(castGUID)
	local s = castGUID and sent[castGUID] or nil
	if s then sent[castGUID] = nil end
	local now = GetTime()
	local length = Length(spell, spellID, s and s.points)
	if spell.own then
		own[spell.key] = { ends = now + length, length = length }
		return
	end
	local key = s and s.key or current
	if not key then return end
	states[key] = states[key] or {}
	local timer = { ends = now + length, length = length }
	pending = { key = key, spell = spell, timer = timer, previous = states[key][spell.key], points = s and s.points, at = now }
	states[key][spell.key] = timer
end

-- The target avoided something right after the cast: put back what was there.
-- It may have been a white swing, so once the combo points have settled they
-- decide: a finisher that landed spent them, a builder that landed gave one.
local function OnAvoided()
	local p = pending
	pending = nil
	if not p or p.key ~= current or GetTime() - p.at > OUTCOME then return end
	local state = states[p.key]
	if not state or state[p.spell.key] ~= p.timer then return end
	state[p.spell.key] = p.previous
	if not p.points then return end
	C_Timer.After(SETTLE, function()
		if p.key ~= current or states[p.key] ~= state or state[p.spell.key] ~= p.previous then return end
		local points = ns.Points()
		local landed
		if p.spell.finisher then landed = points < p.points else landed = points > p.points end
		if landed then state[p.spell.key] = p.timer end
	end)
end

local function Timer(spell)
	local state = spell.own and own or states[current or false]
	return state and state[spell.key]
end

---------------------------------------------------------------------------
-- The view.

local function SavePosition()
	local point, _, relative, x, y = frame:GetPoint(1)
	db.dotsPos = { point, relative, x, y }
end

local function Build()
	frame = CreateFrame("Frame", "SakerhetspolisenDots", UIParent)
	frame:SetSize(WIDTH, ROW * #SPELLS)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	local p = db.dotsPos
	if type(p) == "table" and p[1] then
		frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, -170)
	end
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePosition()
	end)
	frame:EnableMouse(false)
	frame:Hide()
	rows = {}
	for i, spell in ipairs(SPELLS) do
		local r = CreateFrame("StatusBar", nil, frame)
		r:SetPoint("TOPLEFT", ROW, -(i - 1) * ROW)
		r:SetSize(WIDTH - ROW, ROW - 2)
		r:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		r:SetMinMaxValues(0, 1)
		local bg = r:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, 0.55)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(ROW - 2, ROW - 2)
		r.icon:SetPoint("RIGHT", r, "LEFT", -1, 0)
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.label:SetPoint("LEFT", 5, 0)
		r.time = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		r.time:SetPoint("RIGHT", -5, 0)
		r.name = Ask(C_Spell and C_Spell.GetSpellName, spell.id) or spell.name
		r.label:SetText(r.name)
		rows[i] = r
	end
end

local function Paint(now)
	for i, spell in ipairs(SPELLS) do
		local r = rows[i]
		local timer = Timer(spell)
		local left, length = timer and timer.ends - now or 0, timer and timer.length or 1
		if moving then left, length = 5 * i, 30 end
		if not r.hasIcon then
			local icon = Ask(C_Spell and C_Spell.GetSpellTexture, spell.id)
			if icon then
				r.icon:SetTexture(icon)
				r.hasIcon = true
			end
		end
		local on = left > 0
		r.icon:SetDesaturated(not on)
		r:SetAlpha(on and 1 or 0.6)
		r:SetValue(on and math.min(1, left / length) or 0)
		if left <= ENDING then
			r:SetStatusBarColor(1, 0.1, 0.1)
		else
			r:SetStatusBarColor(spell.color[1], spell.color[2], spell.color[3])
		end
		if not on then r.time:SetText("-")
		elseif left < ENDING then r.time:SetText(string.format("%.1f", left))
		else r.time:SetText(string.format("%d", math.ceil(left))) end
		if spell.uptime then
			local share = fightTime > 0 and string.format("%d%%", math.floor(100 * (fightUp[spell.key] or 0) / fightTime + 0.5))
			r.label:SetText(share and (r.name .. "  |cffffd100" .. share .. "|r") or r.name)
		end
	end
end

local driver = CreateFrame("Frame")
local since = 0
local function OnUpdate(_, dt)
	since = since + dt
	if since < 0.05 then return end
	local step = since
	since = 0
	local now = GetTime()
	local fightable = Fightable()
	-- Uptime counts only while you have something to hit.
	if inCombat and fightable then
		fightTime = fightTime + step
		for _, spell in ipairs(SPELLS) do
			local timer = spell.uptime and Timer(spell)
			if timer and timer.ends > now then fightUp[spell.key] = (fightUp[spell.key] or 0) + step end
		end
	end
	local show = moving or fightable or inCombat or now < lingerUntil
	frame:SetShown(show)
	if show then Paint(now) end
end

local function OnEvent(_, event, unit, a, b, c)
	if event == "UNIT_SPELLCAST_SENT" then
		OnSent(b, c)
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		OnCast(a, b)
	elseif event == "UNIT_COMBAT" then
		local action = Plain(a)
		if action and AVOIDED[action] then OnAvoided()
		elseif action == "WOUND" then pending = nil end
	elseif event == "PLAYER_TARGET_CHANGED" then
		states.target = nil
		current = TargetKey()
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		Rekey()
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		local token = Plain(unit)
		if not token then return end
		-- The target keeps its timers without its plate; another mob's plate
		-- may next belong to someone else.
		if current == "plate:" .. token then Rekey(true) end
		states["plate:" .. token] = nil
	elseif event == "PLAYER_REGEN_DISABLED" then
		inCombat = true
		fightTime, fightUp = 0, {}
	elseif event == "PLAYER_REGEN_ENABLED" then
		inCombat = false
		lingerUntil = GetTime() + LINGER
		local now = GetTime()
		for key, state in pairs(states) do
			local live = false
			for _, timer in pairs(state) do live = live or timer.ends > now end
			if not live then states[key] = nil end
		end
	elseif event == "PLAYER_DEAD" then
		wipe(own)
	elseif event == "PLAYER_ENTERING_WORLD" then
		wipe(states)
		current = TargetKey()
		inCombat = InCombatLockdown() and true or false
	end
end

local function Apply()
	local _, class = UnitClass("player")
	driver:UnregisterAllEvents()
	if not db.dots or class ~= "ROGUE" then
		driver:SetScript("OnUpdate", nil)
		moving = false
		if frame then
			frame:EnableMouse(false)
			frame:Hide()
		end
		return
	end
	if not frame then Build() end
	wipe(states)
	pending = nil
	current = TargetKey()
	inCombat = InCombatLockdown() and true or false
	fightTime, fightUp = 0, {}
	driver:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
	driver:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	driver:RegisterUnitEvent("UNIT_COMBAT", "target")
	for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
		"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "PLAYER_ENTERING_WORLD" }) do
		driver:RegisterEvent(e)
	end
	driver:SetScript("OnUpdate", OnUpdate)
end
driver:SetScript("OnEvent", OnEvent)

function ns.DotsInit(saved)
	db = saved
	if db.dots == nil then db.dots = false end
	Apply()
end

-- /sapo dottar [på|av|flytta]. Returns what to say in chat.
function ns.DotsCommand(arg)
	local _, class = UnitClass("player")
	if class ~= "ROGUE" then return "dottarna är bara för rogues." end
	if arg == "flytta" then
		if not db.dots then
			db.dots = true
			Apply()
		end
		moving = not moving
		frame:EnableMouse(moving)
		return moving and "dra dottarna dit du vill ha dem, och skriv /sapo dottar flytta igen när du är klar." or "dottarna är låsta."
	end
	if arg == "på" or arg == "pa" then db.dots = true
	elseif arg == "av" then db.dots = false
	else db.dots = not db.dots end
	Apply()
	return db.dots and "visar Garrote, Rupture, Hemorrhage och Expose Armor på målet och Slice and Dice på dig, med hur stor del av striden de tre sista varit uppe (/sapo dottar flytta för att flytta dem)."
		or "dottarna visas inte."
end
