"""Runs the real Prices.lua, Tooltip.lua and Core.lua: merchant prices are saved per character with the merchant and
its zone, a dearer merchant doesn't replace a cheaper one, tooltips show the merchant, and login keeps the prices."""
import sys
from lupa.lua51 import LuaRuntime
from harness import ADDON as A
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
local mt = {}
local function stub() return setmetatable({}, mt) end
mt.__index = function() return function() return stub() end end
mt.__call = function() return stub() end
SCRIPTS = {}
function CreateFrame() local f = {}; function f:RegisterEvent() end; function f:UnregisterEvent() end
  function f:SetScript(n, fn) SCRIPTS[#SCRIPTS + 1] = fn end; return f end
setmetatable(_G, { __index = function(_, k)
  if k == 'VendorSniperDB' or k == 'TooltipDataProcessor' or k == 'C_MerchantFrame' or k == 'TooltipUtil' then return nil end
  return stub() end })
VS = { Recipes = {} }
function VS.On() end
function VS.SafeRegister() end
function VS.Debug(...) DEBUG = string.format(...) end
ME = "Elf-Realm"
function VS.Recipes.CharacterKey() return ME end
-- the merchant window
NPC, ZONE, ITEMS = nil, nil, {}
function UnitName(u) if u == 'npc' then return rawget(_G, 'NPC') end end
function GetRealZoneText() return rawget(_G, 'ZONE') end
function GetMerchantNumItems() return #ITEMS end
function GetMerchantItemID(i) return ITEMS[i][1] end
function GetMerchantItemInfo(i) return nil, nil, ITEMS[i][2], ITEMS[i][3] or 1, nil, nil, nil, false end
-- tooltips
NORMAL_FONT_COLOR = { r = 1, g = 0.8, b = 0 }
WHITE_FONT_COLOR = { WrapTextInColorCode = function(_, t) return t end }
function GetMoneyString(c) return tostring(c) .. "c" end
C_Item = { GetItemInfoInstant = function(link) return tonumber(link) end }
Auctionator = { Tooltip = { ShowTipWithPricing = function() end }, API = { v1 = {} } }
AUCTION = {}
function Auctionator.API.v1.GetAuctionPriceByItemID(_, id) return AUCTION[id] end
function Auctionator.API.v1.GetVendorPriceByItemID(_, id) return 200 end
HOOK = nil
function hooksecurefunc(t, name, fn) if name == 'ShowTipWithPricing' then HOOK = fn end end
""")
load = lambda f: lua.eval("function(s, n) return assert(loadstring(s, n)) end")(open(A + f, encoding="utf-8").read(), f)("Auctionator_VendorSniper", lua.globals().VS)
load("Prices.lua")
lua.execute("VS.GetSetting = function() return true end; VendorSniperDB = {}; MERCHANT = SCRIPTS[#SCRIPTS]")
load("Tooltip.lua")
ok = 0
def check(c, w):
    global ok
    assert c, w
    ok += 1
    print("ok:", w)
visit = lambda npc, zone, items: lua.execute(f"NPC, ZONE = {npc!r}, {zone!r}; ITEMS = {items}; MERCHANT()".replace("None", "nil"))
tip = lua.eval("""function(id) local lines = {}
  local t = { IsForbidden = function() return false end,
    AddDoubleLine = function(_, l, r) lines[#lines + 1] = l .. ' | ' .. tostring(r) end,
    AddLine = function(_, l, r, g, b, wrap) lines[#lines + 1] = l .. (wrap and ' [wrap]' or '') end }
  HOOK(t, tostring(id)) return table.concat(lines, '\\n') end""")
price = lambda: lua.eval("VendorSniperDB.vendorPrices[1708]['Elf-Realm']")
where = lambda: lua.eval("VS.Prices.VendorWhere(1708, 'Elf-Realm')")

print(tip(1708)); check("Merchant price (cheapest) | 200c" in tip(1708) and "Allison" not in tip(1708),
      "never seen at a merchant: Auctionator's price, no merchant line")
visit("Innkeeper Allison", "Stormwind City", "{ { 1708, 180 } }")
check(price() == 180 and where() == "Innkeeper Allison, Stormwind City", "honored merchant saved with name and zone")
print(tip(1708)); check(tip(1708) == "Merchant price (cheapest) | 180c\n   Innkeeper Allison, Stormwind City [wrap]",
      "tooltip: price, then the merchant on its own wrapped line")
visit("Bartender Bob", "Westfall", "{ { 1708, 200 } }")
check(price() == 180 and where() == "Innkeeper Allison, Stormwind City", "a dearer merchant later doesn't replace it")
visit("Innkeeper Allison", "Stormwind City", "{ { 1708, 190 } }")
check(price() == 190, "the same merchant's new price replaces it (a price change)")
visit("Innkeeper Firebrew", "Ironforge", "{ { 1708, 171 } }")
check(price() == 171 and where() == "Innkeeper Firebrew, Ironforge", "a cheaper merchant replaces it, with its place")
lua.execute("AUCTION[1708] = 100")
t = tip(1708); print(t)
check(t == "Merchant price | 171c\n   Innkeeper Firebrew, Ironforge [wrap]\n   Cheaper on the auction house | 100c",
      "auction house cheaper: merchant line, then the auction house line")
lua.execute("AUCTION[1708] = nil; VendorSniperDB.vendorPrices[1708]['Alt-Realm'] = 150")
t = tip(1708); print(t)
check(t == "Merchant price (cheapest) (Alt) | 150c", "an alt's cheaper price saved before (no place): no merchant line")
lua.execute("VendorSniperDB.vendorPrices[4] = { ['Elf-Realm'] = 50 }; VendorSniperDB.vendorWhere = nil")
visit("Someone", "Elsewhere", "{ { 4, 60 } }")
check(lua.eval("VendorSniperDB.vendorPrices[4]['Elf-Realm']") == 50, "an old price with no place: a dearer one doesn't replace it")
visit(None, None, "{ { 4, 40 } }")
check(lua.eval("VendorSniperDB.vendorPrices[4]['Elf-Realm']") == 40 and lua.eval("VS.Prices.VendorWhere(4, 'Elf-Realm')") is None,
      "no merchant name (odd window): price kept, no place")

# Core.lua's cleanup at login: 0.4.0's bare numbers go, characters' tables stay
lua.execute("VendorSniperDB = nil; SCRIPTS = {}")
load("Core.lua")
lua.execute("""VendorSniperDB = { vendorPrices = { [1708] = { ['Elf-Realm'] = 171 }, [2] = 99 }, vendorWhere = { [1708] = { ['Elf-Realm'] = 'X, Y' } } }
for _, fn in ipairs(SCRIPTS) do pcall(fn, CreateFrame(), 'ADDON_LOADED', 'Auctionator_VendorSniper') end""")
check(lua.eval("VendorSniperDB.vendorPrices[1708]['Elf-Realm']") == 171 and lua.eval("VendorSniperDB.vendorPrices[2]") is None,
      "login keeps characters' merchant prices, drops 0.4.0's leftovers")
check(lua.eval("VendorSniperDB.vendorWhere[1708]['Elf-Realm']") == "X, Y", "login keeps the merchant places")
print(f"\nall {ok} checks passed")
