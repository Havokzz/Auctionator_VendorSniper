"""Writes Auctionator_VendorSniper/RecipeItems.lua from the game's own tables (not part of the add-on).

    python tools/make_recipe_items.py <build>      (the game's build, such as 1.60.1.71619)

Which craft each recipe item ("Recipe: Elixir of Superior Defense") teaches. The names often match, but not always
(that one teaches "Elixir of Greater Defense"), and each language writes them its own way. The client's tables, read
here as CSV from wago.tools: Item (class 9: recipes), ItemXItemEffect and ItemEffect (trigger 6: the spell it teaches)
and SkillLineAbility (the spells that belong to a profession; class books teach others). Run it again after a patch
that adds recipes.
"""
import collections
import os
import sys

from make_suffixes import table, wrapped

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Auctionator_VendorSniper", "RecipeItems.lua")
RECIPE_CLASS = "9"  # Item.ClassID
TEACHES = "6"  # ItemEffect.TriggerType
# Blacksmithing, Leatherworking, Alchemy, Cooking, Tailoring, Engineering, Enchanting, First Aid, Mining, Fishing,
# Herbalism
PROFESSIONS = {"164", "165", "171", "185", "197", "202", "333", "129", "186", "356", "182"}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    build = sys.argv[1]
    recipes = {r["ID"] for r in table("Item", build) if r["ClassID"] == RECIPE_CLASS}
    crafts = {r["Spell"] for r in table("SkillLineAbility", build) if r["SkillLine"] in PROFESSIONS}
    teaches = {r["ID"]: r["SpellID"] for r in table("ItemEffect", build)
               if r["TriggerType"] == TEACHES and r["SpellID"] in crafts}
    found = collections.defaultdict(set)
    for r in table("ItemXItemEffect", build):
        if r["ItemID"] in recipes and r["ItemEffectID"] in teaches:
            found[int(r["ItemID"])].add(int(teaches[r["ItemEffectID"]]))
    if not found:
        sys.exit("no recipe items found: have the tables changed?")
    several = [item for item, spells in found.items() if len(spells) > 1]
    if several:
        sys.exit(f"these items teach more than one craft: {several}")

    out = [
        "local _, VS = ...",
        "",
        f"-- Made by tools/make_recipe_items.py from the game's tables (build {build}): don't edit it by hand.",
        "-- The craft each recipe item teaches: item=recipe (the recipe's ID is its spell's). Their names don't always",
        "-- match: \"Recipe: Elixir of Superior Defense\" teaches \"Elixir of Greater Defense\".",
        "local TEACHES = [[",
        wrapped([f"{item}={min(spells)}" for item, spells in sorted(found.items())], "  "),
        "]]",
        "",
        "VS.RecipeItems = {}",
        "local recipeOf -- itemID -> recipeID",
        "",
        "-- The recipe an item teaches, or nil when the tables don't have it.",
        "function VS.RecipeItems.Teaches(itemID)",
        "  if not recipeOf then",
        "    recipeOf = {}",
        "    for item, recipe in TEACHES:gmatch(\"(%d+)=(%d+)\") do",
        "      recipeOf[tonumber(item)] = tonumber(recipe)",
        "    end",
        "    TEACHES = nil",
        "  end",
        "  return recipeOf[itemID]",
        "end",
        "",
    ]
    with open(OUT, "w", encoding="utf-8", newline="\r\n") as f:
        f.write("\n".join(out))
    print(f"{len(found)} recipe items")


if __name__ == "__main__":
    main()
