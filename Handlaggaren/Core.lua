-- Handläggaren: quest automation.
-- Talking to a quest giver: picks up its quests and hands in finished
-- ones, then accepts and completes them. Holding Shift when the window
-- opens skips everything for that conversation. Never hands in a quest
-- that costs gold. With a choice of rewards it marks the one that sells
-- for most and lets you choose (or picks it, with /hl belöning). Gray
-- (trivial) quests are left alone unless /hl grå. Choosing an NPC's only
-- chat option is off by default (/hl prat): some single options do things
-- (set your home, open a vendor). Quests a party member shares are left
-- for you to accept or decline unless /hl delade. Repeatable quests
-- (Runecloth and other turn-ins that use up items) are left alone unless
-- /hl upprepade. In a party, says in party chat when one of your quests
-- has all its objectives done, as Questie does (/hl meddela turns it off).
-- /hl överge (0.5, off by default) abandons quests that have gone gray:
-- when you level up and at login, never one that is complete (it can still
-- be handed in), a daily or weekly, or one in combat. Each is named in chat.
--
-- Written for Forever's retail-based client (C_GossipInfo), with the older
-- quest greeting functions for NPCs that use that window instead.

local defaults = {
	on = false,       -- accept and hand in (opt-in since 0.5.1; saved settings are kept)
	pickBest = false, -- pick the most valuable reward instead of only marking it
	share = false,    -- share newly accepted quests with the group
	gossip = false,   -- choose an NPC's only chat option
	trivial = false,  -- also take gray quests
	shared = false,   -- accept quests a party member shares
	repeatable = false, -- also pick up repeatable quests (turn-ins that use up items)
	announce = true,  -- tell the party when a quest's objectives are done
	abandonGray = false, -- abandon quests that have gone gray (0.5, opt-in)
}

local db
local skipping = false   -- Shift was down when this conversation opened
local marker

local GetItemInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff99cc66Handläggaren:|r " .. text)
end

local function Money(copper)
	copper = math.floor(copper or 0)
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
	if s > 0 then return string.format("%ds %dc", s, c) end
	return string.format("%dc", c)
end

local function Active()
	return db and db.on and not skipping
end

-- Quests already tried in the last half minute. A quest that cannot be
-- accepted (full log) or handed in (needs gold) would otherwise reopen
-- every time you talk to the NPC and hide the rest of the conversation.
local tried = {}
local function FirstTry(questID)
	if not questID then return true end
	if GetTime() - (tried[questID] or -999) < 30 then return false end
	tried[questID] = GetTime()
	return true
end

---------------------------------------------------------------------------
-- Gossip windows (most NPCs).

local function OnGossip()
	skipping = skipping or IsShiftKeyDown()   -- stays on until the conversation ends
	if not Active() or not C_GossipInfo then return end
	-- Finished quests first.
	for _, q in ipairs(C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}) do
		if q.isComplete and q.questID and FirstTry(q.questID) then
			C_GossipInfo.SelectActiveQuest(q.questID)
			return
		end
	end
	for _, q in ipairs(C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}) do
		if q.questID and not q.isIgnored and (db.trivial or not q.isTrivial)
			and (db.repeatable or not q.repeatable) and FirstTry(q.questID) then
			C_GossipInfo.SelectAvailableQuest(q.questID)
			return
		end
	end
	if db.gossip and C_GossipInfo.GetOptions and C_GossipInfo.SelectOption then
		local options = C_GossipInfo.GetOptions() or {}
		local available = C_GossipInfo.GetAvailableQuests and #C_GossipInfo.GetAvailableQuests() or 0
		local active = C_GossipInfo.GetActiveQuests and #C_GossipInfo.GetActiveQuests() or 0
		if #options == 1 and available == 0 and active == 0 and options[1].gossipOptionID then
			C_GossipInfo.SelectOption(options[1].gossipOptionID)
		end
	end
end

-- The older quest greeting window (NPCs with only quests).
local function OnGreeting()
	skipping = skipping or IsShiftKeyDown()   -- stays on until the conversation ends
	if not Active() then return end
	-- This window gives titles, not quest IDs; the title stands in for the ID.
	for i = 1, (GetNumActiveQuests and GetNumActiveQuests() or 0) do
		local title, isComplete = GetActiveTitle(i)
		if isComplete and FirstTry("a:" .. tostring(title)) then
			SelectActiveQuest(i)
			return
		end
	end
	for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
		local isTrivial, isRepeatable, _
		if GetAvailableQuestInfo then isTrivial, _, isRepeatable = GetAvailableQuestInfo(i) end
		local title = GetAvailableTitle and GetAvailableTitle(i)
		if (db.trivial or not isTrivial) and (db.repeatable or not isRepeatable)
			and FirstTry("n:" .. tostring(title or i)) then
			SelectAvailableQuest(i)
			return
		end
	end
end

---------------------------------------------------------------------------
-- The quest window itself.

local function OnDetail()
	if IsShiftKeyDown() then skipping = true end
	if not Active() then return end
	-- Quests the game accepts by itself need nothing from us. (Escort
	-- quests ask through QUEST_ACCEPT_CONFIRM, which is left to you.)
	if QuestGetAutoAccept and QuestGetAutoAccept() then return end
	-- A shared quest comes from a player, not an NPC.
	if not db.shared and UnitExists("questnpc") and UnitIsPlayer("questnpc") then return end
	AcceptQuest()
end

local function OnProgress()
	if IsShiftKeyDown() then skipping = true end
	if not Active() then return end
	if IsQuestCompletable() and (GetQuestMoneyToGet and GetQuestMoneyToGet() or 0) == 0 then
		CompleteQuest()
	end
end

-- The reward buttons: retail's list, or the older numbered globals.
local function RewardButton(i)
	local frame = QuestInfoRewardsFrame
	if frame and frame.RewardButtons and frame.RewardButtons[i] then return frame.RewardButtons[i] end
	return _G["QuestInfoRewardsFrameQuestInfoItem" .. i]
end

local function Mark(button)
	if not marker then
		marker = CreateFrame("Frame", nil, UIParent)
		marker:SetSize(18, 18)
		marker.icon = marker:CreateTexture(nil, "OVERLAY")
		marker.icon:SetAllPoints()
		marker.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
	end
	marker:SetParent(button)
	marker:SetFrameLevel(button:GetFrameLevel() + 5)
	marker:ClearAllPoints()
	marker:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -2)
	marker:Show()
end

-- Raised whenever a reward screen opens or closes, so a retry that was
-- waiting for item data knows whether it is still the same screen.
local rewardScreen = 0
local LOAD_TRIES = 4      -- checks, half a second apart, for uncached rewards

local function OnComplete(attempt)
	attempt = attempt or 1
	if marker then marker:Hide() end
	if IsShiftKeyDown() then skipping = true end
	local choices = GetNumQuestChoices() or 0
	if choices <= 1 then
		if Active() then GetQuestReward(choices) end
		return
	end
	-- Several rewards: find the one that sells for most. An item the client
	-- hasn't loaded yet has no price; it may be the best one, so ask for it
	-- and look again rather than pick without it.
	local best, bestPrice, unknown = nil, -1, false
	for i = 1, choices do
		local link = GetQuestItemLink("choice", i)
		local price = link and select(11, GetItemInfo(link))
		if not price then
			unknown = true
			if link and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, link) end
		end
		price = price or 0
		if price > bestPrice then best, bestPrice = i, price end
	end
	if unknown and attempt < LOAD_TRIES then
		local screen = rewardScreen
		C_Timer.After(0.5, function()
			if screen == rewardScreen then OnComplete(attempt + 1) end
		end)
		return
	end
	if not best or bestPrice <= 0 then return end
	if Active() and db.pickBest and not unknown then
		Print(string.format("valde %s (säljs för %s).", GetQuestItemLink("choice", best) or "belöningen", Money(bestPrice)))
		GetQuestReward(best)
		return
	end
	-- Only mark it; the frame may still be laying itself out.
	C_Timer.After(0.1, function()
		local button = RewardButton(best)
		if button and button:IsShown() then Mark(button) end
	end)
end

local function OnAccepted(questID)
	if not db or not db.share or not questID or not IsInGroup() then return end
	if C_QuestLog and C_QuestLog.IsPushableQuest and not C_QuestLog.IsPushableQuest(questID) then return end
	if C_QuestLog and C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(questID) end
	if QuestLogPushQuest then QuestLogPushQuest() end
end

---------------------------------------------------------------------------
-- Telling the party when a quest is done.

-- questID -> whether its objectives were done at the last look. A quest
-- seen for the first time (after login, or just accepted with the items
-- already in your bags) is only noted, so nothing is announced twice.
local wasDone = {}

local function QuestLogDone()
	local now = {}
	if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.IsComplete then
		for i = 1, C_QuestLog.GetNumQuestLogEntries() do
			local info = C_QuestLog.GetInfo(i)
			if info and not info.isHeader and info.questID and info.questID > 0 then
				now[info.questID] = { done = C_QuestLog.IsComplete(info.questID) and true or false, title = info.title }
			end
		end
	elseif GetNumQuestLogEntries and GetQuestLogTitle then
		for i = 1, GetNumQuestLogEntries() do
			local title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
			if not isHeader and questID then now[questID] = { done = isComplete == 1, title = title } end
		end
	end
	return now
end

local function InParty()
	if not IsInGroup(LE_PARTY_CATEGORY_HOME) then return false end
	-- Battleground and arena groups have no use for your quests.
	local _, kind = IsInInstance()
	return kind ~= "pvp" and kind ~= "arena"
end

local function Announce(questID, title)
	local link = GetQuestLink and GetQuestLink(questID)
	local text = string.format("{rt1} Handläggaren: klart: %s", link or ("[" .. (title or questID) .. "]"))
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
	-- pcall: the client can refuse addon chat (in some instance fights).
	if send then pcall(send, text, "PARTY") end
end

local function CheckQuests()
	local now = QuestLogDone()
	if db.announce and InParty() then
		for id, q in pairs(now) do
			if q.done and wasDone[id] == false then Announce(id, q.title) end
		end
	end
	wasDone = {}
	for id, q in pairs(now) do wasDone[id] = q.done end
end

-- QUEST_LOG_UPDATE comes in bursts; look once it has settled.
local checkPending = false
local function QueueCheck()
	if checkPending then return end
	checkPending = true
	C_Timer.After(0.3, function()
		checkPending = false
		CheckQuests()
	end)
end

---------------------------------------------------------------------------
-- Abandoning gray quests (0.5, /hl överge).

-- Gray as the quest log colors it: more levels under yours than the game's
-- range for the green ones. Nil when the client can't tell.
local function IsGray(level, playerLevel)
	if not level or level <= 0 then return nil end
	local range = (UnitQuestTrivialLevelRange and UnitQuestTrivialLevelRange("player"))
		or (GetQuestGreenRange and GetQuestGreenRange("player"))
	if type(range) == "number" then return level < playerLevel - range end
	if GetQuestDifficultyColor and QuestDifficultyColors and QuestDifficultyColors.trivial then
		return GetQuestDifficultyColor(level) == QuestDifficultyColors.trivial
	end
	return nil
end

local function Abandon(questID)
	local q = C_QuestLog
	if q and q.SetSelectedQuest and q.SetAbandonQuest and q.AbandonQuest then
		q.SetSelectedQuest(questID)
		q.SetAbandonQuest()
		q.AbandonQuest()
		return true
	end
	return false
end

local missingWarned = false
local abandonAfterCombat = false
-- playerLevel: from PLAYER_LEVEL_UP, which can arrive before UnitLevel has it.
local function AbandonGray(playerLevel)
	if not db.abandonGray then return end
	if InCombatLockdown() then abandonAfterCombat = true return end
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.IsComplete) then return end
	playerLevel = math.max(playerLevel or 0, UnitLevel("player") or 0)
	local gray = {}
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader and not info.isHidden and info.questID and info.questID > 0
			and (info.frequency or 0) == 0 and not C_QuestLog.IsComplete(info.questID)
			and IsGray(info.level, playerLevel) then
			table.insert(gray, { id = info.questID, title = info.title, level = info.level })
		end
	end
	for _, quest in ipairs(gray) do
		local link = (GetQuestLink and GetQuestLink(quest.id)) or ("[" .. tostring(quest.title) .. "]")
		if Abandon(quest.id) then
			Print(string.format("övergav %s (nivå %d, grått).", link, quest.level))
		elseif not missingWarned then
			missingWarned = true
			Print("klienten kan inte överge uppdrag åt tillägg; /hl överge gör inget här.")
			return
		end
	end
end

-- Settled: after a level-up the log and your level take a moment.
local abandonPending = false
local function QueueAbandon(playerLevel)
	if abandonPending then return end
	abandonPending = true
	C_Timer.After(2, function()
		abandonPending = false
		pcall(AbandonGray, playerLevel)
	end)
end

---------------------------------------------------------------------------

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL",
	"QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_ACCEPTED", "GOSSIP_CLOSED", "QUEST_FINISHED",
	"QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
	pcall(events.RegisterEvent, events, event)
end

events:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... == "Handlaggaren" then
			HandlaggarenDB = HandlaggarenDB or {}
			db = HandlaggarenDB
			for k, v in pairs(defaults) do
				if db[k] == nil then db[k] = v end
			end
		end
	elseif not db then
		return
	elseif event == "GOSSIP_SHOW" then OnGossip()
	elseif event == "QUEST_GREETING" then OnGreeting()
	elseif event == "QUEST_DETAIL" then OnDetail()
	elseif event == "QUEST_PROGRESS" then OnProgress()
	elseif event == "QUEST_LOG_UPDATE" then QueueCheck()
	elseif event == "PLAYER_LEVEL_UP" then
		if InCombatLockdown() then abandonAfterCombat = true else QueueAbandon((...)) end
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- Login and reload; zoning in and out of instances is no news.
		local login, reload = ...
		if login or reload then QueueAbandon() end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if abandonAfterCombat then
			abandonAfterCombat = false
			QueueAbandon()
		end
	elseif event == "QUEST_COMPLETE" then
		rewardScreen = rewardScreen + 1
		OnComplete()
	elseif event == "QUEST_ACCEPTED" then
		-- Retail passes the quest ID; older clients pass the log index first.
		local a, b = ...
		OnAccepted(b or a)
	elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
		rewardScreen = rewardScreen + 1
		if marker then marker:Hide() end
		-- These also fire when the NPC's chat window hands over to the quest
		-- window (or back), which is still the same conversation: Shift held
		-- when it opened must keep skipping. Decide afresh only once neither
		-- window is open.
		C_Timer.After(0.2, function()
			local gossip = GossipFrame and GossipFrame:IsShown()
			local quest = QuestFrame and QuestFrame:IsShown()
			if not gossip and not quest then skipping = false end
		end)
	end
end)

local SETTINGS = {
	{ "on", "", "automatiken" },
	{ "pickBest", "belöning", "välj dyraste belöningen själv" },
	{ "share", "dela", "dela nya uppdrag med gruppen" },
	{ "gossip", "prat", "välj NPC:ns enda pratval" },
	{ "trivial", "grå", "ta gråa uppdrag" },
	{ "shared", "delade", "ta uppdrag som gruppen delar" },
	{ "repeatable", "upprepade", "ta upprepningsbara uppdrag" },
	{ "announce", "meddela", "säg till gruppen när ett uppdrag är klart" },
	{ "abandonGray", "överge", "överge uppdrag som blivit gråa" },
}

local function Status()
	local parts = {}
	for _, s in ipairs(SETTINGS) do
		table.insert(parts, string.format("%s: %s", s[3], db[s[1]] and "|cff40ff40på|r" or "|cffff4040av|r"))
	end
	Print(table.concat(parts, ", ") .. ". Håll Shift för att hoppa över.")
end

SLASH_HANDLAGGAREN1 = "/hl"
SLASH_HANDLAGGAREN2 = "/handlaggaren"
SlashCmdList.HANDLAGGAREN = function(msg)
	local cmd = strtrim(msg or ""):lower()
	if cmd == "" then Status() return end
	if cmd == "av" or cmd == "på" or cmd == "pa" then
		db.on = cmd ~= "av"
		Status()
		return
	end
	local aliases = { ["belöning"] = "pickBest", beloning = "pickBest", dela = "share", prat = "gossip", ["grå"] = "trivial", gra = "trivial", delade = "shared", upprepade = "repeatable", meddela = "announce", ["överge"] = "abandonGray", overge = "abandonGray" }
	local key = aliases[cmd]
	if not key then
		Print("/hl visar inställningarna. /hl av | på, /hl belöning, /hl dela, /hl prat, /hl grå, /hl delade, /hl upprepade, /hl meddela, /hl överge slår av eller på.")
		return
	end
	db[key] = not db[key]
	Status()
	-- Turned on: clear out what is gray already.
	if key == "abandonGray" and db[key] then QueueAbandon() end
end
