-- SHEIN (0.5.1; before that just "transmog"): Konsumentverket's transmog
-- browser (0.4, /shein, /konsument transmog, or the
-- button above the auction house): the armor and weapons from the latest scan
-- of the auction house (Search.lua's) as pictures, one card per look at its
-- lowest price, so the many "of the Boar" variants of an item are one card.
-- By default only looks you don't have, of the armor type you wear (the game
-- only lets you transmog within the same type).
--
-- Point at a card and the figure beside the grid tries it on; click to keep it
-- on and build an outfit; right-click to see what goes with it (items sharing
-- its name: "Black Mageweave"). The outfit is listed under the figure with
-- its price; click a line there to search for the item in the auction house,
-- Köp to buy it (Buy.lua), or + to put it in the basket. Alt-click a card puts
-- it in the basket directly. Köp korgen buys the basket, each
-- piece with a click to approve its price and one to buy.
-- Outfits are saved by name under Önskelistor, which says how many of each
-- one's looks you have and how many of the rest the latest scan has for sale.
-- Min garderob (0.6) shows the looks you have instead of those for sale, so an
-- outfit can be put together anywhere, from both. Till transmog saves it among
-- the game's own custom sets, which the transmogrifier's window lists: only
-- putting it on needs the NPC.
-- "Nyss provade" shows what you clicked lately, latest first, and also what
-- you ctrl-clicked in the auction house's own window, so a look you liked is
-- not lost when you try the next one.
-- There is deliberately no tooltip on the cards: it would cover the figure.

local _, ns = ...

local COLS, ROWS = 5, 3
local PER_PAGE = COLS * ROWS
local CARD_W, CARD_H = 134, 172
local WIDTH, HEIGHT = 1080, 740
local FIGURE_H, LINE_H, LINES = 370, 16, 8
local ARMOR = 4

-- key, label; "all" first. Matches Search.lua's slots, plus shirts and
-- tabards and without the slots that don't show.
local SLOTS = {
	{ "all", "Alla" }, { "head", "Head" }, { "shoulder", "Shoulder" }, { "back", "Back" }, { "chest", "Chest" },
	{ "wrist", "Wrist" }, { "hands", "Hands" }, { "waist", "Waist" }, { "legs", "Legs" }, { "feet", "Feet" },
	{ "shirt", "Shirt" }, { "tabard", "Tabard" }, { "weapon", "Weapon" }, { "offhand", "Off Hand" }, { "ranged", "Ranged" },
}
local LABEL = {}
for _, s in ipairs(SLOTS) do LABEL[s[1]] = s[2] end
-- Search.lua counts off-hand weapons as weapons; here they go by the hand.
local EXTRA = { INVTYPE_BODY = "shirt", INVTYPE_TABARD = "tabard", INVTYPE_WEAPONOFFHAND = "offhand" }
-- In the inventory type's place, relics show nothing.
local HIDDEN = { INVTYPE_RELIC = true }
-- Slots where the armor type matters (cloaks are all cloth to the game).
local TYPED = { head = true, shoulder = true, chest = true, wrist = true, hands = true, waist = true, legs = true, feet = true }
-- Held in a hand: shown on the whole figure, never zoomed in on.
local HELD = { weapon = true, offhand = true, ranged = true }
local TYPES = { { 1, "Cloth" }, { 2, "Leather" }, { 3, "Mail" }, { 4, "Plate" } }

-- What the slots held in a hand are divided into, in place of the armor
-- types: label and the game's weapon subclasses. One- and two-handed are
-- apart, as the game does not transmog between them. The last one takes the
-- rest (fishing poles and such).
local KINDS = {
	weapon = { { "Dagger", 15 }, { "Sword", 7 }, { "Axe", 0 }, { "Mace", 4 }, { "Fist", 13 }, { "2H Sword", 8 }, { "2H Axe", 1 },
		{ "2H Mace", 5 }, { "Polearm", 6 }, { "Staff", 10 }, { "Other" } },
	offhand = { { "Weapon" }, { "Shield" }, { "Held" } },
	ranged = { { "Bow", 2 }, { "Crossbow", 18 }, { "Gun", 3 }, { "Thrown", 16 }, { "Wand", 19 }, { "Other" } },
}

local function KindOf(s, class, sub)
	if s == "offhand" then
		if class ~= ARMOR then return "Weapon" end
		return sub == 6 and "Shield" or "Held"
	end
	for _, kind in ipairs(KINDS[s]) do
		if kind[2] == sub then return kind[1] end
	end
	return "Other"
end

local Instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local ItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local frame, figure, ahButton
local cards, lines, chips = {}, {}, {}
local list, page = {}, 1
local slot, armorType, search = "all", nil, ""
local kinds = {}       -- slot -> the kind chosen in it (KINDS), nil for all
local recent = false   -- showing only what was tried on lately
local outfit = {}      -- slot -> entry
local basket = {}      -- entries to buy, in the order they were added
local view, sideOffset = "outfit", 0   -- the list under the figure
local hovered
local looks = {}       -- item id -> { visual, source }
local owned = {}       -- visual -> true, once known to be collected
local asked = {}

local function Settings()
	local db = ns.DB()
	db.mog = db.mog or { missing = true, zoom = true, clothes = true }
	return db.mog
end

-- Whether the cards show your own looks (Min garderob) or those for sale.
local function Mine() return Settings().mine and true or false end

-- What was tried on lately: item ids, latest first.
local KEEP = 60
local function Remember(id)
	local set = Settings()
	set.tried = set.tried or {}
	for i, other in ipairs(set.tried) do
		if other == id then table.remove(set.tried, i) break end
	end
	table.insert(set.tried, 1, id)
	set.tried[KEEP + 1] = nil
end

---------------------------------------------------------------------------
-- The basket, and what was bought (saved: a bought look is not collected
-- until the piece is bound or sold, so it stays among the missing ones).

local function Bought(e)
	local set = Settings()
	return set.bought and set.bought[e.visual] ~= nil
end

local function InBasket(e)
	for i, other in ipairs(basket) do
		if other.key == e.key then return i end
	end
end

local function AddToBasket(e)
	if e.price and not InBasket(e) and not Bought(e) then table.insert(basket, e) end
end

local function RemoveFromBasket(e)
	local i = InBasket(e)
	if i then table.remove(basket, i) end
end

---------------------------------------------------------------------------
-- Items and looks.

local function SlotOf(id)
	local _, _, _, loc, _, class, sub = Instant(id)
	if not loc or HIDDEN[loc] then return end
	local s = EXTRA[loc] or ns.SLOT_OF[loc]
	if s and LABEL[s] then return s, class, sub end
end

-- The item's name, or nil while the game has not loaded it (asked for once).
local function Name(id)
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
	if name and name ~= "" then return name end
	if not asked[id] and C_Item and C_Item.RequestLoadItemDataByID then
		asked[id] = true
		C_Item.RequestLoadItemDataByID(id)
	end
end

local function Look(id)
	local known = looks[id]
	if known then return known[1], known[2] end
	local visual, source = C_TransmogCollection.GetItemInfo(id)
	if visual and source then
		looks[id] = { visual, source }
		return visual, source
	end
end

-- Whether the look is collected, from this item or any other that has it.
local function Owned(visual, source)
	if owned[visual] then return true end
	local tc = C_TransmogCollection
	local has = tc.PlayerHasTransmogItemModifiedAppearance
	if not has then return false end
	local yes = has(source)
	if not yes and tc.GetAllAppearanceSources then
		for _, other in ipairs(tc.GetAllAppearanceSources(visual) or {}) do
			if has(other) then yes = true break end
		end
	end
	if yes then owned[visual] = true end
	return yes
end

-- A source of the look that you have. An auction's look can be collected from
-- another item, and the game's custom sets are saved by source.
local function OwnedSource(visual, source)
	local tc = C_TransmogCollection
	local has = tc.PlayerHasTransmogItemModifiedAppearance
	if not has or has(source) then return source end
	for _, other in ipairs(tc.GetAllAppearanceSources and tc.GetAllAppearanceSources(visual) or {}) do
		if has(other) then return other end
	end
	return source
end

---------------------------------------------------------------------------
-- The wardrobe: every look you have, read once per session. The game can list
-- them too (GetCategoryAppearances), but only through the filters and the
-- search of its own collection window, so every source is asked about instead,
-- some per frame.

local LAST_SOURCE = 400000   -- the highest seen was just under 300000
local PER_FRAME = 5000
local wardrobe = {}          -- source -> { id, slot, class, sub, visual, source }
local wardrobeState          -- nil, "reading" or "done"

local function AddSource(source)
	local info = C_TransmogCollection.GetSourceInfo(source)
	if not info or not info.itemID or info.isHideVisual then return end
	local s, class, sub = SlotOf(info.itemID)
	if not s then return end
	wardrobe[source] = { id = info.itemID, slot = s, class = class, sub = sub, visual = info.visualID, source = source }
	owned[info.visualID] = true
end

local function ReadWardrobe(onDone)
	local has = C_TransmogCollection.PlayerHasTransmogItemModifiedAppearance
	if wardrobeState or not has then return end
	wardrobeState = "reading"
	local source = 0
	local function Step()
		for _ = 1, PER_FRAME do
			source = source + 1
			if has(source) then AddSource(source) end
		end
		if source < LAST_SOURCE then C_Timer.After(0, Step) return end
		wardrobeState = "done"
		onDone()
	end
	Step()
end

-- Whether your class can use the look; yes while the game has not loaded the
-- item. unsure is set then, and the list is made again when it has.
local usable, unsure = {}, false
local function Usable(source)
	if usable[source] ~= nil then return usable[source] end
	local loaded, can = C_TransmogCollection.PlayerCanCollectSource(source)
	if not loaded then unsure = true return true end
	usable[source] = can and true or false
	return usable[source]
end

-- The part of a name that matching pieces share: "Black Mageweave" of
-- "Black Mageweave Vest", "the Fang" of "Gloves of the Fang".
local function Family(name)
	return name:match(" of (.+)$") or name:match("^(.+) %S+$") or name
end

-- The best armor the class can wear at this level.
local function OwnType()
	local best = 1
	for t = 2, 4 do
		if ns.CanWear(ARMOR, t, UnitLevel("player")) then best = t end
	end
	return best
end

local function CheaperFirst(a, b)
	if a.price ~= b.price then return a.price < b.price end
	if a.id ~= b.id then return a.id < b.id end
	return (a.suffix or 0) < (b.suffix or 0)
end

-- What the latest scan has for sale of every look: slot .. visual -> the
-- items, cheapest first. Made again when the scan or the auction house's
-- results have changed (forSale = nil).
local forSale
local function ForSale(s, visual)
	if not forSale then
		forSale = {}
		for _, a in pairs(ns.DB().ah and ns.DB().ah.items or {}) do
			local itemSlot = SlotOf(a.id)
			local look = itemSlot and Look(a.id)
			if look then
				local key = itemSlot .. look
				forSale[key] = forSale[key] or {}
				table.insert(forSale[key], a)
			end
		end
		for _, offers in pairs(forSale) do table.sort(offers, CheaperFirst) end
	end
	return forSale[s .. visual]
end

-- Brings a kept piece (outfit, basket) up to date with the latest scan;
-- without a price it is not for sale now.
local function Reprice(e)
	local offers = ForSale(e.slot, e.visual)
	e.offers = offers or {}
	e.price = offers and offers[1].price or nil
	-- What you have keeps showing the piece you have.
	if offers and not Owned(e.visual, e.source) then e.id = offers[1].id end
end

---------------------------------------------------------------------------
-- Wishlists: saved outfits, { name, pieces = { { slot, id, visual, source } } }.

-- How many of its looks you have (or have bought), how many of the rest are
-- for sale, and what those cost.
local function WishStatus(wish)
	local have, sale, cost = 0, 0, 0
	for _, p in ipairs(wish.pieces) do
		if Bought(p) or Owned(p.visual, p.source) then
			have = have + 1
		else
			local offers = ForSale(p.slot, p.visual)
			if offers then sale, cost = sale + 1, cost + offers[1].price end
		end
	end
	return have, sale, cost
end

local function SaveWish(name)
	local set = Settings()
	set.wishes = set.wishes or {}
	local wish = { name = name, pieces = {} }
	for _, s in ipairs(SLOTS) do
		local e = outfit[s[1]]
		if e then table.insert(wish.pieces, { slot = e.slot, id = e.id, visual = e.visual, source = e.source }) end
	end
	-- The same name again replaces it.
	for i, other in ipairs(set.wishes) do
		if other.name == name then set.wishes[i] = wish return end
	end
	table.insert(set.wishes, wish)
end

local function WearWish(wish)
	wipe(outfit)
	for _, p in ipairs(wish.pieces) do
		local e = { key = p.slot .. p.visual, slot = p.slot, id = p.id, visual = p.visual, source = p.source }
		Reprice(e)
		outfit[p.slot] = e
	end
end

-- Saves the outfit among the game's own custom sets, under the name.
-- Returns whether it worked.
local INV_SLOT = { head = 1, shoulder = 3, shirt = 4, chest = 5, waist = 6, legs = 7, feet = 8, wrist = 9, hands = 10,
	back = 15, weapon = 16, offhand = 17, ranged = 18, tabard = 19 }
local function SaveInGame(name)
	local tc = C_TransmogCollection
	if not tc.NewCustomSet or not ItemUtil or not ItemUtil.CreateItemTransmogInfo then
		ns.Print("spelet kan inte spara outfits här.")
		return
	end
	if tc.IsValidCustomSetName and not tc.IsValidCustomSetName(name) then
		ns.Print("spelet godkänner inte namnet " .. name .. ".")
		return
	end
	local infos, icon, missing = {}, nil, 0
	for i = 1, 19 do infos[i] = ItemUtil.CreateItemTransmogInfo(0, 0, 0) end
	-- "Not one of a pair", as the game has it for the main hand.
	infos[16].secondaryAppearanceID = -1
	for _, s in ipairs(SLOTS) do
		local e = outfit[s[1]]
		if e then
			local source = OwnedSource(e.visual, e.source)
			infos[INV_SLOT[e.slot]].appearanceID = source
			icon = icon or select(5, Instant(e.id))
			if not Owned(e.visual, e.source) then missing = missing + 1 end
		end
	end
	if not icon then return end
	local old
	local sets = tc.GetCustomSets() or {}
	for _, id in ipairs(sets) do
		if tc.GetCustomSetInfo(id) == name then old = id break end
	end
	if not old and #sets >= tc.GetNumMaxCustomSets() then
		ns.Print(string.format("spelet har bara plats för %d outfits; ta bort någon i spelets eget fönster först.", #sets))
		return
	end
	local ok, result
	if old then
		ok, result = pcall(tc.ModifyCustomSet, old, infos)
	else
		ok, result = pcall(tc.NewCustomSet, name, icon, infos)
	end
	if not ok or not (old or result) then
		ns.Print("spelet sparade inte outfiten" .. (not ok and ": " .. tostring(result) or "."))
		return
	end
	ns.Print(name .. " är sparad i spelet. Välj den bland dina egna set hos transmogrifieraren."
		.. (missing > 0 and string.format(" Du saknar %d av delarna än.", missing) or ""))
	return true
end

local SLOT_ORDER = {}
for i, s in ipairs(SLOTS) do SLOT_ORDER[s[1]] = i end

-- The looks you have, by slot.
local function FindMine()
	local byLook, needle, order = {}, search:lower(), nil
	unsure = false
	if recent then
		order = {}
		for i, id in ipairs(Settings().tried or {}) do order[id] = i end
	end
	for source, w in pairs(wardrobe) do
		local s = w.slot
		local ok = (slot == "all" or s == slot) and (not order or order[w.id] ~= nil)
		if ok and not order and TYPED[s] and w.class == ARMOR and w.sub ~= 0 and armorType and w.sub ~= armorType then ok = false end
		if ok and kinds[slot] and KindOf(s, w.class, w.sub) ~= kinds[slot] then ok = false end
		if ok and needle ~= "" then
			local name = Name(w.id)
			ok = name and name:lower():find(needle, 1, true) ~= nil
		end
		if ok and Usable(source) then
			local key = s .. w.visual
			local e = byLook[key]
			if not e then
				byLook[key] = { key = key, id = w.id, slot = s, visual = w.visual, source = source, offers = {}, order = order and order[w.id] }
			else
				if order then e.order = math.min(e.order, order[w.id]) end
				if w.id < e.id then e.id, e.source = w.id, source end
			end
		end
	end
	local found = {}
	for _, e in pairs(byLook) do table.insert(found, e) end
	table.sort(found, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		if a.slot ~= b.slot then return SLOT_ORDER[a.slot] < SLOT_ORDER[b.slot] end
		if a.id ~= b.id then return a.id < b.id end
		return a.key < b.key
	end)
	return found
end

local function Find()
	if Mine() then return FindMine() end
	local db, set = ns.DB(), Settings()
	local byLook, needle = {}, search:lower()
	local order
	if recent then
		order = {}
		for i, id in ipairs(set.tried or {}) do order[id] = i end
	end
	for _, a in pairs(db.ah and db.ah.items or {}) do
		local s, class, sub = SlotOf(a.id)
		local ok = s and (slot == "all" or s == slot) and (not order or order[a.id] ~= nil)
		-- Sub 0 is miscellaneous: no armor type.
		if ok and not order and TYPED[s] and class == ARMOR and sub ~= 0 and armorType and sub ~= armorType then ok = false end
		if ok and kinds[slot] and KindOf(s, class, sub) ~= kinds[slot] then ok = false end
		if ok and needle ~= "" then
			local name = Name(a.id)
			ok = name and name:lower():find(needle, 1, true) ~= nil
		end
		if ok then
			local visual, source = Look(a.id)
			if visual then
				local key = s .. visual
				local e = byLook[key]
				if e then
					table.insert(e.offers, a)
					if order then e.order = math.min(e.order, order[a.id]) end
					if a.price < e.price or (a.price == e.price and a.id < e.id) then e.id, e.source, e.price = a.id, source, a.price end
				elseif order or not (set.missing and Owned(visual, source)) then
					byLook[key] = { key = key, id = a.id, slot = s, visual = visual, source = source, price = a.price, offers = { a }, order = order and order[a.id] }
				end
			end
		end
	end
	local found = {}
	for _, e in pairs(byLook) do
		table.sort(e.offers, CheaperFirst)
		table.insert(found, e)
	end
	table.sort(found, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		if a.price ~= b.price then return a.price < b.price end
		return a.key < b.key
	end)
	return found
end

---------------------------------------------------------------------------
-- Models.

local function TryOn(model, e)
	local hand = (e.slot == "weapon" and "MAINHANDSLOT") or (e.slot == "offhand" and "SECONDARYHANDSLOT") or nil
	pcall(model.TryOn, model, e.source, hand)
end

-- The game's wardrobe camera for a slot: the one most looks in it have. The
-- game has none for some looks (0.4 asked per look, and those cards kept the
-- zoom of whatever they showed before), so the whole slot shares one.
local cameras = {}
local function SlotCamera(s)
	if cameras[s] then return cameras[s] end
	local get = C_TransmogCollection.GetAppearanceCameraID
	if not get or not Model_ApplyUICamera then return end
	local count, best = {}, nil
	local function Count(visual)
		local ok, camera = pcall(get, visual)
		if ok and camera and camera ~= 0 then
			count[camera] = (count[camera] or 0) + 1
			if not best or count[camera] > count[best] then best = camera end
		end
	end
	for _, a in pairs(ns.DB().ah and ns.DB().ah.items or {}) do
		local visual = SlotOf(a.id) == s and Look(a.id)
		if visual then Count(visual) end
	end
	-- Without a scan, by what you have.
	if not best then
		for _, w in pairs(wardrobe) do
			if w.slot == s then Count(w.visual) end
		end
	end
	cameras[s] = best
	return best
end

-- A card has a model for every slot it has shown zoomed in, and "wide" for
-- the whole figure (weapons, zoom off, no camera). In 0.4 one model went
-- from slot to slot, and cards showed the old view or nothing; now each only
-- ever has its own slot's camera.
local function Model(card, key)
	local model = card.models[key]
	if model then return model end
	model = CreateFrame("DressUpModel", nil, card)
	model:SetPoint("TOPLEFT", 2, -2)
	model:SetPoint("BOTTOMRIGHT", -2, 32)
	model:EnableMouse(false)
	local dark = model:CreateTexture(nil, "BACKGROUND")
	dark:SetAllPoints()
	dark:SetColorTexture(0.05, 0.05, 0.07, 1)
	model.camera = key ~= "wide" and SlotCamera(key) or nil
	-- A model loads after it is asked for, and resets its camera then.
	pcall(model.SetScript, model, "OnModelLoaded", function(self)
		if self.camera then pcall(Model_ApplyUICamera, self, self.camera) end
	end)
	card.models[key] = model
	return model
end

local function Dress(model, e)
	model:Undress()
	TryOn(model, e)
	if model.camera then pcall(Model_ApplyUICamera, model, model.camera) end
end

-- fresh: load the character into the model again too.
local function DressCard(card, fresh)
	local e = card.entry
	if not e then return end
	local zoom = Settings().zoom and not HELD[e.slot] and SlotCamera(e.slot)
	local model = Model(card, zoom and e.slot or "wide")
	if model ~= card.model then
		if card.model then card.model:Hide() end
		card.model, fresh = model, true
	end
	model:Show()
	if fresh then model:SetUnit("player") end
	Dress(model, e)
	-- And once more when the game has had time to load it.
	C_Timer.After(0.2, function()
		if card.entry == e and card.model == model and card:IsVisible() then Dress(model, e) end
	end)
end

local function DressFigure()
	if not figure then return end
	if Settings().clothes then figure:Dress() else figure:Undress() end
	for s, e in pairs(outfit) do
		if not (hovered and hovered.slot == s) then TryOn(figure, e) end
	end
	if hovered then TryOn(figure, hovered) end
end

-- How far away the figure stands; the mouse wheel over it changes this.
local distance = 0.85
local function Zoom()
	if figure.SetCamDistanceScale then pcall(figure.SetCamDistanceScale, figure, distance) end
end

-- Loads the character into every model again; the game may take a moment, so
-- the figure is dressed again shortly after too.
local function LoadModels()
	figure:SetUnit("player")
	Zoom()
	DressFigure()
	for _, card in ipairs(cards) do DressCard(card, true) end
	C_Timer.After(0.3, function()
		if not frame:IsShown() then return end
		Zoom()
		DressFigure()
	end)
end

---------------------------------------------------------------------------
-- Drawing.

local function Colored(id)
	local name = Name(id)
	local _, _, quality = ItemInfo(id)
	local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	return (color and color.hex or "|cffffffff") .. (name or "...") .. "|r"
end

local function PaintCard(card)
	local e = card.entry
	if not e then return end
	card.name:SetText(Colored(e.id))
	local level = select(5, ItemInfo(e.id))
	local text = e.price and not Mine() and ns.Money(e.price) or ""
	if level and level > 1 then
		text = text .. (text ~= "" and "  " or "") .. (level > UnitLevel("player") and "|cffff4040" or "|cff999999") .. "nivå " .. level .. "|r"
	end
	if Bought(e) and not Mine() then
		text = text .. "  |cff40ff40köpt|r"
	elseif InBasket(e) then
		text = text .. "  |cffffd100i korgen|r"
	end
	card.price:SetText(text)
	local on = outfit[e.slot] and outfit[e.slot].key == e.key
	if on then card.bg:SetColorTexture(1, 0.82, 0, 0.6) else card.bg:SetColorTexture(1, 1, 1, 0.07) end
end

-- The outfit in slot order.
local function Worn()
	local out = {}
	for _, s in ipairs(SLOTS) do
		if outfit[s[1]] then table.insert(out, outfit[s[1]]) end
	end
	return out
end

local function SideList()
	if view == "basket" then return basket end
	if view == "wishes" then return Settings().wishes or {} end
	return Worn()
end

-- A piece of the outfit that needs no buying. In the basket you may still
-- want one you have the look of.
local function Have(e)
	return view ~= "basket" and Owned(e.visual, e.source)
end

-- What is left to pay; pieces you have and those not for sale cost nothing.
local function Total(entries)
	local total = 0
	for _, e in ipairs(entries) do
		if not Bought(e) and not Have(e) then total = total + (e.price or 0) end
	end
	return total
end

-- The purchase going on, or how the last one went.
local function PaintBuy()
	if not frame then return end
	local buy = ns.Buy
	local on = buy.state ~= nil
	frame.buy:SetShown(on)
	frame.skip:SetShown(on)
	frame.stop:SetShown(on)
	if not on then
		local text = buy.message
		if not text or text == "" then
			local entries = view == "basket" and basket or Worn()
			if view == "wishes" then
				text = "Klicka på en önskelista för att ta på den."
			elseif #entries > 0 and Total(entries) == 0 and view == "outfit" then
				local missing = 0
				for _, e in ipairs(entries) do
					if not Bought(e) and not Have(e) then missing = missing + 1 end
				end
				text = missing == 0 and "Du har alla delar." or string.format("Du saknar %d delar; ingen är till salu nu.", missing)
			elseif #entries > 0 then
				text = "Totalt: " .. ns.Money(Total(entries))
			else
				text = view == "basket" and "Alt-klicka på plagg för att lägga dem här." or "Klicka på plaggen du vill ha på dig."
			end
		end
		frame.status:SetText(text)
		return
	end
	local left = buy.Left() > 1 and string.format(" (%d kvar)", buy.Left()) or ""
	frame.status:SetText(Colored(buy.entry.id) .. left)
	local text
	if buy.state == "search" then
		text = "Kollar priset ..."
	elseif buy.state == "bid" then
		text = "Köper ..."
	elseif buy.state == "approve" then
		text = (buy.pricier and "|cffff6060Dyrare nu:|r " or "Godkänn ") .. ns.Money(buy.price) .. "?"
	else
		text = "Köp för " .. ns.Money(buy.price)
	end
	frame.buy:SetText(text)
	frame.buy:SetEnabled(buy.Clickable() and true or false)
	frame.skip:SetEnabled(buy.state ~= "bid")
	frame.stop:SetEnabled(buy.state ~= "bid")
end

local function PaintWish(line, wish)
	local have, sale, cost = WishStatus(wish)
	local text
	if have == #wish.pieces then
		text = "|cff40ff40klar|r"
	else
		text = string.format("har %d/%d", have, #wish.pieces)
		if sale > 0 then text = text .. string.format(", |cffffd100%d till salu|r %s", sale, ns.Money(cost)) end
	end
	line.name:SetWidth(line:GetWidth() - 235)
	line.name:SetText(wish.name)
	line.price:SetText(text)
	line.buy:Hide()
	line.basket:Show()
	line.basket.text:SetText("x")
end

local function PaintPiece(line, e)
	local have = Have(e)
	local done = have or Bought(e)
	local text
	if have then
		text = "|cff40ff40har|r"
	elseif done then
		text = "|cff40ff40köpt|r"
	elseif e.price then
		text = ns.Money(e.price)
	else
		text = "|cff999999inte till salu|r"
	end
	line.name:SetWidth(line:GetWidth() - 145)
	line.name:SetText(Colored(e.id))
	line.price:SetText(text)
	line.buy:SetShown(e.price ~= nil and not done)
	line.basket:SetShown(view == "basket" or (e.price ~= nil and not done and not InBasket(e)))
	line.basket.text:SetText(view == "basket" and "x" or "+")
end

local ACT = { outfit = "Lägg i korgen", basket = "Köp korgen", wishes = "Spara outfit" }

local function PaintSide()
	local shown = SideList()
	sideOffset = math.max(0, math.min(sideOffset, #shown - #lines))
	for i, line in ipairs(lines) do
		local e = shown[i + sideOffset]
		line.entry = e
		line:SetShown(e ~= nil)
		if e and view == "wishes" then PaintWish(line, e) elseif e then PaintPiece(line, e) end
	end
	frame.sideScroll:Update(sideOffset, #lines, #shown)
	local worn = Worn()
	frame.tabs.outfit.text:SetText(string.format("Outfit (%d)", #worn))
	frame.tabs.basket.text:SetText(string.format("Korg (%d)", #basket))
	frame.tabs.wishes.text:SetText(string.format("Önskelistor (%d)", #(Settings().wishes or {})))
	for _, tab in pairs(frame.tabs) do tab:Paint() end
	frame.act:SetText(view == "outfit" and Mine() and "Till transmog" or ACT[view])
	frame.act:SetEnabled(view == "basket" and #basket > 0 or view ~= "basket" and #worn > 0)
	frame.save:SetShown(view == "outfit")
	frame.save:SetEnabled(#worn > 0)
	frame.clear:SetShown(view ~= "wishes")
	frame.clear:SetText(view == "basket" and "Töm korgen" or "Ta av allt")
	PaintBuy()
end

local function PaintFooter()
	local db = ns.DB()
	local mine = Mine()
	frame.missing:SetShown(not mine)
	frame.missing.label:SetShown(not mine)
	if ns.Scanning() then frame.scan:SetText("Skannar ...") else frame.scan:SetText("Skanna AH") end
	frame.scan:SetEnabled(ns.AHOpen() and not ns.Scanning())
	if mine then
		frame.count:SetText(wardrobeState == "reading" and "Läser in din garderob ..."
			or string.format("%d utseenden du har. Högerklick: vad som matchar. Till transmog: spara outfiten i spelet.", #list))
		return
	end
	local parts = { string.format("%d utseenden.", #list) }
	if db.ah and db.ah.at then
		table.insert(parts, "AH skannat " .. date("%d/%m %H:%M", db.ah.at) .. ".")
	else
		table.insert(parts, "Öppna auktionshuset och tryck Skanna AH.")
	end
	table.insert(parts, "Högerklick: vad som matchar. Alt-klick: lägg i korgen.")
	frame.count:SetText(table.concat(parts, " "))
end

-- Puts the page's looks on the cards. A card that already shows the look
-- keeps its model, so names coming in don't make the pictures blink.
local function Draw()
	local pages = math.max(1, math.ceil(#list / PER_PAGE))
	page = math.max(1, math.min(page, pages))
	hovered = nil
	for i, card in ipairs(cards) do
		local e = list[(page - 1) * PER_PAGE + i]
		local same = e and card.entry and card.entry.key == e.key and card.entry.source == e.source
		card.entry = e
		card:SetShown(e ~= nil)
		if e then
			PaintCard(card)
			if not same then DressCard(card) end
			if card:IsMouseOver() then hovered = e end
		end
	end
	-- The second row belongs to the slot: armor types, weapon kinds or none.
	local group = KINDS[slot] and slot or (slot == "all" or TYPED[slot]) and "armor" or nil
	for _, c in ipairs(chips) do
		if c.group then c:SetShown(c.group == group) end
		c:Paint()
	end
	frame.page:SetText(string.format("Sida %d av %d", page, pages))
	frame.prev:SetEnabled(page > 1)
	frame.next:SetEnabled(page < pages)
	PaintSide()
	PaintFooter()
	DressFigure()
end

function ns.RefreshMog(keepPage)
	if not frame or not frame:IsShown() then return end
	if not keepPage then page = 1 end
	if Mine() then
		-- The pictures' zoom may have been waiting for it too.
		ReadWardrobe(function()
			for _, card in ipairs(cards) do card.entry = nil end
			ns.RefreshMog()
		end)
	end
	list = Find()
	-- A purchase going on keeps what it was started with.
	if not ns.Buy.state then
		forSale = nil
		for _, e in pairs(outfit) do Reprice(e) end
		for _, e in ipairs(basket) do Reprice(e) end
	end
	Draw()
end

local function Repaint()
	for _, card in ipairs(cards) do PaintCard(card) end
	PaintSide()
end

-- Turning page.
local function Turn(by)
	page = page + by
	Draw()
end

---------------------------------------------------------------------------
-- The window.

local function Text(parent, template, ...)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetPoint(...)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function Button(label, width, onClick)
	local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end

-- after: what to do when clicked, besides onClick; searching again if not given.
local function Chip(label, width, isOn, onClick, after)
	local b = CreateFrame("Button", nil, frame)
	b:SetSize(width, 20)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	local hover = b:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, 0.08)
	local text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("CENTER")
	text:SetText(label)
	b.text = text
	b.Paint = function()
		if isOn() then
			bg:SetColorTexture(1, 0.82, 0, 0.35)
			text:SetTextColor(1, 0.9, 0.4)
		else
			bg:SetColorTexture(1, 1, 1, 0.06)
			text:SetTextColor(0.75, 0.75, 0.75)
		end
	end
	b:SetScript("OnClick", function()
		onClick()
		if after then after() else ns.RefreshMog() end
	end)
	table.insert(chips, b)
	return b
end

local function Check(label, key, onChange)
	local c = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
	c:SetSize(22, 22)
	c:SetChecked(Settings()[key])
	c:SetScript("OnClick", function(self)
		Settings()[key] = self:GetChecked() and true or false
		onChange()
	end)
	c.label = Text(frame, "GameFontHighlightSmall", "LEFT", c, "RIGHT", 2, 0)
	c.label:SetText(label)
	return c
end

local function LinkInChat(e)
	local _, link = ItemInfo(e.id)
	if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
end

local function CardClick(card, mouse)
	local e = card.entry
	if not e then return end
	if mouse == "RightButton" then
		local name = Name(e.id)
		if not name then return end
		-- Matching pieces are in the other slots.
		slot, recent = "all", false
		frame.search:SetText(Family(name))
		ns.RefreshMog()
		return
	end
	if IsShiftKeyDown() then LinkInChat(e) return end
	if IsAltKeyDown() then
		if InBasket(e) then RemoveFromBasket(e) else AddToBasket(e) end
		Repaint()
		return
	end
	Remember(e.id)
	if outfit[e.slot] and outfit[e.slot].key == e.key then
		outfit[e.slot] = nil
		hovered = nil   -- show it coming off
	else
		outfit[e.slot] = e
	end
	Repaint()
	DressFigure()
end

local function BuildCard(i, x, y)
	local card = CreateFrame("Button", nil, frame)
	card:SetSize(CARD_W - 6, CARD_H - 6)
	card:SetPoint("TOPLEFT", x + ((i - 1) % COLS) * CARD_W, y - math.floor((i - 1) / COLS) * CARD_H)
	card.bg = card:CreateTexture(nil, "BACKGROUND")
	card.bg:SetAllPoints()
	local hover = card:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, 0.15)
	card.models = {}
	-- Dark behind the text, so a chosen card is a gold frame and stays readable.
	local label = card:CreateTexture(nil, "ARTWORK")
	label:SetPoint("BOTTOMLEFT", 2, 2)
	label:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", -2, 32)
	label:SetColorTexture(0.1, 0.1, 0.12, 1)
	card.name = Text(card, "GameFontHighlightSmall", "BOTTOMLEFT", 4, 17)
	card.name:SetWidth(CARD_W - 14)
	card.price = Text(card, "GameFontHighlightSmall", "BOTTOMLEFT", 4, 4)
	card.price:SetWidth(CARD_W - 14)
	card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	card:SetScript("OnClick", CardClick)
	card:SetScript("OnEnter", function(self) hovered = self.entry DressFigure() end)
	card:SetScript("OnLeave", function() hovered = nil DressFigure() end)
	card:Hide()
	cards[i] = card
end

-- A small word to click at the right end of a line.
local function LineButton(line, label, width, x, onClick)
	local b = CreateFrame("Button", nil, line)
	b:SetSize(width, LINE_H - 2)
	b:SetPoint("RIGHT", x, 0)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 0.82, 0, 0.2)
	local hover = b:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 0.82, 0, 0.35)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("CENTER")
	b.text:SetText(label)
	b:SetScript("OnClick", function() if line.entry then onClick(line.entry) end end)
	return b
end

-- Asks for a name and saves the outfit under it.
StaticPopupDialogs.KONSUMENTVERKET_WISH = {
	text = "Spara outfiten som önskelista. Vad ska den heta? (Samma namn ersätter en gammal.)",
	button1 = OKAY,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = 30,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnAccept = function(self)
		local name = strtrim((self.editBox or self.EditBox):GetText() or "")
		if name == "" then return end
		SaveWish(name)
		if self.which == "KONSUMENTVERKET_MOG" then SaveInGame(name) end
		view, sideOffset = "wishes", 0
		Repaint()
	end,
	EditBoxOnEnterPressed = function(box)
		local popup = box:GetParent()
		StaticPopupDialogs.KONSUMENTVERKET_WISH.OnAccept(popup)
		popup:Hide()
	end,
	EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
}
-- The same, and saves it for the transmogrifier too.
StaticPopupDialogs.KONSUMENTVERKET_MOG = {}
for k, v in pairs(StaticPopupDialogs.KONSUMENTVERKET_WISH) do StaticPopupDialogs.KONSUMENTVERKET_MOG[k] = v end
StaticPopupDialogs.KONSUMENTVERKET_MOG.text = "Spara outfiten i spelet, att välja hos transmogrifieraren. Vad ska den heta? (Samma namn ersätter en gammal.)"
StaticPopupDialogs.KONSUMENTVERKET_UNWISH = {
	text = "Ta bort önskelistan %s?",
	button1 = OKAY,
	button2 = CANCEL,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnAccept = function(_, wish)
		for i, other in ipairs(Settings().wishes or {}) do
			if other == wish then table.remove(Settings().wishes, i) break end
		end
		Repaint()
	end,
}

local function BuildLine(i, x, y, width)
	local line = CreateFrame("Button", nil, frame)
	line:SetSize(width, LINE_H)
	line:SetPoint("TOPLEFT", x, y - (i - 1) * LINE_H)
	line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	line.name = Text(line, "GameFontHighlightSmall", "LEFT", 2, 0)
	line.name:SetWidth(width - 145)
	line.price = Text(line, "GameFontHighlightSmall", "RIGHT", -62, 0)
	line.buy = LineButton(line, "Köp", 34, -24, function(e) ns.Buy.Start({ e }) end)
	line.basket = LineButton(line, "+", 18, -2, function(e)
		if view == "wishes" then
			StaticPopup_Show("KONSUMENTVERKET_UNWISH", e.name, nil, e)
			return
		end
		if view == "basket" then RemoveFromBasket(e) else AddToBasket(e) end
		Repaint()
	end)
	line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	line:SetScript("OnClick", function(self, mouse)
		local e = self.entry
		if not e then return end
		if view == "wishes" then
			WearWish(e)
			view, sideOffset = "outfit", 0
			Repaint()
			DressFigure()
			return
		end
		if mouse == "RightButton" then
			if view == "basket" then RemoveFromBasket(e) else outfit[e.slot] = nil end
			Repaint()
			DressFigure()
		elseif IsShiftKeyDown() then
			LinkInChat(e)
		elseif ns.AHOpen() then
			ns.SearchInAH(Name(e.id))
		else
			ns.Print("öppna auktionshuset först.")
		end
	end)
	line:EnableMouseWheel(true)
	line:SetScript("OnMouseWheel", function(_, delta)
		sideOffset = sideOffset - delta
		PaintSide()
	end)
	line:SetScript("OnEnter", function(self)
		if not self.entry or view == "wishes" then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink("item:" .. self.entry.id)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Klicka för att söka efter det i auktionshuset, högerklicka för att ta bort det.", 0.7, 0.7, 0.7, true)
		GameTooltip:AddLine("Köp kollar priset just nu och låter dig bekräfta; + lägger det i korgen.", 0.7, 0.7, 0.7, true)
		GameTooltip:AddLine("Du får utseendet när plagget binds till dig eller säljs till en handlare.", 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	line:SetScript("OnLeave", function() GameTooltip:Hide() end)
	line:Hide()
	lines[i] = line
end

local function Build()
	local portrait
	frame, portrait = Statskontoret.Window("KonsumentverketTransmog", "SHEIN", WIDTH, HEIGHT)
	local dy = portrait and -12 or 0
	local left = 20
	-- Shrunk to fit on a small screen or with a large interface scale.
	frame:SetScale(math.min(1, (UIParent:GetHeight() - 20) / HEIGHT, (UIParent:GetWidth() - 20) / WIDTH))

	-- Search, and what to show.
	frame.search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
	frame.search:SetSize(200, 20)
	frame.search:SetPoint("TOPLEFT", portrait and 76 or 28, -32)
	frame.search:SetAutoFocus(false)
	local typed = 0
	frame.search:HookScript("OnTextChanged", function(self)
		local text = strtrim(self:GetText() or "")
		if text == search then return end
		search = text
		typed = typed + 1
		local mine = typed
		C_Timer.After(0.3, function() if mine == typed then ns.RefreshMog() end end)
	end)
	frame.missing = Check("Bara utseenden jag saknar", "missing", function() ns.RefreshMog() end)
	frame.missing:SetPoint("LEFT", frame.search, "RIGHT", 16, 0)
	Check("Zooma in på plagget", "zoom", LoadModels):SetPoint("LEFT", frame.search, "RIGHT", 206, 0)
	Chip("Min garderob", 110, Mine, function() Settings().mine = true end):SetPoint("TOPRIGHT", -left, -32)
	Chip("Till salu", 110, function() return not Mine() end, function() Settings().mine = false end)
		:SetPoint("TOPRIGHT", -left - 114, -32)

	local w = (WIDTH - 2 * left - 4 * (#SLOTS - 1)) / #SLOTS
	for i, s in ipairs(SLOTS) do
		Chip(s[2], w, function() return slot == s[1] end, function() slot = s[1] end)
			:SetPoint("TOPLEFT", left + (i - 1) * (w + 4), -56 + dy)
	end
	for i, t in ipairs(TYPES) do
		-- Clicking the chosen type again shows all types.
		local c = Chip(t[2], 80, function() return armorType == t[1] end, function()
			if armorType == t[1] then armorType = nil else armorType = t[1] end
		end)
		c:SetPoint("TOPLEFT", left + (i - 1) * 84, -80 + dy)
		c.group = "armor"
	end
	for s, group in pairs(KINDS) do
		for i, kind in ipairs(group) do
			local c = Chip(kind[1], 79, function() return kinds[s] == kind[1] end, function()
				if kinds[s] == kind[1] then kinds[s] = nil else kinds[s] = kind[1] end
			end)
			c:SetPoint("TOPLEFT", left + (i - 1) * 83, -80 + dy)
			c.group = s
		end
	end

	Chip("Nyss provade", 110, function() return recent end, function() recent = not recent end)
		:SetPoint("TOPRIGHT", -left, -80 + dy)

	-- The grid.
	local top = -106 + dy
	for i = 1, PER_PAGE do BuildCard(i, left, top) end

	-- The figure; drag to turn it, scroll to zoom.
	local fx = left + COLS * CARD_W + 6
	local fw = WIDTH - fx - left
	figure = CreateFrame("DressUpModel", nil, frame)
	figure:SetSize(fw, FIGURE_H)
	figure:SetPoint("TOPLEFT", fx, top)
	local dark = figure:CreateTexture(nil, "BACKGROUND")
	dark:SetAllPoints()
	dark:SetColorTexture(0.05, 0.05, 0.07, 1)
	figure:EnableMouse(true)
	figure:EnableMouseWheel(true)
	figure:SetScript("OnMouseWheel", function(_, delta)
		distance = math.max(0.3, math.min(1.4, distance - delta * 0.1))
		Zoom()
	end)
	local facing, from, start = 0, nil, 0
	figure:SetScript("OnMouseDown", function() from, start = GetCursorPosition(), facing end)
	figure:SetScript("OnMouseUp", function() from = nil end)
	figure:SetScript("OnHide", function() from = nil end)
	figure:SetScript("OnUpdate", function(self)
		if not from then return end
		local x = GetCursorPosition()
		facing = start + (x - from) / 80
		self:SetFacing(facing)
	end)

	Check("Med mina egna kläder", "clothes", DressFigure):SetPoint("TOPLEFT", fx, top - FIGURE_H - 2)
	local function Tab(label, key, x)
		local tab = Chip(label, fw / 3 - 3, function() return view == key end, function()
			view, sideOffset = key, 0
			-- The last purchase's result has been read by now.
			ns.Buy.message = nil
		end, PaintSide)
		tab:SetPoint("TOPLEFT", x, top - FIGURE_H - 26)
		return tab
	end
	frame.tabs = {
		outfit = Tab("Outfit", "outfit", fx),
		basket = Tab("Korg", "basket", fx + fw / 3 + 1),
		wishes = Tab("Önskelistor", "wishes", fx + 2 * fw / 3 + 2),
	}
	for i = 1, LINES do BuildLine(i, fx, top - FIGURE_H - 48, fw - 8) end
	frame.sideScroll = Statskontoret.ScrollMark(frame)
	frame.sideScroll:SetPoint("TOPLEFT", fx + fw - 5, top - FIGURE_H - 48)
	frame.sideScroll:SetHeight(LINES * LINE_H)

	-- The purchase: what, and the button that buys it. It never moves.
	local by = top - FIGURE_H - 50 - LINES * LINE_H
	frame.status = Text(frame, "GameFontHighlightSmall", "TOPLEFT", fx + 2, by)
	frame.status:SetWidth(fw - 4)
	frame.buy = Button("Köp", fw - 150, ns.Buy.Click)
	frame.buy:SetPoint("TOPLEFT", fx, by - 14)
	frame.skip = Button("Hoppa över", 85, ns.Buy.Skip)
	frame.skip:SetPoint("LEFT", frame.buy, "RIGHT", 4, 0)
	frame.stop = Button("Avbryt", 57, function() ns.Buy.Stop("Avbrutet.") end)
	frame.stop:SetPoint("LEFT", frame.skip, "RIGHT", 4, 0)
	-- Nothing waits for a click in a closed window.
	frame:HookScript("OnHide", function()
		if ns.Buy.state and ns.Buy.state ~= "bid" then ns.Buy.Stop() end
	end)

	-- The bottom row.
	frame.count = Text(frame, "GameFontDisableSmall", "TOPLEFT", left + 2, top - ROWS * CARD_H - 2)
	frame.count:SetWidth(COLS * CARD_W - 10)
	local bottom = portrait and 4 or 18
	frame.scan = Button("Skanna AH", 110, function()
		ns.ScanAH()
		PaintFooter()
	end)
	frame.scan:SetPoint("BOTTOMLEFT", left, bottom)
	frame.prev = Button("<", 30, function() Turn(-1) end)
	frame.prev:SetPoint("LEFT", frame.scan, "RIGHT", 150, 0)
	frame.page = Text(frame, "GameFontHighlightSmall", "LEFT", frame.prev, "RIGHT", 8, 0)
	frame.page:SetWidth(90)
	frame.page:SetJustifyH("CENTER")
	frame.next = Button(">", 30, function() Turn(1) end)
	frame.next:SetPoint("LEFT", frame.page, "RIGHT", 8, 0)
	frame.act = Button("Lägg i korgen", 120, function()
		if view == "basket" then
			local todo = {}
			for _, e in ipairs(basket) do
				if e.price and not Bought(e) then table.insert(todo, e) end
			end
			if #todo == 0 then ns.Print("inget i korgen är till salu just nu.") end
			ns.Buy.Start(todo)
			return
		elseif view == "wishes" then
			StaticPopup_Show("KONSUMENTVERKET_WISH")
			return
		end
		if Mine() then StaticPopup_Show("KONSUMENTVERKET_MOG") return end
		for _, e in ipairs(Worn()) do
			if not Have(e) then AddToBasket(e) end
		end
		view, sideOffset = "basket", 0
		Repaint()
	end)
	frame.act:SetPoint("BOTTOMLEFT", fx, bottom)
	frame.save = Button("Spara ...", 110, function() StaticPopup_Show("KONSUMENTVERKET_WISH") end)
	frame.save:SetPoint("LEFT", frame.act, "RIGHT", 6, 0)
	frame.clear = Button("Ta av allt", 110, function()
		wipe(view == "basket" and basket or outfit)
		Repaint()
		DressFigure()
	end)
	frame.clear:SetPoint("BOTTOMRIGHT", -left, bottom)

	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta) Turn(-delta) end)
	frame:Hide()
end

-- mine: open it on Min garderob.
function ns.ToggleTransmog(mine)
	if frame and frame:IsShown() and not (mine and not Mine()) then frame:Hide() return end
	if not C_TransmogCollection or not C_TransmogCollection.GetItemInfo then
		ns.Print("spelet har ingen transmog här.")
		return
	end
	if mine then Settings().mine = true end
	if not frame then
		armorType = OwnType()
		Build()
		-- Beside the auction house the first time; after that it stays where
		-- you put it.
		if ns.AHOpen() and AuctionHouseFrame then
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
		end
	end
	frame:Show()
	-- Scan by itself when there is nothing, or nothing fresh, to show, or the
	-- scan is from before 0.5 (without the item levels a purchase needs).
	local ah = ns.DB().ah
	if ns.AHOpen() and not ns.Scanning() and (not ah or not ah.at or not ah.levels or time() - ah.at > 3600) then ns.ScanAH() end
	ns.RefreshMog(true)
	LoadModels()
end

---------------------------------------------------------------------------
-- The button above the auction house, and what changes the list.

local function ShowButton()
	if ahButton or not AuctionHouseFrame then return end
	ahButton = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
	ahButton:SetSize(120, 22)
	ahButton:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "TOPRIGHT", 0, 2)
	ahButton:SetText("SHEIN")
	ahButton:SetScript("OnClick", function()
		-- At the auction house it is what is for sale you want.
		if not (frame and frame:IsShown()) then Settings().mine = false end
		ns.ToggleTransmog()
	end)
end

-- One refresh for the many events that come in a burst.
local waiting = false
local function Soon(full)
	if not frame or not frame:IsShown() then return end
	if full then frame.stale = true end
	if waiting then return end
	waiting = true
	C_Timer.After(0.5, function()
		waiting = false
		if frame.stale then
			frame.stale = nil
			ns.RefreshMog(true)
		else
			Repaint()
		end
	end)
end

-- Called by Buy.lua.
ns.Buy.OnChange = PaintBuy
function ns.Buy.OnBought(e, offer)
	local set = Settings()
	set.bought = set.bought or {}
	set.bought[e.visual] = time()
	RemoveFromBasket(e)
	-- One less for sale.
	local items = ns.DB().ah and ns.DB().ah.items or {}
	local k = offer.id .. ":" .. (offer.suffix or 0)
	local a = items[k]
	if a then
		a.qty = (a.qty or 1) - 1
		if a.qty <= 0 then items[k] = nil end
		forSale = nil
	end
	if frame and frame:IsShown() then Repaint() end
end

-- Called by Search.lua when a scan ends or gives up.
function ns.ScanDone()
	ns.RefreshMog()
end

-- Ctrl-clicks anywhere while the auction house is open.
local function Tried(link)
	local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
	if not id or not ns.DB() or not ns.AHOpen() or not SlotOf(id) then return end
	Remember(id)
	if recent then Soon(true) end
end
for _, name in ipairs({ "DressUpLink", "DressUpItemLink" }) do
	if type(_G[name]) == "function" then hooksecurefunc(name, Tried) end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "GET_ITEM_INFO_RECEIVED",
	"TRANSMOG_COLLECTION_SOURCE_ADDED", "TRANSMOG_COLLECTION_SOURCE_REMOVED", "TRANSMOG_COLLECTION_UPDATED",
	"TRANSMOG_COLLECTION_ITEM_UPDATE", "TRANSMOG_SOURCE_COLLECTABILITY_UPDATE" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, id)
	if event == "AUCTION_HOUSE_SHOW" then
		-- The auction house's window may be made by the same event.
		C_Timer.After(0, ShowButton)
		Soon(true)
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		-- A name matters to the list itself only while searching by name.
		if asked[id] then Soon(search ~= "") end
	elseif event == "TRANSMOG_COLLECTION_ITEM_UPDATE" or event == "TRANSMOG_SOURCE_COLLECTABILITY_UPDATE" then
		-- The game has loaded something it was asked about.
		if unsure and Mine() then Soon(true) end
	else
		if id and event == "TRANSMOG_COLLECTION_SOURCE_ADDED" then
			AddSource(id)
		elseif id and event == "TRANSMOG_COLLECTION_SOURCE_REMOVED" and wardrobe[id] then
			owned[wardrobe[id].visual] = nil
			wardrobe[id] = nil
		end
		Soon(true)
	end
end)
