local _, VS = ...

-- Adds the disenchant value and materials to item tooltips, below Auctionator's Vendor and Auction lines.
-- Auctionator is a dependency, so it loads first and its tooltip hook runs before ours.

local LABEL_COLOR = NORMAL_FONT_COLOR
local DETAIL = { r = 0.8, g = 0.8, b = 0.8 }
local WARNING = ORANGE_FONT_COLOR or CreateColor(1, 0.5, 0.25)

local function MaterialName(itemID)
  local name = (C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)) or C_Item.GetItemInfo(itemID)
  if not name then
    C_Item.RequestLoadItemDataByID(itemID) -- shows on the next tooltip refresh
    return "item " .. itemID
  end
  return name
end

local function Amount(material)
  if material[2] == material[3] then
    return tostring(material[2])
  end
  return ("%d-%d"):format(material[2], material[3])
end

-- The colours of the disenchant lines (setting disenchantColor): each compares what it's worth with what the item
-- itself brings, its own auction price or what a vendor pays.
-- Green: more, even after the auction house's 5% cut (buying it to disenchant profits, and disenchanting beats
--   selling it).
-- White: about even. Selling the item on the auction house brings more, but no more than the deposit, which
--   is lost when it doesn't sell. A vendor always pays, so a higher vendor price is never white.
-- Red: less.
-- Orange, on a result that gives a range: which of these it is depends on the amount.

-- The deposit as a share of the vendor price: 5% for 2 hours, 20% for 8, 60% for 24 (Forever, Dec 2026). The game
-- only gives the deposit of an item in the bags (C_AuctionHouse.CalculateItemDeposit). By Auctionator's setting,
-- which is saved as 12, 24 or 48 but means 2, 8 or 24 hours on Forever (its Source_Forever/Constants.lua).
local DEPOSIT_SHARE = { [12] = 0.05, [24] = 0.2, [48] = 0.6 }

-- For the duration Auctionator lists with.
local function Deposit(sellPrice)
  local config = Auctionator and Auctionator.Config
  local duration = config and config.Get and tonumber(config.Get("auction_duration"))
  return math.max(1, sellPrice * (DEPOSIT_SHARE[duration] or DEPOSIT_SHARE[24]))
end

-- Whether the tooltip is of a soulbound copy: its own line says so. The item's link is the same either way.
local function IsSoulbound(data)
  for _, line in ipairs(data and data.lines or {}) do
    if line.leftText == ITEM_SOULBOUND then
      return ITEM_SOULBOUND ~= nil
    end
  end
  return false
end

-- What the item itself brings: { auction, vendor, deposit }. nil: nothing to compare with, or the setting is
-- off. Soulbound: no auction, as it can't be listed.
local function SellsFor(link, soulbound)
  if VS.GetSetting("disenchantColor") == false then
    return nil
  end
  local auction = not soulbound and VS.Prices.AuctionByLink(link)
  local sellPrice = select(11, C_Item.GetItemInfo(link))
  local sells = { auction = auction or 0, vendor = sellPrice or 0, deposit = Deposit(sellPrice or 0) }
  return (sells.auction > 0 or sells.vendor > 0) and sells or nil
end

-- worth: what the materials sell for, before the cut.
local function ColorOf(worth, sells)
  local afterCut = math.floor(worth * VS.Disenchant.AH_CUT)
  if afterCut > math.max(sells.auction, sells.vendor) then
    return GREEN_FONT_COLOR
  elseif afterCut < sells.vendor or (sells.auction - worth) * VS.Disenchant.AH_CUT > sells.deposit then
    return RED_FONT_COLOR
  end
  return WHITE_FONT_COLOR
end

-- low, high: the least and most it's worth, before the cut.
local function CompareColor(low, high, sells)
  local color = ColorOf(low, sells)
  return color == ColorOf(high, sells) and color or WARNING
end

-- What the most likely result is worth after the auction house cut, e.g. "Usually (75%)  46s - 1g15s".
-- With nothing to compare with, it's orange when it's less than the average: the rarer results make up the
-- value, so most disenchants are worth less than it says.
local function AddUsualLine(tooltip, value, materials, sells)
  local main = materials[1] -- the most likely material comes first
  local price = VS.Prices.Auction(main[1])
  if not price or main[4] > 0.9 or #materials < 2 then
    return
  end
  local cut = VS.Disenchant.AH_CUT
  local low, high = price * main[2] * cut, price * main[3] * cut
  local text = GetMoneyString(math.floor(low + 0.5), true)
  if high > low then
    text = text .. " - " .. GetMoneyString(math.floor(high + 0.5), true)
  end
  local color = sells and CompareColor(price * main[2], price * main[3], sells)
    or high < value * cut and WARNING or WHITE_FONT_COLOR
  tooltip:AddDoubleLine(("   Usually (%d%%), after the 5%% cut"):format(main[4] * 100), color:WrapTextInColorCode(text),
    DETAIL.r, DETAIL.g, DETAIL.b)
end

local function AddDisenchantLines(tooltip, link, data)
  if VS.GetSetting("disenchantTooltip") == false then
    return
  end
  local value, materials, unpriced = VS.Disenchant.GetValue(link)
  if not value then
    return
  end
  local valueText = value > 0 and GetMoneyString(value, true) or "?"
  if unpriced and value > 0 then
    valueText = valueText .. " +?"
  end
  local sells = SellsFor(link, IsSoulbound(data))
  -- white when a material has no price: the value is then too low to judge
  local valueColor = sells and not unpriced and ColorOf(value, sells) or WHITE_FONT_COLOR
  tooltip:AddDoubleLine("Disenchant", valueColor:WrapTextInColorCode(valueText),
    LABEL_COLOR.r, LABEL_COLOR.g, LABEL_COLOR.b)
  for _, material in ipairs(materials) do
    local price = VS.Prices.Auction(material[1])
    local chance = material[4] * 100
    local chanceText = chance >= 1 and ("%d%%"):format(chance) or ("%.1f%%"):format(chance)
    local priceText = price and (GetMoneyString(price, true) .. " each") or "no price"
    local color = price and sells and CompareColor(price * material[2], price * material[3], sells)
    tooltip:AddDoubleLine(("   %s  %s %s"):format(chanceText, Amount(material), MaterialName(material[1])),
      color and color:WrapTextInColorCode(priceText) or priceText,
      DETAIL.r, DETAIL.g, DETAIL.b, DETAIL.r, DETAIL.g, DETAIL.b)
  end
  AddUsualLine(tooltip, value, materials, sells)
end

-- What the + or - on an essence in the bags means: "Split into 3 Lesser Magic Essence  6s 45c (+34%)".
local function AddEssenceLine(tooltip, link)
  if VS.GetSetting("vendorBagIcons") == false then
    return
  end
  local way, into, worth, gain = VS.Disenchant.Convert(C_Item.GetItemInfoInstant(link))
  if not way then
    return
  end
  local count = VS.Disenchant.LESSER_PER_GREATER
  tooltip:AddDoubleLine((way == "combine" and "Combine %d into %s" or "Split into %d %s"):format(count,
    MaterialName(into)), WHITE_FONT_COLOR:WrapTextInColorCode(GetMoneyString(worth, true)) .. " "
    .. GREEN_FONT_COLOR:WrapTextInColorCode(("(+%d%%)"):format(gain * 100 + 0.5)),
    LABEL_COLOR.r, LABEL_COLOR.g, LABEL_COLOR.b)
end

-- What a merchant charges for the item, when Auctionator has seen it at one (its "Vendor" line is what a
-- merchant pays). Says which is cheaper to buy from: the merchant, or the auction house.
local function AddMerchantPriceLine(tooltip, link)
  if VS.GetSetting("merchantPriceTooltip") == false then
    return
  end
  local itemID = C_Item.GetItemInfoInstant(link)
  local merchant, who
  if itemID then
    merchant, who = VS.Prices.VendorBuy(itemID)
  end
  if not merchant or merchant <= 0 then
    return
  end
  -- the cheapest of your characters' prices: say whose, when more than one has seen it
  local known = VendorSniperDB.vendorPrices and VendorSniperDB.vendorPrices[itemID]
  local several = false
  if known then
    local count = 0
    for _ in pairs(known) do
      count = count + 1
    end
    several = count > 1
  end
  local whose = who and several and (" (%s)"):format(VS.Prices.CharacterName(who)) or ""
  local auction = VS.Prices.Auction(itemID)
  local cheaperThere = auction and auction < merchant
  tooltip:AddDoubleLine("Merchant price" .. (cheaperThere and "" or " (cheapest)") .. whose,
    WHITE_FONT_COLOR:WrapTextInColorCode(GetMoneyString(merchant, true)), LABEL_COLOR.r, LABEL_COLOR.g,
    LABEL_COLOR.b)
  -- which merchant, and where (wrapped, so a long name doesn't widen the tooltip)
  local where = VS.Prices.VendorWhere(itemID, who)
  if where then
    tooltip:AddLine("   " .. where, DETAIL.r, DETAIL.g, DETAIL.b, true)
  end
  if cheaperThere then
    tooltip:AddDoubleLine("   Cheaper on the auction house", GetMoneyString(auction, true),
      DETAIL.r, DETAIL.g, DETAIL.b, DETAIL.r, DETAIL.g, DETAIL.b)
  end
end

-- On the Mat Sniper tab: how many of the item it has bought so far, and their average price (Shop.lua).
local function AddSnipedLine(tooltip, link)
  if not (VS.UI.IsSniperTabShown and VS.UI.IsSniperTabShown() and VendorSniperDB.sniperView == "materials") then
    return
  end
  local itemID = C_Item.GetItemInfoInstant(link)
  local units, spent = VS.Shop.GetSniped(itemID)
  if not units then
    return
  end
  tooltip:AddDoubleLine(("Sniped %d"):format(units), WHITE_FONT_COLOR:WrapTextInColorCode(
    ("avg %s"):format(GetMoneyString(math.floor(spent / units + 0.5), true))), LABEL_COLOR.r, LABEL_COLOR.g,
    LABEL_COLOR.b)
end

-- How much of the item you put up for auction sold, from the auction house's mail (Sales.lua).
local function AddSellRateLine(tooltip, link)
  if VS.GetSetting("sellRateTooltip") == false then
    return
  end
  local text = VS.Sales.RateText(link)
  if not text then
    return
  end
  tooltip:AddDoubleLine("Your sell rate", WHITE_FONT_COLOR:WrapTextInColorCode(text),
    LABEL_COLOR.r, LABEL_COLOR.g, LABEL_COLOR.b)
end

-- "Will be sold to a vendor" for items the Buy button bought with Sell to vendor on.
local function AddSellLine(tooltip, link)
  local itemID = C_Item.GetItemInfoInstant(link)
  local count = itemID and VS.AutoSell.MarkedCount(itemID) or 0
  if count > 0 then
    tooltip:AddLine(("Profiteer: %d will be sold at the next vendor%s"):format(count,
      VS.AutoSell.IsOn() and "" or " (Sell to vendor is off)"), 0.4, 0.8, 1)
  end
end

-- Recipe profit ----------------------------------------------------------------------------------
-- At the trainer and on recipe items ("Pattern: Runecloth Bag"): what a craft sells for, what its
-- reagents cost and the profit, from the recipes saved when the profession window was opened.

local GREEN_TEXT, RED_TEXT = CreateColor(0.25, 1, 0.25), CreateColor(1, 0.31, 0.31)

local VIA_TEXT = {
  AH = "auction house, after the 5% cut",
  vendor = "vendor",
  disenchant = "disenchanted, after the 5% cut",
}

-- owner, ownerKey: another character's name and key, when the recipe is from their profession; the name is shown
-- with the profit.
local function AddRecipeLines(tooltip, recipeID, recipe, owner, ownerKey)
  local suffix = owner and (" (" .. owner .. ")") or ""
  if not recipe.output then
    -- enchants make no item: only what the materials cost
    local cost, unpriced = 0, false
    for _, reagent in ipairs(recipe.reagents) do
      local price = VS.Prices.Cheapest(reagent.itemID)
      cost = cost + (price or 0) * reagent.quantity
      unpriced = unpriced or not price
    end
    if #recipe.reagents > 0 then
      tooltip:AddDoubleLine("Materials cost" .. suffix, WHITE_FONT_COLOR:WrapTextInColorCode(
        (cost > 0 and GetMoneyString(cost, true) or "?") .. (unpriced and cost > 0 and " +?" or "")),
        LABEL_COLOR.r, LABEL_COLOR.g, LABEL_COLOR.b)
    end
    return
  end
  local row = VS.Crafting.Evaluate(recipeID, recipe, nil, ownerKey)
  local profitText = "?"
  if row.profit then
    local color = row.profit >= 0 and GREEN_TEXT or RED_TEXT
    profitText = color:WrapTextInColorCode((row.profit >= 0 and "+" or "-")
      .. GetMoneyString(math.abs(row.profit), true))
  end
  tooltip:AddDoubleLine("Crafting profit" .. suffix, profitText, LABEL_COLOR.r, LABEL_COLOR.g, LABEL_COLOR.b)
  local items = ""
  if row.made ~= 1 then
    items = (row.made == math.floor(row.made) and row.made or ("%.1f"):format(row.made)) .. " items, "
  end
  tooltip:AddDoubleLine(("   Sells for (%s%s)"):format(items, row.via and VIA_TEXT[row.via] or "no price"),
    row.revenue and GetMoneyString(row.revenue, true) or "?",
    DETAIL.r, DETAIL.g, DETAIL.b, DETAIL.r, DETAIL.g, DETAIL.b)
  tooltip:AddDoubleLine("   Reagents", (row.cost > 0 and GetMoneyString(row.cost, true) or "?")
    .. (row.unpriced > 0 and row.cost > 0 and " +?" or ""), DETAIL.r, DETAIL.g, DETAIL.b, DETAIL.r, DETAIL.g, DETAIL.b)
end

-- Debug traces for tooltips, at most one per text every few seconds: tooltips refresh many times a second.
local traced = {}
local function TraceOnce(text, ...)
  if not VS.GetSetting("debug") then
    return
  end
  text = text:format(...)
  if not traced[text] or GetTime() - traced[text] > 5 then
    traced[text] = GetTime()
    VS.Debug(text)
  end
end

-- Recipe items: the recipe they teach is the name after "Pattern: ", "Plans: ", "Recipe: " and so on.
local function AddRecipeItemLines(tooltip, link)
  if VS.GetSetting("recipeTooltips") == false then
    return
  end
  local itemID, _, _, _, _, classID = C_Item.GetItemInfoInstant(link)
  if not itemID or classID ~= Enum.ItemClass.Recipe then
    return
  end
  local name = (C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)) or C_Item.GetItemInfo(link)
  if not name then
    return -- the item's data hasn't loaded yet
  end
  local taught = name:match("^.-:%s*(.+)$")
  local recipeID, recipe, _, learned, key = VS.Recipes.FindByName(taught or name, true)
  if not recipe then
    return -- none of your characters has opened this profession's window, or none can learn it
  end
  local owner = key ~= VS.Recipes.CharacterKey() and key:match("^[^-]+") or nil
  AddRecipeLines(tooltip, recipeID, recipe, owner, key)
  if owner and learned then -- the game's "Already known" is only for the character you're on
    tooltip:AddLine(("   %s already knows this recipe"):format(owner), DETAIL.r, DETAIL.g, DETAIL.b)
  end
end

-- The trainer's tooltip for a service: its ID is the recipe's (a recipe is the spell the trainer teaches).
local function OnAnyTooltip(tooltip, data)
  if VS.GetSetting("recipeTooltips") == false or tooltip:IsForbidden() or not tooltip.GetProcessingTooltipInfo then
    return
  end
  local info = tooltip:GetProcessingTooltipInfo()
  if not info or info.getterName ~= "GetTrainerService" then
    return
  end
  local ok, err = pcall(function()
    local recipe, recipeID
    if data and data.id then
      recipeID = data.id
      recipe = VS.Recipes.Find(recipeID)
    end
    local index = info.getterArgs and info.getterArgs[1]
    if not recipe and index then
      recipeID, recipe = VS.Recipes.FindByName(GetTrainerServiceInfo(index) or "")
    end
    if recipe then
      AddRecipeLines(tooltip, recipeID, recipe)
    end
  end)
  if not ok then
    VS.Debug("trainer tooltip error: %s", tostring(err))
  end
end

if TooltipDataProcessor and TooltipDataProcessor.AllTypes then
  TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, OnAnyTooltip)
end

-- Under Auctionator's lines --------------------------------------------------------------------------
-- The merchant price and a recipe item's profit go right under Auctionator's Vendor and Auction lines,
-- above other add-ons' lines (Price History & Trends adds its own after Auctionator's, and loads before
-- us): they're added when Auctionator's tooltip function runs. shownByAuctionator[tooltip] = { link, time }
-- stops the item tooltip hook below from adding them again in the same frame; that hook adds them when
-- Auctionator's function didn't run.
local shownByAuctionator = setmetatable({}, { __mode = "k" })

local function OnAuctionatorTooltip(tooltip, link)
  if not link or not tooltip or tooltip:IsForbidden() or not tooltip.AddDoubleLine then
    return
  end
  for _, add in ipairs({ AddMerchantPriceLine, AddSnipedLine, AddSellRateLine, AddRecipeItemLines }) do
    local ok, err = pcall(add, tooltip, link)
    if not ok then
      VS.Debug("tooltip error: %s", tostring(err))
    end
  end
  shownByAuctionator[tooltip] = { link = link, time = GetTime() }
end

if Auctionator and Auctionator.Tooltip and Auctionator.Tooltip.ShowTipWithPricing then
  hooksecurefunc(Auctionator.Tooltip, "ShowTipWithPricing", OnAuctionatorTooltip)
end

local function ShownByAuctionator(tooltip, link)
  local shown = shownByAuctionator[tooltip]
  shownByAuctionator[tooltip] = nil
  return shown ~= nil and shown.time == GetTime()
    and C_Item.GetItemInfoInstant(shown.link) == C_Item.GetItemInfoInstant(link)
end

-- Item tooltips ----------------------------------------------------------------------------------

local function ShouldHandle(tooltip)
  if tooltip == GameTooltip or tooltip == ItemRefTooltip then
    return true
  end
  return not tooltip:IsForbidden() and (tooltip:GetName() or ""):match("^ShoppingTooltip") == nil
    and tooltip.AddDoubleLine ~= nil
end

-- For a recipe item ("Pattern: Mooncloth Bag") the game reports the item it makes as the tooltip's item,
-- while the tooltip's data (data.id) is the recipe item. Returns the recipe item's link in that case.
-- data.hyperlink can be the made item's link too, so it's only used when it's the recipe item's.
local function RecipeItemLink(data, link)
  local id = data and data.id
  if type(id) ~= "number" or (link and C_Item.GetItemInfoInstant(link) == id) then
    return nil
  end
  local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(id)
  if classID ~= Enum.ItemClass.Recipe then
    return nil
  end
  if data.hyperlink and C_Item.GetItemInfoInstant(data.hyperlink) == id then
    return data.hyperlink
  end
  return select(2, C_Item.GetItemInfo(id)) or ("item:" .. id)
end

local function OnItemTooltip(tooltip, data)
  if not ShouldHandle(tooltip) then
    return
  end
  local link
  if TooltipUtil and TooltipUtil.GetDisplayedItem then
    link = select(2, TooltipUtil.GetDisplayedItem(tooltip))
  elseif tooltip.GetItem then
    link = select(2, tooltip:GetItem())
  end
  local recipeLink = RecipeItemLink(data, link)
  if recipeLink then
    link = recipeLink -- every line is about the recipe item: its price, how many you have
  elseif data and data.id and link and C_Item.GetItemInfoInstant(link) ~= data.id then
    TraceOnce("item tooltip: the game shows %s, the tooltip's data is item %s", link, tostring(data.id))
  end
  if link then
    local ok, err = true, nil
    local shown = ShownByAuctionator(tooltip, link)
    if not shown then
      ok, err = pcall(AddMerchantPriceLine, tooltip, link)
      if not ok then
        VS.Debug("tooltip error: %s", tostring(err))
      end
      ok, err = pcall(AddSnipedLine, tooltip, link)
      if not ok then
        VS.Debug("tooltip error: %s", tostring(err))
      end
      ok, err = pcall(AddSellRateLine, tooltip, link)
      if not ok then
        VS.Debug("tooltip error: %s", tostring(err))
      end
    end
    ok, err = pcall(AddDisenchantLines, tooltip, link, data)
    if not ok then
      VS.Debug("tooltip error: %s", tostring(err))
    end
    ok, err = pcall(AddEssenceLine, tooltip, link)
    if not ok then
      VS.Debug("tooltip error: %s", tostring(err))
    end
    if not shown then
      ok, err = pcall(AddRecipeItemLines, tooltip, link)
      if not ok then
        VS.Debug("tooltip error: %s", tostring(err))
      end
    end
    ok, err = pcall(AddSellLine, tooltip, link)
    if not ok then
      VS.Debug("tooltip error: %s", tostring(err))
    end
    ok, err = pcall(VS.Inventory.AddTooltipLines, tooltip, link)
    if not ok then
      VS.Debug("tooltip error: %s", tostring(err))
    end
  end
end

if TooltipDataProcessor and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
else
  GameTooltip:HookScript("OnTooltipSetItem", OnItemTooltip)
  ItemRefTooltip:HookScript("OnTooltipSetItem", OnItemTooltip)
end
