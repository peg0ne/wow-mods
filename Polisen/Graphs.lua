-- Polisen, the Statistik tab (0.6): the incidents of the last 30 days as
-- graphs, drawn with plain textures.
--   Dödsfall per dag     a column for each day
--   Tid på dygnet        a column for each hour (this computer's clock)
--   Farligaste platserna and Mest utsatta   the six highest, as bars
-- Every graph counts the same incidents. Hover a column or bar for numbers.

local _, ns = ...

local DAYS, HOURS, BARS = 30, 24, 6
local WIDTH = 692
local GUTTER = 24          -- room for the numbers left of the columns
local DAY_SLOT, DAY_H = 22, 90
local HOUR_SLOT, HOUR_H = 8, 116
local ROW2 = -140          -- top of the lower three graphs
local BAR_NAME, BAR_MAX, BAR_ROW = 112, 70, 20

local WEEKDAYS = { "söndag", "måndag", "tisdag", "onsdag", "torsdag", "fredag", "lördag" }

local graphs

local function Fill(parent, layer, r, g, b, a)
	local tex = parent:CreateTexture(nil, layer)
	if tex.SetColorTexture then tex:SetColorTexture(r, g, b, a) else tex:SetTexture(r, g, b, a) end
	return tex
end

-- One color for all the graphs: they all show the same thing, deaths.
local function Mark(parent)
	return Fill(parent, "ARTWORK", 0.9, 0.4, 0.4, 1)
end

local function Label(parent, template, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function Deaths(n)
	return n == 1 and "1 dödsfall" or n .. " dödsfall"
end

local function Hover(f)
	f:EnableMouse(true)
	local glow = Fill(f, "BACKGROUND", 1, 1, 1, 0.08)
	glow:SetAllPoints()
	glow:Hide()
	f:SetScript("OnEnter", function(self)
		if not self.tip then return end
		glow:Show()
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.tip[1])
		for i = 2, #self.tip do GameTooltip:AddLine(self.tip[i], 1, 1, 1) end
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function()
		glow:Hide()
		GameTooltip:Hide()
	end)
end

-- The top of the scale: the first even, round number at or above n.
local function Top(n)
	local unit = 1
	while true do
		for _, step in ipairs({ 2, 4, 6, 10 }) do
			if n <= step * unit then return step * unit end
		end
		unit = unit * 10
	end
end

-- A column graph at x, y: chart:Update(values) with one number per column.
local function Columns(parent, title, x, y, count, slot, height)
	local chart = CreateFrame("Frame", nil, parent)
	chart:SetSize(GUTTER + count * slot, height + 32)
	chart:SetPoint("TOPLEFT", x, y)
	local head = Label(chart, "GameFontNormalSmall")
	head:SetPoint("TOPLEFT", 0, 0)
	head:SetText(title)
	local base = -18 - height   -- y of the zero line

	-- Lines at 0, half and the top of the scale, with their numbers.
	chart.ticks = {}
	for i = 0, 2 do
		local line = Fill(chart, "BORDER", 1, 1, 1, i == 0 and 0.3 or 0.1)
		line:SetSize(count * slot, 1)
		line:SetPoint("TOPLEFT", GUTTER, base + height * i / 2)
		local fs = Label(chart, "GameFontDisableSmall", "RIGHT")
		fs:SetWidth(GUTTER - 5)
		fs:SetPoint("TOPLEFT", 0, base + height * i / 2 + 5)
		chart.ticks[i] = fs
	end

	chart.columns = {}
	for i = 1, count do
		local c = CreateFrame("Frame", nil, chart)
		c:SetSize(slot, height)
		c:SetPoint("TOPLEFT", GUTTER + (i - 1) * slot, base + height)
		c.mark = Mark(c)
		c.mark:SetWidth(slot - (slot > 12 and 8 or 2))
		c.mark:SetPoint("BOTTOM", 0, 0)
		Hover(c)
		c.under = Label(chart, "GameFontDisableSmall", "CENTER")
		c.under:SetPoint("TOP", c, "BOTTOM", 0, -4)
		chart.columns[i] = c
	end
	-- Only the highest column has its number written out.
	chart.peak = Label(chart, "GameFontHighlightSmall", "CENTER")

	function chart:Update(values)
		local most, at = 0, nil
		for i = 1, count do
			if values[i] > most then most, at = values[i], i end
		end
		local top = Top(most)
		for i = 0, 2 do self.ticks[i]:SetText(top * i / 2) end
		for i, c in ipairs(self.columns) do
			c.mark:SetShown(values[i] > 0)
			c.mark:SetHeight(math.max(1, height * values[i] / top))
		end
		self.peak:SetShown(at ~= nil)
		if at then
			self.peak:ClearAllPoints()
			self.peak:SetPoint("BOTTOM", self.columns[at].mark, "TOP", 0, 2)
			self.peak:SetText(most)
		end
		return most, at
	end
	return chart
end

-- The highest few of a { name = number } table as bars.
local function Bars(parent, title, x, y)
	local chart = CreateFrame("Frame", nil, parent)
	chart:SetSize(BAR_NAME + BAR_MAX + 30, 18 + BARS * BAR_ROW)
	chart:SetPoint("TOPLEFT", x, y)
	local head = Label(chart, "GameFontNormalSmall")
	head:SetPoint("TOPLEFT", 0, 0)
	head:SetText(title)
	chart.rows = {}
	for i = 1, BARS do
		local row = CreateFrame("Frame", nil, chart)
		row:SetSize(BAR_NAME + BAR_MAX + 30, BAR_ROW)
		row:SetPoint("TOPLEFT", 0, -16 - (i - 1) * BAR_ROW)
		row.name = Label(row, "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", 0, 0)
		row.name:SetWidth(BAR_NAME - 6)
		row.mark = Mark(row)
		row.mark:SetHeight(10)
		row.mark:SetPoint("LEFT", BAR_NAME, 0)
		row.number = Label(row, "GameFontHighlightSmall")
		row.number:SetPoint("LEFT", row.mark, "RIGHT", 5, 0)
		Hover(row)
		chart.rows[i] = row
	end

	function chart:Update(counts, total)
		local list = {}
		for name, n in pairs(counts) do table.insert(list, { name = name, n = n }) end
		table.sort(list, function(a, b)
			if a.n ~= b.n then return a.n > b.n end
			return a.name < b.name
		end)
		for i, row in ipairs(self.rows) do
			local item = list[i]
			row:SetShown(item ~= nil)
			if item then
				row.name:SetText(item.name)
				row.mark:SetWidth(math.max(1, BAR_MAX * item.n / list[1].n))
				row.number:SetText(item.n)
				row.tip = { item.name, string.format("%s, %d %% av alla", Deaths(item.n), math.floor(100 * item.n / total + 0.5)) }
			end
		end
	end
	return chart
end

function ns.BuildGraphs(parent)
	graphs = CreateFrame("Frame", nil, parent)
	graphs:SetSize(WIDTH, 300)
	graphs.days = Columns(graphs, "Dödsfall per dag", 0, 0, DAYS, DAY_SLOT, DAY_H)
	graphs.hours = Columns(graphs, "Tid på dygnet", 0, ROW2, HOURS, HOUR_SLOT, HOUR_H)
	graphs.zones = Bars(graphs, "Farligaste platserna", 248, ROW2)
	graphs.victims = Bars(graphs, "Mest utsatta", 480, ROW2)
	for i, c in ipairs(graphs.hours.columns) do
		if (i - 1) % 6 == 0 then c.under:SetText(string.format("%02d", i - 1)) end
	end
	graphs:Hide()
	return graphs
end

-- Counts the incidents again and draws them. Returns the line under the graphs.
function ns.UpdateGraphs()
	-- When each of the days started; time() accepts day 0 and below.
	local today, starts = date("*t"), {}
	for i = 1, DAYS do
		starts[i] = time({ year = today.year, month = today.month, day = today.day - DAYS + i, hour = 0 })
	end
	local days, hours, zones, victims, killers = {}, {}, {}, {}, {}
	for i = 1, DAYS do days[i] = 0 end
	for i = 1, HOURS do hours[i] = 0 end
	local total, killerCount = 0, 0
	for _, inc in ipairs(ns.Incidents()) do
		if inc.time >= starts[1] then
			total = total + 1
			local day = DAYS
			while inc.time < starts[day] do day = day - 1 end
			days[day] = days[day] + 1
			local hour = date("*t", inc.time).hour + 1
			hours[hour] = hours[hour] + 1
			local zone = inc.zone and inc.zone ~= "" and inc.zone or "Okänd plats"
			zones[zone] = (zones[zone] or 0) + 1
			victims[inc.victim] = (victims[inc.victim] or 0) + 1
			local key = inc.guid or inc.suspect
			if not killers[key] then killers[key], killerCount = true, killerCount + 1 end
		end
	end

	local function DayText(i)
		local d = date("*t", starts[i])
		return d.day .. "/" .. d.month, WEEKDAYS[d.wday]
	end
	local most, worst = graphs.days:Update(days)
	for i, c in ipairs(graphs.days.columns) do
		local day, weekday = DayText(i)
		c.tip = { weekday .. " " .. day, Deaths(days[i]) }
		c.under:SetText(i == DAYS and "i dag" or (DAYS - i) % 5 == 0 and day or "")
	end
	graphs.hours:Update(hours)
	for i, c in ipairs(graphs.hours.columns) do
		c.tip = { string.format("kl. %02d-%02d", i - 1, i % 24), Deaths(hours[i]) }
	end
	graphs.zones:Update(zones, total)
	graphs.victims:Update(victims, total)

	if total == 0 then return "Inga anmälningar de senaste 30 dagarna, så det finns inget att rita." end
	return string.format("De senaste 30 dagarna: %s, %d gärningsm%s. Värsta dagen var %s med %d.",
		Deaths(total), killerCount, killerCount == 1 and "an" or "än", (DayText(worst)), most)
end
