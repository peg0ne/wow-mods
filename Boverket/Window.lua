-- Boverket's planner: the three talent trees side by side and, to the
-- right, the plan as a list by level. Left-click a talent to add a point at
-- the end of the plan, right-click to take its last point away (or
-- right-click a row in the list for that very point). Points you have
-- learned are ticked in the list; the next one glows. The spec button
-- switches between the two specs' plans; the one not active is only
-- planned (nothing ticked, nothing to learn) until you switch to it.

local _, ns = ...

local BTN = 34          -- talent button size
local STEP_X, STEP_Y = 44, 46
local TREE_GAP = 10
local LIST_W = 236
local ROW_H = 15
local TOP = 66          -- below the title bar and the tree names

local frame
local buttons = {}      -- [node] = button
local trees = {}        -- [t] = the tree's frame
local lines = {}        -- { tex, t, req, i }
local rows = {}
local offset = 0
local status
local clearArmed

local function Color(tex, r, g, b, a)
	if tex.SetColorTexture then tex:SetColorTexture(r, g, b, a or 1) else tex:SetTexture(r, g, b, a or 1) end
end

local function Text(parent, template, ...)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetPoint(...)
	fs:SetJustifyH("LEFT")
	return fs
end

local function Say(text, bad)
	if not status then return end
	status:SetText(text or "")
	if bad then status:SetTextColor(1, 0.4, 0.3) else status:SetTextColor(0.8, 0.8, 0.8) end
end
ns.Say = Say

local function Level(k) return ns.FIRST_LEVEL + k - 1 end

---------------------------------------------------------------------------
-- Talent buttons.

local function ShowTalentTip(b)
	local tal = b.tal
	GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
	local shown = GameTooltip.SetSpellByID and tal.spellID and pcall(GameTooltip.SetSpellByID, GameTooltip, tal.spellID)
	if not shown then GameTooltip:AddLine(tal.name) end
	GameTooltip:AddLine(string.format("%s, rad %d, högst %d", ns.tabs[tal.t].name, tal.tier, tal.max), 0.6, 0.6, 0.6)
	local levels = {}
	for k, p in ipairs(ns.Plan()) do
		if p.node == tal.node then table.insert(levels, Level(k)) end
	end
	GameTooltip:AddLine(" ")
	if #levels > 0 then
		GameTooltip:AddLine(string.format("Planerat: %d/%d, på nivå %s", #levels, tal.max, table.concat(levels, ", ")), 0.3, 1, 0.3, true)
	else
		GameTooltip:AddLine("Inte planerad.", 0.6, 0.6, 0.6)
	end
	GameTooltip:AddLine("Vänsterklick: ett poäng till. Högerklick: ta bort det sista.", 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function MakeButton(parent, tal)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(BTN, BTN)
	b:SetPoint("TOPLEFT", 8 + (tal.column - 1) * STEP_X, -8 - (tal.tier - 1) * STEP_Y)
	b.tal = tal
	b.edge = b:CreateTexture(nil, "BACKGROUND")
	b.edge:SetPoint("TOPLEFT", -2, 2)
	b.edge:SetPoint("BOTTOMRIGHT", 2, -2)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	b.icon:SetTexture(tal.icon)
	b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b.glow = b:CreateTexture(nil, "OVERLAY")
	b.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	b.glow:SetBlendMode("ADD")
	b.glow:SetPoint("TOPLEFT", -4, 4)
	b.glow:SetPoint("BOTTOMRIGHT", 4, -4)
	b.glow:SetVertexColor(0.3, 1, 0.3)
	b.glow:Hide()
	b.rankBg = b:CreateTexture(nil, "OVERLAY")
	Color(b.rankBg, 0, 0, 0, 0.75)
	b.rankBg:SetPoint("BOTTOMRIGHT", 4, -4)
	b.rankBg:SetSize(26, 12)
	b.rank = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.rank:SetPoint("CENTER", b.rankBg, "CENTER", 0, 0)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(self, mouse)
		local why
		if mouse == "RightButton" then
			why = ns.Remove(self.tal.node)
		else
			why = ns.Add(self.tal.node)
		end
		if why then Say(why, true) else Say("") end
		if GameTooltip:IsOwned(self) then ShowTalentTip(self) end
	end)
	b:SetScript("OnEnter", ShowTalentTip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

-- An axis-aligned line between two points of a tree, as a thin texture.
local function Segment(parent, x1, y1, x2, y2)
	local tex = parent:CreateTexture(nil, "BORDER")
	local left, right = math.min(x1, x2), math.max(x1, x2)
	local top, bottom = math.max(y1, y2), math.min(y1, y2)
	tex:SetPoint("TOPLEFT", left - 1, top + 1)
	tex:SetSize(right - left + 3, top - bottom + 3)
	return tex
end

-- The prerequisite's line: across along its row, then down to the talent.
local function Arrow(parent, req, tal)
	local rx = 8 + (req.column - 1) * STEP_X + BTN / 2
	local ry = -8 - (req.tier - 1) * STEP_Y - BTN / 2
	local tx = 8 + (tal.column - 1) * STEP_X + BTN / 2
	local ty = -8 - (tal.tier - 1) * STEP_Y
	if req.tier == tal.tier then ty = ry end
	if rx ~= tx then table.insert(lines, { tex = Segment(parent, rx, ry, tx, ry), req = req.node }) end
	if ry ~= ty then table.insert(lines, { tex = Segment(parent, tx, ry, tx, ty), req = req.node }) end
end

---------------------------------------------------------------------------
-- The list.

local function ShowRowTip(row)
	local p = ns.Plan()[row.k]
	if not p then return end
	local b = buttons[p.node]
	if b then b:LockHighlight() end
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	GameTooltip:AddLine(string.format("Nivå %d: %s", Level(row.k), p.n or "?"))
	GameTooltip:AddLine("Högerklick: ta bort just det här poänget.", 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function HideRowTip(row)
	local p = ns.Plan()[row.k]
	local b = p and buttons[p.node]
	if b then b:UnlockHighlight() end
	GameTooltip:Hide()
end

---------------------------------------------------------------------------

local function Build()
	local tabs = ns.tabs
	local treeH = ns.tiers * STEP_Y + 8
	local treeX = {}
	local x = 20
	for t, tab in ipairs(tabs) do
		treeX[t] = x
		tab.width = tab.cols * STEP_X + 6
		x = x + tab.width + TREE_GAP
	end
	local lx = x
	local width = lx + LIST_W + 10
	local height = TOP + treeH + 70
	local portrait
	frame, portrait = Statskontoret.Window("BoverketFrame", "Boverket: talangplan", width, height)
	local dy = portrait and -12 or 0

	for t, tab in ipairs(tabs) do
		local tree = CreateFrame("Frame", nil, frame)
		tree:SetSize(tab.width, treeH)
		tree:SetPoint("TOPLEFT", treeX[t], -TOP + dy)
		local bg = tree:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		Color(bg, 0, 0, 0, 0.4)
		local head = Text(frame, "GameFontNormal", "BOTTOMLEFT", tree, "TOPLEFT", 2, 16)
		head:SetText(tab.name)
		tree.count = Text(frame, "GameFontHighlightSmall", "BOTTOMLEFT", tree, "TOPLEFT", 2, 3)
		trees[t] = tree
		for node, tal in pairs(tab.talents) do
			buttons[node] = MakeButton(tree, tal)
			for _, r in ipairs(tal.reqs) do
				local req = tab.talents[r.node]
				if req then Arrow(tree, req, tal) end
			end
		end
	end

	-- The list.
	local listH = treeH
	local list = CreateFrame("Frame", nil, frame)
	list:SetSize(LIST_W - 8, listH)
	list:SetPoint("TOPLEFT", lx, -TOP + dy)
	local listBg = list:CreateTexture(nil, "BACKGROUND")
	listBg:SetAllPoints()
	Color(listBg, 0, 0, 0, 0.3)
	frame.listHead = Text(frame, "GameFontNormal", "BOTTOMLEFT", list, "TOPLEFT", 2, 16)
	frame.listHead:SetText("Ordning")
	frame.total = Text(frame, "GameFontHighlightSmall", "BOTTOMLEFT", list, "TOPLEFT", 2, 3)
	local shown = math.floor((listH - 4) / ROW_H)
	for r = 1, shown do
		local row = CreateFrame("Button", nil, list)
		row:SetSize(LIST_W - 16, ROW_H)
		row:SetPoint("TOPLEFT", 2, -2 - (r - 1) * ROW_H)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		Statskontoret.Stripe(row, r)
		row.mark = row:CreateTexture(nil, "BACKGROUND")
		row.mark:SetAllPoints()
		Color(row.mark, 0.2, 1, 0.2, 0.15)
		row.level = Text(row, "GameFontDisableSmall", "LEFT", 2, 0)
		row.level:SetWidth(22)
		row.level:SetJustifyH("RIGHT")
		row.text = Text(row, "GameFontHighlightSmall", "LEFT", 28, 0)
		row.text:SetWidth(LIST_W - 46)
		row.text:SetWordWrap(false)
		row:RegisterForClicks("RightButtonUp")
		row:SetScript("OnClick", function(self)
			local why = ns.Remove(nil, self.k)
			Say(why, why ~= nil)
		end)
		row:SetScript("OnEnter", ShowRowTip)
		row:SetScript("OnLeave", HideRowTip)
		rows[r] = row
	end
	frame.scroll = Statskontoret.ScrollMark(list)
	frame.scroll:SetPoint("TOPRIGHT", -2, -2)
	frame.scroll:SetHeight(listH - 4)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		local max = math.max(0, #ns.Plan() - #rows)
		offset = math.max(0, math.min(max, offset - delta * 3))
		ns.RefreshWindow()
	end)

	-- The footer: what happened, then the buttons.
	local footY = -TOP + dy - treeH - 8
	status = Text(frame, "GameFontHighlightSmall", "TOPLEFT", 22, footY)
	status:SetWidth(width - 44)
	frame.next = Text(frame, "GameFontNormalSmall", "TOPLEFT", 22, footY - 16)
	frame.next:SetWidth(width - 44)

	local function Btn(label, w, tip, onClick)
		local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		b:SetSize(w, 22)
		b:SetText(label)
		b:SetScript("OnClick", onClick)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(tip, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		return b
	end
	frame.learn = Btn("Lär nästa", 100, "Lär nästa talang i planen (ett poäng). Inte under strid.", function()
		ns.LearnNext()
	end)
	frame.learn:SetPoint("BOTTOMRIGHT", -16, 14)
	frame.spec = Btn("Spec 1", 110, "Byter mellan planerna för dina två specs. Den aktiva specens plan är den som följs; den andra kan du planera i förväg.", function()
		ns.SetViewSpec(3 - ns.ViewSpec())
		offset = 0
		Say("")
	end)
	frame.spec:SetPoint("RIGHT", frame.learn, "LEFT", -4, 0)
	local undo = Btn("Ångra", 70, "Tar bort planens sista poäng.", function()
		ns.Undo()
		Say("")
	end)
	undo:SetPoint("BOTTOMLEFT", 20, 14)
	frame.clear = Btn("Rensa", 70, "Tömmer hela planen. Klicka två gånger.", function(self)
		if clearArmed then
			clearArmed = nil
			ns.Clear()
			Say("planen är tömd.")
			self:SetText("Rensa")
		else
			local armed = {}
			clearArmed = armed
			self:SetText("Säker?")
			C_Timer.After(3, function()
				if clearArmed == armed then clearArmed = nil self:SetText("Rensa") end
			end)
		end
	end)
	frame.clear:SetPoint("LEFT", undo, "RIGHT", 4, 0)
	local take = Btn("Från mina talanger", 140, "Börjar planen med de talanger du redan har lärt dig, och behåller resten av planen där den fortfarande går ihop.", function()
		local dropped = ns.TakeLearned()
		if dropped > 0 then
			Say(string.format("planen börjar nu med dina talanger; %d senare poäng gick inte ihop och togs bort.", dropped), true)
		else
			Say("planen börjar nu med dina talanger.")
		end
	end)
	take:SetPoint("LEFT", frame.clear, "RIGHT", 4, 0)
	frame.take = take

	frame:SetScript("OnShow", function()
		ns.Load()
		ns.RefreshWindow()
	end)
end

function ns.RefreshWindow()
	if not frame or not frame:IsShown() then return end
	local plan = ns.Plan()
	local planned, perTab = ns.Totals()
	local view, active = ns.ViewSpec(), ns.ActiveSpec()
	local onActive = view == active
	local pr = ns.Progress()
	local _, _, learnedPerTab = ns.Learned()
	if not onActive then
		-- What you have learned belongs to the other spec.
		pr = { done = {}, ranks = {}, off = {}, unspent = 0 }
		learnedPerTab = {}
	end
	frame.spec:SetText(ns.SpecName(view):gsub("^%l", string.upper) .. (onActive and " (aktiv)" or ""))
	frame.take:SetEnabled(onActive)
	frame.listHead:SetText(ns.HasTwoSpecs() and ("Ordning, " .. ns.SpecName(view)) or "Ordning")

	for t, tab in ipairs(ns.tabs) do
		if trees[t] then
			trees[t].count:SetText(string.format("%d planerade  |cff808080(%d lärda)|r", perTab[t] or 0, learnedPerTab[t] or 0))
		end
		for node, tal in pairs(tab.talents) do
			local b = buttons[node]
			if not b then break end
			local want = planned[node] or 0
			local have = pr.ranks[node] or 0
			b.rank:SetText(want .. "/" .. tal.max)
			b.icon:SetDesaturated(want == 0)
			b.icon:SetAlpha(want == 0 and 0.6 or 1)
			if want >= tal.max then
				Color(b.edge, 1, 0.82, 0, 1)
				b.rank:SetTextColor(1, 0.82, 0)
			elseif want > 0 then
				Color(b.edge, 0.3, 0.9, 0.3, 1)
				b.rank:SetTextColor(0.3, 1, 0.3)
			else
				Color(b.edge, 0.25, 0.25, 0.25, 1)
				b.rank:SetTextColor(0.6, 0.6, 0.6)
			end
			if have > want then b.rank:SetTextColor(1, 0.4, 0.3) end
			b.glow:SetShown(pr.point and pr.point.node == node or false)
		end
	end
	for _, l in ipairs(lines) do
		local req = ns.Talent(l.req)
		local full = req and (planned[l.req] or 0) >= req.max
		if full then Color(l.tex, 1, 0.82, 0, 0.9) else Color(l.tex, 0.5, 0.5, 0.5, 0.6) end
	end

	-- The list, kept so the next point is in view when it opens.
	local max = math.max(0, #plan - #rows)
	offset = math.max(0, math.min(max, offset))
	for r, row in ipairs(rows) do
		local k = r + offset
		local p = plan[k]
		row.k = k
		if p then
			local count = 0
			for j = 1, k do if plan[j].node == p.node then count = count + 1 end end
			local tal = ns.Talent(p.node)
			local icon = tal and tal.icon and ("|T" .. tal.icon .. ":12:12|t ") or ""
			row.level:SetText(Level(k))
			local name = string.format("%s%s %d/%d", icon, tal and tal.name or (p.n or "?"), count, tal and tal.max or 0)
			if pr.done[k] then
				row.text:SetText("|cff808080" .. name .. "|r |TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t")
			elseif k == pr.k then
				row.text:SetText("|cff40ff40" .. name .. "|r")
			else
				row.text:SetText(name)
			end
			row.mark:SetShown(k == pr.k)
			row:Show()
		else
			row:Hide()
		end
	end
	frame.scroll:Update(offset, #rows, #plan)
	frame.total:SetText(string.format("%d av %d poäng", #plan, ns.MAX_POINTS))

	if not onActive then
		frame.next:SetText(string.format("Det här är planen för %s, som inte är aktiv; den följs när du byter till den. Byt till %s för planen du följer nu.",
			ns.SpecName(view), ns.SpecName(active)))
	elseif pr.point then
		local text = string.format("Nästa: %s, nivå %d.", ns.PointText(pr.point, pr.rank), Level(pr.k))
		if pr.unspent > 0 then
			text = text .. string.format(" |cff40ff40Du har %d poäng att sätta.|r", pr.unspent)
		end
		frame.next:SetText(text)
	elseif #plan == 0 then
		frame.next:SetText("Klicka talangerna i den ordning du ska ta dem, en gång per poäng. Börja med \"Från mina talanger\" om du redan har några.")
	else
		frame.next:SetText("Allt i planen är lärt.")
	end
	if #pr.off > 0 then
		local names = {}
		for _, o in ipairs(pr.off) do table.insert(names, string.format("%s (+%d)", o.tal.name, o.extra)) end
		frame.next:SetText(frame.next:GetText() .. " |cffff6040Lärt utanför planen: " .. table.concat(names, ", ") .. ".|r")
	end
	local canLearn = pr.point and pr.unspent > 0 and not (InCombatLockdown and InCombatLockdown())
	frame.learn:SetEnabled(canLearn and true or false)
end

function ns.ToggleWindow()
	if not frame then
		if not ns.Load() then
			ns.Print("kunde inte läsa dina talangträd (/bov test visar vad klienten har).")
			return
		end
		Build()
		-- Open with the next point in view.
		local pr = ns.Progress()
		if pr.k then offset = math.max(0, pr.k - 5) end
	end
	if frame:IsShown() then frame:Hide() else frame:Show() end
end
