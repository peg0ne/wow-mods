"""Builds FMV/Quests.lua: for the items in FMV/Data.lua that come from quests,
the quests, what must be done before them, and where each one starts.

Usage:
    pip install lupa
    python tools/fmv_quests.py <download dir>

Run it after tools/fmv_data.py. Downloads QuestieDB (tag below) into
<download dir> and lets its own loader, in a Lua 5.1 without file or system
access outside that folder, put together the database for WoW Forever.

QuestieDB (https://github.com/Questie/QuestieDB) comes from Questie, GPLv3; the
data in Quests.lua is derived from it.
"""

import collections
import os
import re
import sys
import tarfile
import urllib.request

import lupa.lua51 as lua51

TAG = "v1.1.19"
URL = "https://github.com/Questie/QuestieDB/archive/refs/tags/%s.tar.gz" % TAG
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLASS_MASK = {"WARRIOR": 1, "PALADIN": 2, "HUNTER": 4, "ROGUE": 8, "PRIEST": 16, "SHAMAN": 64, "MAGE": 128,
              "WARLOCK": 256, "DRUID": 1024}
# The database has no rewards for Forever's tier 0.5 pieces; the quest that
# gives each part has the same name for every class.
T05_QUESTS = {"Part 1": "An Earnest Proposition", "Part 2": "Just Compensation", "Part 3": "Anthion's Parting Words",
              "Part 4": "Saving the Best for Last"}

SANDBOX = r"""
local read, compile = pyread, loadstring
io = { open = function(path, mode)
    if mode ~= "rb" and mode ~= "r" then error("read only") end
    local s = read(path)
    return { read = function() return s end, close = function() end }
end }
os = { getenv = function() end, time = os.time, clock = os.clock, date = os.date }
loadfile = function(path) return compile(read(path), "@" .. path) end
dofile = function(path) return assert(loadfile(path))() end
package = { config = "/\n" }
require, python, pyread = nil, nil, nil
"""
LOAD = r"""
local config = dofile("src/config.lua")
for _, flavor in ipairs(config.flavors) do
    if flavor.expansion == "Forever" then return (dofile("generator/flavor.lua").load(flavor)) end
end
"""
ZONES = r"""
UnitFactionGroup = function() return "Alliance" end
local modules = {}
QuestieLoader = { ImportModule = function(_, name)
    modules[name] = modules[name] or setmetatable({ private = {} }, { __index = function() return 0 end })
    return modules[name]
end }
for _, file in ipairs({ "areaIdToUiMapId", "dungeons", "subZoneToParentZone" }) do
    dofile("support/Forever/Zones/" .. file .. ".lua")
end
local p, out = modules.ZoneDB.private, {}
for key, value in pairs(p) do
    if type(value) == "string" then value = assert(loadstring(value))() end
    out[key] = value
end
return out
"""


def runtime(folder):
    root = os.path.realpath(folder)
    lua = lua51.LuaRuntime(encoding="latin-1", register_eval=False, register_builtins=False)

    def read(path):
        full = os.path.realpath(os.path.join(root, path))
        if not full.startswith(root + os.sep):
            raise ValueError("outside the folder: " + path)
        with open(full, "rb") as f:
            return f.read().decode("latin-1")

    lua.globals().pyread = read
    lua.execute(SANDBOX)
    return lua


def py(v):
    return {k: py(x) for k, x in v.items()} if lua51.lua_type(v) == "table" else v


def values(t):
    return [t[k] for k in sorted(t)] if isinstance(t, dict) else []


def utf8(s):
    return s.encode("latin-1").decode("utf8")


def lua_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    os.makedirs(sys.argv[1], exist_ok=True)
    archive = os.path.join(sys.argv[1], "QuestieDB-%s.tar.gz" % TAG)
    folder = os.path.join(sys.argv[1], "QuestieDB-" + TAG.lstrip("v"))
    if not os.path.exists(archive):
        print("downloading", URL)
        urllib.request.urlretrieve(URL, archive)
    if not os.path.isdir(folder):
        with tarfile.open(archive) as t:
            t.extractall(sys.argv[1], [m for m in t.getmembers() if "/l10n/" not in m.name], filter="data")

    db = {}
    for name, entry in runtime(folder).execute(LOAD).items():
        keys = {v: k for k, v in entry["meta"]["keys"].items()}
        db[name] = {i: {keys[k]: py(x) for k, x in row.items()} for i, row in entry["entities"].items()}
    quests, npcs, objects, items = db["Quest"], db["Npc"], db["Object"], db["Item"]
    zones = py(runtime(folder).execute(ZONES))
    ui_map = {**zones["areaIdToUiMapId"], **zones["areaIdToUiMapIdOverride"]}
    dungeon = {}
    for area, d in zones["dungeons"].items():
        for a in [area] + values(d.get(2)):
            dungeon.setdefault(a, d)

    # The addon's own data.
    lua = lua51.LuaRuntime(encoding="utf-8", register_eval=False, register_builtins=False)
    ns = lua.table()
    with open(os.path.join(REPO, "FMV", "Data.lua"), encoding="utf8") as f:
        lua.eval("function(src, ns) assert(loadstring(src))('FMV', ns) end")(f.read(), ns)
    known = py(ns["items"])
    tier_class = {i: cls for cls, t in py(ns["tier"]).items() for got in t["t05"].values() for i in got.values()}

    def where(spawns):
        """[map, x, y, dungeon or None] of the first spawn with a place on a map."""
        inside = None
        for area, points in spawns.items():
            for p in values(points):
                x, y = p.get(1), p.get(2)
                if x and x > 0 and y > 0 and ui_map.get(area):
                    return [ui_map[area], x, y, None]
            d = dungeon.get(area)
            entrance = d and next((e for e in values(d.get(4)) if ui_map.get(e[1])), None)
            if entrance and not inside:
                inside = [ui_map[entrance[1]], entrance[2], entrance[3], d[1]]
        return inside

    def start(q):
        """[name, map, x, y, dungeon] or [item name] or None."""
        by = quests[q].get("startedBy") or {}
        nowhere = None
        for table, ids in ((npcs, by.get(1)), (objects, by.get(2))):
            for i in values(ids):
                row = table.get(i)
                spot = row and where(row.get("spawns") or {})
                if spot:
                    return [row["name"]] + spot
                nowhere = nowhere or (row and [row["name"], None, None, None, None])
        for i in values(by.get(3)):
            if i in items:
                return [items[i]["name"], None, None, None, None, True]
        return nowhere

    by_name = collections.defaultdict(list)
    for q, row in quests.items():
        if row.get("name"):
            by_name[row["name"].lower()].append(q)

    rewards, starts = {}, {}
    for item, row in sorted(known.items()):
        source, place = row[2], row[3]
        found = values((items.get(item) or {}).get("questRewards"))
        if item in tier_class:
            name = T05_QUESTS[source[-6:]]
            found = [q for q in by_name[name.lower()] if quests[q].get("requiredClasses") == CLASS_MASK[tier_class[item]]]
            # Vanilla's own versions are still in the database beside Forever's.
            found = [q for q in found if q > 80000] or found
        elif place in ("OTHER", "T05"):  # elsewhere it is a boss or a dungeon that shares a quest's name
            # The guide's own word for the quest: the database lacks the
            # rewards of some, and guides differ on which seal is whose.
            low = re.sub(r"\W+", " ", source.lower())
            for name, ids in by_name.items():
                if " " in name and len(name) > 8 and " %s " % re.sub(r"\W+", " ", name).strip() in " %s " % low and not set(ids) & set(found):
                    print("by name: %d %s: %s %s" % (item, row[1], name, ids))
                    found += ids
        found = [q for q in dict.fromkeys(found) if q in quests and start(q)]
        if found:
            rewards[item] = found
        elif re.search("quest", source, re.I) or item in tier_class:
            print("no quest found: %d %s (%s)" % (item, row[1], source))

    todo = [q for found in rewards.values() for q in found]
    while todo:
        q = todo.pop()
        if q in starts:
            continue
        row = quests[q]
        every, one = ([p for p in values(row.get(k)) if p > 0 and p in quests] for k in ("preQuestGroup", "preQuestSingle"))
        starts[q] = (row, start(q), every, one)
        todo += every + one

    def number(n):
        return "nil" if n is None else "%g" % round(n, 2)

    def ids(found):
        return "{" + ",".join(map(str, found)) + "}"

    out = [
        "-- Generated by tools/fmv_quests.py from QuestieDB %s (GPLv3," % TAG,
        "-- https://github.com/Questie/QuestieDB). Don't edit by hand.",
        "-- ns.questItems[item] = quests that give it (one per faction or class)",
        "-- ns.quests[quest] = { name, races, classes (bit masks, 0 = any), quests that must all be done first,",
        "--   quests of which one must be done first, who starts it, map, x, y (percent),",
        "--   the dungeon they are in (map, x, y is then its entrance), true if it is an item that starts it }",
        "local _, ns = ...", "ns.questItems = {"]
    out += ["[%d] = %s," % (i, ids(found)) for i, found in sorted(rewards.items())]
    out += ["}", "ns.quests = {"]
    for q, (row, s, every, one) in sorted(starts.items()):
        if not s:
            print("no start: %d %s" % (q, row["name"]))
        s = (s or [None]) + [None] * 6
        fields = [lua_string(utf8(row["name"])), "%d" % (row.get("requiredRaces") or 0), "%d" % (row.get("requiredClasses") or 0),
                  ids(every), ids(one), lua_string(utf8(s[0])) if s[0] else "nil", number(s[1]), number(s[2]), number(s[3]),
                  lua_string(s[4]) if s[4] else "nil", "true" if s[5] else "nil"]
        while fields[-1] == "nil":
            fields.pop()
        out.append("[%d] = { %s }," % (q, ", ".join(fields)))
    out.append("}")
    with open(os.path.join(REPO, "FMV", "Quests.lua"), "w", encoding="utf8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("%d items, %d quests" % (len(rewards), len(starts)))


if __name__ == "__main__":
    main()
