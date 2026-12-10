local _, VS = ...

-- Sells what the Buy button bought, the next time a merchant window opens.
--
-- With the "Sell to vendor" setting on, every purchase is marked: VendorSniperDB.toSell["Name-Realm"][itemID]
-- = how many units are still to be sold. Purchases arrive by mail, so they're sold once they're in the bags.
-- Only as many units as were bought get sold, so copies the player already had are left alone. When bought
-- units merged with the player's own stack (a rogue's Blinding Powder, a tailor's cloth), the marked amount
-- is split off into a free bag slot first and that new stack is sold; without a free slot they stay marked.
-- Items vendors won't buy (the bag says hasNoValue, or the merchant refused the sale) lose their marks on
-- every character, and Vendor Deals stops listing them (VendorSniperDB.noVendor[itemID] = true). Marks are
-- checked for this at every merchant, even with Sell to vendor off. Most such items are known before
-- they're bought: their tooltip has no sell price (AutoSell.VendorsRefuse), so Vendor Deals never lists them.
--
-- With "Sell junk" on, grey (poor quality) items in the bags are sold at every merchant too.

VS.AutoSell = {}
local AutoSell = VS.AutoSell

local SELL_BATCH = 10      -- items sold at once
local SELL_INTERVAL = 0.2 -- seconds between batches, so the merchant keeps up
local SPLIT_WAIT = 0.5    -- seconds for a split-off stack to land in its slot before selling it
local REFUSAL_WAIT = 1.5  -- seconds after the last sale before checking which ones the merchant refused
-- The backpack, the equipped bags and the reagent bag (bag 5, which only takes crafting reagents)
local REAGENT_BAG = Enum.BagIndex and Enum.BagIndex.ReagentBag
local BAGS = {}
for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
  BAGS[#BAGS + 1] = bag
end

local merchantOpen = false
local selling = false
local blocked = false -- the game refused our selling call: stop until the next merchant visit
local refusalSeen = false -- the merchant said it doesn't buy an item, during this visit's selling

local function Marked(create)
  VendorSniperDB.toSell = VendorSniperDB.toSell or {}
  local key = VS.Recipes.CharacterKey()
  local marked = VendorSniperDB.toSell[key]
  if not marked and create then
    marked = {}
    VendorSniperDB.toSell[key] = marked
  end
  return marked
end

function AutoSell.IsOn()
  return VS.GetSetting("sellToVendor") == true
end

-- Units of the item still to be sold by this character (0 if none).
function AutoSell.MarkedCount(itemID)
  local marked = Marked(false)
  return marked and marked[itemID] or 0
end

function AutoSell.Mark(itemID, quantity)
  local marked = Marked(true)
  marked[itemID] = (marked[itemID] or 0) + quantity
end

-- Forgets every mark of this character; returns how many items were marked.
function AutoSell.ClearMarks()
  local marked = Marked(false)
  local count = 0
  for _ in pairs(marked or {}) do
    count = count + 1
  end
  if marked then
    wipe(marked)
  end
  return count
end

local function Unmark(itemID, quantity)
  local marked = Marked(false)
  if marked and marked[itemID] then
    marked[itemID] = marked[itemID] - quantity
    if marked[itemID] <= 0 then
      marked[itemID] = nil
    end
  end
end

local function SellsJunk()
  return VS.GetSetting("sellJunk") == true
end

-- Items vendors won't buy on WoW Forever although the game gives them a vendor price, confirmed in game.
-- The tooltip check below finds them too; this list is in case it can't (no tooltip data).
local REFUSED = {
  [5530] = true, -- Blinding Powder: 1s 25c vendor price, but the bag says it has no value and merchants refuse it
}

-- The game leaves the "Sell Price" line off the tooltip of items vendors won't buy, even when GetItemInfo
-- gives them a vendor price (confirmed in game: Blinding Powder has none, Linen Cloth shows 13c). So the
-- tooltip tells them apart before anything is bought. Asked once per item; only once the item's data has
-- loaded (a vendor price from GetItemInfo), so a half-loaded tooltip isn't taken for a missing price.
local SELL_PRICE_LINE = Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice
local tooltipRefuses = {} -- itemID -> true (no sell price on its tooltip) or false

local function TooltipRefuses(itemID)
  local known = tooltipRefuses[itemID]
  if known ~= nil then
    return known
  end
  if not (SELL_PRICE_LINE and C_TooltipInfo and C_TooltipInfo.GetItemByID) then
    return false
  end
  local sellPrice = select(11, C_Item.GetItemInfo(itemID))
  if not sellPrice or sellPrice <= 0 then
    return false -- not loaded yet (asked again later), or no vendor price to doubt
  end
  local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
  if not ok or type(data) ~= "table" or type(data.lines) ~= "table" or #data.lines == 0 then
    return false
  end
  local refuses = true
  for _, line in ipairs(data.lines) do
    if line.type == SELL_PRICE_LINE then
      refuses = false
      break
    end
  end
  tooltipRefuses[itemID] = refuses
  if refuses then
    VS.Debug("item %d has a vendor price but no sell price on its tooltip: vendors won't buy it", itemID)
  end
  return refuses
end

-- True for items vendors won't buy, though their vendor price says otherwise: what the game showed at a
-- merchant (VendorSniperDB.noVendor), the built-in list, or a tooltip without a sell price.
function AutoSell.VendorsRefuse(itemID)
  if not itemID then
    return false
  end
  return (VendorSniperDB.noVendor ~= nil and VendorSniperDB.noVendor[itemID] == true) or REFUSED[itemID] == true
    or TooltipRefuses(itemID)
end

local function EmptySlot(bag)
  for slot = 1, C_Container.GetContainerNumSlots(bag) do
    if not C_Container.GetContainerItemID(bag, slot) then
      return bag, slot
    end
  end
end

-- An empty bag slot that takes any item (not a profession bag or the reagent bag): bag, slot; or nil.
-- With `reagent` (the item is a crafting reagent), the reagent bag is used when the other bags are full.
local function FreeSlot(reagent)
  for _, bag in ipairs(BAGS) do
    local free, bagType = C_Container.GetContainerNumFreeSlots(bag)
    if bag ~= REAGENT_BAG and free and free > 0 and bagType == 0 then
      local freeBag, freeSlot = EmptySlot(bag)
      if freeBag then
        return freeBag, freeSlot
      end
    end
  end
  if reagent and REAGENT_BAG and (C_Container.GetContainerNumFreeSlots(REAGENT_BAG) or 0) > 0 then
    return EmptySlot(REAGENT_BAG)
  end
end

-- The next bag slot to sell: bag, slot, itemID, count, link, isJunk. Marked purchases (stacks no bigger
-- than what's marked) and, with Sell junk on, grey items. Skips locked items, items vendors don't buy, and
-- slots in `sent` (already sold this visit, possibly not gone from the bag yet).
-- Also fills visit.merged with a stack holding more than what's marked (bought units merged with the
-- player's own), not split yet this visit, and visit.noValue with marked items vendors won't buy.
local function NextSale(sent, visit)
  visit.merged = nil
  -- marks are checked for items vendors won't buy even with Sell to vendor off; only sold with it on
  local marked = Marked(false)
  if marked and next(marked) == nil then
    marked = nil
  end
  local sellMarked = AutoSell.IsOn()
  local junk = SellsJunk()
  if not marked and not junk then
    return nil
  end
  for _, bag in ipairs(BAGS) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local left = info and info.itemID and marked and marked[info.itemID]
      -- an equipment set's items are never sold as Vendor Deals purchases (junk is never useful gear: sold)
      local skip = sent[bag * 1000 + slot] or visit.keep[bag * 1000 + slot]
        or (info and info.quality ~= Enum.ItemQuality.Poor and VS.InEquipmentSet(bag, slot))
      if left and info.hasNoValue then
        visit.noValue[info.itemID] = info.hyperlink or true
      elseif info and info.itemID and not info.isLocked and not info.hasNoValue and not skip then
        left = sellMarked and left
        if left and info.stackCount <= left then
          return bag, slot, info.itemID, info.stackCount, info.hyperlink, false
        elseif junk and info.quality == Enum.ItemQuality.Poor then
          return bag, slot, info.itemID, info.stackCount, info.hyperlink, true
        elseif left and not visit.merged and not visit.splitTried[info.itemID] then
          visit.merged = { bag = bag, slot = slot, itemID = info.itemID, amount = left, link = info.hyperlink }
        end
      end
    end
  end
end

-- Splits the marked units off a merged stack into a free bag slot, so they can be sold on their own.
-- True if a split was started.
local function SplitOff(merged, visit)
  visit.splitTried[merged.itemID] = true
  if CursorHasItem() or not C_Container.SplitContainerItem or not C_Container.PickupContainerItem then
    return false
  end
  local freeBag, freeSlot = FreeSlot(merged.bag == REAGENT_BAG) -- only reagents sit in the reagent bag
  if not freeBag then
    visit.noRoom[merged.itemID] = merged.link or true
    return false
  end
  C_Container.SplitContainerItem(merged.bag, merged.slot, merged.amount)
  if CursorHasItem() then
    C_Container.PickupContainerItem(freeBag, freeSlot)
  end
  if CursorHasItem() then
    ClearCursor() -- couldn't place it: back to where it came from
    return false
  end
  -- what's left in the original slot is the player's own, even if it's no more than what's marked
  visit.keep[merged.bag * 1000 + merged.slot] = true
  VS.Debug("split %d of %s off your own stack to sell them", merged.amount, merged.link or merged.itemID)
  return true
end

-- Marked items vendors won't buy: forget their marks on every character, and keep them out of Vendor Deals.
local function ForgetNoValue(noValue)
  for itemID, link in pairs(noValue) do
    for _, marked in pairs(VendorSniperDB.toSell or {}) do
      marked[itemID] = nil
    end
    VendorSniperDB.noVendor = VendorSniperDB.noVendor or {}
    VendorSniperDB.noVendor[itemID] = true
    VS.Fire("VENDOR_REFUSED", itemID, type(link) == "string" and link or nil) -- Profits takes back its value
    VS.Print("vendors won't buy %s, though the game gives it a vendor price. It isn't marked to sell anymore,"
      .. " and Vendor Deals won't list it again.", type(link) == "string" and link or ("item " .. itemID))
  end
end

local function SellAll()
  if selling then
    return
  end
  selling = true
  local sold, earned, junkSold, junkEarned = 0, 0, 0, 0
  local sent = {} -- bag * 1000 + slot of every slot sold this visit
  local visit = { splitTried = {}, noRoom = {}, noValue = {}, keep = {} } -- see NextSale and SplitOff
  local sales = {} -- { bag, slot, itemID, count, link, isJunk, price } of every sale sent, checked afterwards
  refusalSeen = false

  -- A sale the merchant refused leaves the item where it was. Some items have a vendor price, yet vendors
  -- won't take them (Blinding Powder): their marks are forgotten, and Vendor Deals stops listing them.
  local function CheckRefused()
    for _, sale in ipairs(sales) do
      local info = C_Container.GetContainerItemInfo(sale.bag, sale.slot)
      if info and info.itemID == sale.itemID and info.stackCount == sale.count and not info.isLocked
        and (refusalSeen or not ERR_VENDOR_DOESNT_BUY) then
        if sale.isJunk then
          junkSold, junkEarned = junkSold - sale.count, junkEarned - sale.price * sale.count
        else
          sold, earned = sold - sale.count, earned - sale.price * sale.count
          visit.noValue[sale.itemID] = sale.link or true
        end
      end
    end
  end

  local function Report()
    selling = false
    CheckRefused()
    if sold > 0 then
      VS.Print("sold %d marked item%s to the vendor for %s.", sold, sold == 1 and "" or "s", VS.FormatMoney(earned))
    end
    if junkSold > 0 then
      VS.Print("sold %d junk item%s for %s.", junkSold, junkSold == 1 and "" or "s", VS.FormatMoney(junkEarned))
    end
    for itemID, link in pairs(visit.noRoom) do
      VS.Print("the %d %s you bought merged with your own, and there's no free bag slot to split them off."
        .. " They stay marked to sell next time.", AutoSell.MarkedCount(itemID),
        type(link) == "string" and link or ("item " .. itemID))
    end
    ForgetNoValue(visit.noValue)
  end

  local function Finish()
    if #sales > 0 then
      C_Timer.After(REFUSAL_WAIT, Report) -- by then a sold item has left its slot
    else
      Report()
    end
  end

  local function Step()
    for _ = 1, SELL_BATCH do
      if not merchantOpen or blocked then
        Finish()
        return
      end
      local bag, slot, itemID, count, link, isJunk = NextSale(sent, visit)
      if not bag then
        if visit.merged and not InCombatLockdown() and SplitOff(visit.merged, visit) then
          C_Timer.After(SPLIT_WAIT, Step) -- then the split-off stack is sold like any other
        else
          Finish()
        end
        return
      end
      sent[bag * 1000 + slot] = true
      C_Container.UseContainerItem(bag, slot) -- at an open merchant this sells the item
      if blocked then -- the game refused it (reported by the event handler below): nothing was sold
        Finish()
        return
      end
      local sellPrice = VS.ItemData.GetSellInfo(itemID) or 0
      sales[#sales + 1] = { bag = bag, slot = slot, itemID = itemID, count = count, link = link, isJunk = isJunk,
        price = sellPrice }
      if isJunk then
        junkSold = junkSold + count
        junkEarned = junkEarned + sellPrice * count
      else
        Unmark(itemID, count)
        sold = sold + count
        earned = earned + sellPrice * count
      end
      VS.Debug("sold %dx %s", count, link or itemID)
    end
    C_Timer.After(SELL_INTERVAL, Step)
  end
  Step()
end

-- Purchases made by the Buy button. Gear bought for its disenchant value is meant for disenchanting, and gear
-- from the Gear tab is bought to wear, so neither is marked.
VS.On("PURCHASED", function(itemID, quantity, via)
  if AutoSell.IsOn() and via ~= "disenchant" and via ~= "gear" and itemID and quantity and quantity > 0 then
    AutoSell.Mark(itemID, quantity)
  end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_CLOSED")
VS.SafeRegister(events, "ADDON_ACTION_BLOCKED")
VS.SafeRegister(events, "ADDON_ACTION_FORBIDDEN")
VS.SafeRegister(events, "UI_ERROR_MESSAGE")
events:SetScript("OnEvent", function(_, event, addon, func)
  if event == "UI_ERROR_MESSAGE" then
    -- payload: error type, message
    if selling and ERR_VENDOR_DOESNT_BUY and func == ERR_VENDOR_DOESNT_BUY then
      refusalSeen = true
    end
    return
  end
  if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
    -- only while selling: Alt+click disenchanting also uses UseContainerItem, and reports its own blocks
    if addon == VS.name and selling and tostring(func):find("UseContainerItem") then
      blocked = true -- SellAll sees this right after its call and stops, leaving that item marked
      VS.Print("the game doesn't allow addons to sell items automatically here. Your bought items stay marked"
        .. " - sell them by right-clicking them at the vendor, or /vsnipe clearsell.")
    end
    return
  end
  if event == "MERCHANT_SHOW" then
    merchantOpen = true
    blocked = false
    local marked = Marked(false)
    -- with marks and Sell to vendor off, nothing is sold, but items vendors won't buy are still found
    if AutoSell.IsOn() or SellsJunk() or (marked and next(marked) ~= nil) then
      -- give the merchant window a moment to finish opening
      C_Timer.After(0.3, function()
        local ok, err = pcall(SellAll)
        if not ok then
          selling = false
          VS.Print("selling marked items failed: %s", tostring(err))
        end
      end)
    end
  else
    merchantOpen = false
  end
end)
