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
	-- round 5: talents (Boverket)
	"GetNumTalentTabs", "GetTalentTabInfo", "GetNumTalents", "GetTalentInfo", "GetTalentPrereqs", "LearnTalent",
	"UnitCharacterPoints", "GetUnspentTalentPoints", "C_ClassTalents", "C_Traits", "PlayerTalentFrame", "ClassTalentFrame",
	"PlayerTalentFrame_Update", "TalentFrame_Update", "PanelTemplates_GetSelectedTab", "GameTooltip.SetTalent",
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

-- Where the player is, for the error log: instance name and type, combat.
local function Where()
	local w = {}
	local ok, inInstance, kind = pcall(IsInInstance)
	if ok then w.instance = inInstance and tostring(kind) or "none" end
	local ok2, name = pcall(GetInstanceInfo)
	if ok2 and inInstance then w.zone = tostring(name) end
	w.combat = InCombatLockdown and InCombatLockdown() or false
	return w
end

-- Error log, kept across sessions in ApiProbeErrors (the last 100 distinct
-- errors; a repeat only bumps its count). The game's own handler still runs.
-- Saved variables load after this file runs, so errors before ADDON_LOADED
-- wait in a table of their own and are added then.
local errorsLoaded = false
local pendingErrors = {}
local function Text(v)
	if issecretvalue and issecretvalue(v) then return "<secret>" end
	return tostring(v)
end
local function RecordError(msg)
	local m = Text(msg)
	local list = errorsLoaded and ApiProbeErrors or pendingErrors
	for _, e in ipairs(list) do
		if e.msg == m then
			e.count = (e.count or 1) + 1
			e.last = date("%Y-%m-%d %H:%M:%S")
			e.where = Where()
			return
		end
	end
	local e = { msg = m, count = 1, first = date("%Y-%m-%d %H:%M:%S"), where = Where() }
	e.last = e.first
	if debugstack then e.stack = debugstack(2, 20, 0) end
	table.insert(list, e)
	while #list > 100 do table.remove(list, 1) end
end
do
	local previous = geterrorhandler()
	seterrorhandler(function(msg, ...)
		pcall(RecordError, msg)
		if previous then return previous(msg, ...) end
	end)
	local loader = CreateFrame("Frame")
	loader:RegisterEvent("ADDON_LOADED")
	loader:SetScript("OnEvent", function(self, _, name)
		if name ~= "ApiProbe" then return end
		self:UnregisterAllEvents()
		ApiProbeErrors = type(ApiProbeErrors) == "table" and ApiProbeErrors or {}
		errorsLoaded = true
		for _, e in ipairs(pendingErrors) do table.insert(ApiProbeErrors, e) end
	end)
end

-- /probe fel: the latest errors in chat; /probe fel rensa empties the log.
local function ShowErrors(clear)
	local out = DEFAULT_CHAT_FRAME
	if clear then
		ApiProbeErrors = {}
		out:AddMessage("|cffaaaaaaApiProbe:|r fel-loggen tömd.")
		return
	end
	local list = ApiProbeErrors or {}
	out:AddMessage(string.format("|cffaaaaaaApiProbe:|r %d fel sparade (hela texten i SavedVariables/ApiProbe.lua efter /reload).", #list))
	for i = math.max(1, #list - 4), #list do
		local e = list[i]
		local w = e.where or {}
		out:AddMessage(string.format("  %dx %s [%s%s] %s", e.count or 1, e.last or "?",
			w.zone or w.instance or "?", w.combat and ", strid" or "", (e.msg or ""):sub(1, 160)))
	end
end

-- Record every blocked or forbidden action, whoever caused it; also kept
-- in the error log with where it happened.
ApiProbeBlocked = {}
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("ADDON_ACTION_BLOCKED")
watcher:RegisterEvent("ADDON_ACTION_FORBIDDEN")
watcher:SetScript("OnEvent", function(_, event, addon, func)
	table.insert(ApiProbeBlocked, { event = event, addon = tostring(addon), func = tostring(func), t = date and date("%H:%M:%S") })
	if ApiProbeDB then ApiProbeDB.blocked = ApiProbeBlocked end
	pcall(RecordError, event .. ": " .. tostring(addon) .. " " .. tostring(func))
end)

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
		result.vignettes = ApiProbeDB.vignettes
		result.minimapTips = ApiProbeDB.minimapTips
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

-- Vignettes: are gathering nodes (or anything else nearby) listed by
-- C_VignetteInfo on Forever? If herbs and ore show up here with positions,
-- Lantmäteriet's marker could tell which known nodes are up. Prints every
-- vignette near you and saves them in ApiProbeDB.vignettes.
local function Plain(v)
	if issecretvalue and issecretvalue(v) then return "<secret>" end
	return v
end
local function VignetteScan()
	local out = DEFAULT_CHAT_FRAME
	local V = C_VignetteInfo
	if not V or not V.GetVignettes then
		out:AddMessage("|cffaaaaaaApiProbe:|r C_VignetteInfo.GetVignettes finns inte.")
		ApiProbeDB = ApiProbeDB or {}
		ApiProbeDB.vignettes = { at = date and date("%Y-%m-%d %H:%M:%S"), missing = true, hasTable = V ~= nil }
		return
	end
	local ok, list = pcall(V.GetVignettes)
	if not ok or type(list) ~= "table" then
		out:AddMessage("|cffaaaaaaApiProbe:|r GetVignettes gav fel: " .. tostring(list))
		ApiProbeDB = ApiProbeDB or {}
		ApiProbeDB.vignettes = { at = date and date("%Y-%m-%d %H:%M:%S"), error = tostring(list) }
		return
	end
	local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local saved = { at = date and date("%Y-%m-%d %H:%M:%S"), map = map, list = {} }
	out:AddMessage(string.format("|cffaaaaaaApiProbe:|r %d vignetter (karta %s):", #list, tostring(map)))
	for _, guid in ipairs(list) do
		local e = { guid = Plain(guid) }
		local okI, info = pcall(V.GetVignetteInfo, guid)
		if okI and type(info) == "table" then
			for k, v in pairs(info) do
				v = Plain(v)
				if type(v) ~= "table" and type(v) ~= "function" and type(v) ~= "userdata" then e[k] = v end
			end
		end
		if map and V.GetVignettePosition then
			local okP, pos = pcall(V.GetVignettePosition, guid, map)
			if okP and pos and pos.GetXY then
				local x, y = pos:GetXY()
				e.x, e.y = Plain(x), Plain(y)
			end
		end
		table.insert(saved.list, e)
		out:AddMessage(string.format("  %s  typ=%s atlas=%s  %s", tostring(e.name), tostring(e.type), tostring(e.atlasName),
			(type(e.x) == "number" and type(e.y) == "number") and string.format("%.1f, %.1f", e.x * 100, e.y * 100) or "ingen position"))
	end
	ApiProbeDB = ApiProbeDB or {}
	ApiProbeDB.vignettes = saved
end

-- Minimap tooltips: what the game shows while the mouse is over the
-- minimap (Lantmäteriet reads herb and ore names from it). For 60 seconds
-- after /probe tips, every change is recorded: whether GameTooltip is
-- shown, its owner, its lines, the cursor's offset from the minimap's
-- centre (pixels) and the zoom. Saved in ApiProbeDB.minimapTips.
local tipWatch
local function TipText(v)
	if issecretvalue and issecretvalue(v) then return "<secret>" end
	if type(v) == "string" then return (v:gsub("|", "!")) end
	return tostring(v)
end
local function MinimapTips()
	local out = DEFAULT_CHAT_FRAME
	local log = { at = date and date("%Y-%m-%d %H:%M:%S"), list = {} }
	ApiProbeDB = ApiProbeDB or {}
	ApiProbeDB.minimapTips = log
	local last
	local stop = GetTime() + 60
	tipWatch = tipWatch or CreateFrame("Frame")
	local since = 0
	tipWatch:SetScript("OnUpdate", function(self, dt)
		since = since + dt
		if since < 0.1 then return end
		since = 0
		if GetTime() > stop then
			self:SetScript("OnUpdate", nil)
			out:AddMessage(string.format("|cffaaaaaaApiProbe:|r minikartans tips: %d ändringar sparade. /reload för att spara dem på disk.", #log.list))
			return
		end
		if not (Minimap and Minimap:IsMouseOver()) then return end
		-- Every visible tooltip, not only GameTooltip: the minimap's dots may
		-- have a tooltip frame of their own.
		local e = { tips = {} }
		local keys = {}
		local fr = EnumerateFrames()
		while fr do
			local ok, kind = pcall(fr.GetObjectType, fr)
			local okN, name = pcall(fr.GetName, fr)
			name = okN and name or nil
			local tipLike = ok and kind == "GameTooltip" or (type(name) == "string" and name:find("Tooltip"))
			if tipLike and fr:IsVisible() then
				local tip = { name = name or tostring(fr), kind = kind, texts = {} }
				local okO, owner = pcall(fr.GetOwner, fr)
				if okO and owner then tip.owner = owner.GetName and owner:GetName() or tostring(owner) end
				for _, r in ipairs({ fr:GetRegions() }) do
					if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsVisible() then
						local text = r:GetText()
						-- A secret text can't even be compared: check that first.
						if issecretvalue and issecretvalue(text) then table.insert(tip.texts, "<secret>")
						elseif text and text ~= "" then table.insert(tip.texts, TipText(text)) end
					end
				end
				table.insert(e.tips, tip)
				table.insert(keys, tip.name .. ":" .. table.concat(tip.texts, "/"))
			end
			fr = EnumerateFrames(fr)
		end
		local key = #keys > 0 and table.concat(keys, "|") or "none"
		local cx, cy = GetCursorPosition()
		local scale = Minimap:GetEffectiveScale()
		local mx, my = Minimap:GetCenter()
		e.px = math.floor((cx / scale - mx) * 10 + 0.5) / 10
		e.py = math.floor((cy / scale - my) * 10 + 0.5) / 10
		e.zoom = Minimap:GetZoom()
		e.t = math.floor((60 - (stop - GetTime())) * 100 + 0.5) / 100
		-- Every change, and the cursor every half second while it stays.
		if key ~= last or (#log.list > 0 and e.t - log.list[#log.list].t >= 0.5) then
			last = key
			if #log.list < 600 then table.insert(log.list, e) end
		end
	end)
	out:AddMessage("|cffaaaaaaApiProbe:|r spelar in minikartans tips i 60 sekunder. Hovra över prickarna (levande noder, tomma ringar, vägpunkten), sedan /reload.")
end

SLASH_APIPROBE1 = "/probe"
SlashCmdList.APIPROBE = function(msg)
	if strtrim(msg or ""):lower() == "namn" then NameScan() return end
	local m = strtrim(msg or ""):lower()
	if m:sub(1, 4) == "vign" then VignetteScan() return end
	if m == "tips" or m == "tooltip" then MinimapTips() return end
	if m == "fel" or m == "fel rensa" then ShowErrors(m == "fel rensa") return end
	local r = Probe()
	DEFAULT_CHAT_FRAME:AddMessage(string.format("|cffaaaaaaApiProbe:|r %s build %s (toc %s). %d missing: %s",
		tostring(r.build.version), tostring(r.build.build), tostring(r.build.toc), #r.missing, table.concat(r.missing, ", ")))
	DEFAULT_CHAT_FRAME:AddMessage("|cffaaaaaaApiProbe:|r saved; /reload to write it to disk.")
end
