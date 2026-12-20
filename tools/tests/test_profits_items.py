"""Loads the whole add-on against the game stand-in, opens the real Profits window on its Mat Sniper view, and checks
that items the game hasn't loaded yet (shown as "item 16724") are loaded and the list drawn again: once per opening,
only the unloaded ones, and not again for one that never loads until the window is opened again."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{ profitsView = "sniper" }})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
date = os.date
-- one day of sniping: three items, 2589 loaded, 16724 and 16723 not
VS.Profits.DayKey = function(t) return os.date("%Y-%m-%d", t) end
VS.Profits.SnipeDay = function(key)
  if key ~= os.date("%Y-%m-%d", NOW) then return nil end
  return {{ profit = 0, count = 3, spent = 0, items = {{
    [2589] = {{ units = 10, spent = 100, worth = 200, valuedPaid = 100 }},
    [16724] = {{ units = 1, spent = 50000, worth = 65550, valuedPaid = 50000 }},
    [16723] = {{ units = 1, spent = 50000, worth = 57000, valuedPaid = 50000 }} }} }}
end
LOADED = {{ [2589] = true }}
C_Item.GetItemInfo = StrictItemInfo(function(id)
  if LOADED[id] then return "Item" .. id, "[Item" .. id .. "]" end
end)
CALLS = {{}}
VS.ItemData.LoadMany = function(ids, timeout, onDone)
  table.sort(ids); CALLS[#CALLS + 1] = table.concat(ids, ","); LAST_DONE = onDone; return {{}}
end
VS.UI.ToggleProfits("sniper")
for _, f in ipairs(FRAMES) do if rawget(f, "itemRows") then WINDOW = f end end
function Open() WINDOW.__scripts.OnShow(WINDOW) end
function RowTexts()
  local t = {{}}
  for _, row in ipairs(WINDOW.itemRows) do
    if rawget(row, "data") then t[#t + 1] = rawget(row.item, "__text") or "" end
  end
  return table.concat(t, "|")
end
""")
c = Checker()
L, X = lua.eval, lua.execute
c.check(L("WINDOW ~= nil"), "the Profits window was made")
X("Open()")
c.check(L("#CALLS") == 1 and L("CALLS[1]") == "16723,16724",
        "opening it asks the game to load the two unloaded items, not the loaded one")
X("LOADED[16724], LOADED[16723] = true, true; LAST_DONE(0)")
c.check(L("#CALLS") == 1, "once they've loaded, the list is drawn again without asking again")
X("LOADED[16723] = nil; LAST_DONE(1)")
c.check(L("#CALLS") == 1, "an item that never loads isn't asked for again while the window stays open")
X("Open()")
c.check(L("#CALLS") == 2 and L("CALLS[2]") == "16723", "opening the window again asks for it once more")
X("LOADED[16723] = true; Open()")
c.check(L("#CALLS") == 2, "with every item loaded, opening it asks for nothing")
c.done()
