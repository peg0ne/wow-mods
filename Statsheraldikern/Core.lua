-- Statsheraldikern: the guild tabard, designed in a window large enough to
-- see it.
--
-- The game's tabard window is small and only steps through each part with
-- arrows, one choice at a time. When it opens (talking to a tabard vendor),
-- this window opens over it instead: the game's own tabard model moved into
-- a large frame (drag to turn it, the wheel to zoom), the crest up close,
-- and for each part a grid of every choice to click.
--
-- The game gives no list of the choices. The model has five parts, each
-- stepped with CycleVariation(part, +1/-1), and tells which emblem and
-- background textures it wears now. So the grid is made by stepping a part
-- all the way round, noting the textures at each step, until they are what
-- they were at the start (the model is back where it was). A part whose
-- steps change no texture (the border: the model shows it, but no texture
-- says which one) has no grid, only the arrows.
--
-- Positions are counted from the tabard the guild has now, which is number
-- 1 of each part. Saving goes through the game's own Accept button, so it
-- costs and checks the same (only the guild master can save). The game's
-- window stays open underneath, invisible and covered, because closing it
-- ends the talk with the vendor; closing this window closes it too.

local ADDON = ...
local S = Statskontoret
local db
local window

local PARTS = 5          -- the model's parts, CycleVariation(1..5, step)
local MAX_STEPS = 300    -- no part has this many choices
local COLS, ROWS, CELL, GAP = 8, 5, 54, 4

local KINDS = {
	{ key = "emblem", label = "Symbol" },
	{ key = "emblemColor", label = "Symbolfärg" },
	{ key = "background", label = "Bakgrund" },
	{ key = "border", label = "Kant" },
	{ key = "borderColor", label = "Kantfärg" },
}
local KIND_LABEL = {}
for _, k in ipairs(KINDS) do KIND_LABEL[k.key] = k.label end

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Statsheraldikern:|r " .. text)
end

local function Call(obj, method, ...)
	if not obj or type(obj[method]) ~= "function" then return nil end
	local ok, a, b = pcall(obj[method], obj, ...)
	if ok then return a, b end
	return nil
end

local function SetColor(tex, r, g, b, a)
	if tex.SetColorTexture then tex:SetColorTexture(r, g, b, a or 1) else tex:SetTexture(r, g, b, a or 1) end
end

---------------------------------------------------------------------------
-- The model.

local holder             -- the frame the model is shown in
local own                -- our own model, only when the game's isn't found
local borrowed           -- how the game's model was placed, to put it back
local zoom = 1

local function GameModel()
	if TabardModel then return TabardModel end
	if TabardFrame then return TabardFrame.TabardModel or TabardFrame.Model end
	return nil
end

local function Model()
	if borrowed then return borrowed.model end
	return own
end

-- Moves the game's tabard model into our frame. Its state (the design so
-- far) stays the game's, so its Accept button saves what we show.
local function Borrow()
	local m = GameModel()
	if m and not borrowed then
		borrowed = { model = m, parent = m:GetParent(), points = {}, strata = m:GetFrameStrata(), level = m:GetFrameLevel() }
		for i = 1, m:GetNumPoints() do borrowed.points[i] = { m:GetPoint(i) } end
		m:SetParent(holder)
		m:ClearAllPoints()
		m:SetPoint("TOPLEFT", 2, -2)
		m:SetPoint("BOTTOMRIGHT", -2, 2)
		m:SetFrameStrata(holder:GetFrameStrata())
		m:SetFrameLevel(holder:GetFrameLevel() + 2)
		m:Show()
	elseif not m and not own then
		local ok, f = pcall(CreateFrame, "TabardModel", nil, holder)
		if ok and f then
			own = f
			own:SetPoint("TOPLEFT", 2, -2)
			own:SetPoint("BOTTOMRIGHT", -2, 2)
			own:SetFrameLevel(holder:GetFrameLevel() + 2)
		end
	end
	local model = Model()
	if own and model == own then Call(own, "SetUnit", "player") end
	zoom = 1
	Call(model, "SetCamDistanceScale", zoom)
	-- The model keeps the camera it had in the game's small frame until
	-- something moves it, and then sat in a corner (0.1): nudge the zoom
	-- once the new size has taken, as zooming by hand did.
	local function Settle()
		local mm = Model()
		if not mm then return end
		Call(mm, "RefreshCamera")
		Call(mm, "SetCamDistanceScale", zoom + 0.01)
		Call(mm, "SetCamDistanceScale", zoom)
	end
	C_Timer.After(0, Settle)
	C_Timer.After(0.2, Settle)
end

local function GiveBack()
	if not borrowed then return end
	local m = borrowed.model
	Call(m, "SetCamDistanceScale", 1)
	m:SetParent(borrowed.parent)
	m:ClearAllPoints()
	for _, p in ipairs(borrowed.points) do m:SetPoint(unpack(p)) end
	m:SetFrameStrata(borrowed.strata)
	m:SetFrameLevel(borrowed.level)
	borrowed = nil
end

---------------------------------------------------------------------------
-- What the model wears now.

local probeFrame = CreateFrame("Frame")
probeFrame:Hide()
local probeU = probeFrame:CreateTexture()
local probeL = probeFrame:CreateTexture()

local function ReadTex(t)
	local r, g, b = t:GetVertexColor()
	return t:GetTexture(), r or 1, g or 1, b or 1
end

-- A snapshot of the crest: background halves and emblem halves with their
-- color. sig tells two apart.
local function Snapshot(m)
	local e = {}
	e.bgU = Call(m, "GetUpperBackgroundFileName")
	e.bgL = Call(m, "GetLowerBackgroundFileName")
	for _, t in ipairs({ probeU, probeL }) do
		t:SetTexture(nil)
		t:SetVertexColor(1, 1, 1)
	end
	Call(m, "GetUpperEmblemTexture", probeU)
	Call(m, "GetLowerEmblemTexture", probeL)
	e.emU, e.uR, e.uG, e.uB = ReadTex(probeU)
	e.emL, e.lR, e.lG, e.lB = ReadTex(probeL)
	local fileU = Call(m, "GetUpperEmblemFileName") or Call(m, "GetUpperEmblemFile")
	local fileL = Call(m, "GetLowerEmblemFileName") or Call(m, "GetLowerEmblemFile")
	e.fileU, e.fileL = fileU, fileL
	e.bgKey = tostring(e.bgU) .. "|" .. tostring(e.bgL)
	e.emKey = string.format("%s|%s|%s|%s|%.2f,%.2f,%.2f|%.2f,%.2f,%.2f", tostring(e.emU), tostring(e.emL),
		tostring(fileU), tostring(fileL), e.uR, e.uG, e.uB, e.lR, e.lG, e.lB)
	e.sig = e.bgKey .. "#" .. e.emKey
	return e
end

---------------------------------------------------------------------------
-- The parts.

-- parts[i]: off = steps from the guild's tabard (number 1); n = how many
-- choices (nil when its steps can't be seen); list = snapshots, list[1]
-- taken at offset base; stale = the list was taken before another part
-- changed, so its pictures are out of date; kind = which part it is.
local parts = {}

local function ResetParts()
	for i = 1, PARTS do parts[i] = { off = 0, base = 0, stale = true } end
end
ResetParts()

local function Step(m, i, d)
	return m and pcall(m.CycleVariation, m, i, d) or false
end

-- Steps part i all the way round, noting each choice, and ends where it
-- began.
local function Enumerate(i)
	local m, p = Model(), parts[i]
	p.stale = false
	if not m then return end
	local first = Snapshot(m)
	local list, prev, steps, wrapped = { first }, first.sig, 0, false
	while steps < MAX_STEPS do
		if not Step(m, i, 1) then break end
		steps = steps + 1
		local e = Snapshot(m)
		if e.sig == prev then break end              -- nothing to see, or the end
		if e.sig == first.sig then wrapped = true break end
		list[#list + 1] = e
		prev = e.sig
	end
	if wrapped then
		p.list, p.n, p.base, p.seen = list, steps, p.off, true
		p.changesBg = list[2].bgKey ~= first.bgKey
		p.changesEm = list[2].emKey ~= first.emKey
	else
		-- Back to where it was: one step if nothing showed (the model may
		-- still have changed), else as many as it moved.
		local back = (#list == 1 and steps > 0) and 1 or (#list - 1)
		if steps >= MAX_STEPS then back = steps end
		for _ = 1, back do Step(m, i, -1) end
		p.list, p.seen = nil, false
	end
end

-- The game's label for part i, if its window has one.
local function GameLabel(i)
	local t = _G["TabardFrameCustomization" .. i .. "Text"]
	if not t then
		local f = _G["TabardFrameCustomization" .. i]
		t = f and (f.Text or f.text)
	end
	local s = t and t.GetText and t:GetText()
	return type(s) == "string" and s or ""
end

-- Which part is which: the background and emblem by what changes when
-- stepped (the emblem has many choices, its color few), the rest by the
-- game's labels, else in the order left over.
local function Classify()
	local taken = {}
	for i = 1, PARTS do
		local p = parts[i]
		p.kind = nil
		local kind
		if p.seen and p.changesBg then
			kind = "background"
		elseif p.seen and p.changesEm then
			kind = p.n > 24 and "emblem" or "emblemColor"
		end
		if kind and not taken[kind] then p.kind, taken[kind] = kind, true end
	end
	for i = 1, PARTS do
		local p = parts[i]
		if not p.kind then
			local t = GameLabel(i):lower()
			local color = t:find("colou?r") or t:find("färg") or t:find("farbe") or t:find("couleur")
			local kind
			if t:find("border") or t:find("kant") or t:find("rand") or t:find("bord") then
				kind = color and "borderColor" or "border"
			elseif t:find("background") or t:find("bakgrund") or t:find("hintergrund") or t:find("fond") then
				kind = "background"
			elseif t:find("emblem") or t:find("symbol") or t:find("icon") then
				kind = color and "emblemColor" or "emblem"
			end
			if kind and not taken[kind] then p.kind, taken[kind] = kind, true end
		end
	end
	local left = {}
	for _, k in ipairs({ "border", "borderColor", "emblemColor", "emblem", "background" }) do
		if not taken[k] then left[#left + 1] = k end
	end
	for i = 1, PARTS do
		if not parts[i].kind then parts[i].kind = table.remove(left, 1) end
	end
end

local function PartOf(kind)
	for i = 1, PARTS do
		if parts[i].kind == kind then return i, parts[i] end
	end
	return nil
end

-- Which list entry is at offset off.
local function Entry(p, off)
	return p.list and p.list[(off - p.base) % p.n + 1]
end

---------------------------------------------------------------------------
-- The crest. The background and emblem textures are pieces of the tabard's
-- own texture (its upper and lower chest), so each emblem half lies on its
-- background half, the same size. (0.1 put the emblem in four quarters
-- around the middle, as the game's window was thought to, and showed none.)

local function Half(c, layer, upper, size)
	local t = c:CreateTexture(nil, layer)
	t:SetPoint(upper and "TOPLEFT" or "BOTTOMLEFT")
	t:SetPoint(upper and "TOPRIGHT" or "BOTTOMRIGHT")
	t:SetHeight(size / 2)
	return t
end

local function NewCrest(parent, size)
	local c = CreateFrame("Frame", nil, parent)
	c:SetSize(size, size)
	c.back = c:CreateTexture(nil, "BACKGROUND")
	c.back:SetAllPoints()
	SetColor(c.back, 0.12, 0.12, 0.12, 1)
	c.bgU = Half(c, "BORDER", true, size)
	c.bgL = Half(c, "BORDER", false, size)
	c.emU = Half(c, "ARTWORK", true, size)
	c.emL = Half(c, "ARTWORK", false, size)
	return c
end

local function DrawCrest(c, e)
	c.bgU:SetTexture(e and e.bgU)
	c.bgL:SetTexture(e and e.bgL)
	c.emU:SetTexture(e and (e.fileU or e.emU))
	c.emL:SetTexture(e and (e.fileL or e.emL))
	if e then
		c.emU:SetVertexColor(e.uR, e.uG, e.uB)
		c.emL:SetVertexColor(e.lR, e.lG, e.lB)
	end
end

---------------------------------------------------------------------------
-- The window.

local Refresh

local function Changed(i)
	for j = 1, PARTS do
		if j ~= i then parts[j].stale = true end
	end
	if TabardFrame_UpdateTextures then pcall(TabardFrame_UpdateTextures) end
	Refresh()
end

-- Steps part i by d, one step at a time.
local function Move(i, d)
	local m, p = Model(), parts[i]
	if not m or d == 0 then return end
	local s = d > 0 and 1 or -1
	for _ = 1, math.abs(d) do
		if Step(m, i, s) then p.off = p.off + s end
	end
	-- Check the picture still matches; else take the list again.
	if p.list and not p.stale then
		local want = Entry(p, p.off)
		if want and Snapshot(m).sig ~= want.sig then p.stale = true end
	end
	if PlaySound and SOUNDKIT and SOUNDKIT.GS_CHARACTER_CREATION_LOOK then
		pcall(PlaySound, SOUNDKIT.GS_CHARACTER_CREATION_LOOK)
	end
	Changed(i)
end

-- Goes to choice c (0 = the guild's tabard) the short way round.
local function Go(i, c)
	local p = parts[i]
	if not p.n then return end
	local d = c - p.off % p.n
	if d > p.n / 2 then d = d - p.n elseif d < -p.n / 2 then d = d + p.n end
	Move(i, d)
end

local function CanSave()
	local b = TabardFrameAcceptButton
	if b and b.IsEnabled then return b:IsEnabled() and true or false end
	return Call(Model(), "CanSaveTabardNow") and true or false
end

local function Cost()
	local cost = GetTabardCreationCost and GetTabardCreationCost()
	if type(cost) ~= "number" then return nil end
	local fmt = GetCoinTextureString or (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString)
	return cost, fmt and fmt(cost) or tostring(cost)
end

local keepGameWindow = false

local function Build()
	local f, portrait = S.Window("StatsheraldikernFrame", "Statsheraldikern: gillets tabard", 920, 640)
	window = f
	-- It lies over the game's window, which must stay covered.
	f:SetMovable(false)
	f:SetScript("OnDragStart", nil)
	f:SetScript("OnDragStop", nil)
	local top = portrait and -64 or -40
	local X = 444

	-- The model.
	holder = CreateFrame("Frame", nil, f)
	holder:SetPoint("TOPLEFT", 22, top)
	holder:SetSize(400, 520)
	local hb = holder:CreateTexture(nil, "BACKGROUND")
	hb:SetAllPoints()
	SetColor(hb, 0, 0, 0, 0.45)
	local grab = CreateFrame("Frame", nil, holder)
	grab:SetAllPoints()
	grab:SetFrameLevel(holder:GetFrameLevel() + 10)
	grab:EnableMouse(true)
	grab:EnableMouseWheel(true)
	local dragX, dragFacing
	grab:SetScript("OnMouseDown", function()
		dragX = GetCursorPosition()
		dragFacing = Call(Model(), "GetFacing") or 0
	end)
	grab:SetScript("OnMouseUp", function() dragX = nil end)
	grab:SetScript("OnHide", function() dragX = nil end)
	grab:SetScript("OnUpdate", function()
		if not dragX then return end
		local x = GetCursorPosition()
		Call(Model(), "SetFacing", dragFacing + (x - dragX) / 90)
	end)
	grab:SetScript("OnMouseWheel", function(_, delta)
		zoom = math.max(0.35, math.min(1.6, zoom - delta * 0.1))
		Call(Model(), "SetCamDistanceScale", zoom)
	end)
	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 2, -6)
	hint:SetText("Dra för att vrida, rulla för att zooma.")
	local front = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	front:SetSize(100, 22)
	front:SetPoint("TOPRIGHT", holder, "BOTTOMRIGHT", 0, -2)
	front:SetText("Framifrån")
	front:SetScript("OnClick", function()
		zoom = 1
		Call(Model(), "SetCamDistanceScale", zoom)
		Call(Model(), "SetFacing", 0)
	end)

	-- The crest.
	local crest = NewCrest(f, 170)
	crest:SetPoint("TOPLEFT", X, top - 2)
	local crestNote = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	crestNote:SetPoint("TOP", crest, "BOTTOM", 0, -4)
	crestNote:SetText("Kanten syns på modellen.")

	-- A row per part: its name, arrows and where you are.
	local rows = {}
	for r, k in ipairs(KINDS) do
		local row = CreateFrame("Button", nil, f)
		row:SetSize(250, 32)
		row:SetPoint("TOPLEFT", X + 190, top - (r - 1) * 34)
		S.Stripe(row, r)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		row.label:SetPoint("LEFT", 6, 0)
		row.label:SetText(k.label)
		local prev = CreateFrame("Button", nil, row)
		prev:SetSize(28, 28)
		prev:SetPoint("LEFT", 100, 0)
		prev:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
		prev:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
		prev:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		local nextB = CreateFrame("Button", nil, row)
		nextB:SetSize(28, 28)
		nextB:SetPoint("RIGHT", -4, 0)
		nextB:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
		nextB:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
		nextB:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.value:SetPoint("LEFT", prev, "RIGHT", 0, 0)
		row.value:SetPoint("RIGHT", nextB, "LEFT", 0, 0)
		prev:SetScript("OnClick", function() local i = PartOf(k.key) if i then Move(i, -1) end end)
		nextB:SetScript("OnClick", function() local i = PartOf(k.key) if i then Move(i, 1) end end)
		row:SetScript("OnClick", function() f.ShowKind(k.key) end)
		row.kind = k.key
		rows[r] = row
	end

	-- The grid of one part's choices.
	local specs = {}
	for _, k in ipairs(KINDS) do specs[#specs + 1] = { k.key, k.label } end
	local tabs = S.Tabs(f, specs, function(key) f.ShowKind(key) end, 92)
	tabs:SetPoint("TOPLEFT", X, top - 192)
	S.Rule(f, X, 20, top - 216)

	local grid = CreateFrame("Frame", nil, f)
	grid:SetPoint("TOPLEFT", X, top - 224)
	grid:SetSize(COLS * (CELL + GAP), ROWS * (CELL + GAP))
	grid:EnableMouseWheel(true)
	local mark = S.ScrollMark(f)
	mark:SetPoint("TOPLEFT", grid, "TOPRIGHT", 2, 0)
	mark:SetHeight(ROWS * (CELL + GAP) - GAP)
	local empty = grid:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("TOPLEFT", 8, -20)
	empty:SetPoint("RIGHT", -8, 0)
	empty:SetJustifyH("LEFT")
	empty:SetText("Den här delen syns bara på modellen. Bläddra med pilarna ovanför och titta på modellen.")

	local cells = {}
	for k = 1, COLS * ROWS do
		local cell = CreateFrame("Button", nil, grid)
		cell:SetSize(CELL, CELL)
		cell:SetPoint("TOPLEFT", ((k - 1) % COLS) * (CELL + GAP), -math.floor((k - 1) / COLS) * (CELL + GAP))
		cell.sel = cell:CreateTexture(nil, "BACKGROUND")
		cell.sel:SetAllPoints()
		SetColor(cell.sel, 1, 0.82, 0, 1)
		cell.crest = NewCrest(cell, CELL - 6)
		cell.crest:SetPoint("CENTER")
		cell:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		cell.home = cell.crest:CreateTexture(nil, "OVERLAY")
		cell.home:SetSize(14, 14)
		cell.home:SetPoint("BOTTOMRIGHT", 2, -2)
		cell.home:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
		cell:SetScript("OnClick", function(self)
			local i = PartOf(f.kind)
			if i and self.c then Go(i, self.c) end
		end)
		cell:SetScript("OnEnter", function(self)
			local _, p = PartOf(f.kind)
			if not (p and p.n and self.c) then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(KIND_LABEL[f.kind] .. " " .. (self.c + 1) .. " av " .. p.n)
			if self.c == 0 then GameTooltip:AddLine("Det gillet har nu.", 0.6, 1, 0.6) end
			GameTooltip:Show()
		end)
		cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
		cells[k] = cell
	end
	local scroll = 0
	grid:SetScript("OnMouseWheel", function(_, delta)
		scroll = scroll - delta
		Refresh()
	end)

	-- Saving.
	local save = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	save:SetSize(110, 24)
	save:SetPoint("BOTTOMRIGHT", -20, 16)
	save:SetText("Spara")
	save:SetScript("OnClick", function()
		if TabardFrameAcceptButton then
			TabardFrameAcceptButton:Click()
		else
			Call(Model(), "Save")
			if TabardFrame and HideUIPanel then HideUIPanel(TabardFrame) end
		end
	end)
	local cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	cancel:SetSize(90, 24)
	cancel:SetPoint("RIGHT", save, "LEFT", -6, 0)
	cancel:SetText("Avbryt")
	cancel:SetScript("OnClick", function() f:Hide() end)
	local undo = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	undo:SetSize(110, 24)
	undo:SetPoint("RIGHT", cancel, "LEFT", -6, 0)
	undo:SetText("Börja om")
	undo:SetScript("OnClick", function()
		Call(Model(), "InitializeTabardColors")
		for i = 1, PARTS do
			parts[i].off = 0
			parts[i].stale = true
		end
		Changed(0)
	end)
	local small = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	small:SetSize(130, 24)
	small:SetPoint("BOTTOMLEFT", 20, 16)
	small:SetText("Spelets fönster")
	small:SetScript("OnClick", function()
		keepGameWindow = true
		f:Hide()
	end)
	local status = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	status:SetPoint("RIGHT", undo, "LEFT", -12, 0)
	status:SetJustifyH("RIGHT")

	local function UpdateSave()
		local ok = CanSave()
		save:SetEnabled(ok)
		local cost, text = Cost()
		if ok then
			status:SetText(text and ("Kostar " .. text) or "")
		elseif IsGuildLeader and not IsGuildLeader() then
			status:SetText("|cff999999Bara gillemästaren kan spara.|r")
		elseif cost and GetMoney() < cost then
			status:SetText("|cffff6666Kostar " .. text .. ", mer än du har.|r")
		else
			status:SetText(text and ("|cff999999Kostar " .. text .. "|r") or "")
		end
	end
	f.UpdateSave = UpdateSave
	local since = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < 0.5 then return end
		since = 0
		UpdateSave()
	end)

	function f.ShowKind(key)
		f.kind = key
		db.kind = key
		tabs:Select(key)
		scroll = nil
		Refresh()
	end

	function Refresh()
		local m = Model()
		DrawCrest(crest, m and Snapshot(m))
		for _, row in ipairs(rows) do
			local _, p = PartOf(row.kind)
			if p and p.n then
				row.value:SetText((p.off % p.n + 1) .. " / " .. p.n)
			elseif p then
				row.value:SetText(p.off == 0 and "som nu" or string.format("%+d", p.off))
			else
				row.value:SetText("")
			end
			if row.kind == f.kind then row.label:SetTextColor(1, 0.82, 0) else row.label:SetTextColor(1, 1, 1) end
		end

		local i, p = PartOf(f.kind)
		-- A part seen once (with a count) is taken again; one never seen is not.
		if i and p.stale and (p.seen or p.n) then Enumerate(i) end
		if not (i and p.list) then
			empty:Show()
			mark:Hide()
			for _, cell in ipairs(cells) do cell:Hide() end
			UpdateSave()
			return
		end
		empty:Hide()
		local n, cur = p.n, p.off % p.n
		local maxScroll = math.max(0, math.ceil(n / COLS) - ROWS)
		if scroll == nil then
			-- Opening a part: show the chosen one.
			local row = math.floor(cur / COLS)
			scroll = math.max(0, row - ROWS + 1)
		end
		scroll = math.max(0, math.min(maxScroll, scroll))
		for k, cell in ipairs(cells) do
			local c = scroll * COLS + k - 1
			if c < n then
				cell.c = c
				DrawCrest(cell.crest, Entry(p, c))
				cell.sel:SetShown(c == cur)
				cell.home:SetShown(c == 0)
				cell:Show()
			else
				cell.c = nil
				cell:Hide()
			end
		end
		mark:Update(scroll, ROWS, math.ceil(n / COLS))
		UpdateSave()
	end

	f:SetScript("OnShow", function(self)
		self:Raise()
		keepGameWindow = false
		Borrow()
		if TabardFrame then TabardFrame:SetAlpha(0) end
		local model = Model()
		Call(model, "InitializeTabardColors")
		ResetParts()
		for i = 1, PARTS do Enumerate(i) end
		Classify()
		self.ShowKind(db.kind and KIND_LABEL[db.kind] and db.kind or "emblem")
	end)
	f:SetScript("OnHide", function()
		GameTooltip:Hide()
		GiveBack()
		if TabardFrame then
			TabardFrame:SetAlpha(1)
			if not keepGameWindow and TabardFrame:IsShown() and HideUIPanel then HideUIPanel(TabardFrame) end
		end
		keepGameWindow = false
	end)
	f:Hide()
end

local function AtVendor()
	return TabardFrame and TabardFrame:IsShown()
end

local function Open()
	if not AtVendor() then return end
	if not window then Build() end
	if window:IsShown() then return end
	window:ClearAllPoints()
	window:SetPoint("TOPLEFT", TabardFrame, "TOPLEFT", 0, 0)
	window:Show()
end

---------------------------------------------------------------------------

local hooked = false
local function Hook()
	if hooked or not TabardFrame then return end
	hooked = true
	TabardFrame:HookScript("OnShow", function()
		if db and not db.off then C_Timer.After(0, Open) end
	end)
	TabardFrame:HookScript("OnHide", function()
		if window and window:IsShown() then window:Hide() end
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "OPEN_TABARD_FRAME", "TABARD_CANSAVE_CHANGED", "TABARD_SAVE_PENDING" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			StatsheraldikernDB = StatsheraldikernDB or {}
			db = StatsheraldikernDB
		end
		Hook()
	elseif event == "OPEN_TABARD_FRAME" then
		-- The game loads and shows its window on this event; wait a frame.
		C_Timer.After(0, function()
			Hook()
			if db and not db.off then Open() end
		end)
	elseif window and window:IsShown() then
		window.UpdateSave()
	end
end)

-- What the model tells about each part, to see what works on this client.
local function Test()
	if not AtVendor() then
		Print("prata med en tabardförsäljare först, testet läser modellen i hans fönster.")
		return
	end
	if not window then Build() end
	if not window:IsShown() then Open() end
	Print("modell: " .. (borrowed and "spelets" or own and "egen" or "|cffff6666ingen|r"))
	local e = Snapshot(Model())
	Print("bakgrund: " .. tostring(e.bgU) .. " / " .. tostring(e.bgL))
	Print("symbol, filer: " .. tostring(e.fileU) .. " / " .. tostring(e.fileL))
	Print(string.format("symbol, texturer: %s / %s, färg %.2f %.2f %.2f", tostring(e.emU), tostring(e.emL), e.uR, e.uG, e.uB))
	for i = 1, PARTS do
		local p = parts[i]
		local what
		if p.seen then
			what = p.n .. " val, ändrar " .. ((p.changesBg and p.changesEm) and "bakgrund och symbol"
				or p.changesBg and "bakgrunden" or "symbolen")
		else
			what = "syns inte i texturerna (bara pilar)"
		end
		Print(i .. ". " .. (KIND_LABEL[p.kind] or "?") .. " (spelet: " .. GameLabel(i) .. "): " .. what)
	end
end

SLASH_STATSHERALDIKERN1 = "/heraldik"
SLASH_STATSHERALDIKERN2 = "/tabard"
SlashCmdList.STATSHERALDIKERN = function(msg)
	if not db then return end
	msg = strtrim(msg or ""):lower()
	if msg == "spelets" or msg == "liten" then
		db.off = not db.off
		Print(db.off and "spelets eget fönster hos tabardförsäljaren (/heraldik spelets för det stora igen)."
			or "det stora fönstret öppnas hos tabardförsäljaren.")
	elseif msg == "test" then
		Test()
	elseif msg == "" then
		if AtVendor() then
			Open()
		else
			Print("öppnas när du pratar med en tabardförsäljare (gillets tabard görs där).")
		end
	else
		Print("/heraldik öppnar det stora fönstret hos tabardförsäljaren, /heraldik spelets växlar till spelets eget lilla fönster, /heraldik test visar vad modellen berättar om varje del.")
	end
end
