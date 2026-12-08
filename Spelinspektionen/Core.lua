-- Spelinspektionen: what the Darkmoon Faire's ticket turn-ins cost.
--
-- Every repeatable turn-in at the Faire (four NPCs, five tiers each, and a
-- second tier-5 item for Yebb Neblegear) wants a stack of one item for a
-- number of Darkmoon Faire Prize Tickets. For each, the price of one item
-- is the cheaper of:
--   - the auction house, from Auctionator's latest scan;
--   - making it yourself, when Konsumentverket has the recipe saved for any
--     of your characters (its saved data is only read): each reagent at the
--     cheaper of a vendor (Konsumentverket's and Bokföring's notes) and the
--     auction house.
-- The list is sorted by price per ticket, cheapest first.
--
-- The item IDs and quests come from Questie's Classic database. How many
-- items a quest wants and how many tickets it gives come from guides, so
-- they are marked "*" until you see the quest in game: the turn-in window
-- shows both, and they are saved (SpelinspektionenDB.learned).

local _, ns = ...

local TICKET = 19182 -- Darkmoon Faire Prize Ticket

local NPC = {
	smith = "Kerri Hicks (smide)",
	eng = "Rinling (ingenjörskonst)",
	leather = "Chronos (läderarbete)",
	drops = "Yebb Neblegear (byten från djur)",
}

-- { item, count, tickets, group, quests }: the quests are the base quest and,
-- for tier 5, the "More ..." one offered once the base one is done.
ns.TURNINS = {
	{ item = 3240, count = 10, tickets = 1, group = "smith", tier = 1, quests = { 7889 } },
	{ item = 3486, count = 7, tickets = 4, group = "smith", tier = 2, quests = { 7890 } },
	{ item = 3835, count = 3, tickets = 8, group = "smith", tier = 3, quests = { 7891 } },
	{ item = 7945, count = 3, tickets = 12, group = "smith", tier = 4, quests = { 7892 } },
	{ item = 12644, count = 8, tickets = 20, group = "smith", tier = 5, quests = { 7893, 7939 } },
	{ item = 4363, count = 3, tickets = 1, group = "eng", tier = 1, quests = { 7894 } },
	{ item = 4375, count = 7, tickets = 4, group = "eng", tier = 2, quests = { 7895 } },
	{ item = 9313, count = 36, tickets = 8, group = "eng", tier = 3, quests = { 7896 } },
	{ item = 11590, count = 6, tickets = 12, group = "eng", tier = 4, quests = { 7897 } },
	{ item = 15994, count = 6, tickets = 20, group = "eng", tier = 5, quests = { 7898, 7942 } },
	{ item = 2309, count = 3, tickets = 1, group = "leather", tier = 1, quests = { 7881 } },
	{ item = 2314, count = 3, tickets = 4, group = "leather", tier = 2, quests = { 7882 } },
	{ item = 5739, count = 3, tickets = 8, group = "leather", tier = 3, quests = { 7883 } },
	{ item = 8185, count = 1, tickets = 12, group = "leather", tier = 4, quests = { 7884 } },
	{ item = 15564, count = 8, tickets = 20, group = "leather", tier = 5, quests = { 7885, 7941 } },
	{ item = 5134, count = 5, tickets = 1, group = "drops", tier = 1, quests = { 7899 } },
	{ item = 11407, count = 5, tickets = 4, group = "drops", tier = 2, quests = { 7900 } },
	{ item = 4582, count = 5, tickets = 8, group = "drops", tier = 3, quests = { 7901 } },
	{ item = 5117, count = 5, tickets = 12, group = "drops", tier = 4, quests = { 7902 } },
	{ item = 11404, count = 10, tickets = 20, group = "drops", tier = 5, quests = { 7903, 7943 } },
	{ item = 19933, count = 10, tickets = 20, group = "drops", tier = 5, quests = { 8222, 8223 } },
}
ns.NPC = NPC

local byQuest = {}
for _, t in ipairs(ns.TURNINS) do
	for _, q in ipairs(t.quests) do byQuest[q] = t end
end

local CALLER = "Spelinspektionen"
local db

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffcc66ffSpelinspektionen:|r " .. text)
end
ns.Print = Print

---------------------------------------------------------------------------
-- Items and prices.

function ns.Money(copper)
	copper = math.floor((copper or 0) + 0.5)
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local parts = {}
	if g > 0 then table.insert(parts, g .. "|cffffd700g|r") end
	if s > 0 then table.insert(parts, s .. "|cffc7c7cfs|r") end
	if c > 0 or #parts == 0 then table.insert(parts, c .. "|cffeda55fc|r") end
	return table.concat(parts, " ")
end

local asked = {}
function ns.ItemName(item)
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item)
	if name then return name, true end
	if not asked[item] and C_Item and C_Item.RequestLoadItemDataByID then
		asked[item] = true
		C_Item.RequestLoadItemDataByID(item)
	end
	return "föremål " .. item, false
end

function ns.Have(item)
	if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(item) or 0 end
	return GetItemCount and GetItemCount(item) or 0
end

-- The auction house's lowest price for one, or nil.
function ns.AHPrice(item)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not api or not api.GetAuctionPriceByItemID then return end
	local ok, price = pcall(api.GetAuctionPriceByItemID, CALLER, item)
	if ok and type(price) == "number" and price > 0 then return price end
end

-- A vendor's price for one, from Konsumentverket's or Bokföring's notes.
function ns.VendorPrice(item)
	for _, saved in ipairs({ KonsumentverketDB, BokforingDB }) do
		local p = type(saved) == "table" and type(saved.vendor) == "table" and saved.vendor[item]
		if type(p) == "number" and p > 0 then return p end
	end
end

-- What a reagent costs to buy, and where ("handlare" or "AH"), or nil.
function ns.ReagentCost(item)
	local v, a = ns.VendorPrice(item), ns.AHPrice(item)
	if v and (not a or v <= a) then return v, "handlare" end
	if a then return a, "AH" end
end

-- A recipe making item that Konsumentverket saved for any character:
-- recipe, "Name-Realm" of a character who knows it. Read only.
function ns.Recipe(item)
	local saved = type(KonsumentverketDB) == "table" and KonsumentverketDB.chars
	if type(saved) ~= "table" then return end
	local me = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
	local found, who
	for char, professions in pairs(saved) do
		if type(professions) == "table" then
			for _, prof in pairs(professions) do
				for _, rec in pairs(type(prof) == "table" and type(prof.recipes) == "table" and prof.recipes or {}) do
					if type(rec) == "table" and rec.item == item and type(rec.reagents) == "table" then
						-- Your own character first.
						if not found or char == me then found, who = rec, char end
					end
				end
			end
		end
	end
	return found, who
end

-- What one costs to make: cost per item and the parts
-- ({ item, n, each, kind }), or nil, parts when a reagent has no price.
function ns.CraftCost(item)
	local rec, who = ns.Recipe(item)
	if not rec then return end
	local total, parts, known = 0, {}, true
	local qty = (type(rec.qty) == "number" and rec.qty > 0) and rec.qty or 1
	for _, r in ipairs(rec.reagents) do
		local each, kind = ns.ReagentCost(r[1])
		table.insert(parts, { item = r[1], n = r[2], each = each, kind = kind })
		if each then total = total + each * r[2] else known = false end
	end
	return known and total / qty or nil, parts, who, qty
end

-- Everything about one turn-in, for the window: count and tickets (learned
-- in game when seen; countGuessed/ticketsGuessed until then), have, ah and craft per item, best per item and how
-- ("AH" or "tillverka"), set (the whole stack), perTicket, toBuy (what the
-- items still missing from your bags cost).
function ns.Figures(t)
	local learned = db and db.learned[t.quests[1]] or {}
	local f = { t = t, count = learned.count or t.count, tickets = learned.tickets or t.tickets }
	f.countGuessed, f.ticketsGuessed = not learned.count, not learned.tickets
	f.have = ns.Have(t.item)
	f.ah = ns.AHPrice(t.item)
	f.craft, f.parts, f.who, f.qty = ns.CraftCost(t.item)
	if f.ah and (not f.craft or f.ah <= f.craft) then
		f.best, f.how = f.ah, "AH"
	elseif f.craft then
		f.best, f.how = f.craft, "tillverka"
	end
	if f.best then
		f.set = f.best * f.count
		f.perTicket = f.set / f.tickets
		f.toBuy = f.best * math.max(0, f.count - f.have)
	end
	return f
end

---------------------------------------------------------------------------
-- Learning counts and tickets from the quest window.

-- The quest window's item in slot i of kind ("required"/"reward"): id, count.
local function QuestItem(kind, i)
	local _, _, count, _, _, id = GetQuestItemInfo(kind, i)
	if not id and GetQuestItemLink then
		local link = GetQuestItemLink(kind, i)
		id = link and tonumber(link:match("item:(%d+)"))
	end
	return id, count
end

local function Learn(kind)
	local quest = GetQuestID and GetQuestID()
	local t = quest and byQuest[quest]
	if not t or not db then return end
	local key = t.quests[1]
	local l = db.learned[key] or {}
	if kind == "required" and GetNumQuestItems then
		for i = 1, GetNumQuestItems() or 0 do
			local id, count = QuestItem("required", i)
			if id == t.item and type(count) == "number" and count > 0 then l.count = count end
		end
	elseif kind == "reward" and GetNumQuestRewards then
		for i = 1, GetNumQuestRewards() or 0 do
			local id, count = QuestItem("reward", i)
			if id == TICKET and type(count) == "number" and count > 0 then l.tickets = count end
		end
	end
	db.learned[key] = l
	if ns.RefreshWindow then ns.RefreshWindow() end
end

---------------------------------------------------------------------------
-- An Auctionator shopping list for what is missing.

local function SearchString(name, count)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and api.ConvertToSearchString then
		local ok, text = pcall(api.ConvertToSearchString, CALLER, { searchString = name, isExact = true, quantity = count })
		if ok and text then return text end
	end
	return "\"" .. name .. "\""
end

function ns.Shop(t)
	local f = ns.Figures(t)
	local need = math.max(0, f.count - f.have)
	local name, loaded = ns.ItemName(t.item)
	if not loaded then
		Print("föremålet laddas, försök igen om en sekund.")
		return
	end
	if need == 0 then
		Print(string.format("du har redan %d x %s i väskorna.", f.count, name))
		return
	end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	local listName = string.format("Spelinspektionen: %s x%d", name, need)
	if api and api.CreateShoppingList and pcall(api.CreateShoppingList, CALLER, listName, { SearchString(name, need) }) then
		Print(string.format("Auctionator-listan \"%s\": öppna Shopping i Auctionator och välj listan.", listName))
	else
		Print(string.format("kunde inte göra en Auctionator-lista; köp %d x %s själv.", need, name))
	end
	if f.how == "tillverka" then
		Print("det är billigare att tillverka dem själv (se fönstret).")
	end
end

---------------------------------------------------------------------------
-- Events and the command.

local redrawPending = false
local function RedrawSoon()
	if redrawPending or not ns.RefreshWindow then return end
	redrawPending = true
	C_Timer.After(0.5, function()
		redrawPending = false
		ns.RefreshWindow()
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_DETAIL",
	"GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= "Spelinspektionen" then return end
		SpelinspektionenDB = SpelinspektionenDB or {}
		db = SpelinspektionenDB
		db.learned = db.learned or {}
		return
	end
	if not db then return end
	if event == "QUEST_PROGRESS" then
		Learn("required")
	elseif event == "QUEST_COMPLETE" or event == "QUEST_DETAIL" then
		Learn("reward")
	else
		RedrawSoon()
	end
end)

SLASH_SPELINSPEKTIONEN1 = "/spel"
SLASH_SPELINSPEKTIONEN2 = "/dmf"
SlashCmdList.SPELINSPEKTIONEN = function(msg)
	msg = strtrim(msg or ""):lower()
	if not db then return end
	if msg == "" then
		ns.ToggleWindow()
	else
		Print("/spel visar vad Darkmoon Faires inlämningar kostar per biljett, billigast först: auktionshusets pris (Auctionators senaste skanning) eller vad dina egna recept kostar att tillverka (Konsumentverket), det som är billigast. Högerklicka på en rad för en inköpslista i Auctionator.")
	end
end
