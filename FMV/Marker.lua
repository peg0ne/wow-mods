-- Quest rewards: which quest to pick up next for an item, where, and the
-- marker there. Quests.lua has the quests and what must be done before each;
-- the game says which ones this character has done. So the marker goes to the
-- start of the chain, or, part of the way through it, to the next quest.
--
-- The marker is the game's own map pin (C_Map.SetUserWaypoint), shown on the
-- map and, being tracked, in the world. There is only one, so it replaces a
-- pin of your own; Lantmäteriet leaves it alone. It goes away when you take
-- the quest, or when you click the item again.

local _, ns = ...

ns.QUEST_MARK = "|TInterface\\GossipFrame\\AvailableQuestIcon:14:14|t"

-- The masks go past 32 bits (Forever's new races), so no bit library.
local function Fits(mask, id)
	return mask == 0 or not id or math.floor(mask / 2 ^ (id - 1)) % 2 == 1
end

-- Skyborne, races 95 and 96, have bits 33 and 34.
local RACE_BIT = { [95] = 33, [96] = 34 }

local function ForMe(quest)
	local q = ns.quests[quest]
	if not q then return false end
	local _, _, race = UnitRace("player")
	local _, _, class = UnitClass("player")
	return Fits(q[2], RACE_BIT[race] or race) and Fits(q[3], class)
end

local function Done(quest)
	return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(quest) or false
end

local function Active(quest)
	return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(quest) or false
end

-- The quest to take next to get to this one, and whether you are on it.
-- nil when nothing on the way is for this character.
local function Next(quest, seen)
	if seen[quest] or not ForMe(quest) then return nil end
	seen[quest] = true
	if Active(quest) then return quest, true end
	local q = ns.quests[quest]
	local open, openActive
	for _, before in ipairs(q[4]) do
		if ForMe(before) and not Done(before) then
			local n, active = Next(before, seen)
			if active then return n, true end
			if n and not open then open, openActive = n, active end
		end
	end
	if open then return open, openActive end
	local any
	for _, before in ipairs(q[5]) do
		if Done(before) then return quest, false end
		any = any or ForMe(before)
	end
	if any then
		for _, before in ipairs(q[5]) do
			local n, active = Next(before, seen)
			if active then return n, true end
			open = open or n
		end
		return open, false
	end
	return quest, false
end

-- For an item: { quest, reward, state }. state: "start" (take quest), "on"
-- (it is in your log) or "done" (the reward's quest is done, so another of
-- its rewards was picked). nil when the item isn't from a quest you can do.
function ns.QuestFor(id)
	local done
	local best
	for _, reward in ipairs(ns.questItems[id] or {}) do
		if ForMe(reward) then
			if Done(reward) then
				done = done or { quest = reward, reward = reward, state = "done" }
			else
				local quest, active = Next(reward, {})
				if active then return { quest = quest, reward = reward, state = "on" } end
				if quest and not best then best = { quest = quest, reward = reward, state = "start" } end
			end
		end
	end
	return best or done
end

local function Place(q)
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(q[7])
	return string.format("%s %.0f, %.0f", info and info.name or "karta " .. q[7], q[8], q[9])
end

-- Where the quest starts, in words.
local function StartText(quest)
	local q = ns.quests[quest]
	if q[11] then return string.format("Börjar med föremålet %s.", q[6]) end
	if not q[7] then return q[6] and "Börjar hos " .. q[6] .. "." or "Var det börjar är okänt." end
	if q[10] then return string.format("Börjar hos %s inne i %s (ingång: %s).", q[6], q[10], Place(q)) end
	return string.format("Börjar hos %s, %s.", q[6], Place(q))
end

local function IsMarked(quest)
	local m = ns.Char().mark
	if not m or m.quest ~= quest then return false end
	local ok, p = pcall(C_Map.GetUserWaypoint)
	return ok and p and p.uiMapID == m.map and p.position and math.abs(p.position.x - m.x) < 0.001
		and math.abs(p.position.y - m.y) < 0.001 or false
end

-- Lines for the item's tooltip, or none.
function ns.QuestLines(id)
	local w = ns.QuestFor(id)
	if not w then return {} end
	local name, lines = ns.quests[w.quest][1], {}
	local reward = ns.quests[w.reward][1]
	if w.state == "done" then return { "Uppdraget " .. reward .. " är redan gjort." } end
	table.insert(lines, "|cffffd100Uppdrag: " .. reward .. "|r")
	if w.state == "on" then
		table.insert(lines, w.quest == w.reward and "Du har uppdraget." or "Du är på väg dit: " .. name .. ".")
		return lines
	end
	if w.quest ~= w.reward then table.insert(lines, "Nästa att ta: " .. name .. ".") end
	table.insert(lines, StartText(w.quest))
	if ns.quests[w.quest][7] then
		table.insert(lines, IsMarked(w.quest) and "|cff40ff40Markören är satt. Klicka för att ta bort den.|r"
			or "|cff40ff40Klicka för att sätta en markör där.|r")
	end
	return lines
end

-- Whether there is a quest to go and take for it, with a known place.
function ns.CanMark(id)
	local w = ns.QuestFor(id)
	return w and w.state == "start" and ns.quests[w.quest][7] ~= nil or false
end

local function Unmark()
	pcall(C_Map.ClearUserWaypoint)
	ns.Char().mark = nil
end

-- Click on an item: sets the marker, or takes it away if it is there.
function ns.ToggleMark(id)
	local w = ns.QuestFor(id)
	if not w then return end
	local q = ns.quests[w.quest]
	if w.state == "done" then
		ns.Print(q[1] .. " är redan gjort.")
	elseif w.state == "on" then
		ns.Print("du har redan " .. q[1] .. " i uppdragsloggen.")
	elseif not q[7] then
		ns.Print(q[1] .. ": " .. StartText(w.quest))
	elseif IsMarked(w.quest) then
		Unmark()
		ns.Print("markören är borttagen.")
	else
		local x, y = q[8] / 100, q[9] / 100
		local ok = pcall(function()
			C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(q[7], x, y))
			C_SuperTrack.SetSuperTrackedUserWaypoint(true)
		end)
		ns.Char().mark = { quest = w.quest, map = q[7], x = x, y = y }
		ok = ok and IsMarked(w.quest)
		if not ok then ns.Char().mark = nil end
		ns.Print((ok and "markör satt för " or "spelet tog inte emot markören för ") .. q[1] .. ". " .. StartText(w.quest))
	end
end

-- Taking the quest takes the marker away; the marks follow the quest log.
local events = CreateFrame("Frame")
for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, a, b)
	local m = ns.Char() and ns.Char().mark
	-- Older clients send the log index before the quest.
	if event == "QUEST_ACCEPTED" and m and (a == m.quest or b == m.quest) then
		if IsMarked(m.quest) then Unmark() else ns.Char().mark = nil end
	end
	ns.Soon()
end)
