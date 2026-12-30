-- The overview on the screen while you play (/fmv på; off by default). Out
-- in the world: every place with something you miss, most first, with the
-- items as icons. In a dungeon or raid: only what is found there, by name
-- and boss. A yellow ! is a quest reward: click it for a marker where the
-- quest starts (Marker.lua). Drag the heading to move it; click it for the whole list.

local _, ns = ...

local WIDTH, LINE_H, ICON = 250, 19, 16
local MAX_LINES, MAX_ICONS = 14, 7

local frame, lines = nil, {}

local function Text(parent, template, ...)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetPoint(...)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function Tip(b)
	local w = b.w
	if not w then return end
	local tips = { ns.SLOT_NAMES[w.slot] .. (w.tier and ", för tier-setet" or ", bäst före raid") }
	if w.forId then table.insert(tips, "Byts mot " .. ns.Item(w.forId) .. " i tier 0.5-kedjan.") end
	ns.ShowItemTip(b, w.id, tips)
end

local function ItemButton(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetScript("OnEnter", Tip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function(self) if self.w then ns.ClickItem(self.w.id, self) end end)
	return b
end

local function Line(i)
	if lines[i] then return lines[i] end
	local line = ItemButton(frame)
	line:SetSize(WIDTH - 12, LINE_H)
	line:SetPoint("TOPLEFT", 6, -24 - (i - 1) * LINE_H)
	line.text = Text(line, "GameFontHighlightSmall", "LEFT", 0, 0)
	line.icons = {}
	for k = 1, MAX_ICONS do
		local b = ItemButton(line)
		b:SetSize(ICON, ICON)
		b:SetPoint("LEFT", 116 + (k - 1) * (ICON + 1), 0)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
		b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		-- A quest to take for it: click for a marker where it starts.
		b.quest = b:CreateTexture(nil, "OVERLAY")
		b.quest:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
		b.quest:SetSize(12, 12)
		b.quest:SetPoint("BOTTOMRIGHT", 3, -2)
		line.icons[k] = b
	end
	lines[i] = line
	return line
end

local function Build()
	frame = CreateFrame("Frame", "FMVOverlay", UIParent)
	frame:SetSize(WIDTH, 60)
	frame:SetFrameStrata("LOW")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	local p = ns.Char().pos
	if p then
		frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		frame:SetPoint("LEFT", UIParent, "LEFT", 20, 60)
	end
	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.45)

	local head = CreateFrame("Button", nil, frame)
	head:SetPoint("TOPLEFT")
	head:SetPoint("TOPRIGHT")
	head:SetHeight(22)
	head:RegisterForDrag("LeftButton")
	head:SetScript("OnDragStart", function() frame:StartMoving() end)
	head:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		local point, _, rel, x, y = frame:GetPoint(1)
		ns.Char().pos = { point, rel, x, y }
	end)
	head:SetScript("OnClick", function() ns.ToggleWindow() end)
	head:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Försvarets materielverk")
		GameTooltip:AddLine("Klicka för hela listan, dra för att flytta. /fmv av döljer översikten.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	head:SetScript("OnLeave", function() GameTooltip:Hide() end)
	frame.head = Text(head, "GameFontNormalSmall", "LEFT", 6, 0)
	Statskontoret.Rule(frame, 6, 6, -22, 0.25)
end

function ns.RefreshOverlay()
	if not frame or not frame:IsShown() then return end
	local _, done, total = ns.List()
	local _, have0, have05 = ns.Tier()
	local head = string.format("Pre-raid %d/%d", done, total)
	if ns.Char().tier then head = head .. string.format("  |cffc0c0c0T0 %d/8  T0.5 %d/8|r", have0, have05) end
	frame.head:SetText(head)

	local n = 0
	local function Show(text, w, items)
		n = n + 1
		local line = Line(n)
		line.text:SetText(text)
		line.text:SetWidth(items and 112 or WIDTH - 12)
		line.w = w
		line:EnableMouse(w ~= nil)
		for k, b in ipairs(line.icons) do
			local item = items and items[k]
			b.w = item
			b:SetShown(item ~= nil)
			if item then
				local _, _, _, icon = ns.Item(item.id)
				b.icon:SetTexture(icon)
				b.quest:SetShown(ns.CanMark(item.id))
				b:SetAlpha(item.tier and 0.6 or 1)   -- only for the set: fainter
			end
		end
		line:Show()
	end

	local wanted = ns.Wanted()
	local instance = ns.Instance()
	if instance then
		local found = ns.FoundIn(wanted, instance)
		for _, w in ipairs(found) do
			if n == MAX_LINES then break end
			local name, _, color, icon = ns.Item(w.id)
			-- The boss, without the dungeon you are standing in.
			local boss = (ns.items[w.id] and ns.items[w.id][2] or ""):gsub("%s*%(.*$", "")
			Show(string.format("|T%s:14:14:0:0:64:64:5:59:5:59|t %s%s%s|r  |cffb0b0b0%s|r", icon,
				ns.CanMark(w.id) and ns.QUEST_MARK or "", color, name, boss), w)
		end
		if #found == 0 then Show("|cff808080Du saknar inget härifrån.|r") end
	elseif #wanted == 0 then
		Show("|cff40ff40Allt är på plats.|r")
	else
		for _, g in ipairs(ns.ByPlace(wanted)) do
			if n == MAX_LINES then break end
			-- More than fit as icons go on a line of their own.
			for first = 1, #g.items, MAX_ICONS do
				if n == MAX_LINES then break end
				local part = {}
				for k = first, math.min(#g.items, first + MAX_ICONS - 1) do table.insert(part, g.items[k]) end
				Show(first == 1 and g.name or "", nil, part)
			end
		end
	end
	for i = n + 1, #lines do lines[i]:Hide() end
	frame:SetHeight(24 + n * LINE_H + 5)
end

function ns.AnyShown()
	return (frame and frame:IsShown()) or ns.WindowShown() or false
end

-- Shows or hides it as set; built the first time it is wanted.
function ns.UpdateOverlay()
	local on = ns.Char().on and true or false
	if on and not frame then Build() end
	if frame then frame:SetShown(on) end
	if on then ns.RefreshOverlay() end
end
