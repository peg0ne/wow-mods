-- The whole list in a window: one page with the pre-raid best in slot for
-- the chosen spec, slot by slot, and one with the dungeon tier sets. Words
-- on the right pick the spec. Point at an item for where it comes from and
-- the alternatives; click one from a quest (a yellow !) for a marker where
-- the quest starts; right-click a slot to leave it out of the count.

local _, ns = ...

local WIDTH, ROW_H, ROWS = 760, 21, 18
local TOP = 88
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local NOT = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t"
local WAIT = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14:14|t"

local frame, rows = nil, {}
local page = "bis"

-- x and width of the columns; the two item columns have tooltips.
local COLS = {
	{ x = 4, w = 20 }, { x = 26, w = 96 }, { x = 124, w = 226, item = "left" }, { x = 354, w = 214 }, { x = 572, w = 146, item = "right" },
}
local HEADS = {
	bis = { "", "Plats", "Bäst före raid", "Kommer från", "Du har" },
	tier = { "", "Plats", "Tier 0", "Kommer från", "Tier 0.5" },
}

local function Text(parent, template, ...)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetPoint(...)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function ItemText(id)
	local name, _, color, icon = ns.Item(id)
	return string.format("|T%s:16:16:0:0:64:64:5:59:5:59|t %s%s|r", icon, color, name)
end

local function Tip(spot)
	local row = spot:GetParent()
	local id = spot.id
	if not id then return end
	local lines = {}
	local e = row.e
	if page == "bis" and spot.side == "left" then
		for _, other in ipairs(e.picks) do
			if other ~= id then table.insert(lines, "Eller: " .. ns.Item(other) .. ", " .. ns.Source(other)) end
		end
		if #e.rest > 0 then
			table.insert(lines, " ")
			table.insert(lines, "|cffffffffAlternativ|r")
			for rank, other in ipairs(e.rest) do
				local name, _, color = ns.Item(other)
				table.insert(lines, string.format("%d. %s%s|r%s  %s", rank + 1, color, name,
					other == e.alt and " |cff40ff40(du har den)|r" or "", ns.Source(other)))
			end
		end
		table.insert(lines, " ")
		table.insert(lines, e.skipped and "Högerklicka för att räkna med platsen igen." or "Högerklicka för att hoppa över platsen.")
	elseif page == "tier" and spot.side == "right" then
		table.insert(lines, "Byts till sig mot tier 0-delen för samma plats i uppdragskedjan.")
	end
	ns.ShowItemTip(spot, id, lines)
end

local function Check(label, tip, x, get, set)
	local ok, b = pcall(CreateFrame, "CheckButton", nil, frame, "UICheckButtonTemplate")
	if not ok then b = CreateFrame("CheckButton", nil, frame) end
	b:SetSize(24, 24)
	b:SetPoint("BOTTOMLEFT", x, 10)
	Text(b, "GameFontHighlightSmall", "LEFT", b, "RIGHT", 2, 0):SetText(label)
	b:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b.get = get
	return b
end

local function Build()
	local portrait
	frame, portrait = Statskontoret.Window("FMVFrame", "Försvarets materielverk", WIDTH, TOP + ROWS * ROW_H + 74)
	local dy = portrait and -10 or 0

	frame.pages = Statskontoret.Tabs(frame, { { "bis", "Pre-raid BiS" }, { "tier", "Tier-set" } }, function(key)
		page = key
		ns.RefreshWindow()
	end)
	frame.pages:SetPoint("TOPLEFT", 66, -28)
	local specs = {}
	for _, s in ipairs(ns.Specs()) do table.insert(specs, { s.key, s.name }) end
	frame.specs = Statskontoret.Tabs(frame, specs, function(key) ns.SetSpec(key) end)
	frame.specs:SetPoint("TOPRIGHT", -16, -28)

	frame.heads = {}
	for c, col in ipairs(COLS) do
		frame.heads[c] = Text(frame, "GameFontNormalSmall", "TOPLEFT", 18 + col.x, -TOP + 22 + dy)
	end
	Statskontoret.Rule(frame, 18, 18, -TOP + 6 + dy, 0.25)

	for i = 1, ROWS do
		local row = CreateFrame("Frame", nil, frame)
		row:SetSize(WIDTH - 36, ROW_H)
		row:SetPoint("TOPLEFT", 18, -TOP + dy - (i - 1) * ROW_H)
		Statskontoret.Stripe(row, i)
		row.cells = {}
		for c, col in ipairs(COLS) do
			row.cells[c] = Text(row, "GameFontHighlightSmall", "LEFT", col.x, 0)
			row.cells[c]:SetWidth(col.w)
			if col.item then
				local spot = CreateFrame("Button", nil, row)
				spot:SetPoint("LEFT", col.x, 0)
				spot:SetSize(col.w, ROW_H)
				spot:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
				spot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				spot.side = col.item
				spot:SetScript("OnEnter", Tip)
				spot:SetScript("OnLeave", function() GameTooltip:Hide() end)
				spot:SetScript("OnClick", function(self, button)
					if button == "RightButton" then
						if page == "bis" and row.e then ns.ToggleSkip(row.e.slot) end
					elseif self.id then
						ns.ClickItem(self.id, self)
					end
				end)
				row[col.item] = spot
			end
		end
		rows[i] = row
	end

	frame.sum = Text(frame, "GameFontNormal", "BOTTOMLEFT", 22, 38)
	frame.sum:SetWidth(WIDTH - 44)
	frame.checks = {
		Check("Översikt på skärmen", "En liten lista över det du saknar och var det finns, medan du spelar. I en dungeon visar den bara det som finns där.", 18,
			function() return ns.Char().on end, ns.SetOverlay),
		Check("Ta med hela tier-setet i översikten", "Av: bara de tier-delar som är bäst före raid för din spec.", 200,
			function() return ns.Char().tier end, function(on) ns.Char().tier = on ns.Refresh() end),
	}
	Text(frame, "GameFontDisableSmall", "BOTTOMRIGHT", -20, 16):SetText("Listorna kommer från Method.gg")
	frame:SetScript("OnShow", function() ns.RefreshWindow() end)
end

local function FillBis()
	local list, done, total = ns.List()
	for i, row in ipairs(rows) do
		local e = list[i]
		row.e = e
		row:SetShown(e ~= nil)
		if e then
			local c = row.cells
			local out = e.skipped or (e.optional and not e.done)
			c[1]:SetText(e.done and READY or out and "|cff808080–|r" or e.alt and WAIT or NOT)
			c[2]:SetText(ns.SLOT_NAMES[e.slot])
			c[3]:SetText(ItemText(e.id))
			c[4]:SetText((not e.done and ns.CanMark(e.id) and ns.QUEST_MARK .. " " or "") .. ns.Source(e.id))
			row.left.id, row.right.id = e.id, not e.done and e.alt or nil
			if e.done then
				c[5]:SetText(e.worn and "|cff40ff40på dig|r" or "|cffffff00i väskan eller banken|r")
			elseif e.skipped then
				c[5]:SetText("|cff808080hoppas över|r")
			elseif e.alt then
				c[5]:SetText(string.format("|cffffff00nr %d:|r %s", e.altRank, (ns.Item(e.alt))))
			elseif e.optional then
				c[5]:SetText("|cff808080behövs inte|r")
			else
				c[5]:SetText("|cffff6040saknas|r")
			end
			row:SetAlpha(out and 0.5 or 1)
		end
	end
	frame.sum:SetText(string.format("Du har %d av %d.", done, total))
end

local function FillTier()
	local list, have0, have05, set = ns.Tier()
	for i, row in ipairs(rows) do
		local e = list[i]
		row.e = e
		row:SetShown(e ~= nil)
		row:SetAlpha(1)
		if e then
			local c = row.cells
			c[1]:SetText(e.state == "t05" and READY or e.state == "t0" and WAIT or NOT)
			c[2]:SetText(ns.SLOT_NAMES[e.slot])
			c[3]:SetText(ItemText(e.t0))
			c[4]:SetText(e.state == "t05" and "|cff808080uppgraderad|r" or e.state == "t0" and "|cff40ff40du har den|r" or ns.Source(e.t0))
			-- The quest is what is next once you have the tier 0 piece.
			c[5]:SetText((e.state == "t0" and ns.CanMark(e.t05) and ns.QUEST_MARK or "") .. ItemText(e.t05))
			row.left.id, row.right.id = e.t0, e.t05
		end
	end
	frame.sum:SetText(string.format("%s: %d av 8.  %s: %d av 8.", set.t0Name, have0, set.t05Name, have05))
end

function ns.RefreshWindow()
	if not frame or not frame:IsShown() then return end
	frame.pages:Select(page)
	frame.specs:Select(ns.Spec().key)
	for c, head in ipairs(HEADS[page]) do frame.heads[c]:SetText(head) end
	for _, b in ipairs(frame.checks) do b:SetChecked(b.get() and true or false) end
	if page == "tier" then FillTier() else FillBis() end
end

function ns.WindowShown() return frame and frame:IsShown() end

function ns.ToggleWindow()
	if not frame then
		Build()
		ns.RefreshWindow()
	elseif frame:IsShown() then
		frame:Hide()
	else
		frame:Show()
	end
end
