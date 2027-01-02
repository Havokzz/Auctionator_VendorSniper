"""Hovers recipe items through the real Recipes.lua, RecipeItems.lua, Crafting.lua and Tooltip.lua: the craft's profit
shows even when the recipe item and its craft have different names, and in any language."""
from harness import GAME, Checker, load, new_lua

lua = new_lua()
lua.execute(GAME)  # stand-ins for the rest of the game
lua.execute(r"""
ME = "Brewer"
function UnitFullName() return ME, "Realm" end
function GetTime() return 0 end
function GetMoneyString(c) return c .. "c" end
Enum = { ItemClass = { Recipe = 9 }, CraftingReagentType = { Basic = 1 } }
C_TradeSkillUI, TooltipDataProcessor, TooltipUtil, C_Traits = {}, false, false, false
NORMAL_FONT_COLOR = { r = 1, g = 0.8, b = 0 }
WHITE_FONT_COLOR = { WrapTextInColorCode = function(_, t) return t end }
function CreateColor() return WHITE_FONT_COLOR end
NAMES = { [13478] = "Recipe: Elixir of Superior Defense", [12958] = "配方：转化奥金", [14468] = "Pattern: Runecloth Bag",
  [999999] = "Recipe: Brand New Brew", [999998] = "Recipe: Unheard Of" }
C_Item = { GetItemInfo = function(id) return NAMES[tonumber(id)] or "Item " .. tostring(id) end,
  GetItemNameByID = function(id) return NAMES[id] end,
  GetItemInfoInstant = function(link) return tonumber(link), nil, nil, nil, nil, 9 end,
  GetItemIconByID = function() return 1 end, GetItemCount = function() return 0 end }
local function R(name, out, made) return { name = name, output = out, made = made or 1, reagents = { { itemID = 1, quantity = 2 } } } end
VendorSniperDB = { characters = {
  ["Brewer-Realm"] = { professions = { Alchemy = { professionID = 171, recipes = { [17187] = R("Transmute: Arcanite", 12360) } } },
    unlearned = { Alchemy = { professionID = 171, recipes = { [17554] = R("Elixir of Greater Defense", 13445),
      [888] = R("Brand New Brew", 777) } } } },
  ["Sewer-Realm"] = { professions = { Tailoring = { professionID = 197, recipes = { [18405] = R("Runecloth Bag", 14046) } } } } } }
VS = { On = function() end, Fire = function() end, Print = function() end, Debug = function(...) DEBUG = string.format(...) end,
  GetSetting = function() return true end, SafeRegister = function() end,
  Prices = { Cheapest = function() return 10, "AH" end, Auction = function() return 100 end, AgeDays = function() return 0 end,
    VendorBuy = function() end, VendorWhere = function() end },
  UI = setmetatable({}, { __index = function() return function() return "" end end }),
  ItemData = { GetSellInfo = function() return 5 end }, Disenchant = { GetValue = function() end },
  DisenchantClick = { KnowsDisenchant = function() return false end },
  Sales = { Rate = function() end, RateText = function() end }, AutoSell = { MarkedCount = function() return 0 end } }
Auctionator = { Tooltip = { ShowTipWithPricing = function() end } }
function hooksecurefunc(t, name, fn) if name == "ShowTipWithPricing" then HOOK = fn end end
function Tip(id)
  local lines = {}
  HOOK({ IsForbidden = function() return false end, AddDoubleLine = function(_, l, r) lines[#lines + 1] = l .. " | " .. tostring(r) end,
    AddLine = function(_, l) lines[#lines + 1] = l end }, tostring(id))
  return table.concat(lines, "\n")
end
""")
for path in ("RecipeItems.lua", "Recipes.lua", "Crafting.lua", "Tooltip.lua"):
    load(lua, path)
c = Checker()
tip = lambda item: lua.eval(f"Tip({item})")

c.check("Crafting profit | +75c" in tip(13478), "Elixir of Superior Defense, whose craft is called Elixir of Greater Defense")
c.check("Crafting profit | +75c" in tip(12958), "a transmute, with its name in Chinese")
c.check("Crafting profit (Sewer) | +75c" in tip(14468) and "Sewer already knows this recipe" in tip(14468),
        "another character's recipe: their name, and that they know it")
c.check("Crafting profit | +75c" in tip(999999), "a recipe item newer than the tables: found by its name")
c.check("Crafting profit" not in tip(999998), "a recipe none of your characters has seen: nothing")
c.check("Crafting profit" not in tip(6663), "nor for one the tables know but no character has seen")
c.check(lua.eval("VS.RecipeItems.Teaches(13478)") == 17554 and lua.eval("VS.RecipeItems.Teaches(5)") is None,
        "the table: what an item teaches, nil for other items")
c.check(lua.eval("DEBUG") is None or "error" not in lua.eval("DEBUG"), f"no errors ({lua.eval('DEBUG')})")
c.done()
