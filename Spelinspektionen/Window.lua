-- Spelinspektionen's window: every Darkmoon Faire turn-in with its price
-- per ticket, cheapest first. Hover a row for where the price comes from;
-- right-click it for an Auctionator shopping list of what you still need.

local _, ns = ...

local ROW_H = 18
local WIDTH = 700
local COLS = {
	{ label = "Inlämning", width = 240 },
	{ label = "Hos", width = 100 },
	{ label = "Biljetter", width = 70 },
	{ label = "Per biljett", width = 90 },
	{ label = "Hela satsen", width = 90 },
	{ label = "Har", width = 60 },
}
local GROUP = { smith = "Smide", eng = "Ingenjör", leather = "Läder", drops = "Byten" }
local GROUP_COLOR = { smith = "c0c0c0", eng = "ffc040", leather = "c08040", drops = "80c080" }
local GUESS = "|cff808080*|r"

local frame, rows = nil, {}

local function Text(parent, template, ...)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetPoint(...)
	fs:SetJustifyH("LEFT")
	return fs
end

local function Price(copper, how)
	if not copper then return "|cff808080?|r" end
	local text = ns.Money(copper)
	if how == "tillverka" then text = text .. " |cff80c0ffT|r" end
	return text
end

local function ShowTooltip(row)
	local f = row.f
	if not f then return end
	local t = f.t
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(string.format("%d x %s", f.count, (ns.ItemName(t.item))))
	GameTooltip:AddLine(ns.NPC[t.group] .. ", nivå " .. t.tier, 0.8, 0.8, 0.8)
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Auktionshuset, styck", f.ah and ns.Money(f.ah) or "|cff808080inget pris|r", 1, 0.82, 0, 1, 1, 1)
	if f.parts then
		local qty = f.qty and f.qty ~= 1 and string.format(" (%g st per tillverkning)", f.qty) or ""
		GameTooltip:AddDoubleLine("Tillverka, styck" .. qty, f.craft and ns.Money(f.craft) or "|cff808080pris saknas|r", 1, 0.82, 0, 1, 1, 1)
		for _, p in ipairs(f.parts) do
			local right = p.each and (ns.Money(p.each * p.n) .. (p.kind == "handlare" and " |cff80c0ffhandlare|r" or " |cffffc040AH|r"))
				or "|cff808080pris okänt|r"
			GameTooltip:AddDoubleLine("   " .. p.n .. " x " .. (ns.ItemName(p.item)), right, 0.9, 0.9, 0.9, 1, 1, 1)
		end
		if f.who then GameTooltip:AddLine("   Receptet: " .. f.who, 0.5, 0.5, 0.5) end
	elseif t.group ~= "drops" then
		GameTooltip:AddLine("Ingen av dina karaktärer har receptet sparat i Konsumentverket.", 0.6, 0.6, 0.6, true)
	else
		GameTooltip:AddLine("Faller från djur; går också att samla själv.", 0.6, 0.6, 0.6, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Hela satsen", f.set and ns.Money(f.set) or "|cff808080okänd|r", 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("I väskorna", f.have .. " / " .. f.count, 1, 0.82, 0, 1, 1, 1)
	if f.toBuy and f.have > 0 then
		GameTooltip:AddDoubleLine("Kvar att köpa", ns.Money(f.toBuy), 1, 0.82, 0, 1, 1, 1)
	end
	if t.tier == 5 then
		GameTooltip:AddLine("Nivå 5 kan lämnas in hur många gånger som helst (\"More ...\").", 0.6, 0.6, 0.6, true)
	else
		GameTooltip:AddLine("Nivå 1-4 slutar erbjudas när ditt rykte hos Darkmoon Faire nått en viss nivå.", 0.6, 0.6, 0.6, true)
	end
	if f.countGuessed or f.ticketsGuessed then
		GameTooltip:AddLine("* Antal från guider; rättas när du ser uppdraget i spelet.", 0.6, 0.6, 0.6, true)
	end
	GameTooltip:AddLine("Högerklicka för en inköpslista i Auctionator.", 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function Build()
	local portrait
	frame, portrait = Statskontoret.Window("SpelinspektionenFrame", "Spelinspektionen: Darkmoon Faire", WIDTH, 90 + #ns.TURNINS * ROW_H + 60)
	local dy = portrait and -12 or 0

	local x = 24
	for _, col in ipairs(COLS) do
		Text(frame, "GameFontNormalSmall", "TOPLEFT", x, -46 + dy):SetText(col.label)
		x = x + col.width
	end
	Statskontoret.Rule(frame, 20, 20, -58 + dy, 0.2)

	for i = 1, #ns.TURNINS do
		local row = CreateFrame("Button", nil, frame)
		row:SetSize(WIDTH - 40, ROW_H)
		row:SetPoint("TOPLEFT", 20, -60 + dy - (i - 1) * ROW_H)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		Statskontoret.Stripe(row, i)
		row.cells = {}
		local cx = 4
		for c, col in ipairs(COLS) do
			local fs = Text(row, "GameFontHighlightSmall", "LEFT", cx, 0)
			fs:SetWidth(col.width - 6)
			fs:SetWordWrap(false)
			row.cells[c] = fs
			cx = cx + col.width
		end
		row:SetScript("OnEnter", ShowTooltip)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, mouse)
			if mouse == "RightButton" and self.f then ns.Shop(self.f.t) end
		end)
		rows[i] = row
	end

	frame.foot = Text(frame, "GameFontDisableSmall", "TOPLEFT", 24, -66 + dy - #ns.TURNINS * ROW_H)
	frame.foot:SetWidth(WIDTH - 48)
	frame.foot:SetText("Billigast per biljett först. Priser från Auctionators senaste skanning; |cff80c0ffT|r = billigare att tillverka "
		.. "(recept sparade i Konsumentverket). * = antal från guider tills du sett uppdraget. Högerklicka för en inköpslista.")
	frame:SetScript("OnShow", function() ns.RefreshWindow() end)
end

function ns.RefreshWindow()
	if not frame or not frame:IsShown() then return end
	local list = {}
	for _, t in ipairs(ns.TURNINS) do table.insert(list, ns.Figures(t)) end
	table.sort(list, function(a, b)
		if (a.perTicket ~= nil) ~= (b.perTicket ~= nil) then return a.perTicket ~= nil end
		if a.perTicket and a.perTicket ~= b.perTicket then return a.perTicket < b.perTicket end
		if a.t.group ~= b.t.group then return a.t.group < b.t.group end
		return a.t.tier < b.t.tier
	end)
	for i, row in ipairs(rows) do
		local f = list[i]
		row.f = f
		local t = f.t
		local c = row.cells
		c[1]:SetText(string.format("%d x %s%s", f.count, (ns.ItemName(t.item)), f.countGuessed and GUESS or ""))
		c[2]:SetText(string.format("|cff%s%s %d|r", GROUP_COLOR[t.group], GROUP[t.group], t.tier))
		c[3]:SetText(f.tickets .. (f.ticketsGuessed and GUESS or ""))
		c[4]:SetText(Price(f.perTicket, f.how))
		c[5]:SetText(Price(f.set, f.how))
		local color = f.have >= f.count and "40ff40" or (f.have > 0 and "ffff00" or "808080")
		c[6]:SetText(string.format("|cff%s%d/%d|r", color, f.have, f.count))
		if GameTooltip:IsOwned(row) then ShowTooltip(row) end
	end
end

function ns.ToggleWindow()
	if not frame then Build() end
	if frame:IsShown() then frame:Hide() else frame:Show() end
end
