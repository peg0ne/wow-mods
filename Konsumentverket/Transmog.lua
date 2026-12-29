-- Konsumentverket's transmog browser (0.4, /konsument transmog, or the
-- button above the auction house): the armor and weapons from the latest scan
-- of the auction house (Search.lua's) as pictures, one card per look at its
-- lowest price, so the many "of the Boar" variants of an item are one card.
-- By default only looks you don't have, of the armor type you wear (the game
-- only lets you transmog within the same type).
--
-- Point at a card and the figure beside the grid tries it on; click to keep it
-- on and build an outfit; right-click to see what goes with it (items sharing
-- its name: "Black Mageweave"). The outfit is listed under the figure with
-- its price; click a line there to search for the item in the auction house.
-- "Nyss provade" shows what you clicked lately, latest first, and also what
-- you ctrl-clicked in the auction house's own window, so a look you liked is
-- not lost when you try the next one.
-- There is deliberately no tooltip on the cards: it would cover the figure.

local _, ns = ...

local COLS, ROWS = 5, 3
local PER_PAGE = COLS * ROWS
local CARD_W, CARD_H = 134, 172
local WIDTH, HEIGHT = 1080, 740
local FIGURE_H, LINE_H = 370, 13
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
local EXTRA = { INVTYPE_BODY = "shirt", INVTYPE_TABARD = "tabard" }
-- In the inventory type's place, relics show nothing.
local HIDDEN = { INVTYPE_RELIC = true }
-- Slots where the armor type matters (cloaks are all cloth to the game).
local TYPED = { head = true, shoulder = true, chest = true, wrist = true, hands = true, waist = true, legs = true, feet = true }
-- Held in a hand: shown on the whole figure, never zoomed in on.
local HELD = { weapon = true, offhand = true, ranged = true }
local TYPES = { { 1, "Cloth" }, { 2, "Leather" }, { 3, "Mail" }, { 4, "Plate" } }

local Instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local ItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local frame, figure, ahButton
local cards, lines, chips = {}, {}, {}
local list, page = {}, 1
local slot, armorType, search = "all", nil, ""
local recent = false   -- showing only what was tried on lately
local outfit = {}      -- slot -> entry
local hovered
local looks = {}       -- item id -> { visual, source }
local owned = {}       -- visual -> true, once known to be collected
local asked = {}

local function Settings()
	local db = ns.DB()
	db.mog = db.mog or { missing = true, zoom = true, clothes = true }
	return db.mog
end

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

local function Find()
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
					if order then e.order = math.min(e.order, order[a.id]) end
					if a.price < e.price or (a.price == e.price and a.id < e.id) then e.id, e.source, e.price = a.id, source, a.price end
				elseif order or not (set.missing and Owned(visual, source)) then
					byLook[key] = { key = key, id = a.id, slot = s, visual = visual, source = source, price = a.price, order = order and order[a.id] }
				end
			end
		end
	end
	local found = {}
	for _, e in pairs(byLook) do table.insert(found, e) end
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
	for _, a in pairs(ns.DB().ah and ns.DB().ah.items or {}) do
		local visual = SlotOf(a.id) == s and Look(a.id)
		if visual then
			local ok, camera = pcall(get, visual)
			if ok and camera and camera ~= 0 then
				count[camera] = (count[camera] or 0) + 1
				if not best or count[camera] > count[best] then best = camera end
			end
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
	local text = ns.Money(e.price)
	if level and level > 1 then
		text = text .. (level > UnitLevel("player") and "  |cffff4040" or "  |cff999999") .. "nivå " .. level .. "|r"
	end
	card.price:SetText(text)
	local on = outfit[e.slot] and outfit[e.slot].key == e.key
	if on then card.bg:SetColorTexture(1, 0.82, 0, 0.6) else card.bg:SetColorTexture(1, 1, 1, 0.07) end
end

local function PaintOutfit()
	local n, total = 0, 0
	for _, s in ipairs(SLOTS) do
		local e = outfit[s[1]]
		if e then
			n, total = n + 1, total + e.price
			local line = lines[n]
			line.entry = e
			line.name:SetText(Colored(e.id))
			line.price:SetText(ns.Money(e.price))
			line:Show()
		end
	end
	for i = n + 1, #lines do
		lines[i].entry = nil
		lines[i]:Hide()
	end
	frame.total:SetText(n > 0 and string.format("%d delar: %s", n, ns.Money(total)) or "Klicka på plaggen du vill ha på dig.")
end

local function PaintFooter()
	local db = ns.DB()
	local parts = { string.format("%d utseenden.", #list) }
	if db.ah and db.ah.at then
		table.insert(parts, "AH skannat " .. date("%d/%m %H:%M", db.ah.at) .. ".")
	else
		table.insert(parts, "Öppna auktionshuset och tryck Skanna AH.")
	end
	table.insert(parts, "Högerklicka på ett plagg för att se vad som matchar.")
	frame.count:SetText(table.concat(parts, " "))
	if ns.Scanning() then frame.scan:SetText("Skannar ...") else frame.scan:SetText("Skanna AH") end
	frame.scan:SetEnabled(ns.AHOpen() and not ns.Scanning())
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
	for _, c in ipairs(chips) do c:Paint() end
	frame.page:SetText(string.format("Sida %d av %d", page, pages))
	frame.prev:SetEnabled(page > 1)
	frame.next:SetEnabled(page < pages)
	PaintOutfit()
	PaintFooter()
	DressFigure()
end

function ns.RefreshMog(keepPage)
	if not frame or not frame:IsShown() then return end
	if not keepPage then page = 1 end
	list = Find()
	Draw()
end

local function Repaint()
	for _, card in ipairs(cards) do PaintCard(card) end
	PaintOutfit()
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

local function Chip(label, width, isOn, onClick)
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
	b.Paint = function()
		if isOn() then
			bg:SetColorTexture(1, 0.82, 0, 0.35)
			text:SetTextColor(1, 0.9, 0.4)
		else
			bg:SetColorTexture(1, 1, 1, 0.06)
			text:SetTextColor(0.75, 0.75, 0.75)
		end
	end
	b:SetScript("OnClick", function() onClick() ns.RefreshMog() end)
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
	Text(frame, "GameFontHighlightSmall", "LEFT", c, "RIGHT", 2, 0):SetText(label)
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

local function BuildLine(i, x, y, width)
	local line = CreateFrame("Button", nil, frame)
	line:SetSize(width, LINE_H)
	line:SetPoint("TOPLEFT", x, y - (i - 1) * LINE_H)
	line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	line.name = Text(line, "GameFontHighlightSmall", "LEFT", 2, 0)
	line.name:SetWidth(width - 80)
	line.price = Text(line, "GameFontHighlightSmall", "RIGHT", -2, 0)
	line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	line:SetScript("OnClick", function(self, mouse)
		local e = self.entry
		if not e then return end
		if mouse == "RightButton" then
			outfit[e.slot] = nil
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
	line:SetScript("OnEnter", function(self)
		if not self.entry then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink("item:" .. self.entry.id)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Klicka för att söka efter det i auktionshuset, högerklicka för att ta av det.", 0.7, 0.7, 0.7, true)
		GameTooltip:AddLine("Du får utseendet när plagget binds till dig eller säljs till en handlare.", 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	line:SetScript("OnLeave", function() GameTooltip:Hide() end)
	line:Hide()
	lines[i] = line
end

local function Build()
	local portrait
	frame, portrait = Statskontoret.Window("KonsumentverketTransmog", "Konsumentverket: transmog", WIDTH, HEIGHT)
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
	Check("Bara utseenden jag saknar", "missing", function() ns.RefreshMog() end):SetPoint("LEFT", frame.search, "RIGHT", 16, 0)
	Check("Zooma in på plagget", "zoom", LoadModels):SetPoint("LEFT", frame.search, "RIGHT", 206, 0)

	local w = (WIDTH - 2 * left - 4 * (#SLOTS - 1)) / #SLOTS
	for i, s in ipairs(SLOTS) do
		Chip(s[2], w, function() return slot == s[1] end, function() slot = s[1] end)
			:SetPoint("TOPLEFT", left + (i - 1) * (w + 4), -56 + dy)
	end
	for i, t in ipairs(TYPES) do
		-- Clicking the chosen type again shows all types.
		Chip(t[2], 80, function() return armorType == t[1] end, function()
			if armorType == t[1] then armorType = nil else armorType = t[1] end
		end):SetPoint("TOPLEFT", left + (i - 1) * 84, -80 + dy)
	end

	Chip("Nyss provade", 110, function() return recent end, function() recent = not recent end)
		:SetPoint("TOPLEFT", left + 4 * 84 + 20, -80 + dy)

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
	frame.total = Text(frame, "GameFontNormalSmall", "TOPLEFT", fx + 2, top - FIGURE_H - 26)
	frame.total:SetWidth(fw - 4)
	-- One line for every slot but "Alla".
	for i = 1, #SLOTS - 1 do BuildLine(i, fx, top - FIGURE_H - 42, fw) end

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
	Button("Ta av allt", 110, function()
		wipe(outfit)
		Repaint()
		DressFigure()
	end):SetPoint("BOTTOMRIGHT", -left, bottom)

	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta) Turn(-delta) end)
	frame:Hide()
end

function ns.ToggleTransmog()
	if frame and frame:IsShown() then frame:Hide() return end
	if not C_TransmogCollection or not C_TransmogCollection.GetItemInfo then
		ns.Print("spelet har ingen transmog här.")
		return
	end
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
	-- Scan by itself when there is nothing, or nothing fresh, to show.
	local ah = ns.DB().ah
	if ns.AHOpen() and not ns.Scanning() and (not ah or not ah.at or time() - ah.at > 3600) then ns.ScanAH() end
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
	ahButton:SetText("Transmog")
	ahButton:SetScript("OnClick", ns.ToggleTransmog)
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
	"TRANSMOG_COLLECTION_SOURCE_ADDED", "TRANSMOG_COLLECTION_UPDATED" }) do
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
	else
		Soon(true)
	end
end)
