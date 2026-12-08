-- ApiProbe: records which API functions and frames exist on this client,
-- into ApiProbeDB (written to WTF/Account/<account>/SavedVariables/ApiProbe.lua
-- on /reload or logout). /probe prints what is missing.

local NAMES = {
	-- items, spells
	"GetItemInfo", "C_Item.GetItemInfo", "C_Item.GetItemInfoInstant", "C_Item.RequestLoadItemDataByID",
	"GetSpellInfo", "C_Spell.GetSpellInfo", "C_Spell.GetSpellName", "GetSpellLink", "C_Spell.GetSpellLink",
	-- bags, merchant
	"C_Container.GetContainerItemInfo", "C_Container.UseContainerItem", "C_Container.GetContainerNumSlots",
	"GetContainerItemInfo", "UseContainerItem", "CanMerchantRepair", "GetRepairAllCost", "RepairAllItems",
	-- professions
	"GetNumTradeSkills", "GetTradeSkillLine", "GetTradeSkillInfo", "GetTradeSkillItemLink",
	"GetTradeSkillRecipeLink", "GetTradeSkillCooldown", "C_TradeSkillUI", "C_TradeSkillUI.GetAllRecipeIDs",
	"C_TradeSkillUI.GetRecipeInfo", "C_TradeSkillUI.GetBaseProfessionInfo", "C_TradeSkillUI.GetTradeSkillLine",
	"GetNumCrafts", "GetCraftDisplaySkillLine", "GetCraftInfo", "GetCraftItemLink",
	"GetNumSkillLines", "GetSkillLineInfo", "GetProfessions", "GetProfessionInfo",
	-- map, units, combat
	"C_Map.GetBestMapForUnit", "C_Map.GetPlayerMapPosition", "C_Map.GetWorldPosFromMapPos",
	"C_Map.GetMapRectOnMap", "CreateVector2D", "GetPlayerInfoByGUID", "CombatLogGetCurrentEventInfo",
	"C_NamePlate.GetNamePlates", "GetQuestDifficultyColor", "C_PartyInfo.InviteUnit", "InviteUnit",
	-- guild, chat
	"C_GuildInfo.GuildRoster", "GuildRoster", "GetGuildRosterShowOffline", "C_ChatInfo.SendAddonMessage",
	"SendAddonMessage", "ChatFrame_SendTell", "ChatEdit_GetActiveWindow", "ChatEdit_InsertLink", "Ambiguate",
	-- UI
	"TooltipDataProcessor.AddTooltipPostCall", "BackdropTemplateMixin", "RaidNotice_AddMessage",
	"RAID_CLASS_COLORS", "LOCALIZED_CLASS_NAMES_MALE", "SOUNDKIT.RAID_WARNING", "WorldMapFrame",
	"WorldMapFrame.ScrollContainer.Child", "UISpecialFrames", "C_Timer.NewTicker", "bit.band", "strsplit",
	"Settings.RegisterCanvasLayoutCategory", "InterfaceOptions_AddCategory", "C_AddOns.GetAddOnInfo",
	"GetAddOnInfo", "C_QuestLog.GetInfo", "GetQuestLogTitle", "C_Item.GetItemQualityColor",
	-- round 2: death recap, restrictions, modern professions, names
	"C_DeathRecap", "C_DeathRecap.GetRecapEvents", "C_DeathRecap.HasRecapEvents", "C_DeathRecap.GetRecapLink",
	"C_DeathRecap.GetRecapMaxHealth", "DeathRecap_GetEvents", "DeathRecap_HasEvents", "GetDeathRecapLink",
	"DeathRecapFrame", "C_DamageMeter", "issecretvalue", "C_Secrets", "C_CombatLog", "C_EventUtils.IsEventValid",
	"C_TradeSkillUI.GetProfessionInfoBySkillLineID", "C_TradeSkillUI.GetChildProfessionInfo",
	"C_TradeSkillUI.GetRecipeCooldown", "C_TradeSkillUI.GetRecipeOutputItemData", "C_TradeSkillUI.GetRecipeSchematic",
	"C_TradeSkillUI.GetRecipeItemLink", "C_TradeSkillUI.GetRecipeLink", "C_TradeSkillUI.IsTradeSkillLinked",
	"C_TradeSkillUI.IsTradeSkillGuild", "C_TradeSkillUI.IsNPCCrafting", "C_TradeSkillUI.GetProfessionInfoByRecipeID",
	"C_TradeSkillUI.OpenTradeSkill", "ProfessionsFrame", "TradeSkillFrame", "C_Item.GetItemNameByID",
	"C_TooltipInfo", "Enum.TooltipDataType.Item", "Enum.TooltipDataType.Unit", "C_Spell.GetSpellCooldown",
	"UnitIsFriend", "UnitIsEnemy", "PlaySound", "GetRealZoneText", "C_Map.GetMapInfo",
	-- round 3: does the default UI already have these backlog features?
	"GetAchievementInfo", "C_AchievementInfo", "AchievementFrame", "GetTotalAchievementPoints",
	"C_Container.SortBags", "ContainerFrameCombinedBags", "BagItemAutoSortButton",
	"MainMenuBarArtFrame", "MainActionBar", "MultiBarBottomLeft", "EditModeManagerFrame", "ActionButton1",
	"ChatFrame_AddMessageEventFilter", "Screenshot", "DoEmote", "C_ChatInfo.PerformEmote",
	"C_QuestLog.SetSelectedQuest", "QuestLogPushQuest", "C_GossipInfo.GetAvailableQuests", "C_GossipInfo.SelectOption",
	"GetQuestReward", "AcceptQuest", "CompleteQuest", "GetNumQuestChoices", "GetQuestItemLink",
	"COMBATLOG_XPGAIN_FIRSTPERSON", "SOUNDKIT.UI_BNET_TOAST", "SendChatMessage", "RequestTimePlayed",
	-- round 4: anything that knows where the world is on the screen (Lantmäteriet's markers)
	"C_Navigation", "C_Navigation.GetFrame", "C_Navigation.GetDistance", "C_Navigation.WasClampedToScreen",
	"C_Navigation.GetTargetState", "C_Map.SetUserWaypoint", "C_Map.ClearUserWaypoint", "C_Map.HasUserWaypoint",
	"C_Map.GetUserWaypoint", "C_SuperTrack.SetSuperTrackedUserWaypoint", "C_SuperTrack.IsSuperTrackingUserWaypoint",
	"UiMapPoint", "UiMapPoint.CreateFromCoordinates", "SuperTrackedFrame", "UnitPosition", "GetCameraZoom",
	"GetCameraPosition", "GetCameraFacing", "GetCameraPitch", "C_Camera", "WorldToScreen", "C_WorldToScreen",
	"IsMouseButtonDown", "GetPlayerFacing", "C_Minimap", "C_Minimap.GetTrackingInfo", "C_NamePlate.GetNamePlateForUnit",
}

-- Events that may or may not exist on this client.
local EVENTS = {
	"COMBAT_LOG_EVENT_UNFILTERED", "PLAYER_DEAD", "NAME_PLATE_UNIT_ADDED", "MERCHANT_SHOW",
	"GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW",
	"TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_CLOSE", "NEW_RECIPE_LEARNED",
	"CRAFT_SHOW", "CRAFT_UPDATE", "TRADE_SKILL_UPDATE", "CHAT_MSG_COMBAT_HOSTILE_DEATH", "CHAT_MSG_COMBAT_SELF_HITS",
	"UNIT_HEALTH", "PLAYER_ENTERING_WORLD", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
	"UPDATE_MOUSEOVER_UNIT", "ZONE_CHANGED_NEW_AREA", "TIME_PLAYED_MSG", "PLAYER_LEVEL_UP",
}

-- Record every blocked or forbidden action, whoever caused it.
ApiProbeBlocked = {}
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("ADDON_ACTION_BLOCKED")
watcher:RegisterEvent("ADDON_ACTION_FORBIDDEN")
watcher:SetScript("OnEvent", function(_, event, addon, func)
	table.insert(ApiProbeBlocked, { event = event, addon = tostring(addon), func = tostring(func), t = date and date("%H:%M:%S") })
	if ApiProbeDB then ApiProbeDB.blocked = ApiProbeBlocked end
end)

-- Guild chat log: why some members' guild lines never reach the chat tab.
-- Each CHAT_MSG_GUILD/OFFICER is recorded with its sender, which arguments
-- are secret, what every registered chat filter answers for it (run again
-- here under pcall), and whether ChatFrame1 then showed it. In
-- ApiProbeDB.chat after /reload; /probe chatt prints the latest.
local chatLog = {}
local function Show(v)
	if issecretvalue and issecretvalue(v) then return "<secret>" end
	if type(v) == "string" then return v:sub(1, 80) end
	return tostring(v)
end
local function ChatFilters(event)
	local get = ChatFrame_GetMessageEventFilters or (ChatFrameUtil and ChatFrameUtil.GetMessageEventFilters)
	if not get then return nil end
	local ok, list = pcall(get, event)
	return ok and type(list) == "table" and list or nil
end
local chatWatch = CreateFrame("Frame")
chatWatch:RegisterEvent("CHAT_MSG_GUILD")
chatWatch:RegisterEvent("CHAT_MSG_OFFICER")
chatWatch:SetScript("OnEvent", function(_, event, ...)
	local n = select("#", ...)
	local args = { ... }
	local e = { t = date and date("%H:%M:%S"), event = event, msg = Show(args[1]), author = Show(args[2]),
		guid = Show(args[12]), line = Show(args[11]), secret = {}, filters = {} }
	for i = 1, n do
		if issecretvalue and issecretvalue(args[i]) then table.insert(e.secret, i) end
	end
	local filters = ChatFilters(event)
	if filters then
		for i, filter in ipairs(filters) do
			local ok, hide = pcall(filter, ChatFrame1, event, unpack(args, 1, n))
			e.filters[i] = ok and Show(hide) or ("error: " .. Show(hide))
		end
	else
		e.filters = "no filter list"
	end
	e.shown = false
	table.insert(chatLog, e)
	if #chatLog > 200 then table.remove(chatLog, 1) end
	ApiProbeDB = ApiProbeDB or {}
	ApiProbeDB.chat = chatLog
end)
if ChatFrame1 then
	hooksecurefunc(ChatFrame1, "AddMessage", function(_, text)
		if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return end
		for i = #chatLog, math.max(1, #chatLog - 5), -1 do
			local e = chatLog[i]
			if not e.shown and e.msg ~= "<secret>" and text:find(e.msg, 1, true) then
				e.shown = true
				return
			end
		end
	end)
end

local function ChatReport()
	local out = DEFAULT_CHAT_FRAME
	out:AddMessage(string.format("|cffaaaaaaApiProbe:|r %d gillerader loggade:", #chatLog))
	for i = math.max(1, #chatLog - 9), #chatLog do
		local e = chatLog[i]
		local f = type(e.filters) == "table" and table.concat(e.filters, ",") or tostring(e.filters)
		out:AddMessage(string.format("  %s %s %s visad=%s hemliga={%s} filter={%s}", e.t or "", (e.event:gsub("CHAT_MSG_", "")),
			e.author, tostring(e.shown), table.concat(e.secret, ","), f))
	end
end

-- Death recap: what the most recent recaps hold, if addons may read them.
local function RecapSample()
	local C = C_DeathRecap
	if not C or not C.GetRecapEvents then return end
	local sample = {}
	for id = 1, 20 do
		local ok, has = pcall(C.HasRecapEvents or function() return true end, id)
		if ok and has then
			local ok2, events = pcall(C.GetRecapEvents, id)
			if ok2 and type(events) == "table" then
				local last = events[1]
				local copy = {}
				if type(last) == "table" then
					for k, v in pairs(last) do copy[k] = (type(v) == "number" or type(v) == "string" or type(v) == "boolean") and v or type(v) end
				end
				sample[id] = { count = #events, first = copy }
			else
				sample[id] = { error = tostring(events) }
			end
		end
	end
	return sample
end

local function Lookup(path)
	local value = _G
	for part in path:gmatch("[^%.]+") do
		if type(value) ~= "table" then return nil end
		value = value[part]
	end
	return value
end

local function Probe()
	local result = { missing = {}, present = {} }
	for _, name in ipairs(NAMES) do
		local ok, value = pcall(Lookup, name)
		if ok and value ~= nil then
			result.present[name] = type(value)
		else
			table.insert(result.missing, name)
		end
	end
	local version, build, date, toc = GetBuildInfo()
	result.build = { version = version, build = build, date = date, toc = toc }
	result.tooltipScripts = {
		OnTooltipSetItem = GameTooltip:HasScript("OnTooltipSetItem"),
		OnTooltipSetUnit = GameTooltip:HasScript("OnTooltipSetUnit"),
	}
	-- What the item API actually returns, for a common item (Linen Cloth).
	local GII = GetItemInfo or (C_Item and C_Item.GetItemInfo)
	if GII then result.itemInfoLinen = { GII(2589) } end
	if C_Spell and C_Spell.GetSpellInfo then
		local info = C_Spell.GetSpellInfo(2550)
		result.spellInfoCooking = type(info) == "table" and info or { info }
	end
	result.events = {}
	if C_EventUtils and C_EventUtils.IsEventValid then
		for _, event in ipairs(EVENTS) do result.events[event] = C_EventUtils.IsEventValid(event) and true or false end
	end
	result.recap = RecapSample()
	-- Own professions through the modern API.
	if GetProfessions then
		result.professions = {}
		for _, index in ipairs({ GetProfessions() }) do
			if index then
				local name, _, rank, max, _, _, skillLine = GetProfessionInfo(index)
				table.insert(result.professions, { name = name, rank = rank, max = max, skillLine = skillLine })
			end
		end
	end
	-- Settings that tell whether a built-in feature is in use.
	result.cvars = {}
	for _, cvar in ipairs({ "combinedBags", "taintLog", "scriptErrors" }) do
		local ok, value = pcall(GetCVar, cvar)
		result.cvars[cvar] = ok and value or "error"
	end
	-- Every setting about names over heads and nameplates, with its value
	-- (Bolagsverket's namnskyltar: which names this client uses).
	local all = C_Console and C_Console.GetAllCommands or ConsoleGetAllCommands
	result.nameCvars = {}
	if all then
		local ok, list = pcall(all)
		for _, c in ipairs(ok and type(list) == "table" and list or {}) do
			local name = type(c) == "table" and c.command
			if type(name) == "string" and (name:lower():find("nameplate") or name:lower():find("unitname")) then
				local okValue, value = pcall(GetCVar, name)
				result.nameCvars[name] = okValue and value ~= nil and tostring(value) or "(no value)"
			end
			-- The raid marker over your head (2026-11-14): anything that might size it.
			local lower = type(name) == "string" and name:lower() or ""
			if lower:find("raid") or lower:find("marker") or lower:find("icon") or lower:find("scale") or lower:find("target") then
				result.markerCvars = result.markerCvars or {}
				local okValue, value = pcall(GetCVar, name)
				result.markerCvars[name] = okValue and value ~= nil and tostring(value) or "(no value)"
			end
		end
	end
	-- No list on this client (2026-11-14): try names from several game
	-- versions; only the ones the client has are saved.
	result.hasCommandList = all and true or false
	for _, name in ipairs({
		"nameplateShowFriends", "nameplateShowFriendlyPlayers", "nameplateShowFriendlyPlayerUnits",
		"nameplateShowFriendlyNPCs", "nameplateShowFriendlyNpcs", "nameplateShowAll", "nameplateShowEnemies",
		"nameplateShowSelf", "nameplateShowOnlyNames", "nameplateShowOnlyNameForFriendlyPlayerUnits",
		"nameplateShowFriendlyMinions", "nameplateShowFriendlyPets", "nameplateShowFriendlyGuardians",
		"nameplateShowFriendlyTotems", "nameplateShowFriendlyPlayerMinions", "nameplateShowFriendlyPlayerPets",
		"nameplateShowFriendlyPlayerGuardians", "nameplateShowFriendlyPlayerTotems",
		"nameplateShowEnemyMinions", "nameplateShowEnemyMinus", "nameplateShowEnemyPets",
		"nameplateUseClassColorForFriendlyPlayerUnitNames", "nameplateShowClassColor", "nameplateShowFriendlyClassColor",
		"ShowClassColorInFriendlyNameplate", "ShowClassColorInNameplate", "nameplateStyle", "nameplateSize",
		"nameplateGlobalScale", "nameplateMaxDistance", "nameplateMotion", "nameplateOtherAtBase",
		"nameplateHideHealthAndPower", "nameplateShowDebuffsOnFriendly", "nameplateResourceOnTarget",
		"nameplateFriendlyHealthBar", "nameplateShowFriendlyHealthBars", "nameplateSimplified",
		"UnitNameOwn", "UnitNameNPC", "UnitNamePlayerGuild", "UnitNamePlayerPVPTitle", "UnitNameGuildTitle",
		"UnitNameFriendlyPlayerName", "UnitNameFriendlyPetName", "UnitNameFriendlyGuardianName",
		"UnitNameFriendlyTotemName", "UnitNameFriendlyMinionName", "UnitNameEnemyPlayerName",
		"UnitNameEnemyPetName", "UnitNameEnemyGuardianName", "UnitNameEnemyTotemName", "UnitNameEnemyMinionName",
		"UnitNameNonCombatCreatureName", "UnitNameFriendlySpecialNPCName", "UnitNameHostleNPC",
		"UnitNameInteractiveNPC", "UnitNameForceHideMinus", "ShowQuestUnitCircles", "findYourselfMode",
	}) do
		local ok, value = pcall(GetCVar, name)
		if ok and value ~= nil then result.nameCvars[name] = tostring(value) end
	end
	-- The options panel's own settings: each checkbox names its variable.
	-- "category name / label" -> variable = value, for anything about names.
	result.panelSettings = {}
	pcall(function()
		local panel = _G.SettingsPanel
		local cats = panel and panel.GetAllCategories and panel:GetAllCategories() or {}
		local function Walk(cat, depth)
			if depth > 4 or not cat then return end
			local catName = cat.GetName and cat:GetName() or "?"
			local layout = cat.GetLayout and cat:GetLayout()
			local inits = layout and layout.GetInitializers and layout:GetInitializers() or {}
			for _, init in ipairs(inits) do
				local data = init.GetData and init:GetData() or init.data
				local setting = data and data.setting
				local var = setting and setting.GetVariable and setting:GetVariable()
				local label = data and data.name or (setting and setting.GetName and setting:GetName())
				local text = tostring(var) .. " " .. tostring(label) .. " " .. tostring(catName)
				if var and (text:lower():find("name") or text:lower():find("plate")) then
					local okValue, value = pcall(function() return setting:GetValue() end)
					result.panelSettings[catName .. " / " .. tostring(label)] = tostring(var) .. " = " .. (okValue and tostring(value) or "?")
				end
			end
			for _, sub in ipairs(cat.GetSubcategories and cat:GetSubcategories() or {}) do Walk(sub, depth + 1) end
		end
		for _, cat in ipairs(cats) do Walk(cat, 0) end
	end)
	if GetTotalAchievementPoints then
		local ok, points = pcall(GetTotalAchievementPoints)
		result.achievementPoints = ok and points or "error"
	end
	result.blocked = ApiProbeBlocked
	result.time = time()
	-- Keep snapshots taken earlier (profession window, death recap).
	if ApiProbeDB then
		result.tradeSkill = ApiProbeDB.tradeSkill
		result.recapAfterDeath = ApiProbeDB.recapAfterDeath
	end
	ApiProbeDB = result
	return result
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_DEAD")
f:SetScript("OnEvent", function(_, event)
	C_Timer.After(5, function()
		Probe()
		if event ~= "PLAYER_DEAD" then return end
		-- The recap of this death, field by field, marking secret values.
		local s = {}
		local ok, link = pcall(GetDeathRecapLink)
		s.link = ok and (issecretvalue and issecretvalue(link) and "<secret>" or tostring(link)) or "error"
		local plain = ok and not (issecretvalue and issecretvalue(link)) and type(link) == "string"
		local id = plain and tonumber(link:match("death:(%d+)"))
		s.id = id
		if id and C_DeathRecap and C_DeathRecap.GetRecapEvents then
			local ok2, events = pcall(C_DeathRecap.GetRecapEvents, id)
			if ok2 and type(events) == "table" then
				s.count = #events
				s.events = {}
				for i = 1, math.min(6, #events) do
					local copy = {}
					for k, v in pairs(events[i]) do
						if issecretvalue and issecretvalue(v) then copy[k] = "<secret>"
						elseif type(v) == "table" or type(v) == "function" then copy[k] = type(v)
						else copy[k] = v end
					end
					s.events[i] = copy
				end
			else
				s.error = tostring(events)
			end
		end
		ApiProbeDB.recapAfterDeath = s
	end)
end)

-- Opening a profession window: record what the modern API says about it.
local tf = CreateFrame("Frame")
pcall(tf.RegisterEvent, tf, "TRADE_SKILL_SHOW")
pcall(tf.RegisterEvent, tf, "TRADE_SKILL_LIST_UPDATE")
tf:SetScript("OnEvent", function(_, event)
	C_Timer.After(1, function()
		local T = C_TradeSkillUI
		if not T or not ApiProbeDB then return end
		local s = { event = event }
		local ok, base = pcall(T.GetBaseProfessionInfo)
		if ok and type(base) == "table" then
			s.base = {}
			for k, v in pairs(base) do if type(v) ~= "table" then s.base[k] = v end end
		end
		local ok2, ids = pcall(T.GetAllRecipeIDs)
		if ok2 and type(ids) == "table" then
			s.recipeCount = #ids
			s.recipes = {}
			for i = 1, math.min(5, #ids) do
				local info = T.GetRecipeInfo(ids[i])
				local r = { id = ids[i] }
				if type(info) == "table" then
					for k, v in pairs(info) do if type(v) ~= "table" and type(v) ~= "function" then r[k] = v end end
				end
				if T.GetRecipeOutputItemData then
					local okOut, out = pcall(T.GetRecipeOutputItemData, ids[i])
					if okOut and type(out) == "table" then r.outputItemID, r.outputHyperlink = out.itemID, out.hyperlink end
				end
				if T.GetRecipeCooldown then
					local okCd, cd = pcall(T.GetRecipeCooldown, ids[i])
					if okCd then r.cooldown = cd end
				end
				table.insert(s.recipes, r)
			end
		end
		ApiProbeDB.tradeSkill = s
	end)
end)

-- /probe namn (2026-11-14): every text in the UI showing your name, to find
-- what draws the name over your head. Also saved in ApiProbeDB.nameScan.
local function FrameLabel(frame)
	local parts = {}
	while frame and #parts < 6 do
		local ok, name = pcall(frame.GetName, frame)
		-- Some frames' GetName is their own and returns a FontString (the
		-- damage meter's bars); only a real name is a name.
		if not ok or (issecretvalue and issecretvalue(name)) or type(name) ~= "string" then name = nil end
		local okType, kind = pcall(frame.GetObjectType, frame)
		if not okType or type(kind) ~= "string" then kind = "?" end
		table.insert(parts, 1, name or ("(" .. kind .. ")"))
		local okParent, parent = pcall(frame.GetParent, frame)
		frame = okParent and parent or nil
	end
	return table.concat(parts, " > ")
end

local function NameScan()
	local me = UnitName("player")
	local hits, frames = {}, 0
	local function Check(region)
		local okType, kind = pcall(region.GetObjectType, region)
		if not okType or (kind ~= "FontString" and kind ~= "EditBox" and kind ~= "Button") then return end
		if not region.GetText then return end
		local ok, text = pcall(region.GetText, region)
		if not ok or type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return end
		if text:find(me, 1, true) then
			local okShown, shown = pcall(region.IsVisible, region)
			table.insert(hits, string.format("%s: \"%s\"%s", FrameLabel(region), text,
				okShown and shown and "" or " (dold)"))
		end
	end
	local frame = EnumerateFrames()
	while frame do
		frames = frames + 1
		if not (frame.IsForbidden and frame:IsForbidden()) then
			Check(frame)
			local ok, regions = pcall(function() return { frame:GetRegions() } end)
			if ok then for _, region in ipairs(regions) do Check(region) end end
		end
		frame = EnumerateFrames(frame)
	end
	local plates = 0
	if C_NamePlate and C_NamePlate.GetNamePlates then
		local ok, list = pcall(C_NamePlate.GetNamePlates)
		if ok and type(list) == "table" then plates = #list end
	end
	ApiProbeDB = ApiProbeDB or {}
	ApiProbeDB.nameScan = { name = me, frames = frames, plates = plates, hits = hits }
	local out = DEFAULT_CHAT_FRAME
	out:AddMessage(string.format("|cffaaaaaaApiProbe:|r %d ramar, %d namnskyltar, %d texter med \"%s\":", frames, plates, #hits, me))
	for _, hit in ipairs(hits) do out:AddMessage("  " .. hit) end
end

SLASH_APIPROBE1 = "/probe"
SlashCmdList.APIPROBE = function(msg)
	if strtrim(msg or ""):lower() == "namn" then NameScan() return end
	if strtrim(msg or ""):lower() == "chatt" then ChatReport() return end
	local r = Probe()
	DEFAULT_CHAT_FRAME:AddMessage(string.format("|cffaaaaaaApiProbe:|r %s build %s (toc %s). %d missing: %s",
		tostring(r.build.version), tostring(r.build.build), tostring(r.build.toc), #r.missing, table.concat(r.missing, ", ")))
	DEFAULT_CHAT_FRAME:AddMessage("|cffaaaaaaApiProbe:|r saved; /reload to write it to disk.")
end
