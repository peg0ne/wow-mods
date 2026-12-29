-- Polisen: bounties (0.6). A member promises gold for killing a hostile
-- player a number of times. Each time someone in the guild kills that player
-- (see Victories in Core.lua) it counts by itself and whoever placed the
-- bounty is told, at once or the next time they log in; when the last kill
-- is in, they are told who to pay. The gold is for the whole bounty, shared
-- by how many of the kills each member made. It is a promise: addons can't
-- send money, so the placer mails it.
--
-- Guild channel (0.5 and older ignore these):
--   W;id;by;name;guid;class;gold;need;stamp;withdrawn   a bounty; need is
--                   the kills it takes, withdrawn is when its placer took it
--                   back, or 0
--   H;id;killer;stamp   one kill that counts towards it
--   Q;digest        I just logged in and this is what my bounties add up to;
--                   somebody whose don't match sends all of theirs, then
--   V;asker         that was everything. The asker then sends what was
--                   missing or out of date in the answer.
--
-- A bounty only ever gains kills or is withdrawn, and whether it is finished
-- is worked out from those, so it doesn't matter in which order members hear
-- about things.
--
-- db.bounties[id] = { id, by, name, guid, class, gold, need, time, withdrawn,
-- hits = { { killer, time }, ... } } plus three fields only this computer
-- knows: mine (placed on this account), told (how many of the kills its
-- placer has been told about) and paid (who has got their gold, see Mail.lua).

local _, ns = ...

local OPEN_DAYS = 30       -- how long a bounty stands
local KEEP_DAYS = 45       -- closed ones stay longer, for placers who are away
local MAX_GOLD = 100000
local MAX_NEED = 20
local SAME_KILL = 60       -- groupmates' reports this close are one kill
local WARN_EVERY = 300

local answered = {}        -- asker -> GetTime() when somebody answered
local answer               -- the messages we get while being answered, as a set
local warned = {}

local function Expired(b)
	return b.time < ns.Now() - KEEP_DAYS * 86400
end

-- The kills that count, oldest first, and when the last one needed was made
-- (nil until then).
local function Progress(b)
	table.sort(b.hits, function(x, y)
		if x.time ~= y.time then return x.time < y.time end
		return x.killer < y.killer
	end)
	local list = {}
	for _, hit in ipairs(b.hits) do
		if #list < b.need and not (b.withdrawn and hit.time >= b.withdrawn) then table.insert(list, hit) end
	end
	return list, #list >= b.need and list[#list].time or nil
end
ns.BountyProgress = Progress

local function IsOpen(b)
	if b.withdrawn or b.time < ns.Now() - OPEN_DAYS * 86400 then return false end
	local _, done = Progress(b)
	return not done
end
ns.BountyOpen = IsOpen

function ns.GoldText(gold)
	return gold > 0 and gold .. " guld" or "bara äran"
end

local function Times(n)
	return n == 1 and "1 gång" or n .. " gånger"
end

-- What each member has earned: { { name, kills, gold }, ... }, most kills
-- first. Gold that doesn't divide evenly goes to the first.
function ns.BountyShares(b)
	local list, by, left = {}, {}, b.gold
	for _, hit in ipairs((Progress(b))) do
		local share = by[hit.killer]
		if not share then
			share = { name = hit.killer, kills = 0 }
			by[hit.killer] = share
			table.insert(list, share)
		end
		share.kills = share.kills + 1
	end
	table.sort(list, function(x, y)
		if x.kills ~= y.kills then return x.kills > y.kills end
		return x.name < y.name
	end)
	for _, share in ipairs(list) do
		share.gold = math.floor(b.gold * share.kills / b.need)
		left = left - share.gold
	end
	if list[1] and select(2, Progress(b)) then list[1].gold = list[1].gold + left end
	return list
end

local function Matches(b, guid, name)
	if b.guid and guid then return b.guid == guid end
	return name ~= nil and b.name:lower() == name:lower()
end

-- The open bounties on a player: the list and the gold together; nil if none.
function ns.BountiesOn(guid, name)
	local list, gold = {}, 0
	for _, b in pairs(ns.db.bounties) do
		if IsOpen(b) and Matches(b, guid, name) then
			table.insert(list, b)
			gold = gold + b.gold
		end
	end
	if #list > 0 then return list, gold end
end

-- Open ones first, the most gold at the top; then the closed, newest first.
function ns.Bounties()
	local list = {}
	for _, b in pairs(ns.db.bounties) do table.insert(list, b) end
	table.sort(list, function(a, b)
		local ao, bo = IsOpen(a), IsOpen(b)
		if ao ~= bo then return ao end
		if ao and a.gold ~= b.gold then return a.gold > b.gold end
		local at = select(2, Progress(a)) or a.withdrawn or a.time
		local bt = select(2, Progress(b)) or b.withdrawn or b.time
		if at ~= bt then return at > bt end
		return a.id < b.id
	end)
	return list
end

function ns.BountyIsMine(b)
	return b.mine or ns.IsMe(b.by)
end

local function Wire(b)
	return string.format("W;%s;%s;%s;%s;%s;%d;%d;%d;%d", ns.Clean(b.id), ns.Clean(b.by), ns.Clean(b.name), b.guid or "",
		b.class or "", b.gold, b.need, b.time, b.withdrawn or 0)
end

local function HitWire(b, hit)
	return string.format("H;%s;%s;%d", ns.Clean(b.id), ns.Clean(hit.killer), hit.time)
end

-- Everything we know, as the messages that say it: a bounty before its kills.
local function Messages()
	local list = {}
	for _, b in pairs(ns.db.bounties) do
		if not Expired(b) then
			table.insert(list, Wire(b))
			for _, hit in ipairs(b.hits) do table.insert(list, HitWire(b, hit)) end
		end
	end
	return list
end

local function Changed()
	if ns.RefreshWindow then ns.RefreshWindow() end
end

-- Counts a kill. Two reports close together are groupmates who both saw it:
-- the earliest stands, the same one on every computer. Returns whether it
-- was new.
local function AddHit(b, killer, stamp)
	for _, hit in ipairs(b.hits) do
		if math.abs(hit.time - stamp) < SAME_KILL then
			if stamp < hit.time or (stamp == hit.time and killer < hit.killer) then
				hit.killer, hit.time = killer, stamp
			end
			return false
		end
	end
	table.insert(b.hits, { killer = killer, time = stamp })
	return true
end

local function Banner(text)
	if ns.db.noCheer then return end
	if RaidNotice_AddMessage and RaidWarningFrame then
		RaidNotice_AddMessage(RaidWarningFrame, "Polisen: " .. text, { r = 1, g = 0.82, b = 0 }, 6)
	end
	ns.Fanfare()
end

-- Tells this player about new kills on their bounties, once each.
local function TellPlacer()
	for _, b in pairs(ns.db.bounties) do
		local hits, done = Progress(b)
		if #hits > (b.told or 0) and ns.BountyIsMine(b) then
			b.told = #hits
			local last, target = hits[#hits], ns.ClassText(b.class, b.name)
			if done then
				local pay = {}
				for _, share in ipairs(ns.BountyShares(b)) do
					if not ns.IsMe(share.name) and share.gold > 0 then
						table.insert(pay, string.format("%s till %s", ns.GoldText(share.gold), share.name))
					end
				end
				ns.Print(string.format("|cffffd100Din skottpeng är uppfylld!|r %s är fälld %s, senast av %s %s.%s", target,
					Times(b.need), ns.IsMe(last.killer) and "dig" or last.killer, ns.Ago(last.time),
					#pay > 0 and (" Skicka " .. table.concat(pay, ", ") .. " med posten: vid en brevlåda kan Polisen fylla i brevet.") or ""))
				Banner(string.format("Din skottpeng på %s är uppfylld!", b.name))
			else
				ns.Print(string.format("din skottpeng på %s: fälld %d av %s, senast av %s %s.", target, #hits, Times(b.need),
					ns.IsMe(last.killer) and "dig" or last.killer, ns.Ago(last.time)))
			end
		end
	end
end

-- What a kill did for somebody else's bounty.
local function Announce(b, mine)
	local hits, done = Progress(b)
	local target = ns.ClassText(b.class, b.name)
	if not done then
		if mine then ns.Print(string.format("skottpengen på %s från %s: fälld %d av %s.", target, b.by, #hits, Times(b.need))) end
		return
	end
	local share
	for _, s in ipairs(ns.BountyShares(b)) do
		if ns.IsMe(s.name) then share = s.gold end
	end
	local last = hits[#hits].killer
	ns.Print(string.format("|cffffd100Skottpengen är uppfylld:|r %s, senast fälld av %s.%s", target, ns.IsMe(last) and "dig" or last,
		share and string.format(" Din del: %s från %s, som får veta det.", ns.GoldText(share), b.by) or ""))
	if share then Banner(string.format("Skottpengen på %s: %s till dig!", b.name, ns.GoldText(share))) end
end

-- A victory was reported just now, mine or a guildmate's. Every member
-- counts it; the killer also sends it. Told a few seconds later, when
-- groupmates who report the same kill have agreed on whose it is.
function ns.SettleBounties(k, mine)
	local counted = {}
	for _, b in pairs(ns.db.bounties) do
		if IsOpen(b) and k.time >= b.time and Matches(b, k.guid, k.victim) and AddHit(b, k.killer, k.time) then
			if mine then ns.Send(HitWire(b, { killer = k.killer, time = k.time })) end
			table.insert(counted, b)
		end
	end
	if #counted == 0 then return end
	C_Timer.After(4, function()
		for _, b in ipairs(counted) do
			if not ns.BountyIsMine(b) then Announce(b, mine) end
		end
		TellPlacer()
	end)
	Changed()
end

-- Places a bounty. who = { name, guid, class }; need = kills it takes.
function ns.PlaceBounty(who, gold, need)
	local me = ns.Me() or UnitName("player")
	local stamp = ns.Now()
	-- The id is the placer and the second: step past one already taken.
	while ns.db.bounties[me .. ":" .. stamp] do stamp = stamp + 1 end
	local b = { id = me .. ":" .. stamp, by = me, name = who.name, guid = who.guid, class = who.class,
		gold = gold, need = need, time = stamp, hits = {}, mine = true }
	ns.db.bounties[b.id] = b
	ns.Send(Wire(b))
	ns.Print(string.format("du har utlyst en skottpeng på %s: %s för att fälla %s %s. Den gäller i %d dagar, och du får veta varje gång det händer.",
		ns.ClassText(b.class, b.name), ns.GoldText(gold), b.name, Times(need), OPEN_DAYS))
	Changed()
end

function ns.WithdrawBounty(id)
	local b = ns.db.bounties[id]
	if not b or not IsOpen(b) or not ns.BountyIsMine(b) then return end
	b.withdrawn = ns.Now()
	ns.Send(Wire(b))
	ns.Print(string.format("du har dragit tillbaka skottpengen på %s.", ns.ClassText(b.class, b.name)))
	Changed()
end

-- "50", "50g" or "50 guld" as whole gold, or nil.
function ns.ParseGold(text)
	local n = tonumber((text or ""):match("^%s*(%d+)%s*g?u?l?d?%s*$"))
	if n and n <= MAX_GOLD then return n end
end

-- "3" as a number of kills; 1 when left empty, nil when it makes no sense.
function ns.ParseNeed(text)
	if not text or text == "" then return 1 end
	local n = tonumber(text)
	if n and n >= 1 and n <= MAX_NEED then return math.floor(n) end
end

-- /polisen skottpeng 50 [x3] [name]; without a name, on your target.
function ns.BountyCommand(rest)
	local amount, name = rest:match("^(%d+)%s*(.-)$")
	-- "50 guld x3", "50g x3", "50 3x" mean the same as "50 x3".
	name = name and (name .. " "):gsub("^[gG]%s+", ""):gsub("^[gG]uld%s+", "")
	name = name and strtrim(name)
	local times, after = (name or ""):match("^[xX](%d+)%s*(.-)$")
	if not times then times, after = (name or ""):match("^(%d+)[xX]%s*(.-)$") end
	if times then name = after end
	local gold, need = ns.ParseGold(amount), ns.ParseNeed(times)
	if not gold or not need then
		ns.Print(string.format("så här: /polisen skottpeng 50 x3 med den fientliga spelaren som mål, eller /polisen skottpeng 50 x3 Namn Efternamn. x3 är hur många gånger spelaren ska fällas (högst %d, utan blir det en gång). Högst %d guld.", MAX_NEED, MAX_GOLD))
		return
	end
	if name ~= "" then
		local known = ns.KnownPlayer(name)
		if not known then ns.Print("ingen i registret heter " .. name .. ", så namnet måste vara rättstavat för att det ska räknas.") end
		ns.PlaceBounty(known or { name = name }, gold, need)
		return
	end
	local Plain = ns.Plain
	local target = UnitExists("target") and Plain(UnitIsPlayer("target")) and Plain(UnitName("target"))
	if not target then
		ns.Print("välj en fientlig spelare som mål, eller skriv namnet: /polisen skottpeng 50 Namn Efternamn.")
		return
	end
	local theirs, ours = Plain(UnitFactionGroup("target")), Plain(UnitFactionGroup("player"))
	if theirs and theirs == ours then
		ns.Print("skottpengar gäller bara spelare i den andra fraktionen.")
		return
	end
	local _, class = UnitClass("target")
	ns.PlaceBounty({ name = target, guid = Plain(UnitGUID("target")), class = Plain(class) }, gold, need)
end

-- Somebody with a bounty but no reports is close (reported players get the
-- ordinary warning, which mentions the bounty).
function ns.BountySeen(guid, name)
	local list, gold = ns.BountiesOn(guid, name)
	if not list then return end
	local key = guid or name
	if GetTime() - (warned[key] or -999) < WARN_EVERY then return end
	warned[key] = GetTime()
	local text = string.format("%s är i närheten! Skottpeng: %s.", list[1].name, ns.GoldText(gold))
	ns.Print(text)
	if ns.db.alarm and RaidNotice_AddMessage and RaidWarningFrame then
		RaidNotice_AddMessage(RaidWarningFrame, "Polisen: " .. text, { r = 1, g = 0.82, b = 0 })
	end
end

---------------------------------------------------------------------------
-- The guild channel.

-- One number for everything we know, the same for members who know the same.
local function Digest()
	local sum = 0
	for _, text in ipairs(Messages()) do
		local h = 0
		for i = 1, #text do h = (h * 31 + text:byte(i)) % 1000003 end
		sum = (sum + h) % 1000003
	end
	return sum
end

local function OnBounty(sender, f)
	local gold, need, stamp, withdrawn = tonumber(f[7]), ns.ParseNeed(f[8]), tonumber(f[9]), tonumber(f[10])
	if (f[2] or "") == "" or (f[3] or "") == "" or (f[4] or "") == "" or not gold or not need or not stamp or not withdrawn then return end
	if gold < 0 or gold > MAX_GOLD or stamp > ns.Now() + 3600 then return end
	local new = { id = f[2], by = f[3], name = f[4], guid = f[5] ~= "" and f[5] or nil, class = f[6] ~= "" and f[6] or nil,
		gold = math.floor(gold), need = need, time = stamp, hits = {} }
	if Expired(new) then return end
	local b = ns.db.bounties[new.id]
	if not b then
		b = new
		ns.db.bounties[b.id] = b
		-- Just placed, by the one who sent it: news. Else it is catching up.
		if withdrawn == 0 and sender == b.by and ns.Now() - stamp < 60 and not ns.db.quiet then
			ns.Print(string.format("%s har utlyst en skottpeng på %s: %s för att fälla %s %s.", b.by,
				ns.ClassText(b.class, b.name), ns.GoldText(b.gold), b.name, Times(b.need)))
		end
	end
	if withdrawn > 0 then b.withdrawn = math.min(b.withdrawn or withdrawn, withdrawn) end
	Changed()
end

local function OnHit(f)
	local b, stamp = ns.db.bounties[f[2] or ""], tonumber(f[4])
	if not b or (f[3] or "") == "" or not stamp or stamp < b.time then return end
	AddHit(b, f[3], stamp)
	C_Timer.After(4, TellPlacer)
	Changed()
end

local function OnQuestion(sender, digest)
	if tonumber(digest) == Digest() then return end
	local asked = GetTime()
	C_Timer.After(1 + math.random() * 4, function()
		-- Somebody else was quicker.
		if (answered[sender] or -1) >= asked then return end
		answered[sender] = GetTime()
		for _, text in ipairs(Messages()) do ns.Send(text) end
		ns.Send("V;" .. sender)
	end)
end

local function OnAnswered(asker)
	answered[asker or ""] = GetTime()
	if not answer or not ns.IsMe(asker) then return end
	local got = answer
	answer = nil
	for _, text in ipairs(Messages()) do
		if not got[text] then ns.Send(text) end
	end
end

-- Returns whether the message was one of ours.
function ns.OnBountyMessage(sender, f)
	if answer and (f[1] == "W" or f[1] == "H") then answer[table.concat(f, ";")] = true end
	if f[1] == "W" then OnBounty(sender, f)
	elseif f[1] == "H" then OnHit(f)
	elseif f[1] == "Q" then OnQuestion(sender, f[2])
	elseif f[1] == "V" then OnAnswered(f[2])
	else return false end
	return true
end

-- Some seconds after login, when the guild roster is known.
function ns.StartBounties()
	for id, b in pairs(ns.db.bounties) do
		-- Kept while its placer still owes for it (see Mail.lua).
		if Expired(b) and not ns.BountyOwed(b) then ns.db.bounties[id] = nil end
	end
	if not ns.InOurGuild() then return end
	TellPlacer()
	answer = {}
	ns.Send("Q;" .. Digest())
end
