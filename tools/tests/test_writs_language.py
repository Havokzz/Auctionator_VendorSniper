"""The Writs tab on a French client (GitHub issue #3): the items the orders ask for are shown and searched by the
name the game gives, not the English one the order list is keyed by. Also: every order has its item's ID built in
(finding it by name only works on an English client), and nothing is searched before the names have loaded."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(r"""
NAMES, REQUESTED, SEARCHES, PRINTED = {}, {}, {}, {}
C_Item.GetItemInfo = StrictItemInfo(function(item) return NAMES[item] end)
C_Item.RequestLoadItemDataByID = function(id) REQUESTED[id] = true end
C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == DONE end }
Auctionator.API.v1.MultiSearchAdvanced = function(_, terms) SEARCHES[#SEARCHES + 1] = terms end
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
VS.Print = function(text, ...) PRINTED[#PRINTED + 1] = text:format(...) end
function Find(orderID)
  for _, row in ipairs(VS.Writs.GetRows()) do if row.orderID == orderID then return row end end
end
""")
c = Checker()
L, X = lua.eval, lua.execute
BAG = 264153  # Runecloth Bag

rows = list(L("VS.Writs.GetRows()").values())
missing = [r.name for r in rows if not r.itemID]
c.check(len(rows) == 120 and not missing, f"all {len(rows)} orders have their item's ID built in ({missing})")
c.check(all(r.questID for r in rows), "every order has its quest")
for order, item in ((264020, 5540), (264082, 4393), (264089, 10498), (264116, 9224)):
    c.check(L(f"Find({order}).itemID") == item, f"order {order} asks for item {item}")

# names not loaded yet
c.check(L(f"Find({BAG}).name") == "Runecloth Bag", "before the name loads, the English one stands in")
X(f"REQUESTED = {{}}; VS.Writs.Search(Find({BAG}))")
c.check(L("#SEARCHES") == 0, "nothing is searched before the names have loaded")
c.check(L(f"REQUESTED[{BAG}] and REQUESTED[14046]"), "a click asks the game for both names")
c.check("click again" in (L("PRINTED[#PRINTED]") or ""), "and says to click again")

X(f'NAMES[{BAG}] = "Commande d\'artisan : Sac en étoffe runique"')
X(f"VS.Writs.Search(Find({BAG}))")
c.check(L("#SEARCHES") == 0, "still nothing with only the order's name loaded")

# loaded, in French
X('NAMES[14046] = "Sac en étoffe runique"')
row = L(f"Find({BAG})")
c.check(row.name == "Sac en étoffe runique", "the row shows the French name")
c.check(L(f"(function() DONE = 94353; local done = Find({BAG}).done; DONE = nil; return done end)()") is True,
        "an order done already is still recognised")
X(f"VS.Writs.Search(Find({BAG}))")
terms = [t.searchString for t in L("SEARCHES[1] or {}").values()]
c.check(terms == ["Commande d'artisan : Sac en étoffe runique", "Sac en étoffe runique"],
        f"the search uses the French names ({terms})")
c.check(L("SEARCHES[1] and SEARCHES[1][2] and SEARCHES[1][2].isExact and SEARCHES[1][2].quantity") == 1, "an exact search, for the amount needed")

# sold by a vendor: only the order is searched, and the item's name isn't waited for
X(f"NAMES[14046] = nil; local row = Find({BAG}); row.via = 'vendor'; VS.Writs.Search(row)")
c.check(L("#SEARCHES") == 2 and L("#SEARCHES[2]") == 1, "an item from a vendor isn't searched")

# the tab asks the game for the items' names, not only the orders'
X('REQUESTED = {}; PANEL = VS.UI.CreateWritsTab(CreateFrame("Frame")); PANEL.__scripts.OnShow(PANEL)')
c.check(L("REQUESTED[264082] and REQUESTED[14046] and REQUESTED[4393]"), "opening the tab loads orders and items")
c.check(not L("REQUESTED[264153]"), "but not a name that's loaded already")
c.check(L("#ERRORS") == 0, f"no errors ({list(L('ERRORS').values())[:2]})")
c.done()
