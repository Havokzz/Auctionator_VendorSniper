"""Runs the real Sales.lua against a stand-in mailbox: a sold auction counts once, whether it's read with its gold or
again at 0 gold once taken; the one-time merge of mails remembered the old way fixes double counts and runs once."""
from lupa.lua51 import LuaRuntime
from harness import ADDON
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
NOW = 1797400000
function time() return NOW end
function GetRealmName() return "" end
function UnitFactionGroup() return "Horde" end
AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"
FRAME = nil
function CreateFrame() local f = { scripts = {} }; function f:RegisterEvent() end; function f:SetScript(n, fn) self.scripts[n] = fn end; FRAME = f; return f end
INBOX = {}
function GetInboxNumItems() return #INBOX end
function GetInboxHeaderInfo(i) local m = INBOX[i]; return nil, nil, "AH", m.subject, m.money, 0, m.days, 0, false, false, false, false end
C_Item = { GetItemInfo = function(x) return x end }
VS = {}
function VS.Debug() end
function VS.Fire() end
""")
lua.eval("function(s, n) return assert(loadstring(s, n)) end")(open(ADDON + "Sales.lua", encoding="utf-8").read(), "Sales.lua")(None, lua.globals().VS)
ok = 0
def check(c, what):
    global ok
    assert c, what
    ok += 1
    print("ok:", what)
L = lua.eval
mail = lambda: lua.execute("FRAME.scripts.OnEvent(FRAME, 'MAIL_INBOX_UPDATE')")
# --- new behaviour ---
lua.execute("VendorSniperDB = { salesSeenMerged = true }")
lua.execute("INBOX = { { subject = 'Auction successful: Arcanite Rod', money = 50000, days = 29.5 } }")
mail()
check(L("(select(2, VS.Sales.Rate('Arcanite Rod')))") == 1, "a sale with its gold: 1 sold")
lua.execute("INBOX[1].money = 0; NOW = NOW + 5")  # the gold taken, read again (the days left move on with the clock)
lua.execute("INBOX[1].days = INBOX[1].days - 5 / 86400")
mail()
check(L("(select(2, VS.Sales.Rate('Arcanite Rod')))") == 1, "the same mail at 0 gold: still 1 sold")
lua.execute("""INBOX = { { subject = 'Auction successful: Green Silk Pack', money = 6602, days = 29.9 },
  { subject = 'Auction successful: Green Silk Pack', money = 6602, days = 29.9 } }""")
mail()
check(L("(select(2, VS.Sales.Rate('Green Silk Pack')))") == 2, "two equal sales at once: 2 sold")
mail()
check(L("(select(2, VS.Sales.Rate('Green Silk Pack')))") == 2, "read again: still 2")
# --- the one-time merge of records saved the old way ---
lua.execute(r"""
E = 1799000000
VendorSniperDB = {
  sales = { [" Horde"] = {
    ["Arcanite Rod"] = { s = 2, e = 0, c = 0 },
    ["Green Silk Pack"] = { s = 5, e = 0, c = 0 },
    ["Kingsblood"] = { s = 20, e = 0, c = 0 },
    ["Bruiseweed"] = { s = 0, e = 20, c = 0 },
  } },
  salesSeen = { [" Horde"] = {
    ["Auction successful: Arcanite Rod|50000"] = { E },
    ["Auction successful: Arcanite Rod|0"] = { E + 3 },
    ["Auction successful: Green Silk Pack|6602"] = { E + 10, E + 2, E + 500, E + 497, E + 900 },
    ["Auction successful: Kingsblood (20)|0"] = { E + 50 },
    ["Auction expired: Bruiseweed (20)|0"] = { E + 70 },
  } },
}
""")
lua.execute("FRAME.scripts.OnEvent(FRAME, 'PLAYER_LOGIN')")
sales = lambda n: L("VendorSniperDB.sales[' Horde']['%s'].s" % n)
seen = lambda k: L("#(VendorSniperDB.salesSeen[' Horde']['%s'] or {})" % k)
check(sales("Arcanite Rod") == 1 and seen("Auction successful: Arcanite Rod") == 1,
      "Arcanite Rod counted with gold and at 0: back to 1 sold, one mail remembered")
check(sales("Green Silk Pack") == 5 and seen("Auction successful: Green Silk Pack") == 5,
      "Green Silk Pack's five sales stay five")
check(sales("Kingsblood") == 20 and seen("Auction successful: Kingsblood (20)") == 1,
      "Kingsblood seen only at 0 gold: kept, nothing taken off")
check(L("VendorSniperDB.sales[' Horde']['Bruiseweed'].e") == 20 and seen("Auction expired: Bruiseweed (20)") == 1,
      "expired mails untouched")
check(L("VendorSniperDB.salesSeen[' Horde']['Auction successful: Arcanite Rod|0'] == nil"), "old keys gone")
lua.execute("VendorSniperDB.sales[' Horde']['Arcanite Rod'].s = 7; FRAME.scripts.OnEvent(FRAME, 'PLAYER_LOGIN')")
check(sales("Arcanite Rod") == 7, "runs only once")
# after the merge, the same mail read again (at 0 gold, a little later) isn't counted again
lua.execute("VendorSniperDB.sales[' Horde']['Arcanite Rod'].s = 1; NOW = E - 29 * 86400")
lua.execute("INBOX = { { subject = 'Auction successful: Arcanite Rod', money = 0, days = 29 + 20 / 86400 } }")
mail()
check(sales("Arcanite Rod") == 1, "after the merge, the remembered mail isn't counted again")
print(f"\nall {ok} checks passed")
