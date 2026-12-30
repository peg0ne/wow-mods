-- Försvarets materielverk (FMV): what you still need before raiding.
--
-- Data.lua has, per class and spec, the pre-raid best in slot with ranked
-- alternatives, and the class's dungeon tier sets, from Method's guides
-- (tools/fmv_data.py). This file compares them with what you own, and
-- Window.lua and Overlay.lua show it: the whole list in a window (/fmv),
-- and what is left on the screen while you play (/fmv på, off by default).
--
-- Owned means worn, in the bags or in the bank; the game's item count covers
-- all three. A tier 0.5 piece is made from the tier 0 piece for the same
-- slot, which is handed in. So while you have neither, what to look for is
-- the tier 0 piece in its dungeon; once you have that, the quest chain.
--
-- Everything is saved per character (FMVCharDB): an alt has no use for it.

local _, ns = ...

-- Where things come from, in the order the overview lists them when it
-- finds equally much. match: plain text to find in the name of the instance
-- you are in (lower case), and in an item's source.
ns.PLACES = {
	BRS = { name = "Blackrock Spire", match = { "blackrock spire" } },
	BRD = { name = "Blackrock Depths", match = { "blackrock depths" } },
	SCHOLO = { name = "Scholomance", match = { "scholomance" } },
	STRAT = { name = "Stratholme", match = { "stratholme" } },
	DM = { name = "Dire Maul", match = { "dire maul" } },
	BLACKMAW = { name = "Blackmaw Hold", match = { "blackmaw hold" } },
	SHAPER = { name = "Shaper's Terrace", match = { "shaper's terrace", "shapers terrace" } },
	ALCAZ = { name = "Alcaz Prison", match = { "alcaz" } },
	MARA = { name = "Maraudon", match = { "maraudon" } },
	ZF = { name = "Zul'Farrak", match = { "zul'farrak" } },
	ST = { name = "Sunken Temple", match = { "sunken temple", "atal'hakkar" } },
	DROWNED = { name = "The Drowned City", match = { "drowned city" } },
	ULDA = { name = "Uldaman", match = { "uldaman" } },
	RFD = { name = "Razorfen Downs", match = { "razorfen downs" } },
	RAID = { name = "Raider", match = { "hyjal summit", "barrow deeps", "onyxia's lair" } },
	T05 = { name = "Tier 0.5-kedjan" },
	CRAFT = { name = "Hantverk" },
	UNDERMINE = { name = "Undermine-säljaren" },
	REP = { name = "Rykte" },
	PVP = { name = "PvP" },
	DMF = { name = "Darkmoon Faire" },
	WORLD = { name = "Världsbyten" },
	OTHER = { name = "Uppdrag och annat" },
}

ns.SLOT_NAMES = {
	HEAD = "Huvud", NECK = "Hals", SHOULDER = "Axlar", BACK = "Rygg", CHEST = "Bröst", WRIST = "Handleder",
	HANDS = "Händer", WAIST = "Midja", LEGS = "Ben", FEET = "Fötter", FINGER1 = "Ring 1", FINGER2 = "Ring 2",
	TRINKET1 = "Trinket 1", TRINKET2 = "Trinket 2", MAINHAND = "Vapen", OFFHAND = "Andra handen",
	TWOHAND = "Tvåhandsvapen", RANGED = "Avstånd/relik",
}
ns.TIER_SLOTS = { "HEAD", "SHOULDER", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET" }

local char
local _, class = UnitClass("player")

function ns.Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff8fae5dFörsvarets materielverk:|r " .. text)
end
local Print = ns.Print

function ns.Char() return char end

---------------------------------------------------------------------------
-- Items.

-- Name (the game's when it has loaded it, else the guide's), link, quality
-- color and icon.
function ns.Item(id)
	local known = ns.items[id]
	local name, link, quality
	if C_Item and C_Item.GetItemInfo then name, link, quality = C_Item.GetItemInfo(id) end
	if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
	local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
	local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	return name or (known and known[1]) or ("Föremål " .. id), link, color and color.hex or "|cffffffff",
		icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function ns.Source(id)
	local known = ns.items[id]
	local source = known and known[2] or ""
	local quest = source == "" and ns.QuestFor(id)
	if quest then return "Uppdrag: " .. ns.quests[quest.reward][1] end
	if source == "" then return "|cff808080källan står inte i guiden|r" end
	return source
end

local function Count(id)
	if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id, true) or 0 end
	return GetItemCount and GetItemCount(id, true) or 0
end

-- Whether you wear it: { [item] = true }.
local function Worn()
	local worn = {}
	for slot = 1, 18 do
		local id = GetInventoryItemID and GetInventoryItemID("player", slot)
		if id then worn[id] = true end
	end
	return worn
end

---------------------------------------------------------------------------
-- The spec.

-- The talent tree with the most points (1-3), nil when none or not readable.
-- The three Classic trees lie side by side in one trait tree (README, "The
-- Forever client"): a wide gap in posX starts the next one.
local TREE_GAP = 1500
local treeCache, treeRead
local function TalentTree()
	if treeRead then return treeCache end
	if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetNodeInfo) then return nil end
	local ok, best = pcall(function()
		local config = C_ClassTalents.GetActiveConfigID()
		local info = config and C_Traits.GetConfigInfo(config)
		local tree = info and info.treeIDs and info.treeIDs[1]
		if not tree then return nil end
		local nodes = {}
		for _, node in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
			local n = C_Traits.GetNodeInfo(config, node)
			if n and n.isVisible ~= false and (n.maxRanks or 0) > 0 then
				table.insert(nodes, { x = n.posX or 0, rank = n.activeRank or n.currentRank or 0 })
			end
		end
		table.sort(nodes, function(a, b) return a.x < b.x end)
		local points, last = {}, nil
		for _, n in ipairs(nodes) do
			if not last or n.x - last > TREE_GAP then table.insert(points, 0) end
			last = n.x
			points[#points] = points[#points] + n.rank
		end
		treeRead = #nodes > 0
		local most
		for t, p in ipairs(points) do
			if p > 0 and (not most or p > points[most]) then most = t end
		end
		return most
	end)
	treeCache = ok and best or nil
	return treeCache
end

function ns.ForgetTalents() treeRead = nil end

function ns.Specs() return ns.specs[class] or {} end

-- The spec the lists are for: the one you picked, else the one your talents
-- say, else the class's first. Also returns whether you picked it.
function ns.Spec()
	local specs = ns.Specs()
	for _, s in ipairs(specs) do
		if s.key == char.spec then return s, true end
	end
	local tree = TalentTree()
	for _, s in ipairs(specs) do
		if s.tree == tree then return s, false end
	end
	return specs[1], false
end

-- key nil: follow the talents.
function ns.SetSpec(key)
	char.spec = key
	ns.Refresh()
end

---------------------------------------------------------------------------
-- What you have and what is missing.

local function Mine(id)
	local faction = ns.items[id] and ns.items[id][4]
	return not faction or faction == (UnitFactionGroup("player") or ""):sub(1, 1)
end

function ns.IsSkipped(slot)
	local s = char.skip[ns.Spec().key]
	return s and s[slot] or false
end

function ns.ToggleSkip(slot)
	local key = ns.Spec().key
	char.skip[key] = char.skip[key] or {}
	char.skip[key][slot] = not char.skip[key][slot] or nil
	ns.Refresh()
end

-- The tier pieces, by slot: { slot, t0, t05, state }. state: "t05" (you have
-- the upgraded piece), "t0" (ready to hand in) or nil. Also how many of each
-- you have; an upgraded piece counts as both.
function ns.Tier()
	local set, spec = ns.tier[class], ns.Spec()
	local list, have0, have05 = {}, 0, 0
	local t05 = set.t05[spec.role] or set.t05.ALL
	for _, slot in ipairs(ns.TIER_SLOTS) do
		local e = { slot = slot, t0 = set.t0[slot], t05 = t05[slot] }
		if Count(e.t05) > 0 then
			e.state = "t05"
			have05 = have05 + 1
			have0 = have0 + 1
		elseif Count(e.t0) > 0 then
			e.state = "t0"
			have0 = have0 + 1
		end
		table.insert(list, e)
	end
	return list, have0, have05, set
end

-- The best in slot list: { slot, id, rest, done, worn, skipped, optional,
-- alt, altRank, altWorn }, and how many of the counted slots are done.
-- id is the piece to show (yours when done). alt is the best of the
-- alternatives you have. optional: not needed, since the weapons you have
-- (or the two one-handers the list has as well) fill the hands.
function ns.List()
	local spec = ns.Spec()
	local worn, used, list, bySlot = Worn(), {}, {}, {}
	-- One copy fills one slot: two of the same ring or sword need two.
	local function Claim(id)
		if Count(id) > (used[id] or 0) then
			used[id] = (used[id] or 0) + 1
			return true
		end
	end
	for _, s in ipairs(spec.slots) do
		local e = { slot = s[1], picks = s[2], rest = s[3], skipped = ns.IsSkipped(s[1]) }
		for _, id in ipairs(e.picks) do
			if not e.done and Claim(id) then e.id, e.done, e.worn = id, true, worn[id] end
		end
		for _, id in ipairs(e.picks) do
			if not e.id and Mine(id) then e.id = id end
		end
		e.id = e.id or e.picks[1]
		table.insert(list, e)
		bySlot[e.slot] = e
	end
	for _, e in ipairs(list) do
		if not e.done then
			for rank, id in ipairs(e.rest) do
				if Claim(id) then
					e.alt, e.altRank, e.altWorn = id, rank + 1, worn[id]
					break
				end
			end
		end
	end
	local main, off, two = bySlot.MAINHAND, bySlot.OFFHAND, bySlot.TWOHAND
	if two and main then
		if two.done and not (main.done and (not off or off.done)) then
			main.optional = true
			if off then off.optional = true end
		else
			two.optional = true
		end
	end
	local done, total = 0, 0
	for _, e in ipairs(list) do
		if not e.optional and not e.skipped then
			total = total + 1
			if e.done then done = done + 1 end
		end
	end
	return list, done, total
end

-- What to go and get: { id, slot, place, forId, tier }. forId is the tier
-- 0.5 piece a tier 0 piece is for; tier is set when it is only for the set.
function ns.Wanted()
	local wanted, seen = {}, {}
	local baseOf = {}
	local tier = ns.Tier()
	for _, sets in pairs(ns.tier[class].t05) do
		for slot, id in pairs(sets) do baseOf[id] = ns.tier[class].t0[slot] end
	end
	local function Add(id, slot, onlyTier)
		local forId
		local base = baseOf[id]
		if base and Count(base) == 0 then id, forId = base, id end
		if seen[id] then return end
		seen[id] = true
		local known = ns.items[id]
		table.insert(wanted, { id = id, slot = slot, place = known and known[3] or "OTHER", forId = forId, tier = onlyTier })
	end
	for _, e in ipairs((ns.List())) do
		if not e.done and not e.optional and not e.skipped then Add(e.id, e.slot) end
	end
	if char.tier then
		for _, e in ipairs(tier) do
			if e.state ~= "t05" then Add(e.t05, e.slot, true) end
		end
	end
	return wanted
end

-- The wanted items by place: { place, name, items }, most first.
function ns.ByPlace(wanted)
	local groups, byKey = {}, {}
	for _, w in ipairs(wanted) do
		local g = byKey[w.place]
		if not g then
			g = { place = w.place, name = (ns.PLACES[w.place] or ns.PLACES.OTHER).name, items = {} }
			byKey[w.place] = g
			table.insert(groups, g)
		end
		table.insert(g.items, w)
	end
	table.sort(groups, function(a, b)
		if #a.items ~= #b.items then return #a.items > #b.items end
		return a.name < b.name
	end)
	return groups
end

-- The name of the dungeon or raid you are in, or nil.
function ns.Instance()
	local inside, kind = IsInInstance()
	if not inside or (kind ~= "party" and kind ~= "raid") then return nil end
	return (GetInstanceInfo())
end

-- The wanted items found in the instance with this name.
function ns.FoundIn(wanted, instance)
	local name = instance:lower():gsub("\226\128\153", "'")
	local place
	for key, p in pairs(ns.PLACES) do
		for _, m in ipairs(p.match or {}) do
			if name:find(m, 1, true) then place = key end
		end
	end
	local found = {}
	for _, w in ipairs(wanted) do
		local here = w.place == place
		-- Some drop in several dungeons; the source names them all.
		if not here and place then
			local source = (ns.items[w.id] and ns.items[w.id][2] or ""):lower()
			for _, m in ipairs(ns.PLACES[place].match) do
				if source:find(m, 1, true) then here = true end
			end
		end
		if here then table.insert(found, w) end
	end
	return found
end

---------------------------------------------------------------------------
-- The item tooltip both views use. lines: extra lines at the end.

function ns.ShowItemTip(owner, id, lines)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id)
	if not shown then GameTooltip:AddLine((ns.Item(id))) end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(ns.Source(id), 1, 0.82, 0, true)
	for _, line in ipairs(ns.QuestLines(id)) do GameTooltip:AddLine(line, 1, 1, 1, true) end
	for _, line in ipairs(lines or {}) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
	GameTooltip:Show()
end

-- A click: with shift it puts the item's link in the chat line you are
-- writing, else it sets the marker where the item's quest starts.
function ns.ClickItem(id, owner)
	if ns.LinkItem(id) then return end
	ns.ToggleMark(id)
	local enter = owner:GetScript("OnEnter")
	if enter and GameTooltip:GetOwner() == owner then enter(owner) end
end

function ns.LinkItem(id)
	if not IsShiftKeyDown() then return false end
	local _, link = ns.Item(id)
	if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
	return true
end

---------------------------------------------------------------------------
-- Events.

function ns.Refresh()
	if not char then return end
	if ns.RefreshWindow then ns.RefreshWindow() end
	if ns.RefreshOverlay then ns.RefreshOverlay() end
end

-- Bag and item events come in bursts; one refresh covers them.
local pending
function ns.Soon()
	if pending or not ns.AnyShown() then return end
	pending = true
	C_Timer.After(0.5, function()
		pending = nil
		ns.Refresh()
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
	"PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "GET_ITEM_INFO_RECEIVED",
	"TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= "FMV" then return end
		FMVCharDB = FMVCharDB or {}
		char = FMVCharDB
		if char.tier == nil then char.tier = true end
		char.skip = char.skip or {}
	elseif event == "PLAYER_LOGIN" then
		ns.UpdateOverlay()
	else
		if event == "TRAIT_CONFIG_UPDATED" or event:find("^ACTIVE_") then ns.ForgetTalents() end
		ns.Soon()
	end
end)

---------------------------------------------------------------------------
-- Slash commands.

function ns.SetOverlay(on)
	char.on = on
	ns.UpdateOverlay()
	ns.Refresh()
end

SLASH_FMV1 = "/fmv"
SLASH_FMV2 = "/materiel"
SlashCmdList.FMV = function(msg)
	msg = strtrim((msg or ""):lower())
	if msg == "" then
		ns.ToggleWindow()
	elseif msg == "på" or msg == "pa" then
		ns.SetOverlay(true)
		Print("översikten är på. Dra i rubriken för att flytta den, klicka på den för hela listan. /fmv av stänger av.")
	elseif msg == "av" then
		ns.SetOverlay(false)
		Print("översikten är av.")
	elseif msg == "tier" then
		char.tier = not char.tier
		ns.Refresh()
		Print(char.tier and "översikten tar med hela tier-setet." or "översikten tar bara med pre-raid BiS.")
	elseif msg == "test" then
		local spec, picked = ns.Spec()
		local _, done, total = ns.List()
		local _, have0, have05 = ns.Tier()
		Print(string.format("%s (%s), träd %s. BiS %d/%d, tier 0 %d/8, tier 0.5 %d/8, kvar att skaffa %d. Instans: %s.",
			spec.name, picked and "vald" or "från talangerna", tostring(TalentTree()), done, total, have0, have05,
			#ns.Wanted(), ns.Instance() or "ingen"))
	else
		Print("/fmv öppnar listan, /fmv på och /fmv av visar eller döljer översikten på skärmen, "
			.. "/fmv tier tar med eller hoppar över tier-setet i översikten, /fmv test visar vad som räknas.")
	end
end
