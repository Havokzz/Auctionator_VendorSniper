"""Master Chef in Crafting.lua: its rank is read from the legacy talents, and a cooking recipe's profit counts the extra
food it makes, for this character and your others; nothing else is changed by it."""
from harness import Checker, load, new_lua

lua = new_lua()
lua.execute(r"""
TIMERS, EVENTS, FIRED = {}, {}, 0
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end }
function RunTimers() local t = TIMERS; TIMERS = {}; for _, fn in ipairs(t) do fn() end end
FRAMES = {}
function CreateFrame() local f = { ev = {} }
  function f:RegisterEvent(e) self.ev[e] = true end
  function f:SetScript(_, fn) self.fn = fn end
  FRAMES[#FRAMES + 1] = f; return f end
function Event(e) for _, f in ipairs(FRAMES) do if f.ev[e] and f.fn then f.fn(f, e) end end; RunTimers() end
function UnitFullName() return ME or "Cook", "Realm" end
C_TradeSkillUI = {}
RANK, TREE = 5, 1187
C_Traits = {
  GetConfigIDByTreeID = function(tree) return not NO_CONFIG and tree == TREE and 77 or nil end,
  GetTreeNodes = function() return { 1, 2 } end,
  GetNodeInfo = function(_, node) return { entryIDs = { node * 10 }, activeRank = node == 2 and RANK or 3 } end,
  GetEntryInfo = function(_, entry) return { definitionID = entry + 1 } end,
  GetDefinitionInfo = function(d) return { spellID = d == 21 and 1225457 or 1225459 } end }
C_Item = { GetItemInfo = function(id) return "Item " .. id end, GetItemIconByID = function() return 1 end,
  GetItemCount = function() return 0 end }
local function R(out, made) return { name = "r" .. out, output = out, made = made, reagents = { { itemID = 1, quantity = 1 } } } end
VendorSniperDB = { characters = {
  ["Cook-Realm"] = { professions = { Kochen = { professionID = 185, recipes = { [100] = R(10, 1), [101] = R(11, 2) } },
      Alchemy = { professionID = 171, recipes = { [200] = R(20, 1) } } },
    unlearned = { Kochen = { professionID = 185, recipes = { [102] = R(12, 1) } } } },
  ["Alt-Realm"] = { masterChef = 20, professions = { Kochen = { professionID = 185, recipes = { [103] = R(13, 1) } } } },
  ["New-Realm"] = { professions = {} } } }
VS = { Debug = function() end, Print = function() end, handlers = {},
  Prices = { Cheapest = function() return 50, "AH" end, Auction = function() return 100 end, AgeDays = function() return 0 end },
  ItemData = { GetSellInfo = function() return 5 end }, Disenchant = { GetValue = function() end },
  DisenchantClick = { KnowsDisenchant = function() return false end }, Sales = { Rate = function() end },
  SafeRegister = function(f, e) return pcall(f.RegisterEvent, f, e) end }
function VS.On(n, fn) VS.handlers[n] = VS.handlers[n] or {}; table.insert(VS.handlers[n], fn) end
function VS.Fire(n) if n == "CRAFTING_CHANGED" then FIRED = FIRED + 1 end
  for _, fn in ipairs(VS.handlers[n] or {}) do fn() end end
function Row(id, key)
  for _, c in pairs(VendorSniperDB.characters) do for _, g in ipairs({ c.professions, c.unlearned or {} }) do
    for _, p in pairs(g) do if p.recipes[id] then return VS.Crafting.Evaluate(id, p.recipes[id], nil, key) end end end end end
""")
load(lua, "Recipes.lua")
load(lua, "Crafting.lua")
c = Checker()
L, X = lua.eval, lua.execute

c.check(L("Row(100).made") == 1 and L("Row(100).profit") == 45, "before the talent is read: one per craft, 45c profit")
X("Event('PLAYER_ENTERING_WORLD')")
c.check(L("VendorSniperDB.characters['Cook-Realm'].masterChef") == 50, "5/5 is read as 50%, past the other talents")
c.check(L("FIRED") == 1, "and the crafting tab is told")
c.check(L("Row(100).made") == 1.5 and L("Row(100).extra") == 50, "cooking: 1.5 per craft")
c.check(L("Row(100).revenue") == 142 and L("Row(100).profit") == 92, f"its profit counts them ({L('Row(100).profit')}c)")
c.check(L("Row(100).sales.vendor") == 7 and L("Row(100).listed") == 150, "so does each way to sell it")
c.check(L("Row(101).made") == 2.5, "a recipe that makes two: one more half of the time")
c.check(L("Row(102).made") == 1.5, "a cooking recipe not learned yet, as at the trainer")
c.check(L("Row(200).made") == 1 and L("Row(200).extra") is None and L("Row(200).profit") == 45, "alchemy: unchanged")
c.check(abs(L("Row(103, 'Alt-Realm').made") - 1.2) < 1e-9, "another character's recipe: their own rank")

X("Event('TRAIT_CONFIG_UPDATED')")
c.check(L("FIRED") == 1, "nothing changed: nothing is worked out again")
X("RANK = 2; Event('TRAIT_CONFIG_UPDATED')")
c.check(abs(L("Row(100).made") - 1.2) < 1e-9 and L("FIRED") == 2, "respecced to 2/5: 20%")
X("NO_CONFIG = true; Event('PLAYER_ENTERING_WORLD')")
c.check(abs(L("Row(100).made") - 1.2) < 1e-9, "the game doesn't say: what was known stays")
X("NO_CONFIG = nil; RANK = 0; Event('TRAIT_TREE_CHANGED')")
c.check(L("Row(100).made") == 1 and L("Row(100).extra") is None, "talent gone: one per craft again")
X("ME, RANK = 'Fresh', 5; Event('PLAYER_ENTERING_WORLD')")
c.check(L("VendorSniperDB.characters['Fresh-Realm']") is None, "a character without professions: nothing saved")
X("C_Traits = nil; ME = nil; Event('PLAYER_ENTERING_WORLD')")
c.check(L("Row(100).made") == 1, "a game without legacy talents: no error")
c.done()
