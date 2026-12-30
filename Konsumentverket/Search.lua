-- What SHEIN (Transmog.lua, Buy.lua) needs from the auction house: the scan
-- of all armor and weapons (Skanna AH), saved in KonsumentverketDB.ah so it
-- can be looked through away from the auction house too, and which slot an
-- item goes in and what armor a class can wear. Searches made in the auction
-- house's own window add to the scan.
--
-- Until 0.7 this file was also an equipment search by stats (/konsument sök),
-- which nobody used. It keeps its name since a new file needs a game restart.

local _, ns = ...

local ARMOR, WEAPON = 4, 2

-- Slots, by the game's inventory types.
ns.SLOT_OF = {
	INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back",
	INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands",
	INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger",
	INVTYPE_TRINKET = "trinket",
	INVTYPE_WEAPON = "weapon", INVTYPE_2HWEAPON = "weapon", INVTYPE_WEAPONMAINHAND = "weapon", INVTYPE_WEAPONOFFHAND = "weapon",
	INVTYPE_SHIELD = "offhand", INVTYPE_HOLDABLE = "offhand",
	INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged", INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged",
}

-- The armor a class can wear in Classic, by armor subclass: the level it
-- learns it at (Mail for hunters and shamans and Plate at 40); 6 is shields.
-- Weapons are not checked.
local WEAR = {
	WARRIOR = { [2] = 1, [3] = 1, [4] = 40, [6] = 1 },
	PALADIN = { [2] = 1, [3] = 1, [4] = 40, [6] = 1 },
	HUNTER = { [2] = 1, [3] = 40 },
	SHAMAN = { [2] = 1, [3] = 40, [6] = 1 },
	ROGUE = { [2] = 1 },
	DRUID = { [2] = 1 },
}

function ns.CanWear(class, sub, level)
	if class ~= ARMOR or sub == 0 or sub == 1 or sub > 6 then return true end   -- misc, cloth, relics
	local learnt = WEAR[select(2, UnitClass("player"))] or {}
	return learnt[sub] ~= nil and level >= learnt[sub]
end

---------------------------------------------------------------------------
-- The auction house: a browse of all armor and weapons, sorted by price.

local ahOpen = false
local scanning, scanItems, scanStarted = false, nil, 0

function ns.AHOpen() return ahOpen end
function ns.Scanning() return scanning end

local function ReadBrowse()
	local ah, db = C_AuctionHouse, ns.DB()
	if not ah or not ah.GetBrowseResults or not db then return end
	local results = ah.GetBrowseResults() or {}
	local now = time()
	local into = scanning and scanItems or db.ah.items
	for _, r in ipairs(results) do
		local key = r.itemKey
		if key and key.itemID and r.minPrice then
			local k = key.itemID .. ":" .. (key.itemSuffix or 0)
			into[k] = { id = key.itemID, suffix = key.itemSuffix, level = key.itemLevel, price = r.minPrice, qty = r.totalQuantity, at = now }
		end
	end
	local full = not ah.HasFullBrowseResults or ah.HasFullBrowseResults()
	if scanning then
		if not full and ah.RequestMoreBrowseResults then
			ah.RequestMoreBrowseResults()
			return
		end
		scanning = false
		db.ah = { at = now, items = scanItems, levels = true }
		scanItems = nil
		local n = 0
		for _ in pairs(db.ah.items) do n = n + 1 end
		ns.Print(string.format("auktionshuset skannat: %d sorters rustning och vapen.", n))
		if ns.ScanDone then ns.ScanDone() end
	end
end

function ns.ScanAH()
	local ah = C_AuctionHouse
	if not ahOpen or not ah or not ah.SendBrowseQuery then
		ns.Print("öppna auktionshuset först.")
		return
	end
	local price = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
	local ok, err = pcall(ah.SendBrowseQuery, {
		searchString = "",
		sorts = { { sortOrder = price, reverseSort = false } },
		filters = {},
		itemClassFilters = { { classID = ARMOR }, { classID = WEAPON } },
	})
	if not ok then
		ns.Print("auktionshuset nekade skanningen: " .. tostring(err))
		return
	end
	scanning, scanItems, scanStarted = true, {}, GetTime()
	C_Timer.After(60, function()
		if scanning and GetTime() - scanStarted >= 59 then
			scanning, scanItems = false, nil
			ns.Print("inget svar från auktionshuset på en minut; försök igen.")
			if ns.ScanDone then ns.ScanDone() end
		end
	end)
end

function ns.SearchInAH(name)
	local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
	if not bar or not name then return end
	-- A category chosen on the left would narrow the search.
	pcall(function() AuctionHouseFrame.CategoriesList:SetSelectedCategory(nil) end)
	pcall(function()
		bar.SearchBox:SetText(name)
		bar:StartSearch()
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
	"AUCTION_HOUSE_BROWSE_RESULTS_ADDED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
	local db = ns.DB()
	if not db then return end
	db.ah = db.ah or { items = {} }
	if event == "AUCTION_HOUSE_SHOW" then
		ahOpen = true
	elseif event == "AUCTION_HOUSE_CLOSED" then
		ahOpen, scanning, scanItems = false, false, nil
	else
		ReadBrowse()
	end
end)
