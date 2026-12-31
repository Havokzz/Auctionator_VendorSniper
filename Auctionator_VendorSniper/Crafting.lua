local _, VS = ...

-- Profit of every recipe this character knows, from Auctionator's prices.
--   cost    = sum of reagents at their cheapest source (auction house, or a vendor if it sells them)
--   revenue = items made x the best way to sell one: auction house (minus the 5% cut), a vendor, or
--             disenchanting it and selling the materials (minus the 5% cut)
--   profit  = revenue - cost

VS.Crafting = {}
local Crafting = VS.Crafting

local AH_CUT = 0.95
local LOAD_TIMEOUT = 20

local loadBatch

-- Item IDs used by the recipes, so their names and vendor prices can be loaded.
local function AllItemIDs()
  local ids, seen = {}, {}
  local function Add(itemID)
    if itemID and not seen[itemID] then
      seen[itemID] = true
      ids[#ids + 1] = itemID
    end
  end
  for _, profession in pairs(VS.Recipes.GetProfessions()) do
    for _, recipes in ipairs({ profession.recipes, profession.enchants or {} }) do
      for _, recipe in pairs(recipes) do
        Add(recipe.output)
        for _, reagent in ipairs(recipe.reagents) do
          Add(reagent.itemID)
        end
      end
    end
  end
  return ids
end

-- Loads every item the recipes use, then fires CRAFTING_CHANGED so the tab recalculates.
function Crafting.LoadItems()
  if loadBatch then
    return
  end
  loadBatch = VS.ItemData.LoadMany(AllItemIDs(), LOAD_TIMEOUT, function()
    loadBatch = nil
    VS.Fire("CRAFTING_CHANGED")
  end)
end

-- How many times the recipe can be made from what's in the bags (and bank, where the client knows it).
local function CraftableFromBags(recipe)
  local count
  for _, reagent in ipairs(recipe.reagents) do
    local have = C_Item.GetItemCount(reagent.itemID, true) or 0
    local times = math.floor(have / reagent.quantity)
    count = math.min(count or times, times)
  end
  return count or 0
end

-- The colour of each way to sell a crafted item, everywhere it's shown. The purple is Vendor Deals' DE.
-- Not gold for a vendor: the lines around it in the profession window are gold.
Crafting.SALE_COLORS = { AH = "|cff40ff40", vendor = "|cff4dbfff", disenchant = "|cffa335ee" }

local BIND_ON_PICKUP = 1

-- Whether a crafted item can end up disenchanted: always when it can be sent to an enchanter (Bind on Equip, or no
-- binding); Bind on Pickup only when this character can disenchant it.
local function CanBeDisenchanted(itemID)
  return select(14, C_Item.GetItemInfo(itemID)) ~= BIND_ON_PICKUP or VS.DisenchantClick.KnowsDisenchant()
end

-- The best way to sell one crafted item: value, "AH" / "vendor" / "disenchant", the auction house price before the
-- 5% cut (nil when it sells to a vendor, which takes no cut), and what each way pays: { AH, vendor, disenchant },
-- without the ones that aren't possible or have no price.
local function BestSale(itemID)
  local best, via, listed = nil, nil, nil
  local sales = {}
  local auction = VS.Prices.Auction(itemID)
  if auction then
    sales.AH = math.floor(auction * AH_CUT)
    best, via, listed = sales.AH, "AH", auction
  end
  local sellPrice = VS.ItemData.GetSellInfo(itemID)
  if sellPrice and sellPrice > 0 then
    sales.vendor = sellPrice
    if not best or sellPrice > best then
      best, via, listed = sellPrice, "vendor", nil
    end
  end
  local disenchant = CanBeDisenchanted(itemID) and VS.Disenchant.GetValue(itemID)
  if disenchant and disenchant > 0 then
    sales.disenchant = math.floor(disenchant * AH_CUT)
    if not best or disenchant * AH_CUT > best then
      best, via, listed = sales.disenchant, "disenchant", disenchant
    end
  end
  return best, via, listed, sales
end

-- Cost, sale value and profit of one recipe: { recipeID, profession, name, icon, output, link, made, cost,
-- unpriced, revenue, listed, via, sales, profit, age, craftable, sellRate, sold, ended, difficulty,
-- reagents = { {itemID, quantity, price, source, buyer} } } (buyer: the character a vendor price is for).
-- listed is what everything one craft makes sells for on the auction house before the 5% cut (nil when
-- it's sold to a vendor). sales is what one craft makes sold each way, after the cut: { AH, vendor, disenchant }.
-- profit is nil when a price is missing, and for a recipe that makes no item (enchant is true then: only its cost
-- counts).
function Crafting.Evaluate(recipeID, recipe, professionName)
  local cost, unpriced, reagents = 0, 0, {}
  for _, reagent in ipairs(recipe.reagents) do
    local price, source, buyer = VS.Prices.Cheapest(reagent.itemID)
    reagents[#reagents + 1] = { itemID = reagent.itemID, quantity = reagent.quantity, price = price, source = source,
      buyer = buyer }
    if price then
      cost = cost + price * reagent.quantity
    else
      unpriced = unpriced + 1
    end
  end
  local sale, via, listed, sales
  if recipe.output then
    sale, via, listed, sales = BestSale(recipe.output)
  end
  sales = sales or {}
  for way, value in pairs(sales) do
    sales[way] = math.floor(value * recipe.made)
  end
  local revenue = sale and math.floor(sale * recipe.made) or nil
  local name, link, quality, sellRate, sold, ended
  if recipe.output then
    name, link, quality = C_Item.GetItemInfo(recipe.output)
    sellRate, sold, ended = VS.Sales.Rate(name or recipe.name)
  end
  return {
    recipeID = recipeID,
    profession = professionName,
    name = name or recipe.name,
    recipeName = recipe.name, -- "Transmute: Arcanite" for the item Arcanite Bar
    icon = recipe.output and C_Item.GetItemIconByID(recipe.output) or recipe.icon,
    output = recipe.output,
    enchant = not recipe.output or nil,
    link = link,
    quality = quality,
    made = recipe.made,
    cost = cost,
    unpriced = unpriced,
    revenue = revenue,
    listed = revenue and listed and math.floor(listed * recipe.made) or nil,
    via = via,
    sales = sales,
    profit = revenue and unpriced == 0 and (revenue - cost) or nil,
    age = via == "AH" and VS.Prices.AgeDays(recipe.output) or nil,
    craftable = CraftableFromBags(recipe),
    sellRate = sellRate, -- your sell rate (Sales.lua): 0-1, or nil with too few sales
    sold = sold,         -- units of the crafted item you sold, and units that ended (sold or expired)
    ended = ended,
    difficulty = recipe.difficulty, -- the skill-up colour (Recipes.lua), nil until its window was opened again
    reagents = reagents,
  }
end

-- One row per recipe this character knows (see Evaluate; and readyAt, while it's on cooldown), sorted by profit,
-- unknown profits last.
function Crafting.GetRows()
  local rows = {}
  for professionName, profession in pairs(VS.Recipes.GetProfessions()) do
    for _, recipes in ipairs({ profession.recipes, profession.enchants or {} }) do
      for recipeID, recipe in pairs(recipes) do
        local row = Crafting.Evaluate(recipeID, recipe, professionName)
        row.readyAt = VS.Cooldowns.ReadyAt(recipeID) -- on cooldown until then, or nil
        rows[#rows + 1] = row
      end
    end
  end
  table.sort(rows, function(a, b)
    if (a.profit ~= nil) ~= (b.profit ~= nil) then
      return a.profit ~= nil
    end
    if a.profit and a.profit ~= b.profit then
      return a.profit > b.profit
    end
    return (a.name or "") < (b.name or "")
  end)
  return rows
end

-- Sorting ----------------------------------------------------------------------------------------
-- The Crafting tab's orders, by column header: what each sorts by (nil: unknown, always last), and whether the
-- first click puts the highest first.
Crafting.SORTS = {
  name = { value = function(row) return row.name and row.name:lower() end },
  profit = { value = function(row) return row.profit end, descending = true },
  revenue = { value = function(row) return row.revenue end, descending = true },
  cost = { value = function(row) return row.unpriced == 0 and row.cost or nil end },
  craftable = { value = function(row) return row.readyAt and 0 or row.craftable end, descending = true },
  sold = { value = function(row) return row.sellRate end, descending = true },
  difficulty = { value = function(row) return row.difficulty end }, -- orange first
}

-- Sorts rows in place by the craftSort setting; ties go by profit, then name. Enchants can't be sold, so they come
-- after everything else, whatever the order.
function Crafting.SortRows(rows)
  local ValueOf = (Crafting.SORTS[VS.GetSetting("craftSort")] or Crafting.SORTS.profit).value
  local descending = VS.GetSetting("craftSortDescending")
  local function Compare(x, y, highFirst) -- true/false, or nil when equal
    if x == y then
      return nil
    elseif x == nil or y == nil then
      return y == nil
    elseif highFirst then
      return x > y
    end
    return x < y
  end
  table.sort(rows, function(a, b)
    if a.enchant ~= b.enchant then
      return b.enchant == true
    end
    local first = Compare(ValueOf(a), ValueOf(b), descending)
    if first == nil then
      first = Compare(a.profit, b.profit, true)
    end
    if first == nil then
      first = Compare(a.name, b.name)
    end
    if first == nil then
      return a.recipeID < b.recipeID
    end
    return first
  end)
  return rows
end

-- For an item that sells best disenchanted: how often (0-1) one craft's disenchant is worth less than its reagents.
-- Its profit is an average, and most disenchants give the cheaper material. nil for other items, or when a price is
-- missing.
function Crafting.LossChance(row)
  if row.via ~= "disenchant" or not row.profit then
    return nil
  end
  local outcomes, unpriced = VS.Disenchant.GetOutcomes(row.output)
  if not outcomes or unpriced then
    return nil
  end
  return VS.Disenchant.LossChance(outcomes, row.cost / row.made)
end

-- Opens Auctionator's Shopping tab with a search for the crafted item and the recipe's reagents (the auction
-- house must be open). The crafted item comes first, so its competition shows at the top.
function Crafting.SearchReagents(row, times)
  if VS.Scan.IsReceiving() then
    -- a search replaces the browse results the scan is reading, which would leave it stuck at 93%
    VS.Print("wait until the scan reaches 95%, then click again (a search now would break the scan).")
    return
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.MultiSearchAdvanced) then
    VS.Print("Auctionator's search isn't available.")
    return
  end
  local terms = {}
  local product = row.output and (C_Item.GetItemInfo(row.output) or row.name)
  if product then
    terms[1] = { searchString = product, isExact = true }
  end
  for _, reagent in ipairs(row.reagents) do
    local name = C_Item.GetItemInfo(reagent.itemID)
    if name and reagent.source ~= "vendor" then
      terms[#terms + 1] = { searchString = name, isExact = true, quantity = reagent.quantity * (times or 1) }
    end
  end
  if #terms == 0 then
    VS.Print("nothing to search for: the items haven't loaded yet.")
    return
  end
  local ok, err = pcall(api.MultiSearchAdvanced, VS.callerID, terms)
  if not ok then
    VS.Print("Auctionator's search failed: %s", tostring(err))
  end
end
