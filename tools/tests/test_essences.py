"""Loads the whole add-on and checks the bag icons on essences, in the default bags and in Baganator: a + on lesser
ones worth combining (three in the bags), a - on greater ones worth splitting, nothing when it gains under 1%, and
the tooltip line that says how much. The coin still wins when a vendor pays more."""
from harness import ADDON, ADDON_NAME, GAME, RECORDING_TOOLTIP, Checker, load, new_lua, toc_files

LESSER, GREATER = 10938, 10939  # Magic Essence

lua = new_lua()
lua.execute(GAME)
lua.execute(RECORDING_TOOLTIP)
lua.execute(r"""
GREEN_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<green>" .. t end }
WHITE_FONT_COLOR = { WrapTextInColorCode = function(_, t) return t end }
TooltipUtil = false -- the hook then reads the item from the tooltip (GetItem)
ITEM_HOOKS = {}
TooltipDataProcessor = { AllTypes = "all", AddTooltipPostCall = function(kind, fn)
  if kind == Enum.TooltipDataType.Item then ITEM_HOOKS[#ITEM_HOOKS + 1] = fn end end }

-- the bags: BAG[slot] = { itemID, count }, drawn by the combined bag frame
NAMES = { [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence", [10978] = "Small Glimmering Shard" }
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
  return stack and { itemID = stack[1], hyperlink = Link(stack[1]), stackCount = stack[2], quality = 2, isBound = false }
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
    or texture:find("GoldIcon", 1, true) and "coin" or texture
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
-- details as Baganator passes them; mine: the button holds this character's item
function InBaganator(slot, mine)
  local icon, id = INIT(BUTTONS[slot]), BAG[slot][1]
  if not mine then icon.VendorSniperButton = nil end
  local shown = UPDATE(icon, { itemID = id, itemLink = Link(id), itemCount = BAG[slot][2], quality = 2 })
  return Kind(icon.texture, shown)
end
function EssenceLine(id)
  TT.item = Link(id)
  GameTooltip:SetOwner()
  for _, hook in ipairs(ITEM_HOOKS) do hook(GameTooltip, {}) end
  for _, line in ipairs(TT.lines) do if line:find("^Combine") or line:find("^Split") then return line end end
  return "none"
end
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
VS.Prices.Auction = function(id) return PRICES[id] end
VS.Prices.AuctionByLink = function(link) return PRICES[tonumber(link:match("item:(%d+)"))] end
""")
c = Checker()
L, X = lua.eval, lua.execute


def prices(lesser, greater, sell=0):
    X(f"PRICES = {{ [{LESSER}] = {lesser}, [{GREATER}] = {greater}, [10978] = 500 }}; SELL = {sell}")


X(f"BAG = {{ {{ {LESSER}, 2 }}, {{ {GREATER}, 1 }}, {{ {LESSER}, 5 }} }}")
prices(215, 480)
c.check(L("Icons()") == "none - none", f"three lesser (645) sell for more than a greater (480): - on it ({L('Icons()')})")
c.check(L("InBaganator(2, true)") == "-" and L("InBaganator(3, true)") == "none", "the same in Baganator")
line = L(f"EssenceLine({GREATER})")
c.check(line == "Split into 3 Lesser Magic Essence | 645c <green>(+34%)", f"its tooltip says how much ({line})")
c.check(L(f"EssenceLine({LESSER})") == "none", "nothing on the lesser one's tooltip")

prices(100, 480)
c.check(L("Icons()") == "+ none +", f"a greater (480) sells for more than three lesser (300): + on them ({L('Icons()')})")
c.check(L("InBaganator(1, true)") == "+", "in Baganator every stack in the bags counts")
c.check(L("InBaganator(1, false)") == "none" and L("InBaganator(3, false)") == "+",
        "an alt's stack in Baganator needs three of its own")
line = L(f"EssenceLine({LESSER})")
c.check(line == "Combine 3 into Greater Magic Essence | 480c <green>(+60%)", f"its tooltip says how much ({line})")

X(f"BAG = {{ {{ {LESSER}, 2 }} }}; Fire('BAG_UPDATE_DELAYED')")
c.check(L("Icons()") == "none none none", "two lesser ones can't be combined: no +")
X(f"BAG = {{ {{ {LESSER}, 2 }}, {{ {LESSER}, 1 }} }}; ContainerFrameCombinedBags:Show(); Fire('BAG_UPDATE_DELAYED')")
c.check(L("Seen()") == "+ + none", f"a third one arrives in another stack: + on both by itself ({L('Seen()')})")

X(f"BAG = {{ {{ {LESSER}, 5 }}, {{ {GREATER}, 5 }}, {{ 10978, 5 }} }}")
prices(1000, 3020)
c.check(L("Icons()") == "none none none" and L(f"EssenceLine({LESSER})") == "none", "a gain under 1% isn't worth it")
prices(1000, 3030)
c.check(L("Icons()") == "+ none none" and "(+1%)" in L(f"EssenceLine({LESSER})"), "from 1%: the + and its line")
prices(100, 480)
c.check(L("Icons()") == "+ none none", "shards don't convert")
prices(100, 480, 200)
c.check(L("Icons()").startswith("coin"), "a vendor pays more than even a third of a greater: the coin")
prices("nil", 480)
c.check(L("Icons()") == "none none none" and L(f"EssenceLine({GREATER})") == "none", "a price missing: nothing")
prices(100, 480)
X("VendorSniperDB.vendorBagIcons = false")
c.check(L("Icons()") == "none none none" and L(f"EssenceLine({LESSER})") == "none", "the option off: no icon, no line")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
for name in ("Combine", "Split"):
    with open(ADDON + f"Textures/{name}.tga", "rb") as file:
        head = file.read(18)
    c.check(head[2] == 2 and head[12:17] == bytes([32, 0, 32, 0, 32]),
            f"{name}.tga is a kind of image the game reads (uncompressed, 32x32, with transparency)")
c.done()
