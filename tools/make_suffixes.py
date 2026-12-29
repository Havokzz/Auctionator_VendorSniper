"""Writes Auctionator_VendorSniper/GearSuffixes.lua from the game's own tables (not part of the add-on).

    python tools/make_suffixes.py <build>      (the game's build, such as 1.60.1.71619)

The auction house and item links number a random suffix ("of the Eagle") differently: an item key has the ID of its
name, an item link the bonus that carries its stats, and several bonuses share a name. Which bonuses an item can
have is in the client's tables, read here as CSV from wago.tools: ItemXBonusTree (item -> tree), ItemBonusTreeNode
(tree -> bonuses and other trees) and ItemBonus (type 5: a bonus's name). Stops when an item could have two bonuses
with the same name, as the name wouldn't tell them apart. Run it again after a patch that adds gear.
"""
import collections
import csv
import io
import os
import sys
import urllib.request

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Auctionator_VendorSniper", "GearSuffixes.lua")
NAME = "5"  # ItemBonus.Type of a suffix's name


def table(name, build):
    request = urllib.request.Request(f"https://wago.tools/db2/{name}/csv?build={build}",
                                     headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=60) as answer:
        return list(csv.DictReader(io.StringIO(answer.read().decode("utf-8"))))


def wrapped(numbers, indent):
    """A long Lua string of space-separated values, in lines of at most 110 characters."""
    lines, line = [], indent
    for number in numbers:
        if len(line) + len(number) + 1 > 110:
            lines.append(line.rstrip())
            line = indent
        line += number + " "
    return "\n".join(lines + [line.rstrip()])


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    build = sys.argv[1]
    names = {int(r["ParentItemBonusListID"]): int(r["Value_0"])
             for r in table("ItemBonus", build) if r["Type"] == NAME}
    children = collections.defaultdict(list)
    for r in table("ItemBonusTreeNode", build):
        children[int(r["ParentItemBonusTreeID"])].append(
            (int(r["ChildItemBonusTreeID"]), int(r["ChildItemBonusListID"])))

    def bonuses(tree, above=()):
        found = set()
        for child, bonus in children[tree]:
            if bonus in names:
                found.add(bonus)
            if child and child not in above:
                found |= bonuses(child, above + (tree,))
        return found

    items = collections.defaultdict(set)
    for r in table("ItemXBonusTree", build):
        items[int(r["ItemID"])] |= bonuses(int(r["ItemBonusTreeID"]))
    groups = collections.defaultdict(list)  # the bonuses items can have -> those items
    for item, found in items.items():
        if found:
            if len({names[b] for b in found}) != len(found):
                sys.exit(f"item {item} has two bonuses with the same name: the name alone can't tell them apart")
            groups[tuple(sorted(found))].append(item)
    if not groups:
        sys.exit("no suffixes found: have the tables changed?")

    used = sorted({b for group in groups for b in group})
    out = [
        "local _, VS = ...",
        "",
        f"-- Made by tools/make_suffixes.py from the game's tables (build {build}): don't edit it by hand.",
        "-- An auction house item key has the ID of a suffix's name (14334 = \"of the Knight\"), an item link the bonus",
        "-- with its stats (12755). Several bonuses share a name, but an item only ever has one of them.",
        "",
        "-- bonus=name",
        "local NAMES = [[",
        wrapped([f"{b}={names[b]}" for b in used], "  "),
        "]]",
        "-- Items that can have the same bonuses, together: those bonuses, then the items.",
        "local GROUPS = {",
    ]
    for group, members in sorted(groups.items(), key=lambda g: min(g[1])):
        out += ["  { [[", wrapped([str(b) for b in group], "    "), "  ]], [[",
                wrapped([str(i) for i in sorted(members)], "    "), "  ]] },"]
    out += ["}", "", "VS.GearSuffixes = {}", "local groupOf -- itemID -> its group's bonuses: { [name] = bonus }", "",
            "local function Load()",
            "  local nameOf = {}",
            "  for bonus, name in NAMES:gmatch(\"(%d+)=(%d+)\") do",
            "    nameOf[bonus] = tonumber(name)",
            "  end",
            "  groupOf = {}",
            "  for _, group in ipairs(GROUPS) do",
            "    local byName = {}",
            "    for bonus in group[1]:gmatch(\"%d+\") do",
            "      byName[nameOf[bonus]] = tonumber(bonus)",
            "    end",
            "    for item in group[2]:gmatch(\"%d+\") do",
            "      groupOf[tonumber(item)] = byName",
            "    end",
            "  end",
            "  NAMES, GROUPS = nil, nil",
            "end",
            "",
            "-- The bonus of an item with the suffix the auction house gives (itemKey.itemSuffix), or nil when the tables",
            "-- don't have it.",
            "function VS.GearSuffixes.Bonus(itemID, suffix)",
            "  if not groupOf then",
            "    Load()",
            "  end",
            "  local group = groupOf[itemID]",
            "  return group and group[suffix]",
            "end",
            ""]
    with open(OUT, "w", encoding="utf-8", newline="\r\n") as f:
        f.write("\n".join(out))
    print(f"{sum(map(len, groups.values()))} items, {len(groups)} groups, {len(used)} bonuses, {os.path.getsize(OUT) // 1024} KB")


if __name__ == "__main__":
    main()
