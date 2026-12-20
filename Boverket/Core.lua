-- Boverket: a talent plan, so the points go where you meant them to.
--
-- The plan is an ordered list of talent points, one per level from 10 on
-- (51 at level 60), clicked together in the planner (Window.lua). Each
-- point is checked as it is added, the way the game checks it: five points
-- in a tree per tier above the first, the talent an arrow comes from at
-- full rank, no more than the talent's ranks. The plans are saved per
-- character (BoverketCharDB.plans[spec]) as { node = node ID, n = name }.
--
-- Dual spec: each of the two specs has a plan of its own, and the one for
-- the active spec is the one followed (reminder, talent window, "Lär
-- nästa"). The planner shows the active spec's plan and can switch to the
-- other one to edit it. Which spec is active is read from the game's spec
-- group (C_SpecializationInfo.GetActiveSpecGroup, GetActiveSpecGroup or
-- GetActiveTalentGroup), else from the active trait config: the first
-- config ID seen is spec 1, a second one spec 2 (BoverketCharDB.configs).
-- Which of these Forever has is not yet known; /bov test prints it.
--
-- Against what you have learned, the plan gives the next talent to take:
-- walking the plan in order, the first point whose rank you don't have yet.
-- It is printed when you have a point to spend (BoverketDB.remind), marked
-- in the game's talent window, and "Lär nästa" learns it.
--
-- Forever has none of Classic's talent functions: its talents are retail's
-- trait system (C_ClassTalents, C_Traits), learned from /bov dump on a mage
-- (2026-12-08). All three Classic trees are one trait tree, side by side:
-- the nodes' posX puts them in three groups (about 4000 apart, 600 per
-- column) and posY gives the tier (600 per tier). A tier's condition is
-- the points still to spend in that tree ((tier - 1) x 5 less what is
-- spent there). Arrows are visibleEdges on the talent they start from
-- (type 2). Unspent points are the tree's currency (quantity). Learning is
-- C_Traits.PurchaseRank and a commit.

local _, ns = ...

ns.MAX_POINTS = 51
ns.FIRST_LEVEL = 10

local COL_STEP, TIER_STEP, TREE_GAP = 600, 600, 1500

-- The game gives the trees no names; Classic's, left to right.
local TREE_NAMES = {
	WARRIOR = { "Arms", "Fury", "Protection" },
	PALADIN = { "Holy", "Protection", "Retribution" },
	HUNTER = { "Beast Mastery", "Marksmanship", "Survival" },
	ROGUE = { "Assassination", "Combat", "Subtlety" },
	PRIEST = { "Discipline", "Holy", "Shadow" },
	SHAMAN = { "Elemental", "Enhancement", "Restoration" },
	MAGE = { "Arcane", "Fire", "Frost" },
	WARLOCK = { "Affliction", "Demonology", "Destruction" },
	DRUID = { "Balance", "Feral Combat", "Restoration" },
}

local EDGE_SUFFICIENT, EDGE_REQUIRED = 2, 3

local db, char

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffBoverket:|r " .. text)
end
ns.Print = Print

---------------------------------------------------------------------------
-- The talent trees, read from the game.

-- ns.tabs[t] = { name, talents = { [node] = talent }, count, cols };
-- ns.nodes[node] = talent = { node, t, name, icon, spellID, entryID, tier,
-- column, max, reqs = { { node, type } }, need = points in the tree first }.
ns.tabs, ns.nodes = {}, {}
ns.tiers = 7

function ns.HasApi()
	return C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetNodeInfo and true or false
end

function ns.ConfigID()
	if not ns.HasApi() then return nil end
	local ok, id = pcall(C_ClassTalents.GetActiveConfigID)
	return ok and id or nil
end

local function TreeID(configID)
	local ok, info = pcall(C_Traits.GetConfigInfo, configID)
	return ok and info and info.treeIDs and info.treeIDs[1]
end

local function NodeInfo(configID, node)
	local ok, info = pcall(C_Traits.GetNodeInfo, configID, node)
	return ok and info or nil
end

local function Spell(configID, entryID)
	local ok, entry = pcall(C_Traits.GetEntryInfo, configID, entryID)
	if not ok or not entry or not entry.definitionID then return nil end
	local okd, def = pcall(C_Traits.GetDefinitionInfo, entry.definitionID)
	if not okd or not def then return nil end
	local spellID = def.spellID
	local name = def.overrideName
	local icon = def.overrideIcon
	if spellID and C_Spell then
		if not name and C_Spell.GetSpellName then name = C_Spell.GetSpellName(spellID) end
		if not icon and C_Spell.GetSpellTexture then icon = C_Spell.GetSpellTexture(spellID) end
	end
	return spellID, name, icon
end

-- Reads the trees; true once there are talents (the game may not have them
-- right at login).
function ns.Load()
	local configID = ns.ConfigID()
	local treeID = configID and TreeID(configID)
	if not treeID then return false end
	local okn, nodeIDs = pcall(C_Traits.GetTreeNodes, treeID)
	if not okn or type(nodeIDs) ~= "table" then return false end

	local list = {}
	local minY
	for _, node in ipairs(nodeIDs) do
		local info = NodeInfo(configID, node)
		local entryID = info and info.entryIDs and info.entryIDs[1]
		if info and info.isVisible ~= false and entryID and (info.maxRanks or 0) > 0 then
			local spellID, name, icon = Spell(configID, entryID)
			table.insert(list, {
				node = node, entryID = entryID, spellID = spellID, name = name or ("Talang " .. node), icon = icon,
				x = info.posX or 0, y = info.posY or 0, max = info.maxRanks, reqs = {}, info = info,
			})
			if not minY or (info.posY or 0) < minY then minY = info.posY or 0 end
		end
	end
	if #list == 0 then return false end

	-- Trees: groups of nodes with a wide gap between them, left to right.
	table.sort(list, function(a, b) return a.x < b.x end)
	local tabs, nodes = {}, {}
	local names = TREE_NAMES[select(2, UnitClass("player")) or ""] or {}
	local tab, lastX
	for _, tal in ipairs(list) do
		if not tab or tal.x - lastX > TREE_GAP then
			tab = { talents = {}, count = 0, cols = 1, minX = tal.x }
			table.insert(tabs, tab)
			tab.name = names[#tabs] or ("Träd " .. #tabs)
		end
		lastX = tal.x
		tal.t = #tabs
		tal.column = math.floor((tal.x - tab.minX) / COL_STEP + 0.5) + 1
		tal.tier = math.floor((tal.y - minY) / TIER_STEP + 0.5) + 1
		tab.cols = math.max(tab.cols, tal.column)
		tab.talents[tal.node] = tal
		tab.count = tab.count + 1
		nodes[tal.node] = tal
	end
	local tiers = 1
	for _, tal in pairs(nodes) do
		tiers = math.max(tiers, tal.tier)
		tal.need = (tal.tier - 1) * 5
		for _, edge in ipairs(tal.info.visibleEdges or {}) do
			local target = nodes[edge.targetNode]
			if target and (edge.type == EDGE_SUFFICIENT or edge.type == EDGE_REQUIRED) then
				table.insert(target.reqs, { node = tal.node, type = edge.type })
			end
		end
	end
	for _, tal in pairs(nodes) do tal.info = nil end
	ns.tabs, ns.nodes, ns.tiers = tabs, nodes, tiers
	ns.treeID = treeID
	return true
end

---------------------------------------------------------------------------
-- Dual spec.

-- The active spec (1 or 2) and where that came from.
local GROUP_FUNCS = {
	{ "C_SpecializationInfo.GetActiveSpecGroup", function() return C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup end },
	{ "GetActiveSpecGroup", function() return GetActiveSpecGroup end },
	{ "GetActiveTalentGroup", function() return GetActiveTalentGroup end },
}

function ns.ActiveSpec()
	for _, g in ipairs(GROUP_FUNCS) do
		local fn = g[2]()
		if type(fn) == "function" then
			local ok, group = pcall(fn)
			if ok and (group == 1 or group == 2) then return group, g[1] end
		end
	end
	local id = ns.ConfigID()
	if id and char then
		char.configs = char.configs or {}
		for s = 1, 2 do
			if char.configs[s] == id then return s, "config " .. id end
		end
		for s = 1, 2 do
			if not char.configs[s] then
				char.configs[s] = id
				return s, "config " .. id .. " (ny)"
			end
		end
		return 1, "config " .. id .. " (okänd, en tredje)"
	end
	return 1, "inget"
end

-- The spec whose plan the planner shows and edits; nil follows the
-- active one.
ns.viewSpec = nil

function ns.ViewSpec()
	return ns.viewSpec or (ns.ActiveSpec())
end

function ns.SetViewSpec(s)
	local active = ns.ActiveSpec()
	if s == active then s = nil end
	ns.viewSpec = s
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- Whether the character seems to use two specs: a plan for spec 2, or
-- spec 2 active now.
function ns.HasTwoSpecs()
	return ns.ActiveSpec() == 2 or (char and char.plans and #(char.plans[2] or {}) > 0) or false
end

function ns.SpecName(s)
	return "spec " .. s
end

function ns.Talent(node)
	return ns.nodes[node]
end

-- The rank you have learned per node, the total and per tree.
function ns.Learned()
	local ranks, total, perTab = {}, 0, {}
	for t in ipairs(ns.tabs) do perTab[t] = 0 end
	local configID = ns.ConfigID()
	if not configID then return ranks, 0, perTab end
	for node, tal in pairs(ns.nodes) do
		local info = NodeInfo(configID, node)
		local rank = info and tonumber(info.activeRank or info.currentRank) or 0
		if rank > 0 then
			ranks[node] = rank
			total = total + rank
			perTab[tal.t] = perTab[tal.t] + rank
		end
	end
	return ranks, total, perTab
end

-- Points to spend: the tree's currency, else one per level from 10 less
-- what is learned.
function ns.Unspent(learnedTotal)
	local configID = ns.ConfigID()
	if configID and ns.treeID and C_Traits.GetTreeCurrencyInfo then
		local ok, list = pcall(C_Traits.GetTreeCurrencyInfo, configID, ns.treeID, false)
		local cur = ok and type(list) == "table" and list[1]
		if cur and type(cur.quantity) == "number" then return cur.quantity end
	end
	local level = UnitLevel("player") or 0
	local earned = math.max(0, math.min(level - ns.FIRST_LEVEL + 1, ns.MAX_POINTS))
	return math.max(0, earned - (learnedTotal or 0))
end

---------------------------------------------------------------------------
-- The plan.

-- The plan of a spec, by default the one the planner shows.
function ns.Plan(s)
	if not char then return {} end
	s = s or ns.ViewSpec()
	char.plans[s] = char.plans[s] or {}
	return char.plans[s]
end

local function SetPlan(points)
	char.plans[ns.ViewSpec()] = points
end

-- Whether the arrows into tal are satisfied by ranks: every "required" one
-- full, and one of the others full if there are any. Returns nil or the
-- talent still missing.
local function MissingReq(tal, ranks)
	local anyOk, firstSufficient = false, nil
	for _, r in ipairs(tal.reqs) do
		local req = ns.nodes[r.node]
		local full = req and (ranks[r.node] or 0) >= req.max
		if r.type == EDGE_REQUIRED then
			if not full then return req end
		else
			firstSufficient = firstSufficient or req
			if full then anyOk = true end
		end
	end
	if firstSufficient and not anyOk then return firstSufficient end
	return nil
end

-- Checks a list of points in order. Returns nil when it holds, else the
-- position of the first point that breaks a rule and why.
function ns.Check(points)
	local ranks, perTab = {}, {}
	for k, p in ipairs(points) do
		if k > ns.MAX_POINTS then return k, "planen är full (" .. ns.MAX_POINTS .. " poäng)" end
		local tal = ns.nodes[p.node]
		if not tal then return k, (p.n or "en talang") .. " finns inte längre" end
		local tab = ns.tabs[tal.t]
		if (perTab[tal.t] or 0) < tal.need then
			return k, string.format("%s kräver %d poäng i %s först (du har %d)", tal.name, tal.need, tab.name, perTab[tal.t] or 0)
		end
		local req = MissingReq(tal, ranks)
		if req then return k, string.format("%s kräver %s %d/%d först", tal.name, req.name, req.max, req.max) end
		if (ranks[p.node] or 0) >= tal.max then return k, tal.name .. " är redan full" end
		ranks[p.node] = (ranks[p.node] or 0) + 1
		perTab[tal.t] = (perTab[tal.t] or 0) + 1
	end
	return nil
end

-- Planned ranks per node and points per tree, for the whole plan.
function ns.Totals(s)
	local ranks, perTab = {}, {}
	for _, p in ipairs(ns.Plan(s)) do
		local tal = ns.nodes[p.node]
		ranks[p.node] = (ranks[p.node] or 0) + 1
		if tal then perTab[tal.t] = (perTab[tal.t] or 0) + 1 end
	end
	return ranks, perTab
end

local function Changed()
	if ns.RefreshWindow then ns.RefreshWindow() end
	if ns.RefreshTalentFrame then ns.RefreshTalentFrame() end
end
ns.Changed = Changed

-- Adds one point of a talent at the end. Returns nil or why not.
function ns.Add(node)
	local tal = ns.nodes[node]
	if not tal or not char then return "talangen hittas inte" end
	local try = {}
	for k, p in ipairs(ns.Plan()) do try[k] = p end
	try[#try + 1] = { node = node, n = tal.name }
	local _, why = ns.Check(try)
	if why then return why end
	SetPlan(try)
	Changed()
	return nil
end

-- Removes the point at position k, or, without k, the last point of the
-- talent. Refuses when a later point would then break a rule.
function ns.Remove(node, k)
	local plan = ns.Plan()
	if not k then
		for j = #plan, 1, -1 do
			if plan[j].node == node then k = j break end
		end
	end
	if not k or not plan[k] then return "inte planerad" end
	local try = {}
	for j, p in ipairs(plan) do if j ~= k then try[#try + 1] = p end end
	local bad, why = ns.Check(try)
	if bad then return "kan inte tas bort: " .. why end
	SetPlan(try)
	Changed()
	return nil
end

function ns.Undo()
	local plan = ns.Plan()
	if #plan == 0 then return end
	table.remove(plan)
	Changed()
end

function ns.Clear()
	if char then SetPlan({}) end
	Changed()
end

-- Rebuilds the plan from what you have learned, first through the trees by
-- tier (a valid order: arrows point down or along a tier from the left),
-- then the rest of the old plan, keeping each of its points that still fits.
function ns.TakeLearned()
	if not char or ns.ViewSpec() ~= ns.ActiveSpec() then return 0 end
	local ranks = ns.Learned()
	local list = {}
	for node, r in pairs(ranks) do
		local tal = ns.nodes[node]
		if tal then table.insert(list, { tal = tal, r = r }) end
	end
	table.sort(list, function(a, b)
		if a.tal.tier ~= b.tal.tier then return a.tal.tier < b.tal.tier end
		if a.tal.t ~= b.tal.t then return a.tal.t < b.tal.t end
		if #a.tal.reqs ~= #b.tal.reqs then return #a.tal.reqs < #b.tal.reqs end
		return a.tal.column < b.tal.column
	end)
	local new = {}
	for _, e in ipairs(list) do
		for _ = 1, e.r do table.insert(new, { node = e.tal.node, n = e.tal.name }) end
	end
	local seen, dropped = {}, 0
	for _, p in ipairs(ns.Plan()) do
		seen[p.node] = (seen[p.node] or 0) + 1
		if seen[p.node] > (ranks[p.node] or 0) then
			new[#new + 1] = p
			if ns.Check(new) then
				new[#new] = nil
				dropped = dropped + 1
			end
		end
	end
	SetPlan(new)
	Changed()
	return dropped
end

-- Where you are against the plan: the next point to take (its position k,
-- the point and the rank it brings the talent to), and the talents learned
-- beyond the plan. Always against the active spec's plan.
function ns.Progress()
	local ranks, learnedTotal = ns.Learned()
	local plan = ns.Plan((ns.ActiveSpec()))
	local count, nextK, done, rankAt = {}, nil, {}, nil
	for k, p in ipairs(plan) do
		count[p.node] = (count[p.node] or 0) + 1
		done[k] = count[p.node] <= (ranks[p.node] or 0)
		if not done[k] and not nextK then nextK, rankAt = k, count[p.node] end
	end
	local off = {}
	for node, r in pairs(ranks) do
		if r > (count[node] or 0) and ns.nodes[node] then
			table.insert(off, { tal = ns.nodes[node], extra = r - (count[node] or 0) })
		end
	end
	return {
		k = nextK, point = nextK and plan[nextK], rank = rankAt, done = done,
		ranks = ranks, learned = learnedTotal, unspent = ns.Unspent(learnedTotal), off = off,
	}
end

-- A talent as chat text: its name, the rank and the tree.
function ns.PointText(p, rank)
	local tal = ns.nodes[p.node]
	if not tal then return p.n or "?" end
	return string.format("|cffffd100%s|r %d/%d (%s)", tal.name, rank, tal.max, ns.tabs[tal.t].name)
end

-- Learns the next planned talent: buys the rank and commits, as the game's
-- talent window does. Out of combat only.
function ns.LearnNext()
	if InCombatLockdown and InCombatLockdown() then Print("inte under strid.") return end
	local configID = ns.ConfigID()
	if not configID or not C_Traits.PurchaseRank then Print("kan inte lära talanger härifrån; välj den i spelets talangfönster.") return end
	local pr = ns.Progress()
	if not pr.point then Print("planen har inget mer att lära.") return end
	if pr.unspent <= 0 then Print("du har inga talangpoäng att sätta.") return end
	if C_ClassTalents.CanChangeTalents then
		local ok, can, _, err = pcall(C_ClassTalents.CanChangeTalents)
		if ok and can == false then Print("talangerna går inte att ändra nu" .. (err and err ~= "" and (": " .. err) or "") .. ".") return end
	end
	local p = pr.point
	local okp, bought = pcall(C_Traits.PurchaseRank, configID, p.node)
	if not okp or not bought then
		if C_Traits.RollbackConfig then pcall(C_Traits.RollbackConfig, configID) end
		Print("spelet tog inte emot " .. ns.PointText(p, pr.rank) .. (okp and "" or (": " .. tostring(bought))) .. ".")
		return
	end
	local commit = C_ClassTalents.CommitConfig or C_Traits.CommitConfig
	local okc, committed = pcall(commit, configID)
	if not okc or committed == false then
		if C_Traits.RollbackConfig then pcall(C_Traits.RollbackConfig, configID) end
		Print("kunde inte spara talangen" .. (okc and "" or (": " .. tostring(committed))) .. ".")
		return
	end
	Print("lär " .. ns.PointText(p, pr.rank) .. ".")
end

---------------------------------------------------------------------------
-- The reminder: a chat line when you have a point to spend.

local lastSaid
local function Remind(force)
	if not db or (not db.remind and not force) then return end
	if not ns.Load() then return end
	local pr = ns.Progress()
	local active = ns.ActiveSpec()
	local state = active .. ":" .. pr.learned .. ":" .. pr.unspent .. ":" .. tostring(pr.k)
	if pr.unspent <= 0 or (state == lastSaid and not force) then return end
	lastSaid = state
	local spec = ns.HasTwoSpecs() and (" (" .. ns.SpecName(active) .. ")") or ""
	if not pr.point then
		if #ns.Plan(active) == 0 then
			Print(string.format("du har %d talangpoäng att sätta och ingen plan%s. /bov gör en.", pr.unspent, spec))
		else
			Print(string.format("du har %d talangpoäng att sätta; planen%s tar slut här. /bov lägger till fler.", pr.unspent, spec))
		end
		return
	end
	local text = string.format("du har %d talangpoäng att sätta. Nästa enligt planen%s: %s.", pr.unspent, spec, ns.PointText(pr.point, pr.rank))
	if #pr.off > 0 then text = text .. " |cffff8040Dina talanger avviker från planen (/bov).|r" end
	Print(text)
end
ns.Remind = Remind

---------------------------------------------------------------------------
-- The game's talent window (retail's PlayerSpellsFrame.TalentsFrame, or
-- the older ClassTalentFrame.TalentsTab): the planned rank by each button,
-- the next talent glowing, and a button to the planner. The buttons are
-- only given textures of our own; nothing of theirs is changed.

local marks = {}
local talentsFrame

local function Mark(button)
	local m = marks[button]
	if m then return m end
	m = {}
	m.bg = button:CreateTexture(nil, "OVERLAY", nil, 6)
	m.bg:SetColorTexture(0, 0, 0, 0.8)
	m.bg:SetPoint("TOPLEFT", button, "TOPLEFT", -4, 4)
	m.bg:SetSize(16, 14)
	m.text = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	m.text:SetDrawLayer("OVERLAY", 7)
	m.text:SetPoint("CENTER", m.bg, "CENTER", 0, 0)
	m.glow = button:CreateTexture(nil, "OVERLAY", nil, 5)
	m.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	m.glow:SetBlendMode("ADD")
	m.glow:SetPoint("TOPLEFT", -6, 6)
	m.glow:SetPoint("BOTTOMRIGHT", 6, -6)
	m.glow:SetVertexColor(0.3, 1, 0.3)
	marks[button] = m
	return m
end

function ns.RefreshTalentFrame()
	local f = talentsFrame
	if not f or not f:IsVisible() or not f.GetTalentButtonByNodeID then return end
	for _, m in pairs(marks) do
		m.bg:Hide()
		m.text:Hide()
		m.glow:Hide()
	end
	if not next(ns.nodes) then return end
	local planned = ns.Totals((ns.ActiveSpec()))
	local pr = ns.Progress()
	for node, want in pairs(planned) do
		local ok, button = pcall(f.GetTalentButtonByNodeID, f, node)
		if ok and button and button.CreateTexture then
			local m = Mark(button)
			local have = pr.ranks[node] or 0
			m.text:SetText(want)
			if have >= want then m.text:SetTextColor(0.6, 0.6, 0.6) else m.text:SetTextColor(0.3, 1, 0.3) end
			m.bg:Show()
			m.text:Show()
		end
	end
	if pr.point and pr.unspent > 0 then
		local ok, button = pcall(f.GetTalentButtonByNodeID, f, pr.point.node)
		if ok and button and button.CreateTexture then Mark(button).glow:Show() end
	end
end

local function HookTalentFrame()
	local f = (PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame) or (ClassTalentFrame and ClassTalentFrame.TalentsTab)
	if talentsFrame or not f then return end
	talentsFrame = f
	f:HookScript("OnShow", function()
		C_Timer.After(0, function()
			ns.Load()
			ns.RefreshTalentFrame()
		end)
	end)
	local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	b:SetSize(100, 22)
	-- Left of the game's talent search box, which sits in the top right corner.
	if f.SearchBox then
		b:SetPoint("RIGHT", f.SearchBox, "LEFT", -12, 0)
	else
		b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
	end
	-- One strata above the talent window: some of its own frames cover the
	-- spot left of the search box and took the clicks.
	local above = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG", DIALOG = "FULLSCREEN" }
	b:SetFrameStrata(above[f:GetFrameStrata()] or "HIGH")
	if b.SetFixedFrameStrata then b:SetFixedFrameStrata(true) end
	b:SetFrameLevel(f:GetFrameLevel() + 50)
	b:SetText("Boverket")
	b:SetScript("OnClick", function() ns.ToggleWindow() end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Boverket: din talangplan")
		GameTooltip:AddLine("Siffran vid en talang är planerad rang; grön = kvar att ta. Talangen som lyser är nästa.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Events.

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED",
	"TRAIT_NODE_CHANGED", "TRAIT_TREE_CURRENCY_INFO_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "PLAYER_REGEN_ENABLED",
	"ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
	"PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_LIST_UPDATED" }) do
	pcall(events.RegisterEvent, events, event)
end

local pending, lastActive
local function Soon(delay, force)
	if pending then return end
	pending = true
	C_Timer.After(delay, function()
		pending = nil
		ns.Load()
		-- After a spec switch the planner follows the new spec.
		local active = ns.ActiveSpec()
		if lastActive and active ~= lastActive then ns.viewSpec = nil end
		lastActive = active
		Changed()
		Remind(force)
	end)
end

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == "Boverket" then
			BoverketDB = BoverketDB or {}
			BoverketCharDB = BoverketCharDB or {}
			db, char = BoverketDB, BoverketCharDB
			if db.remind == nil then db.remind = true end
			-- 0.1 saved points by Classic tab and index, which Forever
			-- never had; only node points are kept. 0.1's one plan
			-- (char.plan) is spec 1's.
			char.plans = char.plans or {}
			if char.plan then
				local plan = {}
				for _, p in ipairs(char.plan) do if p.node then table.insert(plan, p) end end
				char.plans[1] = plan
				char.plan = nil
			end
			char.plans[1] = char.plans[1] or {}
			char.plans[2] = char.plans[2] or {}
		elseif arg1 == "Blizzard_PlayerSpells" or arg1 == "Blizzard_ClassTalentUI" then
			HookTalentFrame()
		end
	elseif event == "PLAYER_LOGIN" then
		HookTalentFrame()
		C_Timer.After(5, function() Soon(0) end)
	else
		Soon(1)
	end
end)

---------------------------------------------------------------------------
-- /bov dump: Forever has no Classic talent functions but retail's
-- C_ClassTalents and C_Traits. This saves what they return for your
-- character into BoverketDB.dump (written at /reload), to learn how the
-- three trees are laid out there.

local function Copy(v, depth)
	if type(v) ~= "table" then
		if issecretvalue and issecretvalue(v) then return "<secret>" end
		if type(v) == "function" or type(v) == "userdata" then return "<" .. type(v) .. ">" end
		return v
	end
	if depth <= 0 then return "<table>" end
	local out = {}
	for k, x in pairs(v) do out[tostring(k)] = Copy(x, depth - 1) end
	return out
end

local function Call(out, key, f, ...)
	if type(f) ~= "function" then out[key] = "<missing>" return nil end
	local r = { pcall(f, ...) }
	if not r[1] then out[key] = "<error> " .. tostring(r[2]) return nil end
	table.remove(r, 1)
	out[key] = Copy(r, 6)
	return unpack(r)
end

function ns.Dump()
	local d = { at = date and date("%Y-%m-%d %H:%M:%S"), level = UnitLevel("player"), class = select(2, UnitClass("player")) }
	local CT, T = C_ClassTalents, C_Traits
	d.ctKeys, d.traitsKeys = {}, {}
	for k in pairs(CT or {}) do table.insert(d.ctKeys, k) end
	for k in pairs(T or {}) do table.insert(d.traitsKeys, k) end
	table.sort(d.ctKeys)
	table.sort(d.traitsKeys)
	d.frames = {}
	for k, v in pairs(_G) do
		if type(k) == "string" and type(v) == "table" and (k:find("Talent") or k:find("PlayerSpells")) and #d.frames < 80 then
			table.insert(d.frames, k)
		end
	end
	d.calls = {}
	local c = d.calls
	if GetSpecialization then Call(c, "GetSpecialization", GetSpecialization) end
	for _, name in ipairs({ "GetActiveSpecGroup", "GetNumSpecGroups", "GetActiveTalentGroup", "GetNumTalentGroups" }) do
		Call(c, name, _G[name])
	end
	local SI = C_SpecializationInfo
	d.specInfoKeys = {}
	for k in pairs(SI or {}) do table.insert(d.specInfoKeys, k) end
	table.sort(d.specInfoKeys)
	if SI then
		Call(c, "SI.GetActiveSpecGroup", SI.GetActiveSpecGroup)
		Call(c, "SI.GetNumSpecGroups", SI.GetNumSpecGroups)
	end
	local configID = CT and Call(c, "GetActiveConfigID", CT.GetActiveConfigID)
	if CT then
		Call(c, "GetActiveSpecID", CT.GetActiveSpecID)
		Call(c, "GetStarterBuildActive", CT.GetStarterBuildActive)
		Call(c, "GetHasStarterBuild", CT.GetHasStarterBuild)
		Call(c, "GetTraitTreeForSpec", CT.GetTraitTreeForSpec, CT.GetActiveSpecID and CT.GetActiveSpecID() or 0)
	end
	if T and T.GetConfigIDBySystemID then Call(c, "GetConfigIDBySystemID1", T.GetConfigIDBySystemID, 1) end
	if not T or not configID then
		BoverketDB.dump = d
		Print("ingen aktiv talangkonfiguration (configID); sparat det som fanns. /reload och säg till Claude.")
		return
	end
	local info = Call(c, "GetConfigInfo", T.GetConfigInfo, configID)
	local treeIDs = info and info.treeIDs or {}
	d.trees = {}
	local nodesSeen = 0
	for _, treeID in ipairs(treeIDs) do
		local tr = {}
		d.trees[tostring(treeID)] = tr
		Call(tr, "GetTreeInfo", T.GetTreeInfo, configID, treeID)
		Call(tr, "GetTreeCurrencyInfo", T.GetTreeCurrencyInfo, configID, treeID, false)
		Call(tr, "GetTraitSystemFlags", T.GetTraitSystemFlags, configID)
		local nodes = T.GetTreeNodes and T.GetTreeNodes(treeID) or {}
		tr.nodeCount = #nodes
		tr.nodes = {}
		for _, nodeID in ipairs(nodes) do
			local n = {}
			local ni = Call(n, "info", T.GetNodeInfo, configID, nodeID)
			ni = ni or {}
			n.entries = {}
			for _, entryID in ipairs(ni.entryIDs or {}) do
				local e = {}
				local ei = Call(e, "entry", T.GetEntryInfo, configID, entryID)
				if ei and ei.definitionID then
					local di = Call(e, "definition", T.GetDefinitionInfo, ei.definitionID)
					if di and di.spellID and C_Spell and C_Spell.GetSpellName then e.spellName = C_Spell.GetSpellName(di.spellID) end
				end
				n.entries[tostring(entryID)] = e
			end
			for _, condID in ipairs(ni.conditionIDs or {}) do
				n.conditions = n.conditions or {}
				Call(n.conditions, tostring(condID), T.GetConditionInfo, configID, condID)
			end
			tr.nodes[tostring(nodeID)] = n
			nodesSeen = nodesSeen + 1
		end
	end
	BoverketDB.dump = d
	Print(string.format("sparat %d träd och %d noder. Gör /reload och säg till Claude.", #treeIDs, nodesSeen))
end

---------------------------------------------------------------------------
-- Slash commands.

SLASH_BOVERKET1 = "/bov"
SLASH_BOVERKET2 = "/boverket"
SLASH_BOVERKET3 = "/talang"
SlashCmdList.BOVERKET = function(msg)
	msg = strtrim((msg or ""):lower())
	if msg == "" then
		ns.ToggleWindow()
	elseif msg == "påminn" or msg == "paminn" then
		db.remind = not db.remind
		Print(db.remind and "säger till i chatten när du har ett talangpoäng att sätta." or "säger inte längre till om talangpoäng.")
	elseif msg == "nästa" or msg == "nasta" then
		if not ns.Load() then Print("kunde inte läsa dina talanger (/bov test).") return end
		local pr = ns.Progress()
		if pr.unspent > 0 then
			Remind(true)
		elseif pr.point then
			Print("nästa talang enligt planen: " .. ns.PointText(pr.point, pr.rank) .. " (inga poäng att sätta nu).")
		else
			Print("planen har inget mer att lära.")
		end
	elseif msg == "lär" or msg == "lar" then
		if ns.Load() then ns.LearnNext() end
	elseif msg == "dump" then
		local ok, err = pcall(ns.Dump)
		if not ok then Print("dump misslyckades: " .. tostring(err)) end
	elseif msg == "test" then
		Print(string.format("C_ClassTalents %s, C_Traits %s, configID %s, talangfönstret %s.",
			tostring(C_ClassTalents ~= nil), tostring(C_Traits ~= nil), tostring(ns.ConfigID()),
			talentsFrame and "hittat" or "inte öppnat än"))
		local active, from = ns.ActiveSpec()
		Print(string.format("aktiv spec %d (från %s); spec 1 har %d poäng planerade, spec 2 %d.",
			active, from, #ns.Plan(1), #ns.Plan(2)))
		if ns.Load() then
			for t, tab in ipairs(ns.tabs) do Print(string.format("träd %d: %s, %d talanger, %d kolumner.", t, tab.name, tab.count, tab.cols)) end
			local pr = ns.Progress()
			Print(string.format("lärda %d, att sätta %d, planerade %d, avvikande %d.", pr.learned, pr.unspent, #ns.Plan(active), #pr.off))
		else
			Print("kunde inte läsa talangträden.")
		end
	else
		Print("/bov öppnar planen: vänsterklicka en talang för att lägga ett poäng (i den ordning du ska ta dem), högerklicka för att ta bort. "
			.. "/bov nästa säger vilken talang som är nästa, /bov lär lär den, /bov påminn slår av eller på påminnelsen i chatten, /bov test visar vad klienten har.")
	end
end
