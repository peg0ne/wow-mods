-- Konsumentverket's crafting queue (0.4): right-click a recipe, "Lägg i
-- tillverkningskön", and say how many. The queue window (/konsument kö, the
-- "Kö" buttons in our window and above the profession window) lists what
-- is left, how many of each your bags can make now, and three buttons:
--
--   Tillverka  makes the first thing in the queue you have the reagents
--              for, as many as you can at once, through the game's own
--              C_TradeSkillUI.CraftRecipe. The game wants a click per
--              batch and the profession's window open, so it is one press
--              per recipe, not the whole queue at once.
--   Köp allt   one Auctionator shopping list for everything still queued
--              (what the bags hold is taken off once, against the sum).
--   Töm        empties the queue.
--
-- Each craft that finishes (UNIT_SPELLCAST_SUCCEEDED with the recipe's
-- spell) takes one off, so crafting it from the profession window counts
-- too. Saved per character in KonsumentverketDB.queue, as
-- { id = recipeID, profession = name, n = left, name = recipe name }.

local _, ns = ...

local ROWS, ROW_H, WIDTH = 10, 18, 380
local COLS = {
	{ label = "Recept", width = 210 },
	{ label = "Kvar", width = 60 },
	{ label = "Kan göra nu", width = 80 },
}

local frame, rows, offset = nil, {}, 0

local function Queue()
	local db = ns.DB()
	if not db then return {} end
	local key = ns.CharKey()
	db.queue[key] = db.queue[key] or {}
	return db.queue[key]
end

-- The recipe ID and profession of one of this character's own saved
-- recipes (the table itself, as the windows hold it); nil for another
-- character's, which this one can't craft.
function ns.FindRecipe(rec)
	local _, char = ns.Professions()
	for profession, saved in pairs(char) do
		for id, r in pairs(saved.recipes or {}) do
			if r == rec then return id, profession end
		end
	end
end

local function Recipe(job)
	local _, char = ns.Professions()
	local saved = char[job.profession]
	return saved and saved.recipes and saved.recipes[job.id]
end

-- How many of a queued job the bags can make now.
local function CanMake(job, rec)
	if not rec then return 0 end
	if #(rec.reagents or {}) == 0 then return job.n end
	return math.min(job.n, ns.Value(rec).canMake)
end

function ns.QueueLabel()
	local n = 0
	for _, job in ipairs(Queue()) do n = n + job.n end
	return n > 0 and ("Kö (" .. n .. ")") or "Kö"
end

-- The first job in the open profession the bags can make now, with the
-- recipe and how many; else nil and the first job there that lacks
-- reagents.
local function Next()
	local short
	for _, job in ipairs(Queue()) do
		local rec = Recipe(job)
		if rec and job.profession == ns.openProfession then
			local can = CanMake(job, rec)
			if can > 0 then return job, rec, can end
			short = short or job
		end
	end
	return nil, short
end

function ns.QueueAdd(rec, n)
	local id, profession = ns.FindRecipe(rec)
	if not id then
		ns.Print("bara recept den här karaktären kan går att lägga i kön.")
		return
	end
	local queue, job = Queue(), nil
	for _, j in ipairs(queue) do
		if j.id == id then job = j end
	end
	if job then
		job.n = job.n + n
	else
		job = { id = id, profession = profession, n = n, name = rec.name }
		table.insert(queue, job)
	end
	ns.Print(string.format("lade %d x %s i kön (%d kvar).", n, rec.name or "?", job.n))
	if frame and frame:IsShown() then ns.RefreshQueue() else ns.ToggleQueue() end
end

local function Remove(job)
	local queue = Queue()
	for i, j in ipairs(queue) do
		if j == job then table.remove(queue, i) break end
	end
	ns.RefreshQueue()
end

local function Move(job, step)
	local queue = Queue()
	for i, j in ipairs(queue) do
		if j == job then
			local k = i + step
			if k >= 1 and k <= #queue then queue[i], queue[k] = queue[k], queue[i] end
			break
		end
	end
	ns.RefreshQueue()
end

local function Craft()
	if not ns.openProfession then
		ns.Print("öppna yrkesfönstret för det du ska tillverka först.")
		return
	end
	local job, rec, count = Next()
	if not job then
		if rec then
			ns.Print(string.format("reagenser fattas till %s; Köp allt lägger det som fattas i en inköpslista.", rec.name or "?"))
		else
			ns.Print(string.format("inget i kön görs med %s.", ns.openProfession))
		end
		return
	end
	local ui = C_TradeSkillUI
	if not ui or not ui.CraftRecipe then
		ns.Print("den här klienten låter inte tillägg tillverka.")
		return
	end
	local ok, err = pcall(ui.CraftRecipe, job.id, count)
	if not ok then
		ns.Print("kunde inte tillverka: " .. tostring(err))
		return
	end
	ns.Print(string.format("tillverkar %d x %s.", count, rec.name or job.name or "?"))
end

local function ShopAll()
	local jobs = {}
	for _, job in ipairs(Queue()) do
		local rec = Recipe(job)
		if rec then table.insert(jobs, { rec, job.n }) end
	end
	if #jobs == 0 then
		ns.Print("kön är tom.")
		return
	end
	ns.ShopList(jobs, "Konsumentverket: kön", "det som är kvar i kön")
end

StaticPopupDialogs.KONSUMENTVERKET_CLEAR = {
	text = "Tömma tillverkningskön?",
	button1 = YES,
	button2 = NO,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	OnAccept = function()
		wipe(Queue())
		ns.RefreshQueue()
	end,
}

---------------------------------------------------------------------------
-- The window.

local function Text(parent, template, ...)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetPoint(...)
	fs:SetJustifyH("LEFT")
	return fs
end

local function ShowTooltip(row)
	local job = row.job
	if not job then return end
	local rec = Recipe(job)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(job.name or "?")
	GameTooltip:AddLine(job.profession or "?", 0.8, 0.8, 0.8)
	if rec then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(string.format("Till %d st:", job.n), 1, 0.82, 0)
		for _, r in ipairs(rec.reagents or {}) do
			local need, have = r[2] * job.n, ns.Have(r[1])
			local color = have >= need and "40ff40" or "ff5050"
			GameTooltip:AddDoubleLine(need .. " x " .. ns.ItemName(r[1]), "|cff" .. color .. have .. " i väskorna|r", 1, 1, 1, 1, 1, 1)
		end
	else
		GameTooltip:AddLine("Receptet finns inte längre bland de sparade.", 1, 0.5, 0.5, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Högerklicka för att ändra antal, flytta eller ta bort.", 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function RowMenu(row)
	local job = row.job
	if not job then return end
	if not (MenuUtil and MenuUtil.CreateContextMenu) then
		Remove(job)
		return
	end
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(job.name or "?")
		root:CreateButton("Ändra antal...", function()
			ns.AskCount({ name = job.name }, function(_, n)
				job.n = n
				ns.RefreshQueue()
			end, job.n)
		end)
		root:CreateButton("Flytta upp", function() Move(job, -1) end)
		root:CreateButton("Flytta ner", function() Move(job, 1) end)
		root:CreateButton("Ta bort", function() Remove(job) end)
	end)
end

local function Build()
	local portrait
	frame, portrait = Statskontoret.Window("KonsumentverketQueueFrame", "Tillverkningskö", WIDTH, 360)
	local dy = portrait and -12 or 0

	local x = 24
	for _, col in ipairs(COLS) do
		Text(frame, "GameFontNormalSmall", "TOPLEFT", x, -56 + dy):SetText(col.label)
		x = x + col.width
	end
	Statskontoret.Rule(frame, 20, 20, -68 + dy, 0.2)

	for i = 1, ROWS do
		local row = CreateFrame("Button", nil, frame)
		row:SetSize(WIDTH - 40, ROW_H)
		row:SetPoint("TOPLEFT", 20, -70 + dy - (i - 1) * ROW_H)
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
		row:RegisterForClicks("RightButtonUp")
		row:SetScript("OnClick", RowMenu)
		rows[i] = row
	end

	frame.scroll = Statskontoret.ScrollMark(frame)
	frame.scroll:SetPoint("TOPRIGHT", -12, -72 + dy)
	frame.scroll:SetHeight(ROWS * ROW_H - 4)

	frame.status = Text(frame, "GameFontHighlightSmall", "TOPLEFT", 24, -256 + dy)
	frame.status:SetWidth(WIDTH - 48)

	frame.craft = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.craft:SetSize(120, 24)
	frame.craft:SetPoint("BOTTOMLEFT", 20, 16)
	frame.craft:SetText("Tillverka")
	frame.craft:SetScript("OnClick", Craft)

	local shop = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	shop:SetSize(90, 24)
	shop:SetPoint("LEFT", frame.craft, "RIGHT", 6, 0)
	shop:SetText("Köp allt")
	shop:SetScript("OnClick", ShopAll)

	local clear = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	clear:SetSize(70, 24)
	clear:SetPoint("BOTTOMRIGHT", -20, 16)
	clear:SetText("Töm")
	clear:SetScript("OnClick", function()
		if #Queue() > 0 then StaticPopup_Show("KONSUMENTVERKET_CLEAR") end
	end)

	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta)
		offset = math.max(0, math.min(offset - delta, #Queue() - ROWS))
		ns.RefreshQueue()
	end)
	frame:HookScript("OnDragStop", function(self)
		local left, top = self:GetLeft(), self:GetTop()
		if left and top then ns.DB().queuePos = { left, top } end
	end)
	frame:Hide()
end

function ns.RefreshQueue()
	local label = ns.QueueLabel()
	if ns.profQueueButton then ns.profQueueButton:SetText(label) end
	if ns.RefreshWindow then ns.RefreshWindow() end
	if not frame or not frame:IsShown() then return end
	local queue = Queue()
	offset = math.max(0, math.min(offset, #queue - ROWS))
	for i, row in ipairs(rows) do
		local job = queue[i + offset]
		row.job = job
		if job then
			local rec = Recipe(job)
			local can = CanMake(job, rec)
			local open = job.profession == ns.openProfession
			row.cells[1]:SetText((rec and "" or "|cff808080") .. (job.name or "?") .. (rec and "" or "|r"))
			row.cells[2]:SetText(tostring(job.n))
			local color = can >= job.n and "40ff40" or (can > 0 and "ffff00" or "808080")
			row.cells[3]:SetText("|cff" .. color .. can .. "|r" .. (open and "" or " |cff808080(" .. (job.profession or "?") .. ")|r"))
			row:Show()
			if GameTooltip:IsOwned(row) then ShowTooltip(row) end
		else
			row:Hide()
		end
	end
	frame.scroll:Update(offset, ROWS, #queue)

	local job, rec, count = Next()
	frame.craft:SetEnabled(job ~= nil)
	if #queue == 0 then
		frame.status:SetText("Kön är tom. Högerklicka ett recept i Konsumentverket och välj Lägg i tillverkningskön.")
	elseif job then
		frame.status:SetText(string.format("Nästa: %d x %s. Tillverka gör dem i ett svep; rör du dig avbryts det, tryck då igen.", count, rec.name or job.name or "?"))
	elseif rec then
		frame.status:SetText(string.format("Reagenser fattas till det som är kvar i %s. Köp allt lägger det som fattas i en inköpslista i Auctionator.", ns.openProfession))
	else
		local names, seen = {}, {}
		for _, j in ipairs(queue) do
			if not seen[j.profession] then
				seen[j.profession] = true
				table.insert(names, j.profession)
			end
		end
		frame.status:SetText("Öppna yrkesfönstret för " .. table.concat(names, " eller ") .. " för att tillverka.")
	end
end

-- Opens or closes the queue window, where it was last dragged to.
function ns.ToggleQueue()
	if not frame then Build() end
	if frame:IsShown() then frame:Hide() return end
	frame:ClearAllPoints()
	local pos = ns.DB().queuePos
	if pos then
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos[1], pos[2])
	else
		frame:SetPoint("CENTER")
	end
	frame:Show()
	ns.RefreshQueue()
end

---------------------------------------------------------------------------
-- Events: a finished craft takes one off; the bags change what can be made.

local events = CreateFrame("Frame")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:SetScript("OnEvent", function(_, event, _, _, spellID)
	if not ns.DB() then return end
	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		if spellID == nil or (issecretvalue and issecretvalue(spellID)) then return end
		local queue = Queue()
		for i, job in ipairs(queue) do
			if job.id == spellID then
				job.n = job.n - 1
				if job.n <= 0 then
					table.remove(queue, i)
					ns.Print(string.format("klart: %s.%s", job.name or "?", #queue == 0 and " Kön är tom." or ""))
				end
				ns.RefreshQueue()
				return
			end
		end
	elseif frame and frame:IsShown() then
		ns.RefreshQueue()
	end
end)
