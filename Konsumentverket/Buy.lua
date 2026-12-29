-- Konsumentverket's purchases from the auction house (0.5), for the transmog
-- window's Köp buttons and basket. It only knows a queue of things to buy:
--   1. look up what is for sale of the first right now (never the scan's price)
--   2. show the cheapest buyout on the button; one click approves the price,
--      the next buys
--   3. wait for the auction house's answer, then go on with the next
-- The game wants a click for every purchase, so a basket is two clicks each
-- (approve, buy), on a button that stays put.
--
-- What keeps it from spending more than you meant to:
--   * the click pays exactly the price on the button, and the button is dead
--     for a moment after its text changes, so a double click buys one thing
--   * every price is approved with a click of its own first; one over the
--     scan's by more than a tenth says so
--   * a looked-up price is only good for a minute; after that it looks again
--   * no answer to a purchase stops everything, as it may have gone through
--
-- An entry is { id, price (the scan's), offers = { { id, suffix, level }, ... } },
-- offers being the auction house's items that have the look, cheapest first.

local _, ns = ...

local MARGIN = 1.1       -- how far over the scan's price is not called dearer
local LOCK = 0.5         -- seconds the button is dead after it changes
local FRESH = 60         -- seconds a looked-up price is good for
local SEARCH_WAIT, BID_WAIT = 8, 10
local MAX_OFFERS = 5     -- variants of a look to try before giving up

local Buy = { bought = 0, spent = 0, failed = 0 }
ns.Buy = Buy
-- state: nil (idle), "search", "approve", "ready" or "bid".
-- pricier: the price is well over the scan's.

local queue = {}
local step = 0           -- goes up with every change, so old timers do nothing
local offer, tries, auctionID, seenAt, lockedUntil, moneyBefore, blocked
local Lookup

-- The last steps of the purchases, saved (KonsumentverketDB.buyLog) so that
-- one that does not work can be looked into after a /reload.
local LOG = 150
local function Log(...)
	local db = ns.DB and ns.DB()
	if not db then return end
	db.buyLog = db.buyLog or {}
	local parts = { date("%H:%M:%S") }
	for i = 1, select("#", ...) do table.insert(parts, tostring((select(i, ...)))) end
	table.insert(db.buyLog, table.concat(parts, " "))
	while #db.buyLog > LOG do table.remove(db.buyLog, 1) end
end

local function KeyText(key)
	if type(key) ~= "table" then return tostring(key) end
	return string.format("%s/level %s/suffix %s", tostring(key.itemID), tostring(key.itemLevel), tostring(key.itemSuffix))
end

local function Changed()
	if Buy.OnChange then Buy.OnChange() end
end

local function Set(state)
	Buy.state = state
	Log("state", state)
	step = step + 1
	Changed()
end

-- Runs f after seconds unless something has happened since.
local function Later(seconds, f)
	local mine = step
	C_Timer.After(seconds, function() if mine == step then f() end end)
end

function Buy.Stop(message)
	wipe(queue)
	Buy.entry, Buy.price, auctionID = nil, nil, nil
	Buy.message = message
	Set(nil)
end

local function Summary()
	local parts = {}
	if Buy.bought > 0 then table.insert(parts, string.format("%d köpta för %s.", Buy.bought, ns.Money(Buy.spent))) end
	if Buy.failed > 0 then table.insert(parts, string.format("%d gick inte att köpa.", Buy.failed)) end
	return table.concat(parts, " ")
end

local function Next()
	table.remove(queue, 1)
	if #queue == 0 then Buy.Stop(Summary()) return end
	offer, tries = 1, 0
	Lookup()
end

local function Fail(why)
	Buy.failed = Buy.failed + 1
	Log("fail", why)
	ns.Print(ns.ItemName(Buy.entry.id) .. ": " .. why)
	Next()
end

local function Key(o)
	return C_AuctionHouse.MakeItemKey(o.id, o.level or 0, o.suffix or 0)
end

local function SameKey(a, b)
	return a and b and a.itemID == b.itemID and (a.itemLevel or 0) == (b.itemLevel or 0) and (a.itemSuffix or 0) == (b.itemSuffix or 0)
end

-- The next variant of the look, or give up.
local function NextOffer()
	offer, tries = offer + 1, 0
	if offer > MAX_OFFERS or not Buy.entry.offers[offer] then Fail("finns inte till salu längre.") return end
	Lookup()
end

function Lookup()
	Buy.entry, Buy.price, auctionID = queue[1], nil, nil
	local o = Buy.entry.offers[offer]
	if not o then Fail("finns inte till salu längre.") return end
	Set("search")
	local ah = C_AuctionHouse
	local key = Key(o)
	local waited = 0
	Log("lookup", KeyText(key), "offer", offer, "of", #Buy.entry.offers, "scan price", Buy.entry.price)
	local function Send()
		-- The auction house ignores a search for an item the game has not
		-- loaded, and drops messages sent too fast.
		if (ah.GetItemKeyInfo and not ah.GetItemKeyInfo(key)) or not ah.IsThrottledMessageSystemReady() then
			waited = waited + 0.2
			if waited > SEARCH_WAIT then
				Log("item known", ah.GetItemKeyInfo and ah.GetItemKeyInfo(key) ~= nil, "ready", ah.IsThrottledMessageSystemReady())
			end
			if waited > SEARCH_WAIT then Fail("auktionshuset svarar inte.") else Later(0.2, Send) end
			return
		end
		local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
		local ok, err = pcall(ah.SendSearchQuery, key, sorts, true)
		Log("search sent", ok, err)
		if not ok then Fail(tostring(err)) return end
		Later(SEARCH_WAIT, function() Fail("auktionshuset svarar inte.") end)
	end
	Send()
end

-- The lookup's answer: the cheapest buyout that is not your own.
local function Results(key)
	Log("results", KeyText(key), "n", type(key) == "table" and C_AuctionHouse.GetNumItemSearchResults(key))
	if Buy.state ~= "search" or not SameKey(key, Key(Buy.entry.offers[offer])) then return end
	local ah = C_AuctionHouse
	local best
	for i = 1, ah.GetNumItemSearchResults(key) do
		local r = ah.GetItemSearchResultInfo(key, i)
		if r and i <= 5 then
			Log("  auction", r.auctionID, "buyout", r.buyoutAmount, "bid", r.bidAmount or r.minBid, "qty", r.quantity, "own", r.containsOwnerItem, r.containsAccountItem)
		end
		if r and r.auctionID and r.buyoutAmount and r.buyoutAmount > 0 and not r.containsOwnerItem and not r.containsAccountItem
			and (not best or r.buyoutAmount < best.buyoutAmount) then
			best = r
		end
	end
	if not best then
		-- The first answer can be empty although there are some; ask again.
		if ah.HasFullItemSearchResults and not ah.HasFullItemSearchResults(key) and tries < 3 then
			tries = tries + 1
			Later(0.5, Lookup)
			return
		end
		NextOffer()
		return
	end
	if best.buyoutAmount > GetMoney() then
		Fail("du har inte råd (" .. ns.Money(best.buyoutAmount) .. ").")
		return
	end
	auctionID, Buy.price = best.auctionID, best.buyoutAmount
	seenAt, lockedUntil = GetTime(), GetTime() + LOCK
	Buy.pricier = Buy.price > Buy.entry.price * MARGIN
	Set("approve")
	Later(LOCK, Changed)
end

function Buy.Clickable()
	return (Buy.state == "ready" or Buy.state == "approve") and GetTime() >= lockedUntil - 0.01
end

-- The game refused the purchase, so nothing was bought: look the item up in
-- the auction house's own window instead.
local function Blocked()
	local name = ns.ItemName(Buy.entry.id)
	ns.Print("spelet blockerade köpet av " .. name .. ". Inget köptes; köp det i auktionshusets eget fönster.")
	Buy.Stop("Spelet blockerade köpet. Inget köptes.")
	ns.SearchInAH(name)
end

-- The button. Must run straight from the click: the game refuses a purchase
-- otherwise.
function Buy.Click()
	Log("click", Buy.state, "clickable", Buy.Clickable())
	if not Buy.Clickable() then return end
	if GetTime() - seenAt > FRESH then Lookup() return end
	if Buy.state == "approve" then
		lockedUntil = GetTime() + LOCK
		Set("ready")
		Later(LOCK, Changed)
		return
	end
	-- Called plainly and before anything else happens: through pcall, after
	-- the button was redrawn, the game blocked every purchase (0.5).
	moneyBefore, blocked = GetMoney(), false
	Buy.state = "bid"
	C_AuctionHouse.PlaceBid(auctionID, Buy.price)
	Log("PlaceBid", auctionID, Buy.price, "money", moneyBefore, "blocked", blocked)
	if blocked then Blocked() return end
	-- Unless the answer has come already.
	if Buy.state ~= "bid" then return end
	Set("bid")
	Later(BID_WAIT, function()
		ns.Print("inget svar på köpet av " .. ns.ItemName(Buy.entry.id) .. ". Titta i brevlådan innan du försöker igen; det kan ha gått igenom.")
		Buy.Stop("Stoppat: inget svar på köpet.")
	end)
end

local function Success()
	local e, price = Buy.entry, Buy.price
	Buy.bought, Buy.spent = Buy.bought + 1, Buy.spent + price
	ns.Print("köpte " .. ns.ItemName(e.id) .. " för " .. ns.Money(price) .. ".")
	if Buy.OnBought then Buy.OnBought(e, e.offers[offer]) end
	Next()
end

function Buy.Skip()
	if Buy.state and Buy.state ~= "bid" then Next() end
end

-- Buys the entries, one click each. Replaces a queue that is not waiting for
-- an answer.
function Buy.Start(entries)
	Log("start", #entries, "state", Buy.state, "open", ns.AHOpen(), "scanning", ns.Scanning())
	if Buy.state == "bid" or #entries == 0 then return end
	if not ns.AHOpen() then ns.Print("öppna auktionshuset först.") return end
	if ns.Scanning() then ns.Print("vänta tills skanningen är klar.") return end
	wipe(queue)
	for _, e in ipairs(entries) do table.insert(queue, e) end
	Buy.bought, Buy.spent, Buy.failed, Buy.message = 0, 0, 0, nil
	offer, tries = 1, 0
	Lookup()
end

function Buy.Left() return #queue end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED", "AUCTION_HOUSE_PURCHASE_COMPLETED",
	"AUCTION_HOUSE_SHOW_ERROR", "PLAYER_MONEY", "AUCTION_HOUSE_CLOSED",
	"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg, arg2)
	if not Buy.state then return end
	if not event:find("SEARCH_RESULTS") then Log(event, arg, arg2, "money", GetMoney()) end
	if event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
		Results(arg)
	elseif event == "AUCTION_HOUSE_CLOSED" then
		if Buy.state == "bid" then ns.Print("auktionshuset stängdes mitt i ett köp; titta i brevlådan om det gick igenom.") end
		Buy.Stop(Summary())
	elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		-- Comes while PlaceBid runs; Click takes it from there.
		if arg == "Konsumentverket" then blocked = true end
	elseif Buy.state ~= "bid" then
		return
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
		if arg == auctionID then Success() end
	elseif event == "PLAYER_MONEY" then
		-- The money leaving is an answer too, should the other not come.
		if moneyBefore - GetMoney() == Buy.price then Success() end
	elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
		Fail("köpet gick inte igenom; någon annan kan ha hunnit före.")
	end
end)
