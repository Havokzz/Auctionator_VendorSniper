"""Offline tests for Mat Sniper profiles (Shop.lua): migration of the old list, switching, saving per
character, new, copy, rename, delete and Min units. Runs the add-on's own Shop.lua in Lua 5.1 (lupa) with the
game's API stubbed.

    python tools/test_shop_profiles.py
"""

import os
import sys

from lupa.lua51 import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
SHOP = os.path.join(HERE, "..", "Auctionator_VendorSniper", "Shop.lua")

STUBS = r"""
-- anything: a table whose every field is a function returning nothing (frames, game namespaces)
local function Anything()
  local t = {}
  return setmetatable(t, { __index = function(_, key)
    return function() end
  end })
end
CreateFrame = function() return Anything() end
C_Timer = { After = function() end, NewTimer = function() return Anything() end,
  NewTicker = function() return Anything() end }
C_AuctionHouse = Anything()
C_Item = Anything()
Enum = setmetatable({}, { __index = function() return {} end })
GetTime = function() return 0 end
GetMoney = function() return 0 end
time = os.time
date = os.date
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove = table.insert, table.remove
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
hooksecurefunc = function() end
geterrorhandler = function() return error end

printed = {}
fired = {}
character = "Alice-Realm"
VS = {
  Print = function(text, ...) if select("#", ...) > 0 then text = text:format(...) end
    printed[#printed + 1] = text end,
  Debug = function() end,
  SafeRegister = function() return true end,
  On = function() end,
  Fire = function(name) fired[#fired + 1] = name end,
  GetSetting = function() return nil end,
  FormatMoney = function(c) return tostring(c) end,
  Recipes = { CharacterKey = function() return character end },
  Prices = { Auction = function() return 1000 end },
}
"""


def fresh(db):
    """A new Lua state with Shop.lua loaded and VendorSniperDB set to db (a Lua table constructor)."""
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(STUBS)
    with open(SHOP, "rb") as f:
        source = f.read().decode("utf-8")
    chunk = lua.eval("function(src) return assert(loadstring(src, '@Shop.lua')) end")(source)
    chunk("Auctionator_VendorSniper", lua.globals().VS)
    lua.execute("VendorSniperDB = " + db)
    return lua


def run(lua, code):
    return lua.execute(code)


def pair(lua, code):
    """ok, why from a call that returns true alone, or false and why."""
    result = lua.execute(code)
    return result if isinstance(result, tuple) else (result, None)


FAILED = []


def check(name, condition):
    print(("ok   " if condition else "FAIL ") + name)
    if not condition:
        FAILED.append(name)


def test_migration():
    lua = fresh("{ shopList = { { itemID = 2589, maxPrice = 50 }, { itemID = 4306, toBuy = 3, off = true } },"
                " shopMinUnits = 5 }")
    name, count, units, old, old_units = run(lua, """
      local name = VS.Shop.GetProfile()
      return name, #VS.Shop.GetList(), VS.Shop.GetMinUnits(), VendorSniperDB.shopList, VendorSniperDB.shopMinUnits
    """)
    check("migration: the old list becomes Default", name == "Default" and count == 2)
    check("migration: Min units comes along", units == 5)
    check("migration: the old keys are gone", old is None and old_units is None)
    same = run(lua, """
      local list = VS.Shop.GetList()
      return list[1].itemID == 2589 and list[1].maxPrice == 50 and list[2].toBuy == 3 and list[2].off == true
    """)
    check("migration: entries keep price, To buy and tick", same)
    check("migration: only one profile", run(lua, "return #VS.Shop.GetProfiles()") == 1)

    lua = fresh("{}")
    name, count, units = run(lua, """
      local name = VS.Shop.GetProfile()
      return name, #VS.Shop.GetList(), VS.Shop.GetMinUnits()
    """)
    check("new user: an empty Default", name == "Default" and count == 0 and units == 1)

    lua = fresh("{ shopMinUnits = 4 }")
    check("no list yet: Min units still kept", run(lua, "return VS.Shop.GetMinUnits()") == 4)


def test_older_version_list_kept():
    # profiles exist, then an older version was run and saved a list of its own: kept as another profile
    lua = fresh("{ shopProfiles = { Default = { list = { { itemID = 1 } }, minUnits = 2 } },"
                " shopList = { { itemID = 7 } }, shopMinUnits = 1 }")
    names = run(lua, "return table.concat(VS.Shop.GetProfiles(), ',')")
    check("older version's list kept as Default 2", names == "Default,Default 2")
    name, count = run(lua, "local n, p = VS.Shop.GetProfile() return n, #p.list")
    check("still on Default after", name == "Default" and count == 1)
    # an empty list saved by an older version adds nothing
    lua = fresh("{ shopProfiles = { Default = { list = {}, minUnits = 1 } }, shopList = {}, shopMinUnits = 1 }")
    check("an empty old list adds no profile", run(lua, "return #VS.Shop.GetProfiles()") == 1)
    check("and its keys go",
          run(lua, "return VendorSniperDB.shopList == nil and VendorSniperDB.shopMinUnits == nil"))


def test_new_copy_switch_per_character():
    lua = fresh("{ shopList = { { itemID = 2589, maxPrice = 50, toBuy = 10 } }, shopMinUnits = 3 }")
    ok, why = pair(lua, "return VS.Shop.NewProfile('Herbs')")
    check("new profile: created", ok is True)
    name, count, units = run(lua, "return (VS.Shop.GetProfile()), #VS.Shop.GetList(), VS.Shop.GetMinUnits()")
    check("new profile: switched to it, empty, Min units 1", name == "Herbs" and count == 0 and units == 1)
    run(lua, "VS.Shop.Add(765) VS.Shop.SetMinUnits(8)")
    check("adding goes to the active profile",
          run(lua, "return #VendorSniperDB.shopProfiles.Herbs.list") == 1
          and run(lua, "return #VendorSniperDB.shopProfiles.Default.list") == 1)
    check("Min units saved in the profile", run(lua, "return VendorSniperDB.shopProfiles.Herbs.minUnits") == 8)

    # another character: still on Default, and its choice is its own
    run(lua, "character = 'Bob-Realm'")
    name, units = run(lua, "return (VS.Shop.GetProfile()), VS.Shop.GetMinUnits()")
    check("another character starts on Default", name == "Default" and units == 3)
    run(lua, "VS.Shop.SetProfile('herbs')")  # any capitals
    check("switching finds any capitals", run(lua, "return (VS.Shop.GetProfile())") == "Herbs")
    run(lua, "VS.Shop.SetProfile('Default')")
    run(lua, "character = 'Alice-Realm'")
    check("each character remembers its own", run(lua, "return (VS.Shop.GetProfile())") == "Herbs")

    # copy: a deep copy of the list and Min units
    ok, why = pair(lua, "return VS.Shop.NewProfile('Herbs AH2', true)")
    check("copy: created", ok is True)
    same = run(lua, """
      local a, b = VendorSniperDB.shopProfiles.Herbs, VendorSniperDB.shopProfiles["Herbs AH2"]
      return #a.list == #b.list and a.list[1] ~= b.list[1] and a.list[1].itemID == b.list[1].itemID
        and b.minUnits == 8
    """)
    check("copy: same items and Min units, separate tables", same)
    run(lua, "VS.Shop.SetToBuy(1, 2)")
    check("copy: editing the copy leaves the original",
          run(lua, "return VendorSniperDB.shopProfiles.Herbs.list[1].toBuy") is None)

    ok, why = pair(lua, "return VS.Shop.NewProfile('  herbs ')")
    check("names: a taken name (any capitals) is refused", ok is False and "already" in why)
    ok, why = pair(lua, "return VS.Shop.NewProfile('   ')")
    check("names: an empty name is refused", ok is False)
    ok, why = pair(lua, "return VS.Shop.NewProfile(string.rep('x', 33))")
    check("names: a too-long name is refused", ok is False)
    check("free name", run(lua, "return VS.Shop.FreeProfileName('Herbs')") == "Herbs 2")


def test_rename_delete():
    lua = fresh("{ shopList = { { itemID = 1 } } }")
    run(lua, "VS.Shop.NewProfile('Cloth')")
    run(lua, "character = 'Bob-Realm' VS.Shop.SetProfile('Cloth')")
    ok, why = pair(lua, "return VS.Shop.RenameProfile('cloth', 'Cloth AH')")
    check("rename: done", ok is True)
    check("rename: Bob follows it", run(lua, "return (VS.Shop.GetProfile())") == "Cloth AH")
    run(lua, "character = 'Alice-Realm'")
    check("rename: Alice follows it", run(lua, "return (VS.Shop.GetProfile())") == "Cloth AH")
    ok, why = pair(lua, "return VS.Shop.RenameProfile('Cloth AH', 'default')")
    check("rename: onto another's name refused", ok is False)
    ok, why = pair(lua, "return VS.Shop.RenameProfile('Cloth AH', 'cloth ah')")
    check("rename: capitals only is allowed",
          ok is True and run(lua, "return (VS.Shop.GetProfile())") == "cloth ah")

    ok, why = pair(lua, "return VS.Shop.DeleteProfile('cloth ah')")
    check("delete: done", ok is True)
    check("delete: Alice back on Default", run(lua, "return (VS.Shop.GetProfile())") == "Default")
    run(lua, "character = 'Bob-Realm'")
    check("delete: Bob back on Default", run(lua, "return (VS.Shop.GetProfile())") == "Default")
    ok, why = pair(lua, "return VS.Shop.DeleteProfile('Default')")
    check("delete: the last profile stays", ok is False and run(lua, "return #VS.Shop.GetProfiles()") == 1)

    # Default gone: characters fall back to the first by name
    lua = fresh("{}")
    run(lua, "VS.Shop.NewProfile('Zeta') VS.Shop.NewProfile('Alpha') VS.Shop.DeleteProfile('Default')")
    run(lua, "character = 'Carol-Realm'")
    check("no Default: the first by name", run(lua, "return (VS.Shop.GetProfile())") == "Alpha")


def test_events_and_command():
    lua = fresh("{}")
    run(lua, "VS.Shop.NewProfile('Ore') fired = {}")
    run(lua, "VS.Shop.SetProfile('Default')")
    events = run(lua, "return table.concat(fired, ',')")
    check("switching fires SHOP_PROFILES_CHANGED and SHOP_CHANGED",
          "SHOP_PROFILES_CHANGED" in events and "SHOP_CHANGED" in events)
    run(lua, "fired = {} VS.Shop.SetProfile('Default')")
    check("switching to the same profile fires nothing", run(lua, "return #fired") == 0)
    run(lua, "printed = {} VS.Shop.ProfileCommand('')")
    line = run(lua, "return printed[1]")
    check("/vsnipe profile lists them", "Default" in line and "Ore" in line and "this character" in line)
    run(lua, "printed = {} VS.Shop.ProfileCommand('ore')")
    check("/vsnipe profile ore switches", run(lua, "return (VS.Shop.GetProfile())") == "Ore"
          and "Ore" in run(lua, "return printed[1]"))
    run(lua, "printed = {} VS.Shop.ProfileCommand('nope')")
    check("/vsnipe profile nope says so", "no profile" in run(lua, "return printed[1]"))
    check("Min units: a bad value is 1", run(lua, "VS.Shop.SetMinUnits('x') return VS.Shop.GetMinUnits()") == 1)
    check("Shop.MinUnits uses the profile", run(lua, "VS.Shop.SetMinUnits(6) return VS.Shop.MinUnits({})") == 6)


def test_switch_stops_sniping():
    lua = fresh("{ shopList = { { itemID = 2589, maxPrice = 50 } } }")
    run(lua, "VS.Shop.NewProfile('Empty') VS.Shop.SetProfile('Default')")
    run(lua, "AuctionHouseFrame = { IsShown = function() return true end } VS.Shop.Press()")
    check("sniping started", run(lua, "return (VS.Shop.GetStep())") == run(lua, "return VS.Shop.WATCHING"))
    ok, why = pair(lua, "printed = {} return VS.Shop.SetProfile('Empty')")
    check("switching stops sniping", ok is True
          and run(lua, "return (VS.Shop.GetStep())") == run(lua, "return VS.Shop.IDLE")
          and "stopped" in run(lua, "return printed[#printed]"))


if __name__ == "__main__":
    test_migration()
    test_older_version_list_kept()
    test_new_copy_switch_per_character()
    test_rename_delete()
    test_events_and_command()
    test_switch_stops_sniping()
    print("\n%d failed" % len(FAILED) if FAILED else "\nall passed")
    sys.exit(1 if FAILED else 0)
