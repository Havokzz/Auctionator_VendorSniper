local _, VS = ...

-- Profiteer's API for other add-ons: Profiteer.API.v1, documented in API.md in the GitHub repository.
-- It shares what Profiteer works out or records itself; auction prices come from Auctionator, which has its own
-- API for them. Rules for this file:
--   * v1 is a promise: its functions, results and events may be added to, never changed or removed.
--   * Read only: nothing here buys, scans or changes a setting.
--   * Tables handed out are made for the caller, never Profiteer's own.
--   * An item is an item ID or an item link. What isn't known is nil, never an error.

local AUCTION, VENDOR = "auction", "vendor"
local SOURCES = { AH = AUCTION, vendor = VENDOR, disenchant = "disenchant" } -- our names -> the API's

local API = {}

-- The saved variables don't exist until ADDON_LOADED: before that nothing is known.
local function Ready()
  return VendorSniperDB ~= nil
end

local function ItemID(item)
  if type(item) == "number" then
    return item
  elseif type(item) == "string" then
    return (C_Item.GetItemInfoInstant(item))
  end
end

local function IsItem(item)
  return type(item) == "number" or type(item) == "string"
end

-- price, character, where: what a merchant charges for one, in copper. The cheapest any of your characters was
-- charged (reputation discounts included), that character ("Name-Realm"), and the merchant ("Merchant, Zone").
-- character and where are nil for a price that's only from Auctionator.
function API.GetMerchantPrice(item)
  local itemID = Ready() and ItemID(item)
  if not itemID then
    return nil
  end
  local price, character = VS.Prices.VendorBuy(itemID)
  if not price or price <= 0 then
    return nil
  end
  return price, character, VS.Prices.VendorWhere(itemID, character)
end

-- price, source, character, where: the cheapest way to get one, "auction" or "vendor"; character and where as
-- in GetMerchantPrice, for a vendor.
function API.GetCheapestSource(item)
  local itemID = Ready() and ItemID(item)
  if not itemID then
    return nil
  end
  local price, source, character = VS.Prices.Cheapest(itemID)
  if not price then
    return nil
  end
  return price, SOURCES[source], character, VS.Prices.VendorWhere(itemID, character)
end

-- { value, valueAfterCut, unpriced, materials = { { itemID, min, max, chance } } }: what disenchanting one gives
-- on average. unpriced: a material has no price, so the value is too low. nil if it can't be disenchanted.
function API.GetDisenchantInfo(item)
  if not Ready() or not IsItem(item) then
    return nil
  end
  local value, materials, unpriced = VS.Disenchant.GetValue(item)
  if not value then
    return nil
  end
  local list = {}
  for i, material in ipairs(materials) do
    list[i] = { itemID = material[1], min = material[2], max = material[3], chance = material[4] }
  end
  return { value = value, valueAfterCut = math.floor(value * VS.Disenchant.AH_CUT),
    unpriced = unpriced and true or false, materials = list }
end

-- chance, unpriced: how likely (0-1) disenchanting `units` (default 1) bought at `price` each is to lose money
-- after the auction house's cut. unpriced: a material has no price and counts as worthless, so the real risk is
-- lower. nil if it can't be disenchanted.
function API.GetDisenchantRisk(item, price, units)
  units = units or 1
  if not Ready() or not IsItem(item) or type(price) ~= "number" or type(units) ~= "number" or units < 1 then
    return nil
  end
  units = math.floor(units)
  local outcomes, unpriced = VS.Disenchant.GetOutcomes(item)
  if not outcomes then
    return nil
  end
  return VS.Disenchant.LossChanceMany(outcomes, units, price * units), unpriced and true or false
end

-- rate, sold, ended: how much of what you put up for auction sold, on this realm and faction. rate is 0-1, or nil
-- while too few have ended to call it one; sold and ended (sold or expired) are units. All nil when none ended.
function API.GetSellRate(item)
  if not Ready() or not IsItem(item) then
    return nil
  end
  local rate, sold, ended = VS.Sales.Rate(type(item) == "string" and C_Item.GetItemInfo(item) or item)
  if not sold or ended == 0 then
    return nil
  end
  return rate, sold, ended
end

local function Reagents(recipe)
  local list, cost, unpriced = {}, 0, 0
  for i, reagent in ipairs(recipe.reagents or {}) do
    local price, source = VS.Prices.Cheapest(reagent.itemID)
    list[i] = { itemID = reagent.itemID, quantity = reagent.quantity, price = price, source = SOURCES[source or ""] }
    if price then
      cost = cost + price * reagent.quantity
    else
      unpriced = unpriced + 1
    end
  end
  return list, cost, unpriced
end

-- One craft of a recipe (its spell ID), from this character's professions once their windows have been opened:
-- { recipeID, name, profession, learned, itemID, made, cost, unpriced, revenue, soldBy, profit,
--   reagents = { { itemID, quantity, price, source } } }
-- cost: the reagents at their cheapest, leaving out the `unpriced` ones without a price. revenue: what it makes at
-- its best, after the auction house's cut; soldBy: "auction", "vendor" or "disenchant" (for a Bind on Pickup
-- item, only when this character can disenchant). profit is nil when a price is missing. An enchant makes no
-- item: itemID, revenue, soldBy and profit are nil.
function API.GetCraftInfo(recipeID)
  if not Ready() or type(recipeID) ~= "number" then
    return nil
  end
  local recipe, profession, learned = VS.Recipes.Find(recipeID)
  if not recipe then
    return nil
  end
  local reagents, cost, unpriced = Reagents(recipe)
  local info = { recipeID = recipeID, name = recipe.name, profession = profession, learned = learned and true or false,
    itemID = recipe.output, made = recipe.output and recipe.made or nil, cost = cost, unpriced = unpriced,
    reagents = reagents }
  if recipe.output then
    local row = VS.Crafting.Evaluate(recipeID, recipe, profession)
    info.name = row.name
    info.revenue, info.soldBy, info.profit = row.revenue, SOURCES[row.via or ""], row.profit
  end
  return info
end

-- Callbacks ----------------------------------------------------------------------------------------

-- the API's events -> ours
local EVENTS = {
  PRICES_CHANGED = "PRICES_UPDATED",                    -- Auctionator has new auction prices
  MERCHANT_PRICES_CHANGED = "MERCHANT_PRICES_CHANGED",  -- a merchant's price was recorded, or changed
  SALES_CHANGED = "SALES_CHANGED",                      -- auction mail was counted: sell rates changed
  RECIPES_CHANGED = "RECIPES_CHANGED",                  -- this character's saved recipes changed
}
local callbacks = {}

local function CheckArguments(name, event, fn)
  if type(event) ~= "string" or not EVENTS[event] then
    error(("Profiteer.API.v1.%s: unknown event %q"):format(name, tostring(event)), 3)
  elseif type(fn) ~= "function" then
    error(("Profiteer.API.v1.%s: the callback must be a function"):format(name), 3)
  end
end

local function IndexOf(event, fn)
  for i, callback in ipairs(callbacks[event]) do
    if callback == fn then
      return i
    end
  end
end

-- Calls fn(event) whenever event happens. Registering the same function twice still calls it once.
function API.RegisterCallback(event, fn)
  CheckArguments("RegisterCallback", event, fn)
  if not IndexOf(event, fn) then
    table.insert(callbacks[event], fn)
  end
end

function API.UnregisterCallback(event, fn)
  CheckArguments("UnregisterCallback", event, fn)
  local index = IndexOf(event, fn)
  if index then
    table.remove(callbacks[event], index)
  end
end

for event, ours in pairs(EVENTS) do
  callbacks[event] = {}
  VS.On(ours, function()
    -- a copy: a callback may unregister itself; an error in one add-on's doesn't stop the others'
    for _, fn in ipairs({ unpack(callbacks[event]) }) do
      local ok, err = pcall(fn, event)
      if not ok then
        geterrorhandler()(err)
      end
    end
  end)
end

local shared = rawget(_G, "Profiteer")
if type(shared) ~= "table" then
  shared = {}
  Profiteer = shared
end
shared.API = { v1 = API }
