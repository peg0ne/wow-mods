-- Lantmäteriet: the nodes the guild knows, as pins on the world map and the
-- minimap. A pin is the node's icon, bright when you can gather it and dim
-- when your skill is too low; hover it for the name, what it needs and who
-- found it when. Only your own professions' nodes unless /lm alla.
--
-- World map: like Eniro's dots, a node on a zone map also shows on the
-- continent (through C_Map.GetMapRectOnMap), and on OpenMap's stitched map
-- through OpenMapAPI. Minimap: nodes on the map you are on, placed by their
-- distance in yards; the minimap's size in yards depends on its zoom and
-- on whether you are indoors.

local _, ns = ...

---------------------------------------------------------------------------
-- Shared.

local function Look(icon, node)
	local kind, need = ns.NodeInfo(node.name)
	icon:SetTexture(ns.ICON[kind])
	local can = ns.CanGather(ns.Status(kind, need))
	icon:SetDesaturated(not can)
	icon:SetAlpha(can and 1 or 0.5)
end

local function Ago(t)
	local days = math.floor((GetServerTime() - (t or 0)) / 86400)
	if days <= 0 then return "i dag" end
	if days == 1 then return "i går" end
	return days .. " dagar sedan"
end

local function Tip(self)
	local node = self.node
	if not node then return end
	local kind, need = ns.NodeInfo(node.name)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(node.name)
	local c = ns.STATUS_COLOR[ns.Status(kind, need)]
	GameTooltip:AddLine(ns.NeedText(kind, need), c[1], c[2], c[3])
	local who = node.mine and "dig" or (node.by or "någon i gillet")
	GameTooltip:AddLine("Senast sedd av " .. who .. ", " .. Ago(node.t), 0.7, 0.7, 0.7)
	GameTooltip:Show()
end

local function Shown(node)
	local kind = ns.NodeInfo(node.name)
	return kind and ns.ShowKind(kind)
end

-- On the world map each kind can be switched off on its own (0.3.3:
-- db.mapHerb, db.mapOre, db.mapLock; /lm karta ört, malm, lås).
local MAP_KEY = { [ns.HERB] = "mapHerb", [ns.ORE] = "mapOre", [ns.LOCK] = "mapLock" }

local function ShownOnMap(node)
	local kind = ns.NodeInfo(node.name)
	return kind and ns.ShowKind(kind) and ns.db[MAP_KEY[kind]] ~= false
end

---------------------------------------------------------------------------
-- World map.

local mapPins, canvas = {}, nil

local function Canvas()
	if canvas then return canvas end
	local scroll = WorldMapFrame and WorldMapFrame.ScrollContainer
	canvas = scroll and scroll.Child
	return canvas
end

-- Where a map's rectangle falls on the map being viewed: minX, maxX,
-- minY, maxY, or nil when it isn't on it.
local function Rect(map, viewed)
	if map == viewed then return 0, 1, 0, 1 end
	if not C_Map.GetMapRectOnMap then return end
	local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, map, viewed)
	if not ok or not minX or maxX == minX then return end
	return minX, maxX, minY, maxY
end

local function Stitched()
	local api = OpenMapAPI
	if not api or not api.IsStitched or not api.WorldFromMap or not api.MapFromWorld then return false end
	local ok, on = pcall(api.IsStitched)
	return ok and on or false
end

-- On OpenMap's stitched map: where a node falls, past the map's edges too.
local function StitchedSpot(map, x, y, viewed)
	local ok, u, v = pcall(OpenMapAPI.WorldFromMap, map, x, y)
	if not ok or not u then return end
	local ok2, px, py = pcall(OpenMapAPI.MapFromWorld, viewed, u, v)
	if ok2 and px and px > -3 and px < 4 and py > -3 and py < 4 then return px, py end
end

local function PinLevel(c)
	local level = c:GetFrameLevel() + 400
	local art = OpenMapAPI and OpenMapAPI.ArtTopLevel and OpenMapAPI.ArtTopLevel()
	if type(art) == "number" and art + 4 > level then level = art + 4 end
	return level
end

local function MapPin(i)
	local pin = mapPins[i]
	if pin then return pin end
	pin = CreateFrame("Frame", nil, Canvas())
	pin.icon = pin:CreateTexture(nil, "OVERLAY")
	pin.icon:SetAllPoints()
	pin:EnableMouse(true)
	pin:SetScript("OnEnter", Tip)
	pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
	mapPins[i] = pin
	return pin
end

local MAX_MAP_PINS = 600

local function RefreshMap()
	local c = Canvas()
	if not c or not WorldMapFrame:IsShown() then return end
	local n = 0
	local viewed = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
	local w, h = c:GetSize()
	if ns.db.map and viewed and w and w > 0 then
		local scale = c:GetEffectiveScale() / UIParent:GetEffectiveScale()
		local size = 12 / scale
		local level = PinLevel(c)
		local stitched = Stitched()
		for map, list in pairs(ns.db.nodes) do
			local minX, maxX, minY, maxY
			if not stitched then minX, maxX, minY, maxY = Rect(map, viewed) end
			for _, node in ipairs((stitched or minX) and list or {}) do
				if n >= MAX_MAP_PINS then break end
				if ShownOnMap(node) then
					local px, py
					if stitched then
						px, py = StitchedSpot(map, node.x, node.y, viewed)
					else
						px, py = minX + node.x * (maxX - minX), minY + node.y * (maxY - minY)
						if px < 0 or px > 1 or py < 0 or py > 1 then px = nil end
					end
					if px then
						n = n + 1
						local pin = MapPin(n)
						pin.node = node
						pin:SetSize(size, size)
						if pin:GetFrameLevel() ~= level and not InCombatLockdown() then pin:SetFrameLevel(level) end
						pin:ClearAllPoints()
						pin:SetPoint("CENTER", c, "TOPLEFT", px * w, -py * h)
						Look(pin.icon, node)
						pin:Show()
					end
				end
			end
		end
	end
	for i = n + 1, #mapPins do mapPins[i]:Hide() end
end

local hooked = false
local function HookMap()
	if hooked or not WorldMapFrame then return end
	hooked = true
	local elapsed = 0
	WorldMapFrame:HookScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed > 0.5 then
			elapsed = 0
			RefreshMap()
		end
	end)
	WorldMapFrame:HookScript("OnHide", function()
		for _, pin in ipairs(mapPins) do pin:Hide() end
	end)
end

---------------------------------------------------------------------------
-- Minimap.

-- The minimap's diameter in yards at each zoom level (0-5).
local OUTDOOR = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR = { [0] = 300, 240, 180, 120, 80, 50 }
local MAX_MINI_PINS = 60

local miniPins = {}

-- 0.3.4: on the minimap a pin is a hollow ring in the node's color, so the
-- game's own tracking dot shows in the middle: a ring with a dot is a live
-- node, an empty ring an empty spot. The ring takes no mouse, so hovering
-- the dot gives the game's tooltip (the world map's pins keep ours).
local RING = "Interface\\AddOns\\Lantmateriet\\Media\\Ring"

local function MiniPin(i)
	local pin = miniPins[i]
	if pin then return pin end
	pin = CreateFrame("Frame", nil, Minimap)
	pin:SetSize(16, 16)
	pin:SetFrameLevel(Minimap:GetFrameLevel() + 5)
	pin.icon = pin:CreateTexture(nil, "OVERLAY")
	pin.icon:SetAllPoints()
	pin.icon:SetTexture(RING)
	pin:EnableMouse(false)
	miniPins[i] = pin
	return pin
end

-- A ring just checked by hovering it (HoverPick): node -> { till, up }.
local flash = setmetatable({}, { __mode = "k" })

local function RingLook(pin, node)
	local ring = pin.icon
	local f = flash[node]
	if f and GetTime() < f.till then
		if f.up then
			-- Just picked: big and white.
			pin:SetSize(22, 22)
			ring:SetVertexColor(1, 1, 1)
			ring:SetAlpha(1)
		else
			-- Just found empty: small and dark.
			pin:SetSize(12, 12)
			ring:SetVertexColor(0.4, 0.4, 0.4)
			ring:SetAlpha(0.6)
		end
		return
	end
	pin:SetSize(16, 16)
	if ns.IsGone(node) then
		-- Gathered or found empty a while ago: a faint grey ring.
		ring:SetVertexColor(0.5, 0.5, 0.5)
		ring:SetAlpha(0.3)
		return
	end
	local kind, need = ns.NodeInfo(node.name)
	local status = ns.Status(kind, need)
	local can = ns.CanGather(status)
	local c = can and ns.KIND_COLOR[kind] or ns.STATUS_COLOR[status] or ns.STATUS_COLOR.unknown
	ring:SetVertexColor(c[1], c[2], c[3])
	ring:SetAlpha(can and 0.95 or 0.55)
end

local function GetSetting(name)
	local get = C_CVar and C_CVar.GetCVar or GetCVar
	local ok, v = pcall(get, name)
	if ok then return v end
end

-- How the minimap shows the map you are on now, or nil when it can't be
-- told.
local function MiniGeometry()
	if not Minimap:IsVisible() then return end
	local map, x, y = ns.MyPosition()
	local list = map and ns.Nodes(map)
	local w, h
	if map then w, h = ns.MapYards(map) end
	if not w then return end
	list = list or {}   -- a map with no nodes yet can still learn one
	local zoom = Minimap:GetZoom() or 0
	local indoors = IsIndoors and IsIndoors()
	local yards = (indoors and INDOOR or OUTDOOR)[zoom] or 400
	local radius = Minimap:GetWidth() / 2
	local g = { map = map, x = x, y = y, w = w, h = h, list = list, yards = yards, radius = radius,
		perYard = radius * 2 / yards }
	local facing = GetSetting("rotateMinimap") == "1" and GetPlayerFacing and GetPlayerFacing()
	if facing then g.cos, g.sin = math.cos(-facing), math.sin(-facing) end
	return g
end

-- Where a node is on the minimap: pixels from its centre, or nil when it
-- is off the minimap.
local function MiniSpot(g, node)
	local east, north = (node.x - g.x) * g.w, (g.y - node.y) * g.h
	if east * east + north * north >= (g.yards / 2) ^ 2 then return end
	if g.cos then east, north = east * g.cos - north * g.sin, east * g.sin + north * g.cos end
	local px, py = east * g.perYard, north * g.perYard
	if px * px + py * py > (g.radius - 4) ^ 2 then return end
	return px, py
end

-- 0.3.4: picking a node on the minimap. The game's tooltip for a minimap
-- dot is GameTooltip owned by UIParent, and on Forever its text is a
-- secret value (ApiProbe /probe tips, 2026-12-08): an addon can tell that
-- some dot is under the mouse, never which. So new nodes can't be learned
-- from it, but a known spot whose ring has a dot under it can be marked
-- up: hold the mouse on the ring until the tooltip shows, and the spot is
-- marked up and gets the marker (Pick) when the mouse leaves the minimap.
-- Holding the mouse inside a ring for a full second with no tooltip at
-- all marks the spot empty. A first try marked empty after a moment
-- anywhere near the ring and cleared live nodes whose dot sat beside it;
-- any tooltip while on the ring now counts as up instead.
local PREFER_SECONDS = 600 -- a picked node keeps the marker this long at most
local NEAR = 8             -- pixels from a ring's centre that count as on it
local HOLD = 0.3           -- seconds the tooltip must show (not just passing over)
local FLASH = 2.5          -- seconds the picked ring shows it
local EMPTY_NEAR = 6       -- for empty the mouse must be inside the ring
local EMPTY_HOLD = 1.0     -- for a full second, with no tooltip at all

local onNode, onSince, onTip, onDone

-- A minimap dot's tooltip is up.
local function DotTooltip()
	if not GameTooltip:IsShown() or GameTooltip:GetOwner() ~= UIParent then return false end
	local fs = _G.GameTooltipTextLeft1
	local text = fs and fs:GetText()
	if issecretvalue and issecretvalue(text) then return true end
	-- A client that lets the name be read: it must be a node's.
	return type(text) == "string" and ns.NodeInfo(strtrim(text)) ~= nil
end

local function HoverPick()
	local g = MiniGeometry()
	if not g then onNode = nil return end
	local cx, cy = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	local mx, my = Minimap:GetCenter()
	if not cx or not mx then return end
	cx, cy = cx / scale - mx, cy / scale - my
	local best, bestD
	for _, node in ipairs(g.list) do
		if Shown(node) then
			local px, py = MiniSpot(g, node)
			if px then
				local d = math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
				if not bestD or d < bestD then best, bestD = node, d end
			end
		end
	end
	if not best or bestD > NEAR then onNode = nil return end
	local now = GetTime()
	if onNode ~= best then onNode, onSince, onTip, onDone = best, now, false, false end
	if onDone then return end
	if DotTooltip() then onTip = true end
	if onTip then
		-- A dot is there: up, and it gets the marker.
		if now - onSince < HOLD then return end
		onDone = true
		flash[best] = { till = now + FLASH, up = true }
		ns.MarkSeen(best)
		ns.prefer = { node = best, map = g.map, till = now + PREFER_SECONDS }
	elseif bestD <= EMPTY_NEAR and now - onSince >= EMPTY_HOLD then
		-- A full second inside the ring and no tooltip at all: empty.
		onDone = true
		flash[best] = { till = now + FLASH, up = false }
		if not ns.IsGone(best) then ns.MarkGone(g.map, best, nil, nil, true) end
		if ns.prefer and ns.prefer.node == best then ns.prefer = nil end
	end
end

local hovering = false   -- the mouse is over the minimap

local function RefreshMinimap()
	local n = 0
	-- With the mouse over the minimap every known spot has its ring, also
	-- with /lm minimap off, to see at a glance which have a dot inside.
	-- With /lm höga (db.miniLow) the nodes your skill is too low for keep
	-- a red ring at all times, so a tracking dot in one is one to leave.
	local all = ns.db and (ns.db.minimap or hovering)
	local g = ns.db and (all or ns.db.miniLow) and MiniGeometry()
	if g then
		for _, node in ipairs(g.list) do
			if n >= MAX_MINI_PINS then break end
			if Shown(node) and (all or ns.Status(ns.NodeInfo(node.name)) == "low") then
				local px, py = MiniSpot(g, node)
				if px then
					n = n + 1
					local pin = MiniPin(n)
					pin.node = node
					pin:ClearAllPoints()
					pin:SetPoint("CENTER", Minimap, "CENTER", px, py)
					RingLook(pin, node)
					pin:Show()
				end
			end
		end
	end
	for i = n + 1, #miniPins do miniPins[i]:Hide() end
end

---------------------------------------------------------------------------
-- The marker in the world. An addon can't place anything in the world,
-- but the game's own waypoint can: C_Navigation.GetFrame() is a frame the
-- game keeps where the waypoint is on the screen, on the ground at its
-- real height (/lm nav showed it working on Forever). With /lm markör the
-- nearest node you can gather gets the waypoint, and a marker of ours with
-- its name and distance sits on that frame. One node at a time; the
-- waypoint also shows on the maps like any other.
--
-- It is on only while you aren't tracking anything else: while you
-- super-track a quest, or have a waypoint of your own, ours stays away.
-- Ours is remembered in db.navOurs, so a /reload doesn't take it for
-- yours.
--
-- Whether a node is up can't be read from the game (not even the
-- tracker's minimap dots), so this goes by what the soft target sees: a
-- known spot you face within its reach (SoftTargetInteractRange, /lm
-- räckvidd) is up when the soft target names it, and empty when it finds
-- nothing there. A node is passed over for a while (ns.GONE_SECONDS)
-- after it is gathered, by you or (db.guildGone) the guild, or found
-- empty (db.skipEmpty).
--
-- Off until you turn it on (db.marker), as it takes the game's waypoint.

local MARK_YARDS = 400   -- the nearest node within this gets the waypoint
local MARK_NEAR = 6      -- closer than this the glow takes over
local EMPTY_SIDE = 4     -- yards a saved spot may lie off your line of sight (it is where you stood)
local EMPTY_ANGLE = math.rad(40)  -- and never wider than this
local EMPTY_CHECKS = 3   -- half-second checks in a row
-- A saved spot is where its finder stood, a few yards from the node
-- itself, so standing where the node was you may have the spot beside or
-- behind you (0.3.2: such spots were never found empty). This close,
-- facing doesn't count, and it takes longer, so walking past isn't enough.
local AT_SPOT = 5
local AT_SPOT_CHECKS = 5
-- How far the soft target really finds a node, whatever the setting says:
-- tested on Forever 2026-12-08, with the setting at 100 a live herb was
-- found from about 15 yards. Beyond that "nothing seen" isn't "empty".
local SEEN_YARDS = 15

local emptyChecks = setmetatable({}, { __mode = "k" })
local target         -- the node our waypoint is on
local mark

-- How far the soft target reaches, or nil while it can't be trusted to
-- see a node: off, or for a gamepad only (1; 2 and 3 are mouse and
-- keyboard), or while mounted, fighting or dead, when it may see nothing.
local function SoftReach()
	if IsMounted and IsMounted() then return end
	if UnitAffectingCombat("player") or UnitIsDeadOrGhost("player") then return end
	local get = C_CVar and C_CVar.GetCVar or GetCVar
	local ok, v = pcall(get, "SoftTargetInteract")
	if not ok or (tonumber(v) or 0) < 2 then return end
	local ok2, r = pcall(get, "SoftTargetInteractRange")
	return math.min(tonumber(ok2 and r) or SEEN_YARDS, SEEN_YARDS)
end

-- Why the last check of the marked node came out as it did, for /lm test.
local why

-- A known spot within the soft target's reach: up (the soft target names
-- it) or, when you face it (or stand at it) and the soft target finds
-- nothing, empty.
local function CheckReach(map, node, east, north, d, reach, marked)
	local function Why(text)
		if marked then why = string.format("%d yd: %s", math.floor(d + 0.5), text) end
	end
	local facing = GetPlayerFacing and GetPlayerFacing()
	if not facing then Why("spelet säger inte vart du tittar") return end
	local ahead = -east * math.sin(facing) + north * math.cos(facing)
	local angle = d > 1 and math.acos(math.max(-1, math.min(1, ahead / d))) or 0
	local allowed = math.min(EMPTY_ANGLE, math.max(math.rad(12), math.asin(math.min(1, EMPTY_SIDE / math.max(d, 1)))))
	local soft = ns.Plain(UnitName("softinteract"))
	if soft == node.name then
		if angle <= EMPTY_ANGLE then
			emptyChecks[node] = nil
			ns.MarkSeen(node)
			Why("syns, den finns kvar")
		end
		return
	end
	-- Something else in front (it may stand before the node): no telling.
	if soft then emptyChecks[node] = nil Why("du har " .. soft .. " framför dig") return end
	if d > reach - 2 then emptyChecks[node] = nil Why("utanför räckvidden (" .. reach .. " yd)") return end
	local atSpot = d <= AT_SPOT
	if not atSpot and angle > allowed then
		emptyChecks[node] = nil
		Why(string.format("du tittar %d grader bredvid (högst %d)", math.deg(angle), math.deg(allowed)))
		return
	end
	local needed = atSpot and AT_SPOT_CHECKS or EMPTY_CHECKS
	emptyChecks[node] = (emptyChecks[node] or 0) + 1
	Why(string.format("ser tom ut, %d av %d", emptyChecks[node], needed))
	if emptyChecks[node] >= needed then
		emptyChecks[node] = nil
		ns.MarkGone(map, node, nil, nil, true)
		Why("tom, hoppas över i " .. math.floor(ns.GONE_SECONDS / 60) .. " minuter")
	end
end

-- Why the soft target can't be used just now.
local function NoReach()
	if not ns.db.skipEmpty then return "/lm tomma är av" end
	if IsMounted and IsMounted() then return "du rider" end
	if UnitAffectingCombat("player") then return "du är i strid" end
	if UnitIsDeadOrGhost("player") then return "du är död" end
	return "det mjuka målet är av (/lm glöd)"
end

-- For /lm test: the marked node and how its last check went.
function ns.MarkerStatus()
	if not ns.db.marker then return "markören är av." end
	if not target then return "markören står inte på någon nod." end
	return "markören på " .. target.name .. (ns.IsGone(target) and " (tom eller plockad)" or "") .. ", " .. (why or "för långt bort för att kollas") .. "."
end

local function Available()
	return C_Navigation and C_Navigation.GetFrame and C_Map.SetUserWaypoint and C_Map.HasUserWaypoint
		and C_Map.GetUserWaypoint and UiMapPoint and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint
end

-- Whether the waypoint now set is the player's own (not ours).
local function TheirsSet()
	local ok, has = pcall(C_Map.HasUserWaypoint)
	if not ok or not has then return false end
	local o = ns.db.navOurs
	if not o then return true end
	local ok2, p = pcall(C_Map.GetUserWaypoint)
	if not ok2 or not p or p.uiMapID ~= o.map or not p.position then return true end
	return math.abs(p.position.x - o.x) > 0.0005 or math.abs(p.position.y - o.y) > 0.0005
end

local function HideMark()
	if mark then mark:Hide() end
end

local function OursTracked()
	local ok, on = pcall(C_SuperTrack.IsSuperTrackingUserWaypoint)
	return ok and on
end

-- Whether anything (a quest, a waypoint, ...) is super-tracked.
local function TrackingAnything()
	if C_SuperTrack.IsSuperTrackingAnything then
		local ok, on = pcall(C_SuperTrack.IsSuperTrackingAnything)
		if ok then return on end
	end
	local q = C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
	return type(q) == "number" and q ~= 0
end

-- Takes our waypoint away (unless the player has put their own there).
local function Release()
	local db = ns.db
	if not db.navOurs then return end
	if not TheirsSet() then pcall(C_Map.ClearUserWaypoint) end
	db.navOurs, target = nil, nil
	HideMark()
end

local function Aim(map, node)
	local db = ns.db
	local o = db.navOurs
	local okHas, has = pcall(C_Map.HasUserWaypoint)
	if o and o.map == map and o.x == node.x and o.y == node.y and okHas and has then
		target = node
		return
	end
	local ok = pcall(function()
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, node.x, node.y))
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	end)
	if ok then
		db.navOurs = { map = map, x = node.x, y = node.y }
		target = node
	end
end

-- Every half second: checks the nodes right by you, and moves the
-- waypoint to the nearest node worth going to.
local function Pick()
	local db = ns.db
	local map, x, y = ns.MyPosition()
	local list = map and ns.Nodes(map)
	local w, h
	if map then w, h = ns.MapYards(map) end
	if not list or not w then Release() return end
	if TheirsSet() then
		-- The player set a waypoint of their own: it is theirs now.
		db.navOurs, target = nil, nil
		HideMark()
		return
	end
	if db.navOurs and not OursTracked() then
		-- The player tracked something else: ours goes.
		pcall(C_Map.ClearUserWaypoint)
		db.navOurs, target = nil, nil
	end
	if not db.navOurs and TrackingAnything() then HideMark() return end
	local best, bestD
	local reach = db.skipEmpty and SoftReach()
	why = not reach and NoReach() or nil
	for _, node in ipairs(list) do
		local kind, need = ns.NodeInfo(node.name)
		if kind and ns.ShowKind(kind) and ns.CanGather(ns.Status(kind, need)) then
			local east, north = (node.x - x) * w, (y - node.y) * h
			local d = math.sqrt(east * east + north * north)
			if reach and d <= reach then CheckReach(map, node, east, north, d, reach, node == target) end
			if d <= MARK_YARDS and not ns.IsGone(node) and (not bestD or d < bestD) then best, bestD = node, d end
		end
	end
	-- A node you hovered on the minimap goes first (0.3.4).
	local p = ns.prefer
	if p and (GetTime() > p.till or p.map ~= map or ns.IsGone(p.node)) then ns.prefer, p = nil, nil end
	if p then best = p.node end
	if best then Aim(map, best) else Release() end
end

local function Mark()
	if mark then return mark end
	mark = CreateFrame("Frame", nil, UIParent)
	mark:SetFrameStrata("BACKGROUND")
	mark:SetSize(28, 28)
	mark:EnableMouse(false)
	mark.glow = mark:CreateTexture(nil, "BACKGROUND")
	mark.glow:SetTexture("Interface\\GLUES\\Models\\UI_Draenei\\GenericGlow64")
	mark.glow:SetBlendMode("ADD")
	mark.glow:SetPoint("CENTER")
	mark.glow:SetSize(52, 52)
	mark.icon = mark:CreateTexture(nil, "ARTWORK")
	mark.icon:SetAllPoints()
	mark.text = mark:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	mark.text:SetPoint("BOTTOM", mark, "TOP", 0, 2)
	return mark
end

-- Ten times a second: our marker on the game's waypoint frame.
local function Draw()
	local frame = target and OursTracked() and C_Navigation.GetFrame()
	local ok, dist = pcall(C_Navigation.GetDistance)
	dist = ok and tonumber(dist)
	if not frame or not frame.GetCenter or not frame:GetCenter() or (dist and dist < MARK_NEAR) then HideMark() return end
	local m = Mark()
	local kind = ns.NodeInfo(target.name)
	local r, g, b = unpack(ns.KIND_COLOR[kind] or { 1, 1, 1 })
	m.icon:SetTexture(ns.ICON[kind])
	m.glow:SetVertexColor(r, g, b)
	m.text:SetText(dist and string.format("%s %d yd", target.name, math.floor(dist + 0.5)) or target.name)
	m.text:SetTextColor(r, g, b)
	local _, clamped = pcall(C_Navigation.WasClampedToScreen)
	m:SetAlpha(clamped == true and 0.5 or 1)
	if m.on ~= frame then
		m:ClearAllPoints()
		m:SetPoint("BOTTOM", frame, "TOP", 0, 6)
		m.on = frame
	end
	m:Show()
end

local markTicker = CreateFrame("Frame")
local pickSince, drawSince = 1, 1
-- 0.3.4: the game's waypoint pin covers the tracking dot of the node it is
-- on, so with the mouse over the minimap our waypoint steps aside: you see
-- whether the dot is there. It comes back when the mouse leaves.
local peeking = false
markTicker:SetScript("OnUpdate", function(_, dt)
	local db = ns.db
	if not db then return end
	if ns.navTesting then return end  -- /lm nav has the waypoint for now
	if not db.marker or not Available() then
		if db.navOurs then Release() else HideMark() end
		return
	end
	if Minimap:IsVisible() and Minimap:IsMouseOver() then
		if not peeking and db.navOurs then
			peeking = true
			if not TheirsSet() then pcall(C_Map.ClearUserWaypoint) end
			HideMark()
		end
		if peeking then return end
	elseif peeking then
		peeking = false
		pickSince = 1   -- put it back right away
	end
	pickSince, drawSince = pickSince + dt, drawSince + dt
	if pickSince > 0.5 then
		pickSince = 0
		Pick()
	end
	if drawSince > 0.1 then
		drawSince = 0
		Draw()
	end
end)

function ns.SetMarker()
	local db = ns.db
	if not Available() then
		ns.Print("spelet har ingen vägpunkt att sätta markören med här.")
		return
	end
	db.marker = not db.marker
	if db.marker then
		ns.Print("den närmaste noden du kan plocka (inom " .. MARK_YARDS .. " yards) får spelets vägpunkt och en markör i världen. "
			.. "Sätter du en egen vägpunkt får den vara i fred.")
	else
		ns.Print("ingen markör i världen; vägpunkten är borta.")
	end
end

---------------------------------------------------------------------------
-- /lm nav: does the game's own waypoint (C_Navigation) work on this
-- client? Puts a waypoint on the nearest known node for 20 seconds and
-- prints where the game draws it on the screen, then puts yours back.
-- The lines are saved (LantmaterietDB.navLog) to read after /reload;
-- chat only says when it starts and ends.

local function NavLog(text, quiet)
	if not quiet then ns.Print(text) end
	table.insert(ns.db.navLog, date("%H:%M:%S ") .. text)
end

function ns.NavTest()
	ns.db.navLog = {}
	local W, H = UIParent:GetSize()
	table.insert(ns.db.navLog, string.format("skärm %dx%d, zoom %s", W, H, tostring(select(2, pcall(GetCameraZoom)))))
	if not (C_Navigation and C_Navigation.GetFrame and C_Map.SetUserWaypoint and UiMapPoint) then
		NavLog("spelet har inga vägpunkter här.")
		return
	end
	local map, x, y = ns.MyPosition()
	local list = map and ns.Nodes(map)
	local best, bestD
	for _, node in ipairs(list or {}) do
		local d = ns.Yards(map, x, y, node.x, node.y)
		if d and (not bestD or d < bestD) then best, bestD = node, d end
	end
	if not best then
		NavLog("ingen känd nod på den här kartan.")
		return
	end
	local okOld, old = pcall(C_Map.GetUserWaypoint)
	local wasTracking = C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint()
	local ok, err = pcall(function()
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, best.x, best.y))
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	end)
	if not ok then
		NavLog("vägpunkten gick inte att sätta: " .. tostring(err))
		return
	end
	NavLog(string.format("vägpunkt på %s, %d yards bort. Titta mot den, vrid på kameran och gå mot den.", best.name, bestD))
	-- What the game's names for the states are, and its own pin's setting.
	local states = {}
	for k, v in pairs(Enum and Enum.NavigationState or {}) do table.insert(states, k .. "=" .. tostring(v)) end
	local get = C_CVar and C_CVar.GetCVar or GetCVar
	local okNav, showNav = pcall(get, "showInGameNavigation")
	table.insert(ns.db.navLog, "lägen: " .. table.concat(states, ", ") .. "; showInGameNavigation=" .. tostring(okNav and showNav))
	ns.navTesting = true
	local left = 20
	local ticker
	ticker = C_Timer.NewTicker(1, function()
		left = left - 1
		local frame = C_Navigation.GetFrame()
		local cx, cy
		if frame and frame.GetCenter then cx, cy = frame:GetCenter() end
		local _, dist = pcall(C_Navigation.GetDistance)
		local _, clamped = pcall(C_Navigation.WasClampedToScreen)
		local _, state = pcall(C_Navigation.GetTargetState)
		local z = ns.MyHeight()
		local facing = GetPlayerFacing and GetPlayerFacing()
		local okValid, valid = pcall(C_Navigation.HasValidScreenPosition)
		local pin = SuperTrackedFrame
		local pinText = "ingen"
		if pin then
			local px, py = pin:GetCenter()
			pinText = string.format("%s alfa %.2f vid %s,%s", pin:IsVisible() and "syns" or "dold", pin:GetEffectiveAlpha() or 0,
				px and math.floor(px) or "-", py and math.floor(py) or "-")
		end
		NavLog(string.format("vänd %s, ram %s, mitt %s,%s, avstånd %s, vid kanten %s, läge %s, giltig %s, spelets nål %s, din höjd %s",
			facing and string.format("%.2f", facing) or "-",
			frame and "ja" or "nej", cx and math.floor(cx) or "-", cy and math.floor(cy) or "-",
			tostring(dist), tostring(clamped), tostring(state), tostring(okValid and valid), pinText,
			z and string.format("%.1f", z) or "ingen"), true)
		if left <= 0 then
			ticker:Cancel()
			ns.navTesting = nil
			pcall(function()
				if okOld and old then
					C_Map.SetUserWaypoint(old)
					C_SuperTrack.SetSuperTrackedUserWaypoint(wasTracking and true or false)
				else
					C_Map.ClearUserWaypoint()
				end
			end)
			NavLog("klart; din egen vägpunkt är tillbaka. /reload sparar raderna.")
		end
	end)
end

---------------------------------------------------------------------------

function ns.RefreshPins()
	if not ns.db then return end
	RefreshMap()
	RefreshMinimap()
end

local ticker = CreateFrame("Frame")
local since = 0
ticker:SetScript("OnUpdate", function(_, dt)
	since = since + dt
	if since < 0.1 then return end
	since = 0
	if ns.db then
		hovering = Minimap:IsVisible() and Minimap:IsMouseOver() or false
		if hovering then HoverPick() else onNode = nil end
		RefreshMinimap()
	end
end)

HookMap()
if not hooked then
	local waiter = CreateFrame("Frame")
	waiter:RegisterEvent("ADDON_LOADED")
	waiter:SetScript("OnEvent", function(self)
		HookMap()
		if hooked then self:UnregisterAllEvents() end
	end)
end
