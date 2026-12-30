"""Builds FMV/Data.lua (pre-raid best in slot per spec, and the dungeon tier
sets) from Method's WoW Forever class guides.

Usage:
    python tools/fmv_data.py <download dir>

Downloads the 28 "Stats & BIS Gear" pages and the Tier 0.5 guide into
<download dir> (files already there are reused; delete them to refresh) and
writes FMV/Data.lua. Only the facts are kept: which item goes in which slot,
in what order, and where it comes from.

The guides are hand-written in two layouts: a loadout with a ranked table per
slot, or one table of picks and one of alternatives. The script stops if a
spec comes out with too few slots, which is what a third layout looks like.
"""

import collections
import datetime
import html
import os
import re
import sys
import time
import urllib.request

BASE = "https://www.method.gg/wow-forever/"
TIER_PAGE = "dungeon-tier-sets-and-full-tier-dungeon-set-quest-chain-guide-in-wow-forever"

# class -> (spec key, page, label, talent tree, tier 0.5 role)
SPECS = {
    "WARRIOR": [("arms", "arms-warrior", "Arms", 1, "MELEE"), ("fury", "fury-warrior", "Fury", 2, "MELEE"),
                ("prot", "protection-warrior", "Protection", 3, "TANK")],
    "PALADIN": [("holy", "holy-paladin", "Holy", 1, "HEALER"), ("prot", "protection-paladin", "Protection", 2, "TANK"),
                ("ret", "retribution-paladin", "Retribution", 3, "MELEE")],
    "HUNTER": [("bm", "beast-mastery-hunter", "Beast Mastery", 1, None), ("mm", "marksmanship-hunter", "Marksmanship", 2, None),
               ("surv", "survival-hunter", "Survival", 3, None)],
    "ROGUE": [("ass", "assassination-rogue", "Assassination", 1, None), ("combat", "combat-rogue", "Combat", 2, None),
              ("sub", "subtlety-rogue", "Subtlety", 3, None)],
    "PRIEST": [("disc", "discipline-priest", "Discipline", 1, "HEALER"), ("holy", "holy-priest", "Holy", 2, "HEALER"),
               ("shadow", "shadow-priest", "Shadow", 3, "CASTER")],
    "SHAMAN": [("ele", "elemental-shaman", "Elemental", 1, "CASTER"), ("enh", "enhancement-shaman", "Enhancement", 2, "MELEE"),
               ("resto", "restoration-shaman", "Restoration", 3, "HEALER")],
    "MAGE": [("arcane", "arcane-mage", "Arcane", 1, None), ("fire", "fire-mage", "Fire", 2, None),
             ("frost", "frost-mage", "Frost", 3, None)],
    "WARLOCK": [("aff", "affliction-warlock", "Affliction", 1, None), ("demo", "demonology-warlock", "Demonology", 2, None),
                ("destro", "destruction-warlock", "Destruction", 3, None)],
    "DRUID": [("balance", "balance-druid", "Balance", 1, "CASTER"), ("feral", "feral-dps-druid", "Feral (katt)", 2, "MELEE"),
              ("bear", "feral-tank-druid", "Feral (björn)", 2, "TANK"), ("resto", "restoration-druid", "Restoration", 3, "HEALER")],
}

SLOT_ORDER = ["HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET",
              "FINGER1", "FINGER2", "TRINKET1", "TRINKET2", "MAINHAND", "OFFHAND", "TWOHAND", "RANGED"]
SLOTS = {
    "head": "HEAD", "helm": "HEAD", "helmet": "HEAD", "neck": "NECK", "necklace": "NECK", "shoulder": "SHOULDER", "shoulders": "SHOULDER",
    "back": "BACK", "cloak": "BACK", "cape": "BACK", "chest": "CHEST", "wrist": "WRIST", "wrists": "WRIST", "bracers": "WRIST",
    "hands": "HANDS", "gloves": "HANDS", "waist": "WAIST", "belt": "WAIST", "legs": "LEGS", "feet": "FEET", "boots": "FEET",
    "ring": "FINGER", "ring 1": "FINGER", "ring1": "FINGER", "ring2": "FINGER", "ring 2": "FINGER", "rings": "FINGER", "finger": "FINGER", "finger 1": "FINGER", "finger 2": "FINGER",
    "trinket": "TRINKET", "trinket 1": "TRINKET", "trinket1": "TRINKET", "trinket2": "TRINKET", "trinket 2": "TRINKET", "trinkets": "TRINKET",
    "main hand": "MAINHAND", "main - hand": "MAINHAND", "main-hand": "MAINHAND", "main_hand": "MAINHAND", "1h weapon": "MAINHAND", "1h": "MAINHAND", "one hand": "MAINHAND", "one-hand": "MAINHAND", "2h": "TWOHAND",
    "mainhand": "MAINHAND", "offhand": "OFFHAND", "oh": "OFFHAND", "mh": "MAINHAND",
    "off hand": "OFFHAND", "off - hand": "OFFHAND", "off-hand": "OFFHAND", "off_hand": "OFFHAND", "shield": "OFFHAND",
    "weapon": "TWOHAND", "2h weapon": "TWOHAND", "staff": "TWOHAND", "two hand": "TWOHAND", "two-hand": "TWOHAND",
    "ranged": "RANGED", "ranged weapon": "RANGED", "wand": "RANGED", "libram": "RANGED", "idol": "RANGED", "totem": "RANGED",
    "relic": "RANGED",
}
# The order of the tier 0 tables.
TIER_SLOTS = ["WAIST", "WRIST", "HANDS", "FEET", "SHOULDER", "HEAD", "CHEST", "LEGS"]

# Where an item comes from: the first match decides. The key groups the
# overview; the addon has the names and matches dungeons with the instance.
PLACES = [
    (r"t?0?\.5 quest|t0\.5|tier 0\.5", "T05"),
    (r"shaper|cinder and vitrix", "SHAPER"), (r"blackmaw (hold|behemoth)|\bbmh\b", "BLACKMAW"), (r"alcaz", "ALCAZ"),
    (r"hyjal summit|barrow deeps|onyxia's lair", "RAID"),
    (r"blackrock spire|\b[lu]?brs\b", "BRS"), (r"blackrock depths|\bbrd\b", "BRD"),
    (r"scholomance|\bscholo\b", "SCHOLO"), (r"stratholme|\bstrat\b", "STRAT"), (r"dire maul|\bdm\b", "DM"), (r"maraudon", "MARA"),
    (r"zul'?farrak", "ZF"), (r"sunken temple|atal'hakkar", "ST"), (r"drowned city", "DROWNED"), (r"uldaman", "ULDA"),
    (r"razorfen downs", "RFD"), (r"undermine", "UNDERMINE"),
    (r"leatherworking|blacksmithing|tailoring|engineering|enchanting|alchemy|crafted", "CRAFT"),
    (r"reputation|exalted|revered|honored|friendly", "REP"),
    (r"darkmoon", "DMF"), (r"pvp|rank \d|honor", "PVP"), (r"world drop|\bboe\b|auction|world boe", "WORLD"),
]


def text(x):
    x = html.unescape(re.sub(r"<[^>]+>", " ", x)).replace("\u2019", "'").replace("\u00a0", " ")
    return re.sub(r"\s+([,.):])", r"\1", re.sub(r"\(\s+", "(", re.sub(r"\s+", " ", x))).strip()


def fetch(folder, name, url):
    path = os.path.join(folder, name + ".html")
    if not os.path.exists(path):
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=30) as r:
            data = r.read()
        with open(path, "wb") as f:
            f.write(data)
        time.sleep(1)
    with open(path, encoding="utf8") as f:
        return f.read()


ITEM = re.compile(r'<a [^>]*?item=(\d+)[^>]*>(.*?)</a>([^<]*)', re.S)


def items(cell):
    """[(id, name, faction or None)] in a table cell."""
    out = []
    for m in ITEM.finditer(cell):
        name = text(m.group(2))
        tail = m.group(3) + " " + name
        faction = "H" if "(Horde" in tail else "A" if "(Alliance" in tail else None
        if int(m.group(1)) not in [o[0] for o in out]:
            out.append((int(m.group(1)), name, faction))
    return out


class Book:
    """Sources and names by item, over every page."""

    def __init__(self):
        self.sources = collections.defaultdict(collections.Counter)
        self.names, self.factions = {}, {}

    def add(self, found, source):
        source = text(source)
        parts = [p.strip() for p in re.split(r"\s+/\s+", source)]
        if len(parts) != len(found):
            parts = [p.strip() for p in source.split(",")] if len(found) > 1 and source.count(",") == len(found) - 1 else None
        for i, (item, name, faction) in enumerate(found):
            self.names.setdefault(item, name)
            if faction:
                self.factions[item] = faction
            src = parts[i] if parts and len(found) > 1 else source
            src = re.sub(r"\s*\(Requires .*\)$", "", src)
            src = re.sub(r"^(Drop|Quest|Vendor|Profession|Reputation)\s*[:-]\s*(?=\S)", "", src)
            src = re.sub(r"(\d+)x? ?(Tarnished Undermine Real)\b.*", r"\1 \2s", src).strip()
            src = re.sub(r"(^|/ )Reputation\s*[:-]\s*", r"\1", src)
            if src:
                # A page's own row for one item beats a guess from a shared cell.
                self.sources[item][src] += 3 if len(found) == 1 else 1

    def source(self, item):
        c = self.sources[item]
        if not c:
            return ""
        # Prefer one that names a place we know, then the most used.
        return max(c, key=lambda s: (place(s) != "OTHER", c[s], len(s), s))


def place(source):
    low = source.lower()
    for pattern, key in PLACES:
        if re.search(pattern, low):
            return key
    return "OTHER"


def slot_key(label):
    key = text(label).lower().strip("*: ")
    if key not in SLOTS:
        sys.exit("unknown slot label: %r" % label)
    return SLOTS[key]


def parse_spec(page, s, book):
    start = s.index('id="preraid-bis"')
    end = s.find("guide-section-title", start + 40)
    s = s[start:end]
    best, alts = collections.defaultdict(list), collections.defaultdict(list)
    loadout = re.findall(r'<li class="guide-bis-gear__slot">(.*?)</li>', s, re.S)
    if loadout:
        for li in loadout:
            label = re.search(r'slot-label">(.*?)</span>', li, re.S).group(1)
            m = re.search(r'item-name"[^>]*?item=(\d+)[^>]*>(.*?)</a>', li, re.S)
            if m:
                book.names.setdefault(int(m.group(1)), text(m.group(2)))
                best[slot_key(label)].append([int(m.group(1))])
        for slot, body in re.findall(r'id="guide-pre-raid-bis-ranking-([a-z_0-9]+)" role="tabpanel"[^>]*>(.*?)</table>', s, re.S):
            slot = slot_key(slot)
            for row in re.findall(r"<tr>(.*?)</tr>", body, re.S):
                cells = re.findall(r"<td[^>]*>(.*?)</td>", row, re.S)
                if len(cells) >= 2:
                    found = items(cells[0])
                    book.add(found, cells[1])
                    alts[slot] += [f[0] for f in found]
    else:
        tables = re.findall(r"<table.*?</table>", s, re.S)
        for t, body in enumerate(tables[:2]):  # a third is fire resistance
            for row in re.findall(r"<tr[^>]*>(.*?)</tr>", body, re.S):
                cells = re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", row, re.S)
                if len(cells) < 3 or text(cells[0]).lower() == "slot":
                    continue
                found = items(cells[1])
                if not found:
                    continue
                slot = slot_key(cells[0])
                book.add(found, cells[2])
                if t == 0:
                    best[slot].append([f[0] for f in found])
                else:
                    alts[slot] += [f[0] for f in found]

    out = {}
    for slot, picks in best.items():
        names = [slot + "1", slot + "2"] if slot in ("FINGER", "TRINKET") else [slot]
        if len(picks) > len(names):
            # A second row for the slot: more choices, not another slot.
            alts[slot] = [i for p in picks[len(names):] for i in p] + alts[slot]
        chosen = [i for p in picks[:len(names)] for i in p]
        rest = [i for i in dict.fromkeys(alts[slot]) if i not in chosen]
        for name, pick in zip(names, picks):
            out[name] = (pick, rest)
    # "Weapon" beside an off hand is a one-hander.
    if "TWOHAND" in out and "OFFHAND" in out and "MAINHAND" not in out:
        out["MAINHAND"] = out.pop("TWOHAND")
    if len(out) < 14:
        sys.exit("%s: only %d slots found: %s" % (page, len(out), sorted(out)))
    return out


def parse_tier(s, book):
    """Tier 0: class -> {slot: id}; tier 0.5: class -> [{slot: id}, ...]."""
    names = {"MAGE": "Magister|Sorcerer", "WARLOCK": "Dreadmist|Deathmist", "PRIEST": "Devout|Virtuous", "DRUID": "Wildheart|Feralheart",
             "HUNTER": "Beaststalker|Beastmaster", "ROGUE": "Shadowcraft|Darkmantle", "WARRIOR": "Valor|Heroism",
             "PALADIN": "Lightforge|Soulforge", "SHAMAN": "Elements|Five Thunders"}
    parts = {"Part 1": ["WRIST"], "Part 2": ["WAIST", "HANDS"], "Part 3": ["FEET", "LEGS", "SHOULDER"], "Part 4": ["HEAD", "CHEST"]}
    t0, t05 = {}, collections.defaultdict(list)
    for table in re.findall(r"<table.*?</table>", s, re.S):
        rows = []
        for row in re.findall(r"<tr[^>]*>(.*?)</tr>", table, re.S):
            cells = re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", row, re.S)
            if len(cells) == 3:
                found = items(cells[0])
                if found:
                    rows.append((found[0], text(cells[1]), text(cells[2])))
        if len(rows) != 8:
            continue
        joined = " ".join(r[0][1] for r in rows)
        cls = next((c for c, pat in names.items() if re.search(pat, joined)), None)
        if not cls:
            continue
        if rows[0][1].startswith("Part"):
            seen, got = collections.Counter(), {}
            for (item, name, _), part, _ in rows:
                slot = parts[part[:6]][seen[part[:6]]]
                seen[part[:6]] += 1
                got[slot] = item
                book.names.setdefault(item, name)
                book.sources[item]["T0.5 Quest Chain: " + part[:6]] += 50
            t05[cls].append(got)
        else:
            got = {}
            for slot, ((item, name, _), dungeon, boss) in zip(TIER_SLOTS, rows):
                got[slot] = item
                book.names.setdefault(item, name)
                dungeon = dungeon.replace("Unded", "Undead").replace("SpireScholomanceStratholme", "Spire, Scholomance, Stratholme")
                book.sources[item]["%s (%s)" % (boss, dungeon)] += 50
            t0[cls] = got
    return t0, dict(t05)


def lua(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


# The order the guide shows each class's tier 0.5 sets in.
TIER_ROLES = {
    "WARRIOR": ["MELEE", "TANK"], "PALADIN": ["HEALER", "TANK", "MELEE"], "PRIEST": ["HEALER", "CASTER"],
    "SHAMAN": ["CASTER", "MELEE", "HEALER"], "DRUID": ["CASTER", "MELEE", "TANK", "HEALER"],
}
SET_NAMES = {
    "WARRIOR": ("Battlegear of Valor", "Battlegear of Heroism"), "PALADIN": ("Lightforge Armor", "Soulforge Armor"),
    "HUNTER": ("Beaststalker Armor", "Beastmaster Armor"), "ROGUE": ("Shadowcraft Armor", "Darkmantle Armor"),
    "PRIEST": ("Vestments of the Devout", "Vestments of the Virtuous"), "SHAMAN": ("The Elements", "The Five Thunders"),
    "MAGE": ("Magister's Regalia", "Sorcerer's Regalia"), "WARLOCK": ("Dreadmist Raiment", "Deathmist Raiment"),
    "DRUID": ("Wildheart Raiment", "Feralheart Raiment"),
}


def main():
    folder = sys.argv[1]
    os.makedirs(folder, exist_ok=True)
    book, specs = Book(), {}
    for cls, rows in SPECS.items():
        for key, page, *_ in rows:
            url = "%sclass-guides/%s/bis-gear-and-stats" % (BASE, page)
            specs[cls, key] = parse_spec(page, fetch(folder, page, url), book)
    t0, t05 = parse_tier(fetch(folder, "tier", BASE + TIER_PAGE), book)

    chain = {i for sets in t05.values() for got in sets for i in got.values()}

    # Some pages give a tier 0.5 piece vanilla's item number, which Forever
    # doesn't use. Put in the piece the class's own set has for that slot.
    def modern(cls, role, slot, item):
        if item in chain or slot not in TIER_SLOTS or "T0.5" not in book.source(item):
            return item
        got = t05[cls][TIER_ROLES[cls].index(role) if cls in TIER_ROLES else 0][slot]
        print("%s: %d %s is Forever's %d %s" % (cls, item, book.names[item], got, book.names[got]))
        return got

    for cls, rows in SPECS.items():
        for key, _, _, _, role in rows:
            for slot, (picks, rest) in specs[cls, key].items():
                picks = [modern(cls, role, slot, i) for i in picks]
                rest = [modern(cls, role, slot, i) for i in rest]
                specs[cls, key][slot] = (picks, [i for i in dict.fromkeys(rest) if i not in picks])

    out = [
        "-- Generated by tools/fmv_data.py on %s from Method's WoW Forever class" % datetime.date.today(),
        "-- guides (https://www.method.gg/wow-forever). Don't edit by hand.",
        "-- ns.specs[class] = { { key, name, tree, role, slots = { { slot, best item(s), alternatives } } } }",
        "-- ns.tier[class] = { t0Name, t05Name, t0 = { slot = item }, t05 = { role = { slot = item } } }",
        "-- ns.items[item] = { name, source, place (Core.lua's PLACES), faction (\"H\"/\"A\" or nil) }",
        "local _, ns = ...", "ns.specs = {"]
    used = set()

    def ids(found):
        used.update(found)
        return "{" + ",".join(map(str, found)) + "}"

    for cls, rows in SPECS.items():
        out.append("%s = {" % cls)
        for key, page, name, tree, role in rows:
            out.append("{ key = %s, name = %s, tree = %d, role = %s, slots = {" % (lua(key), lua(name), tree, lua(role or "ALL")))
            slots = specs[cls, key]
            for slot in SLOT_ORDER:
                if slot in slots:
                    out.append("{ %s, %s, %s }," % (lua(slot), ids(slots[slot][0]), ids(slots[slot][1])))
            out.append("} },")
        out.append("},")
    out += ["}", "ns.tier = {"]
    for cls in SPECS:
        roles = TIER_ROLES.get(cls, ["ALL"])
        if len(t0.get(cls, {})) != 8 or len(t05.get(cls, [])) != len(roles):
            sys.exit("%s: the tier page has changed" % cls)

        def by_slot(got):
            used.update(got.values())
            return "{ " + ", ".join("%s = %d" % (k, got[k]) for k in SLOT_ORDER if k in got) + " }"

        out.append("%s = { t0Name = %s, t05Name = %s," % (cls, lua(SET_NAMES[cls][0]), lua(SET_NAMES[cls][1])))
        out.append("t0 = %s," % by_slot(t0[cls]))
        out.append("t05 = { " + ", ".join("%s = %s" % (r, by_slot(g)) for r, g in zip(roles, t05[cls])) + " } },")
    out += ["}", "ns.items = {"]
    for item in sorted(used):
        source = book.source(item)
        where = "T05" if item in chain else place(source)
        if where == "T05" and item not in chain:
            print("not in the tier table, but from the tier 0.5 chain: %d %s (%s)" % (item, book.names[item], source))
        faction = book.factions.get(item) or ("H" if source.endswith("(Horde)") else "A" if source.endswith("(Alliance)") else None)
        out.append("[%d] = { %s, %s, %s%s }," % (item, lua(book.names[item]), lua(source), lua(where), ", " + lua(faction) if faction else ""))
    out.append("}")
    by_name = collections.defaultdict(list)
    for item in used:
        by_name[book.names[item].lower()].append(item)
    for name, found in sorted(by_name.items()):
        if len(found) > 1:
            print("same name, several items: %s %s" % (name, found))
    path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "FMV", "Data.lua")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("%d specs, %d items, %d without a source" % (len(specs), len(used), sum(not book.source(i) for i in used)))


if __name__ == "__main__":
    main()
