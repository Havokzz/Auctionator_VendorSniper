"""Loads every file in the TOC's order the way the game does, then fires the login events, and checks nothing
errors. Catches load-order mistakes like 2.8.0's: the game runs an add-on's files before its saved variables
exist, so anything that reads VendorSniperDB while the files load (Options built its Deals dropdown, and
Blizzard's dropdowns ask "is this selected?" right away) errors at every login.

The game's API is a permissive stand-in: frames and unknown functions return more stand-ins. What matters for
these bugs is real: VendorSniperDB is nil until ADDON_LOADED, dropdowns call their isSelected checks while being
set up, C_Item.GetItemInfo errors on nil, and times, money and strings are plain values.
"""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files



def run(saved):
    """Loads the add-on, then logs in. saved: Lua for the saved variables the game assigns before ADDON_LOADED
    (nil for a new user). Returns (file errors, event errors)."""
    lua = new_lua()
    lua.execute(GAME)
    file_errors = []
    for path in toc_files():
        try:
            load(lua, path)
        except Exception as e:  # noqa: BLE001 - every error is a finding
            file_errors.append(f"{path}: {str(e).splitlines()[0]}")
    lua.execute(f"rawset(_G, 'VendorSniperDB', {saved})")
    lua.execute(f"""
      Fire("ADDON_LOADED", "Auctionator"); Fire("ADDON_LOADED", "{ADDON_NAME}")
      Fire("PLAYER_LOGIN"); Fire("PLAYER_ENTERING_WORLD", true, false); RunTimers()
    """)
    event_errors = [str(e).splitlines()[0] for e in lua.globals().ERRORS.values()]
    saved_ok = lua.eval("type(rawget(_G, 'VendorSniperDB')) == 'table'")
    return file_errors, event_errors, saved_ok


c = Checker()
files = toc_files()
c.check(len(files) > 20, f"the TOC lists the add-on's files ({len(files)})")
for label, saved in (("a new user (no saved variables)", "nil"),
                     ("an existing user", "{ dealSource = 'both', minItemProfit = 100, autoScan = true }")):
    file_errors, event_errors, saved_ok = run(saved)
    for e in file_errors + event_errors:
        print("   ", e)
    c.check(not file_errors, f"{label}: every file loads without an error, before the saved variables exist")
    c.check(not event_errors, f"{label}: ADDON_LOADED, PLAYER_LOGIN and PLAYER_ENTERING_WORLD run without an error")
    c.check(saved_ok, f"{label}: VendorSniperDB is set up at ADDON_LOADED")
c.done()
