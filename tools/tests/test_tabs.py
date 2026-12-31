"""Loads the whole add-on, opens the auction house and checks the row of tabs: Writs and Merchant's Favor share one,
Writs & Favor, which shows one of the two, remembers which, and still opens the right one for a player whose saved
tab is from before they were merged."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files


def game(saved, companion=""):
    lua = new_lua()
    lua.execute(GAME)
    lua.execute("""
    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    function AuctionHouseFrame.SetTitle(_, title) TITLE = title end
    function AuctionHouseFrame.GetChildren() end
    """)
    for path in toc_files():
        load(lua, path)
    lua.execute(companion)
    lua.execute(f"""rawset(_G, "VendorSniperDB", {saved})
    Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); Fire("AUCTION_HOUSE_SHOW")
    VendorSniperTab:Show()
    function Show(frame) frame.__scripts.OnShow(frame) end -- as the game does when a tab comes into view
    function State()
      return table.concat({{ VendorSniperDB.sniperView or "?", VendorSniperDB.supplyView or "-",
        ProfiteerSupplyHost:IsShown() and "tab" or "", VendorSniperWritsTab:IsShown() and "writs" or "",
        VendorSniperFavorTab:IsShown() and "favor" or "" }}, " ")
    end""")
    return lua


c = Checker()
lua = game("{}")
L, X = lua.eval, lua.execute
c.check(L("#VendorSniperTab.Tabs") == 6, f"six tabs in the row ({L('#VendorSniperTab.Tabs')})")
c.check("supply" not in L("State()"), "a new player starts on another tab")
X('VS.UI.ShowSniperView("supply"); Show(ProfiteerSupplyHost)')
c.check(L("State()") == "supply writs tab writs ", f"Writs & Favor opens on Writs ({L('State()')})")
c.check(L("TITLE") == "Profiteer: Craftsman's Writs", "and the window's title says so")
X('ProfiteerSupplyHost.Show("favor")')
c.check(L("State()") == "supply favor tab  favor" and L("TITLE") == "Profiteer: Merchant's Favor",
        "the switch shows Merchant's Favor instead, title too")
X('VS.UI.ShowSniperView("deals"); ProfiteerSupplyHost.__scripts.OnHide(ProfiteerSupplyHost)')
c.check(L("State()") == "deals favor   ", "another tab: both views are hidden, so neither keeps recalculating")
X('VS.UI.ShowSniperView("supply"); Show(ProfiteerSupplyHost)')
c.check(L("State()") == "supply favor tab  favor", "back again: Merchant's Favor, as left")
for old in ("writs", "favor"):
    lua = game("{ sniperView = '%s' }" % old)
    lua.execute("Show(VendorSniperTab); Show(ProfiteerSupplyHost)")
    c.check(lua.eval("State()").split()[:4] == ["supply", old, "tab", old],
            f"a saved {old} tab from an older version opens {old} in the merged tab")

# companion add-ons' tabs: next to the tab they name, else at the end
lua = game("{}", """local function Panel(parent) return CreateFrame("Frame", nil, parent) end
ADDED = Profiteer_AddTab({ key = "skillup", label = "Skill Up", after = "crafting" }, Panel)
Profiteer_AddTab({ key = "lures", label = "Lures" }, Panel)
Profiteer_AddTab({ key = "lost", label = "Lost", after = "nosuchtab" }, Panel)""")
lua.execute("""ORDER = {} for i, tab in ipairs(VendorSniperTab.Tabs) do
  tab.__scripts.OnClick(tab) ORDER[i] = VendorSniperDB.sniperView end""")
order = lua.eval("table.concat(ORDER, ' ')")
c.check(order == "deals gear crafting skillup materials supply darkmoon lures lost",
        f"a companion's tab goes after the one it names, else last ({order})")
L = lua.eval
c.check(L("ERRORS[1]") is None, f"no errors ({L('ERRORS[1]')})")
c.done()
