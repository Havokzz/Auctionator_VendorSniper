"""The Buy several stacks window at merchants, with the whole add-on: what it says for an amount, and that it's
always as tall as its text needs, with the buttons below."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
C_MerchantFrame = {{ GetItemInfo = function() return {{ name = "Empty Vial", price = 18, stackCount = 5, numAvailable = -1 }} end }}
GetMerchantItemLink = function() return "|Hitem:3371|h[Empty Vial]|h" end
GetMerchantItemMaxStack = function() return 20 end
C_Item.GetItemInfo = function() return "Empty Vial", nil, 1, 1, 0, "", "", 20, "", 1, 1, 7, 0 end
C_Item.GetItemInfoInstant = function() return 3371 end
C_Container.GetContainerNumFreeSlots = function() return 20, 0 end
GetMoney = function() return GOLD or 1000000 end
UISpecialFrames = {{}}
-- remember the texts, sizes and places that are set
local mt = getmetatable(CreateFrame("Frame"))
local index = mt.__index
mt.__index = function(self, key)
  if key == "SetText" then return function(s, t) rawset(s, "text_", t) end end
  if key == "SetHeight" then return function(s, h) rawset(s, "h_", h) end end
  return index(self, key)
end
VS.MerchantBuy.Open(1)
POPUP = VendorSniperMerchantBuy
-- a line of text is 12 high; the text starts 96 under the window's top edge
LINES = nil
rawset(POPUP, "GetTop", function() return 500 end); rawset(POPUP.summary, "GetTop", function() return 404 end)
rawset(POPUP.summary, "GetStringHeight", function(s) return 12 * (LINES or select(2, rawget(s, "text_"):gsub("\\n", "")) + 1) end)
function Say(amount)
  rawset(POPUP.amount, "GetText", function() return tostring(amount) end)
  POPUP.amount.__scripts.OnTextChanged(POPUP.amount)
  return (rawget(POPUP.summary, "text_"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
""")
c = Checker()
L = lua.eval
c.check(L("Say(88)") == "90 for 324c (5 purchases)\nRounded up: sold in bundles of 5.", f"88 of an item sold by 5: 90, at least what was asked for ({L('Say(88)')!r})")
c.check(L("Say(1)").startswith("5 for 18c (1 purchase)"), "1 of it: a bundle of 5")
c.check("\n" not in L("Say(40)"), "a whole number of bundles: one line")
lua.execute("GOLD = 90")
c.check(L("Say(100)").endswith("Only 25: that's all you can afford."), "too little gold: fewer than asked for, and why")
c.check("Only" not in L("Say(23)") and L("Say(23)").startswith("25 for"), "23, with gold for 25: enough, so no warning")
lua.execute('''GOLD, BOUGHT = nil, 0; BuyMerchantItem = function(_, n) BOUGHT = BOUGHT + n end
GetMerchantItemLink = function() return "|Hitem:3371|h[Empty Vial]|h" end
VS.Print = function() end; Fire("MERCHANT_SHOW"); VS.MerchantBuy.Buy(1, 88); RunTimers()''')
c.check(L("BOUGHT") == 90, f"and 90 is what it buys ({L('BOUGHT')})")
def height(amount):
    L(f"Say({amount})")
    return L("rawget(POPUP, 'h_')")


lua.execute("GOLD = nil")
one, two = height(40), height(88)
c.check(one == 96 + 12 + 44, f"one line: as tall as that needs, with the buttons below it ({one})")
c.check(two == one + 12, f"two lines: one line taller ({two})")
lua.execute("LINES = 4")
c.check(height(88) == one + 36, "a long message that wraps to four: taller still, never under the buttons")
lua.execute("LINES = nil")
c.check(height(40) == one, "and back again when it's short")
lua.execute("rawset(POPUP, 'GetTop', function() end)")
c.check(height(88) == two, "before it's on the screen: a fair guess, set right a moment later")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
c.done()
