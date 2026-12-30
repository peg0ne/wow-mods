-- luacheck settings for the addons. Run `luacheck .` from the repo root;
-- the Lint workflow runs it on every push.
-- WoW runs Lua 5.1. Accessing a global that is not listed below is a warning,
-- which catches typos and API calls that would be nil in game: when you start
-- using a new game API, add it to read_globals.

std = "lua51"
max_line_length = false
exclude_files = { ".git", "tools" }

-- Globals the addons own: SavedVariables, slash commands, library tables.
globals = {
	"ApiProbeBlocked", "ApiProbeDB", "ApiProbeErrors", "BolagsverketDB", "SLASH_BOLAGSVERKET1", "SLASH_BOLAGSVERKET2", "AtervinningscentralenDB",
	"DodsannonserDB", "EniroCharDB", "KonsumentverketDB", "SLASH_KONSUMENTVERKET1", "SLASH_KONSUMENTVERKET2", "SLASH_SHEIN1", "FrokenUrDB", "SLASH_FROKENUR1", "SLASH_FROKENUR2", "GildepanelDB", "HandlaggarenDB", "KolappDB", "PolisenDB",
	"PostnordDB", "Rattsmedicinalverket", "RattsmedicinalverketDB",
	"SCBCharDB", "Statskontoret", "SCBDB", "SLASH_APIPROBE1",
	"SLASH_ATERVINNING1", "SLASH_ATERVINNING2", "SLASH_DODSANNONSER1", "SLASH_DODSANNONSER2",
	"SLASH_DODSANNONSER3", "SLASH_ENIRO1", "SLASH_ENIRO2", "SLASH_GILDEPANEL1", "SLASH_GILDEPANEL2",
	"SLASH_HANDLAGGAREN1", "SLASH_HANDLAGGAREN2", "SLASH_KOLAPP1",
	"SLASH_POLISEN1", "SLASH_POLISEN2", "SLASH_POSTNORD1", "SLASH_QUESTLOGSORT1", "SLASH_QUESTLOGSORT2", "QuestLogSortDB", "QuestLogSortCharDB",
	"SLASH_SCB1", "SLASH_SCB2", "SkolverketCharDB",
	"SkolverketDB", "SlashCmdList", "PTSDB", "SLASH_PTS1", "SLASH_PTS2", "RiksantikvarieambetetDB", "SLASH_RAA1", "SLASH_RAA2",
	"LantmaterietDB", "SLASH_LANTMATERIET1", "SLASH_LANTMATERIET2",
	"StatsheraldikernDB", "SLASH_STATSHERALDIKERN1", "SLASH_STATSHERALDIKERN2",
	"SakerhetspolisenDB", "SLASH_SAKERHETSPOLISEN1", "SLASH_SAKERHETSPOLISEN2",
	"FolkhalsomyndighetenDB", "SLASH_FOLKHALSOMYNDIGHETEN1", "SLASH_FOLKHALSOMYNDIGHETEN2",
	"SpelinspektionenDB", "SLASH_SPELINSPEKTIONEN1", "SLASH_SPELINSPEKTIONEN2",
	"BoverketDB", "BoverketCharDB", "SLASH_BOVERKET1", "SLASH_BOVERKET2", "SLASH_BOVERKET3",
	"FMVCharDB", "SLASH_FMV1", "SLASH_FMV2",
	-- Opening the color picker sets its fields (Bolagsverket).
	"ColorPickerFrame", "StaticPopupDialogs",
}

-- Game API and UI globals the addons read. Some are only fallbacks for older
-- clients (see "The Forever client" in README.md).
read_globals = {
	-- What you wear (FMV).
	"GetInventoryItemID",
	-- Transmog (Konsumentverket).
	"C_TransmogCollection", "ItemUtil", "Model_ApplyUICamera", "IsAltKeyDown",
	-- The mailbox's Send tab (Polisen).
	"MailFrame", "MailFrameTab_OnClick", "SendMail", "SendMailNameEditBox", "SendMailSubjectEditBox", "SendMailSendMoneyButton", "SendMailMoney",
	"MoneyInputFrame_SetCopper", "GetSendMailMoney",
	-- Talents and the talent window (Boverket).
	"C_ClassTalents", "C_Traits", "GetSpecialization", "C_SpecializationInfo", "GetActiveSpecGroup", "GetActiveTalentGroup", "PlayerSpellsFrame", "ClassTalentFrame",
	-- The quest window's items (Spelinspektionen).
	"GetQuestItemInfo", "GetNumQuestItems", "GetNumQuestRewards",
	-- AFK, flight paths and the taskbar flash (Folkhälsomyndigheten).
	"UnitIsAFK", "UnitOnTaxi", "FlashClientIcon",
	-- Combo points and the unit frames (Säkerhetspolisen).
	"UnitPower", "UnitPowerMax", "GetComboPoints", "PlayerFrame", "TargetFrame", "GetActionInfo", "GetMacroSpell",
	-- The tabard vendor's window (Statsheraldikern).
	"TabardFrame", "TabardModel", "TabardFrameAcceptButton", "TabardFrame_UpdateTextures", "GetTabardCreationCost",
	"HideUIPanel", "GetCoinTextureString", "C_CurrencyInfo", "IsGuildLeader",
	"GetChannelList", "EnumerateServerChannels", "LeaveChannelByName", "JoinChannelByName", "ChatFrame_AddChannel", "ChatFrameUtil",
	"LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "UnitXP", "UnitXPMax", "UnitIsFeignDeath", "GetInstanceInfo", "UnitHealth", "UnitAffectingCombat", "tContains",
	"COMBATLOG_HONORGAIN", "COMBATLOG_HONORGAIN_NO_RANK",
	"UnitQuestTrivialLevelRange", "GetQuestGreenRange", "QuestDifficultyColors", "GetServerTime", "GossipFrame", "InCombatLockdown", "IsMounted", "SuperTrackedFrame", "QuestFrame",
	"AcceptQuest", "Ambiguate", "BackdropTemplateMixin", "BokforingFrame", "BokforingDB", "Auctionator", "C_AuctionHouse", "AuctionHouseFrame", "ChatEdit_InsertLink", "GetItemStats", "GetItemInfoInstant", "ITEM_QUALITY_COLORS", "StaticPopup_Show", "OKAY", "CANCEL", "MenuUtil", "ReloadUI",
	"GetMerchantNumItems", "GetMerchantItemID", "GetMerchantItemInfo", "C_MerchantFrame", "GetItemCount", "ProfessionsFrame", "TradeSkillFrame",
	"COMBATLOG_OBJECT_REACTION_HOSTILE", "COMBATLOG_OBJECT_TYPE_GUARDIAN", "CompactUnitFrame_UpdateName", "PartyFrame", "UnitInParty", "UnitInRaid", "UnitIsInMyGuild", "UnitIsUnit",
	"COMBATLOG_OBJECT_TYPE_PET", "COMBATLOG_OBJECT_TYPE_PLAYER", "COMBATLOG_XPGAIN_FIRSTPERSON",
	"C_AddOns", "C_VignetteInfo", "C_CVar", "C_ChatInfo", "C_Container", "C_DeathRecap", "C_EventUtils", "C_GossipInfo",
	"C_GuildInfo", "C_Item", "C_Map", "C_Minimap", "C_Console", "ConsoleGetAllCommands", "C_NamePlate", "UnitCanAttack", "C_PartyInfo", "C_QuestLog", "C_Spell",
	"C_SuperTrack", "C_SpellBook", "IsPlayerSpell", "IsSpellKnown", "GetNumSkillLines", "GetSkillLineInfo", "C_Timer", "GetCameraZoom", "IsMouseButtonDown", "UnitPosition", "C_Navigation", "UiMapPoint", "C_TradeSkillUI", "C_XMLUtil", "CanMerchantRepair",
	"ChatEdit_GetActiveWindow", "ChatFrame_AddMessageEventFilter", "ChatFrame_SendTell",
	"ChatTypeInfo", "CompleteQuest", "CreateFrame", "CreateVector2D", "DEFAULT_CHAT_FRAME",
	"DeathRecap_GetEvents", "Enum", "FauxScrollFrame_GetOffset", "GameTooltip", "GetActiveTitle",
	"GetAddOnMetadata", "GetAvailableQuestInfo", "GetAvailableTitle", "GetBuildInfo", "GetCVar",
	"GetCVarDefault", "GetContainerItemInfo", "GetContainerNumSlots", "GetCursorPosition",
	"GetDeathRecapLink", "GetGuildInfo", "GetGuildRosterInfo", "GetGuildRosterLastOnline",
	"GetGuildRosterMOTD", "GetGuildRosterShowOffline", "GetItemInfo", "GetMaxPlayerLevel", "GetMoney",
	"GetNumActiveQuests", "GetNumAvailableQuests", "GetNumGuildMembers", "GetNumQuestChoices",
	"GetNumQuestLeaderBoards", "GetNumQuestLogEntries", "GetNumTrackingTypes", "GetPlayerInfoByGUID",
	"GetProfessionInfo", "GetProfessions", "GetQuestDifficultyColor", "GetQuestID",
	"GetQuestItemLink", "GetQuestLink", "GetQuestLogLeaderBoard", "GetQuestLogQuestText",
	"GetQuestLogSpecialItemInfo", "GetQuestLogTitle", "GetQuestMoneyToGet", "GetQuestReward",
	"GetRealZoneText", "GetRealmName", "GetRepairAllCost", "GetSpellInfo", "GetSubZoneText",
	"GetTime", "STANDARD_TEXT_FONT", "GetTotalAchievementPoints", "GetTrackingInfo", "GetZoneText", "GuildRoster",
	"InviteUnit", "DisableAddOn", "IsAddOnLoaded", "IsInGroup", "IsInGuild", "IsInInstance", "IsQuestCompletable",
	"IsQuestComplete", "IsShiftKeyDown", "ItemRefTooltip", "LE_PARTY_CATEGORY_HOME", "LOCALIZED_CLASS_NAMES_MALE", "Minimap",
	"NUM_BAG_SLOTS", "IsBagOpen", "OpenAllBags", "CloseBag", "ObjectiveTrackerFrame", "QuestWatchFrame", "OpenMapAPI", "ShowUIPanel", "PanelTemplates_DeselectTab", "PanelTemplates_SelectTab",
	"PanelTemplates_TabResize", "PlaySound", "QUESTS_DISPLAYED", "QuestGetAutoAccept",
	"QuestInfoFrame", "QuestInfoRewardsFrame", "QuestInfoTitleHeader", "QuestInfo_Display",
	"QuestLogListScrollFrame", "QuestLogPushQuest", "QuestLogQuests_Update", "QuestLog_Update",
	"QuestMapLogTitleButton_OnEnter", "QuestMapFrame", "QuestLogFrame", "QuestScrollFrame", "RAID_CLASS_COLORS",
	"RaidNotice_AddMessage", "RaidWarningFrame", "RegisterAddonMessagePrefix", "RepairAllItems",
	"SOUNDKIT", "SelectActiveQuest", "SelectAvailableQuest", "SendAddonMessage", "SendChatMessage",
	"SetCVar", "SetTracking", "ShoppingTooltip1", "ShoppingTooltip2", "SkatteverketCharDB",
	"SkatteverketAPI", "SkatteverketDB", "SwedbankCharDB", "TooltipDataProcessor", "UIParent", "UISpecialFrames",
	"UnitClass", "UnitCreatureFamily", "UnitPlayerControlled", "C_TooltipInfo", "IsInRaid", "UnitExists", "UnitFactionGroup", "UnitGUID",
	"UnitIsDeadOrGhost", "UnitIsFriend", "UnitIsPlayer", "UnitLevel", "UnitName", "UnitRace",
	"UseContainerItem", "WorldMapFrame", "bit", "date", "format", "geterrorhandler", "seterrorhandler", "debugstack", "hooksecurefunc",
	"EnumerateFrames", "issecretvalue", "GetPlayerFacing", "IsIndoors", "strsplit", "strtrim", "time", "tinsert", "wipe",
}

