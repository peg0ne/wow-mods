-- Polisen, the /polisen window, in the style of Skatteverket's panel, with
-- tabs at the top (0.4.1; they were under the window):
--   Efterlysta   reported players, most reports first
--   Händelser    every incident, newest first
--   Segrar       hostile players the guild killed (0.5), newest first
--   Skottpengar  bounties (0.6), the open ones first; withdraw your own here
--   Statistik    graphs of the incidents (0.6), drawn by Graphs.lua
-- Hover a wanted player for their victims. "Glöm" forgets a player on this
-- computer only (the guild keeps its own records).

local _, ns = ...

local ROWS, ROW_H = 16, 18
local WIDTH = 740
-- Column widths per tab: the incidents need room for the killer's name.
local COLS = {
	wanted = { 190, 140, 150, 220 },
	log = { 120, 180, 200, 200 },
	kills = { 120, 200, 220, 160 },
	bounties = { 200, 110, 180, 210 },
}
local HEADERS = {
	wanted = { "Efterlyst", "Klass, nivå", "Anmälningar", "Senast" },
	log = { "När", "Offer", "Gärningsman", "Plats" },
	kills = { "När", "Segrare", "Fälld", "Plats" },
	bounties = { "Efterlyst", "Skottpeng", "Utlyst av", "Läge" },
}

local frame, rows, headers, list = nil, {}, {}, {}
local offset, mode, selected = 0, "wanted", nil

local function Text(parent, template, ...)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetPoint(...)
	fs:SetJustifyH("LEFT")
	return fs
end

local function Button(parent, label, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end

-- What a row is selected by: the suspect's key or the bounty's id.
local function Key(item)
	if mode == "bounties" then return item.id end
	return item.key
end

local function BountyState(b)
	local hits, done = ns.BountyProgress(b)
	local count = string.format("%d av %d", #hits, b.need)
	if done then
		local state = ns.BountyOwed(b) and "|cffff9933Uppfylld, obetald|r, " or b.paid and "|cffffd100Uppfylld, betald|r, " or "|cffffd100Uppfylld|r, "
		return state .. ns.Ago(done)
	end
	if b.withdrawn then return "|cff808080Tillbakadragen|r" end
	if not ns.BountyOpen(b) then return "|cff808080Utgången, " .. count .. "|r" end
	return "|cff40ff40" .. count .. "|r, utlyst " .. ns.Ago(b.time)
end

local function ShowTooltip(row)
	local item = row.item
	if not item or (mode ~= "wanted" and mode ~= "bounties") then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if mode == "bounties" then
		GameTooltip:AddLine(ns.ClassText(item.class, item.name))
		GameTooltip:AddLine(string.format("%s för att fälla %s %d gång%s", ns.GoldText(item.gold), item.name, item.need,
			item.need == 1 and "" or "er"), 1, 1, 1)
		for _, share in ipairs(ns.BountyShares(item)) do
			GameTooltip:AddLine(string.format("%s: %d av %d, %s", share.name, share.kills, item.need, ns.GoldText(share.gold)), 0.3, 1, 0.3)
		end
		GameTooltip:Show()
		return
	end
	GameTooltip:AddLine(ns.ClassText(item.class, item.name))
	local race = item.race and (item.race .. " ") or ""
	GameTooltip:AddLine(string.format("%s%s, nivå %s", race, ns.ClassName(item.class), ns.LevelText(item.level)), 1, 1, 1)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Offer:", 1, 0.5, 0.5)
	for victim, n in pairs(item.victims) do
		GameTooltip:AddLine(n > 1 and string.format("%s (%d gånger)", victim, n) or victim, 1, 1, 1)
	end
	if item.kills then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(string.format("Fälld av gillet %d gång%s", item.kills, item.kills == 1 and "" or "er"), 0.3, 1, 0.3)
	end
	GameTooltip:Show()
end

-- Moves the headings and cells to the tab's column widths.
local function PlaceColumns()
	local x = 24
	for c, fs in ipairs(headers) do
		fs:SetText(HEADERS[mode][c])
		fs:SetPoint("TOPLEFT", x, fs.y)
		x = x + COLS[mode][c]
	end
	for _, row in ipairs(rows) do
		local cx = 4
		for c, fs in ipairs(row.cells) do
			fs:SetPoint("LEFT", cx, 0)
			fs:SetWidth(COLS[mode][c] - 6)
			cx = cx + COLS[mode][c]
		end
	end
end

local function SetMode(newMode)
	mode, offset, selected = newMode, 0, nil
	frame.tabs:Select(mode)
	local graphs = mode == "stats"
	frame.graphs:SetShown(graphs)
	frame.rule:SetShown(not graphs)
	for _, fs in ipairs(headers) do fs:SetShown(not graphs) end
	if not graphs then PlaceColumns() end
	ns.RefreshWindow()
end

local function Build()
	local classic
	frame, classic = Statskontoret.Window("PolisenFrame", "Polisen", WIDTH, 480)
	-- Below the portrait and title bar; buttons in the strip under the inset.
	local dy, left = classic and -12 or 0, classic and 66 or 24

	-- Tabs beside the portrait, where the other windows have their heading.
	frame.tabs = Statskontoret.Tabs(frame, { { "wanted", "Efterlysta" }, { "log", "Händelser" }, { "kills", "Segrar" },
		{ "bounties", "Skottpengar" }, { "stats", "Statistik" } }, SetMode)
	frame.tabs:SetPoint("TOPLEFT", left - 4, -28)

	for c = 1, #HEADERS.wanted do
		headers[c] = Text(frame, "GameFontNormalSmall", "TOPLEFT", 24, -56 + dy)
		headers[c].y = -56 + dy
	end
	frame.rule = Statskontoret.Rule(frame, 20, 20, -68 + dy, 0.2)

	for i = 1, ROWS do
		local row = CreateFrame("Button", nil, frame)
		row:SetSize(WIDTH - 40, ROW_H)
		row:SetPoint("TOPLEFT", 20, -70 + dy - (i - 1) * ROW_H)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		Statskontoret.Stripe(row, i)
		row.cells = {}
		for c = 1, #HEADERS.wanted do
			local fs = Text(row, "GameFontHighlightSmall", "LEFT", 4, 0)
			fs:SetWordWrap(false)
			row.cells[c] = fs
		end
		row:SetScript("OnEnter", ShowTooltip)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row:SetScript("OnClick", function(self)
			if self.item and (mode == "wanted" or mode == "bounties") then
				selected = Key(self.item)
				ns.RefreshWindow()
			end
		end)
		rows[i] = row
	end

	frame.scroll = Statskontoret.ScrollMark(frame)
	frame.scroll:SetPoint("TOPRIGHT", -12, -72 + dy)
	frame.scroll:SetHeight(ROWS * ROW_H - 4)

	frame.graphs = ns.BuildGraphs(frame)
	frame.graphs:SetPoint("TOPLEFT", 24, -58 + dy)

	frame.count = Text(frame, "GameFontDisableSmall", "TOPLEFT", 24, -366 + dy)
	frame.count:SetWidth(WIDTH - 48)

	local act = CreateFrame("Frame", nil, frame)
	act:SetPoint("TOPLEFT", 24, -398 + dy)
	act:SetSize(WIDTH - 48, 24)
	act.label = Text(act, "GameFontHighlightSmall", "LEFT", 0, 0)
	act.label:SetWidth(270)
	act.label:SetWordWrap(false)
	act.forget = Button(act, "Glöm", 70, function()
		if selected then
			ns.Forget(selected)
			selected = nil
		end
	end)
	act.forget:SetPoint("LEFT", act.label, "RIGHT", 8, 0)
	-- A bounty on the selected player: how much gold, and the button.
	act.gold = CreateFrame("EditBox", nil, act, "InputBoxTemplate")
	act.gold:SetSize(50, 20)
	act.gold:SetPoint("LEFT", act.forget, "RIGHT", 18, 0)
	act.gold:SetAutoFocus(false)
	act.gold:SetNumeric(true)
	act.gold:SetMaxLetters(6)
	act.gold:SetScript("OnEscapePressed", act.gold.ClearFocus)
	act.unit = Text(act, "GameFontHighlightSmall", "LEFT", act.gold, "RIGHT", 5, 0)
	act.unit:SetText("guld för")
	act.need = CreateFrame("EditBox", nil, act, "InputBoxTemplate")
	act.need:SetSize(24, 20)
	act.need:SetPoint("LEFT", act.unit, "RIGHT", 12, 0)
	act.need:SetAutoFocus(false)
	act.need:SetNumeric(true)
	act.need:SetMaxLetters(2)
	act.need:SetText("1")
	act.need:SetScript("OnEscapePressed", act.need.ClearFocus)
	act.times = Text(act, "GameFontHighlightSmall", "LEFT", act.need, "RIGHT", 5, 0)
	act.times:SetText("gånger")
	local function Place()
		local s = selected and ns.suspects[selected]
		local gold, need = ns.ParseGold(act.gold:GetText()), ns.ParseNeed(act.need:GetText())
		act.gold:ClearFocus()
		act.need:ClearFocus()
		if not s then return end
		if not gold then ns.Print("skriv hur mycket guld skottpengen är på (högst 100000).") return end
		if not need then ns.Print("spelaren kan behöva fällas 1 till 20 gånger.") return end
		act.gold:SetText("")
		act.need:SetText("1")
		ns.PlaceBounty({ name = s.name, guid = s.guid, class = s.class }, gold, need)
	end
	act.gold:SetScript("OnEnterPressed", Place)
	act.need:SetScript("OnEnterPressed", Place)
	act.place = Button(act, "Utlys skottpeng", 130, Place)
	act.place:SetPoint("RIGHT", 0, 0)
	-- For your own bounty: withdraw it while open, mark it paid once fulfilled.
	act.withdraw = Button(act, "Dra tillbaka", 130, function()
		local b = selected and ns.db.bounties[selected]
		if not b then return end
		if ns.BountyOpen(b) then ns.WithdrawBounty(selected) else ns.MarkBountyPaid(selected) end
	end)
	act.withdraw:SetPoint("RIGHT", 0, 0)
	frame.act = act

	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta)
		offset = math.max(0, math.min(offset - delta, #list - ROWS))
		ns.RefreshWindow()
	end)
	frame:Hide()
end

function ns.RefreshWindow()
	if not frame or not frame:IsShown() then return end
	if mode == "stats" then
		list = {}
		for _, row in ipairs(rows) do row.item = nil row:Hide() end
		frame.act:Hide()
		frame.scroll:Hide()
		frame.count:SetText(ns.UpdateGraphs())
		return
	end
	list = mode == "wanted" and ns.Wanted() or mode == "kills" and ns.Kills()
		or mode == "bounties" and ns.Bounties() or ns.Incidents()
	local found = false
	for _, item in ipairs(list) do
		if selected and Key(item) == selected then found = true end
	end
	if not found then selected = nil end
	offset = math.max(0, math.min(offset, #list - ROWS))
	for i, row in ipairs(rows) do
		local item = list[i + offset]
		row.item = item
		if item then
			local c = row.cells
			if mode == "wanted" then
				c[1]:SetText(ns.ClassText(item.class, item.name))
				c[2]:SetText(string.format("%s, %s", ns.ClassName(item.class), ns.LevelText(item.level)))
				c[3]:SetText(item.count .. (ns.Danger(item.count) > 1 and ("  " .. ns.DangerText(item.count)) or ""))
				c[4]:SetText(string.format("%s, %s", item.last.victim, ns.Ago(item.last.time)))
			elseif mode == "kills" then
				c[1]:SetText(ns.Ago(item.time))
				local who = item.killer
				if item.helpers and #item.helpers > 0 then who = who .. " med " .. table.concat(item.helpers, ", ") end
				c[2]:SetText(who)
				c[3]:SetText(ns.ClassText(item.class, item.victim) .. (item.wanted and " |cffff4040(efterlyst)|r" or ""))
				c[4]:SetText(item.zone)
			elseif mode == "bounties" then
				c[1]:SetText(ns.ClassText(item.class, item.name))
				c[2]:SetText(ns.GoldText(item.gold))
				c[3]:SetText(ns.BountyIsMine(item) and item.by .. " (du)" or item.by)
				c[4]:SetText(BountyState(item))
			else
				c[1]:SetText(ns.Ago(item.time))
				c[2]:SetText(item.victim)
				c[3]:SetText(ns.ClassText(item.class, item.suspect))
				c[4]:SetText(item.zone)
			end
			if selected and Key(item) == selected then row:LockHighlight() else row:UnlockHighlight() end
			row:Show()
		else
			row:Hide()
		end
	end
	for _, row in ipairs(rows) do
		if row:IsShown() and GameTooltip:IsOwned(row) then ShowTooltip(row) end
	end

	local act = frame.act
	for _, part in ipairs({ act.forget, act.gold, act.unit, act.need, act.times, act.place }) do part:SetShown(mode == "wanted") end
	act.withdraw:SetShown(mode == "bounties")
	if mode == "bounties" then
		local b = selected and ns.db.bounties[selected]
		local owed = b and ns.BountyOwed(b)
		local can = owed or (b and ns.BountyOpen(b) and ns.BountyIsMine(b))
		act:Show()
		act.label:SetText(can and ("Vald: " .. b.name) or "Välj en egen för att dra tillbaka eller betala.")
		act.withdraw:SetText(owed and "Markera betald" or "Dra tillbaka")
		if can then act.withdraw:Enable() else act.withdraw:Disable() end
	elseif mode == "wanted" then
		act:Show()
		act.label:SetText(selected and ("Valt: " .. (ns.suspects[selected] and ns.suspects[selected].name or ""))
			or "Klicka på en efterlyst för att välja.")
		if selected then act.forget:Enable() act.place:Enable() else act.forget:Disable() act.place:Disable() end
	else
		act:Hide()
	end

	frame.scroll:Update(offset, ROWS, #list)
	if #list == 0 and mode == "kills" then
		frame.count:SetText("Inga segrar än. När någon i gillet med Polisen 0.5 fäller en fientlig spelare hamnar den här.")
	elseif #list == 0 and mode == "bounties" then
		frame.count:SetText("Inga skottpengar än. Utlys en under Efterlysta, eller med /polisen skottpeng 50 x3 och en fientlig spelare som mål.")
	elseif #list == 0 then
		frame.count:SetText("Inga anmälningar. När en fientlig spelare dödar någon i gillet som har Rättsmedicinalverket hamnar den här.")
	else
		local what = mode == "wanted" and "Fientliga spelare som dödat medlemmar de senaste 30 dagarna, flest anmälningar först."
			or mode == "kills" and "Fientliga spelare som gillet fällt de senaste 30 dagarna, nyast först."
			or mode == "bounties" and "Betalas av den som utlyst den, delat efter vilka som fällt spelaren. Gäller i 30 dagar."
			or "Varje gång en fientlig spelare dödat en medlem, nyast först."
		local range = #list > ROWS and string.format("  Visar %d-%d av %d.", offset + 1, math.min(offset + ROWS, #list), #list) or ""
		frame.count:SetText(what .. range)
	end
end

function ns.ToggleWindow()
	if not frame then Build() end
	if frame:IsShown() then frame:Hide() return end
	frame:Show()
	SetMode(mode)
end
