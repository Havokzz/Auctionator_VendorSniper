"""Loads the whole add-on and checks which bag icon gear gets. Disenchanting only has to pay more than a vendor (its
materials cost next to nothing to list); listing the item itself has to pay 15% more, or it gets the coin."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(r"""
GREEN_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<green>" .. t end }
WHITE_FONT_COLOR = { WrapTextInColorCode = function(_, t) return t end }

-- the bags: BAG[slot] = { itemID, count }, drawn by the combined bag frame
NAMES = { [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence", [2000] = "Shoulders" }
BAG, PRICES, SELL = {}, {}, 0
local function IdOf(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
local function Link(id) return "|Hitem:" .. id .. "|h[" .. NAMES[id] .. "]|h" end
C_Item.GetItemInfoInstant = IdOf
C_Item.GetItemNameByID = function(id) return NAMES[id] end
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = IdOf(item)
  return NAMES[id], Link(id), 2, 20, 0, "Trade Goods", "Enchanting", 20, "", 1, SELL, 7
end)
C_Item.GetItemCount = function(id)
  local count = 0
  for _, stack in pairs(BAG) do if stack[1] == id then count = count + stack[2] end end
  return count
end
C_Container.GetContainerItemInfo = function(_, slot)
  local stack = BAG[slot]
  return stack and { itemID = stack[1], hyperlink = Link(stack[1]), stackCount = stack[2], quality = 3, isBound = BOUND }
end
C_Container.GetContainerItemLink = function(_, slot) return BAG[slot] and Link(BAG[slot][1]) end
BUTTONS = {}
for slot = 1, 3 do
  local button = CreateFrame("Button")
  button.GetBagID = function() return 0 end
  button.GetID = function() return slot end
  button.CreateTexture = function()
    return { SetSize = function() end, SetPoint = function() end, SetShown = function(self, on) self.shown = on end,
      SetTexture = function(self, texture) self.texture = texture end }
  end
  button.VendorSniperCoin = false
  BUTTONS[slot] = button
end
ContainerFrameCombinedBags = CreateFrame("Frame")
ContainerFrameCombinedBags.UpdateItems = function() end
ContainerFrameCombinedBags.EnumerateValidItems = function() return ipairs(BUTTONS) end
Baganator = { API = { RegisterCornerWidget = function(_, _, update, init) UPDATE, INIT = update, init end } }
function Kind(texture, shown)
  if not shown then return "none" end
  return texture:find("Combine", 1, true) and "+" or texture:find("Split", 1, true) and "-"
    or texture:find("GoldIcon", 1, true) and "coin" or texture:find("GroupLoot-DE", 1, true) and "disenchant" or texture
end
function Icons()
  ContainerFrameCombinedBags:UpdateItems()
  return Seen()
end
function Seen()
  local out = {}
  for slot in ipairs(BUTTONS) do
    local icon = BUTTONS[slot].VendorSniperCoin
    out[slot] = icon and Kind(icon.texture, icon.shown) or "none"
  end
  return table.concat(out, " ")
end
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
VS.Disenchant.GetValue = function() return MATS end
VS.DisenchantClick.KnowsDisenchant = function() return ENCHANTER end
VS.Prices.Auction = function(id) return PRICES[id] end
VS.Prices.AuctionByLink = function(link) return PRICES[tonumber(link:match("item:(%d+)"))] end
""")
c = Checker()
L, X = lua.eval, lua.execute


def icon(sell, mats, auction, bound=False, enchanter=True):
    X(f"BAG = {{ {{ 2000, 1 }} }}; SELL, MATS, BOUND, ENCHANTER = {sell}, {mats}, {str(bound).lower()}, "
      f"{str(enchanter).lower()}; PRICES = {{ [2000] = {auction or 'nil'} }}")
    return L("Icons()").split()[0]


# after the cut: 20864 of materials is 19820
for sell, mats, auction, bound, enchanter, expected, why in (
    (18149, 20864, None, True, True, "disenchant", "Golem Fitted Pauldrons, soulbound: 9% more than a vendor pays"),
    (19819, 20864, None, True, True, "disenchant", "1c more than a vendor is enough"),
    (19821, 20864, None, True, True, "coin", "a vendor pays more"),
    (18149, 20864, None, True, False, "none", "soulbound, on a character who can't disenchant"),
    (0, 20864, None, True, True, "disenchant", "vendors refuse it"),
    (18149, 20864, 15000, False, True, "disenchant", "not bound, and it sells for less than its materials"),
    (18149, 20864, 21500, False, True, "disenchant", "it sells for 12% above the vendor: not worth listing"),
    (18149, 20864, 30000, False, True, "none", "it sells for far more: list it"),
    (18149, 15000, 21500, False, True, "coin", "neither disenchanting nor listing is worth it"),
    (18149, 20864, None, False, True, "none", "not bound, and its auction price isn't known"),
):
    seen = icon(sell, mats, auction, bound, enchanter)
    c.check(seen == expected, f"{why}: {expected} ({seen})")
X("VendorSniperDB.vendorBagMargin = 0")
c.check(icon(18149, 15000, 21500) == "none", "the margin set to 0%: listing it is worth it")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
c.done()
