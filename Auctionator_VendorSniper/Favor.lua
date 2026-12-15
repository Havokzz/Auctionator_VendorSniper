local _, VS = ...

-- Merchant's Favor: the cheapest way to earn it with Waylaid Crates (the Merchant's Favor tab).
--
-- A Waylaid Crate is labelled for one kind of goods (each label is its own item, tradeable on the auction
-- house until filled). Any one bundle from its list fills it, and the filled crate is turned in for
-- Merchant's Favor (Azeroth Commerce Authority, Three Corners in Redridge / Durotar Supply and Logistics,
-- near the Crossroads). So the Favor costs the crate plus its cheapest bundle.
--
-- The crates and bundles are from method.gg's guide (with wowhead item IDs, Nov 2026). The Favor per crate is
-- from players' reports on outof.games (Blizzard doesn't publish it): gathered goods 5/10/15/20 and crafted
-- goods 10/20/30/40 by tier. Confirmed in game (Dec 2026): crafted (green) Expert 30 and Artisan 40; the Artisan
-- gathered (white) crates' 20 still isn't ("expected").

VS.Favor = {}
local Favor = VS.Favor

local GATHERED = { apprentice = 5, journeyman = 10, expert = 15, artisan = 20 }
local CRAFTED = { apprentice = 10, journeyman = 20, expert = 30, artisan = 40 }

-- { crate item ID, name after "Waylaid Crate: ", tier, kind table, { {item ID, amount}, ... } }
local CRATES = {
  { 248683, "Apprentice Ore", "apprentice", GATHERED, { { 2770, 20 }, { 2771, 20 } } },
  { 248687, "Journeyman Ore", "journeyman", GATHERED, { { 2775, 10 }, { 2772, 20 } } },
  { 248692, "Expert Ore", "expert", GATHERED, { { 2776, 10 }, { 3858, 20 } } },
  { 248697, "Artisan Ore", "artisan", GATHERED, { { 7911, 10 }, { 10620, 20 }, { 11099, 20 } } },
  { 248703, "Apprentice Ingots", "apprentice", CRAFTED, { { 2840, 20 }, { 3576, 20 }, { 2841, 10 } } },
  { 248706, "Journeyman Ingots", "journeyman", CRAFTED, { { 2842, 10 }, { 3575, 20 } } },
  { 248709, "Expert Ingots", "expert", CRAFTED, { { 3860, 20 }, { 3859, 15 }, { 3577, 10 } } },
  { 248712, "Artisan Ingots", "artisan", CRAFTED, { { 11371, 2 }, { 6037, 10 }, { 12359, 20 } } },
  { 248682, "Apprentice Herbs", "apprentice", GATHERED,
    { { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } } },
  { 248686, "Journeyman Herbs", "journeyman", GATHERED,
    { { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } } },
  { 248690, "Earthly Expert Herbs", "expert", GATHERED, { { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } } },
  { 248691, "Flowering Expert Herbs", "expert", GATHERED,
    { { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } } },
  { 248695, "Earthly Artisan Herbs", "artisan", GATHERED,
    { { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } } },
  { 248696, "Flowering Artisan Herbs", "artisan", GATHERED,
    { { 13463, 20 }, { 13465, 20 }, { 13466, 20 }, { 13467, 20 } } },
  { 248704, "Apprentice Parts", "apprentice", CRAFTED, { { 4359, 16 }, { 4361, 16 }, { 4363, 4 } } },
  { 248707, "Journeyman Parts", "journeyman", CRAFTED, { { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } } },
  { 248710, "Expert Parts", "expert", CRAFTED, { { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } } },
  { 248713, "Artisan Parts", "artisan", CRAFTED, { { 15994, 5 }, { 18631, 5 }, { 16000, 2 } } },
  { 248684, "Apprentice Textiles", "apprentice", GATHERED, { { 2589, 40 }, { 2318, 20 } } },
  { 248688, "Journeyman Textiles", "journeyman", GATHERED, { { 2592, 20 }, { 4306, 40 }, { 2319, 20 } } },
  { 248693, "Expert Textiles", "expert", GATHERED, { { 4338, 40 }, { 4234, 20 } } },
  { 248698, "Artisan Textiles", "artisan", GATHERED, { { 14047, 40 }, { 4304, 20 }, { 8170, 20 } } },
  { 248702, "Apprentice Fabrics", "apprentice", CRAFTED, { { 4231, 2 }, { 2996, 20 } } },
  { 248705, "Journeyman Fabrics", "journeyman", CRAFTED, { { 2997, 6 }, { 4305, 10 }, { 4233, 2 } } },
  { 248708, "Expert Fabrics", "expert", CRAFTED, { { 4339, 8 }, { 4236, 2 } } },
  { 248711, "Artisan Fabrics", "artisan", CRAFTED, { { 14048, 8 }, { 8172, 2 } } },
  { 248685, "Apprentice Curiosities", "apprentice", GATHERED,
    { { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } } },
  { 248689, "Journeyman Curiosities", "journeyman", GATHERED,
    { { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } } },
  { 248694, "Expert Curiosities", "expert", GATHERED, { { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } } },
  { 248699, "Artisan Curiosities", "artisan", GATHERED,
    { { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } } },
}

local LEVELS = { apprentice = 10, journeyman = 10, expert = 20, artisan = 35 } -- the level a crate needs filled

-- Every item the tab shows, so they can be loaded (names and icons come from the game's item cache).
function Favor.ItemIDs()
  local ids = {}
  for _, crate in ipairs(CRATES) do
    ids[#ids + 1] = crate[1]
    for _, fill in ipairs(crate[5]) do
      ids[#ids + 1] = fill[1]
    end
  end
  return ids
end

-- One row per crate: { itemID, name, tier, level, favor, expected (Favor not confirmed), crate (its auction
-- price, or nil), age (days since Auctionator saw it), fills = { {itemID, amount, cost, source, buyer} } (cost
-- nil when unpriced; cheapest first), fill (the cheapest priced one, or nil), total (crate + fill, or nil),
-- perFavor (total per Favor, or nil), fillPerFavor (the fill alone per Favor, for a crate you already have) }.
-- Sorted by perFavor, then fillPerFavor, cheapest first.
function Favor.GetRows()
  local rows = {}
  for _, crate in ipairs(CRATES) do
    local itemID, name, tier, kind, list = crate[1], crate[2], crate[3], crate[4], crate[5]
    local row = {
      itemID = itemID, name = name, tier = tier, level = LEVELS[tier], favor = kind[tier],
      expected = tier == "artisan" and kind == GATHERED, crate = VS.Prices.Auction(itemID),
      age = VS.Prices.AgeDays(itemID), fills = {},
    }
    -- checked just now (a click checks before it searches): the real listings beat Auctionator's lowest price
    local liveCrate = VS.Listings.Fresh(itemID)
    if liveCrate then
      local cheapest = liveCrate.units[1]
      row.crate, row.crateNone, row.liveAt = cheapest and cheapest[1] or nil, cheapest == nil, liveCrate.at
    end
    for _, fill in ipairs(list) do
      local price, source, buyer = VS.Prices.Cheapest(fill[1])
      local entry = {
        itemID = fill[1], amount = fill[2], cost = price and math.floor(price * fill[2] + 0.5), source = source,
        buyer = buyer,
      }
      -- the whole amount from the listings, cheapest first (a single cheap lure won't cover 20); nil when fewer
      -- are listed. Vendor prices are fixed: never checked.
      local live = source ~= "vendor" and VS.Listings.Fresh(fill[1])
      if live then
        local cost, listed = VS.Listings.Cost(fill[1], fill[2])
        entry.cost, entry.live, entry.source = cost and math.floor(cost + 0.5) or nil, true, "AH"
        entry.short = cost == nil and (listed or live.total) or nil
        row.liveAt = math.max(row.liveAt or 0, live.at)
      end
      row.fills[#row.fills + 1] = entry
    end
    table.sort(row.fills, function(a, b)
      if (a.cost ~= nil) ~= (b.cost ~= nil) then
        return a.cost ~= nil
      end
      return (a.cost or 0) < (b.cost or 0)
    end)
    row.fill = row.fills[1].cost and row.fills[1] or nil
    if row.fill then
      row.fillPerFavor = row.fill.cost / row.favor
      if row.crate then
        row.total = row.crate + row.fill.cost
        row.perFavor = row.total / row.favor
      end
    end
    rows[#rows + 1] = row
  end
  table.sort(rows, function(a, b)
    if (a.perFavor ~= nil) ~= (b.perFavor ~= nil) then
      return a.perFavor ~= nil
    end
    if a.perFavor and a.perFavor ~= b.perFavor then
      return a.perFavor < b.perFavor
    end
    if (a.fillPerFavor ~= nil) ~= (b.fillPerFavor ~= nil) then
      return a.fillPerFavor ~= nil
    end
    return (a.fillPerFavor or 0) < (b.fillPerFavor or 0)
  end)
  return rows
end

-- A click on a crate: first checks the live listings of the crate and its cheapest fill (a few seconds), as
-- the lowest listing can be a single cheap "lure" that won't cover a whole fill. If the cheapest fill turns out
-- dearer than another, that one is checked too. When the real cost per Favor is more than 5% worse, the crate
-- moves to its real place in the list (onChanged refreshes it) and chat says why, instead of opening the
-- search; otherwise, or when the prices were checked moments ago, the search opens.
local WORSE = 1.05
local RECHECK = 120 -- seconds: a click within this long of a check uses it

local function Find(rows, itemID)
  for rank, row in ipairs(rows) do
    if row.itemID == itemID then
      return row, rank
    end
  end
end

local function ItemText(itemID)
  local _, link = C_Item.GetItemInfo(itemID)
  return link or ("item " .. itemID)
end

local function Money(copper)
  return copper and VS.FormatMoney(math.floor(copper + 0.5)) or "?"
end

function Favor.Open(clicked, onChanged)
  if VS.Scan.IsReceiving() then
    VS.Print("wait until the scan reaches 95%, then click again (a search now would break the scan).")
    return
  end
  if VS.Listings.Status() then
    VS.Print("a price check is already running: one moment.")
    return
  end
  local before = clicked
  local announced = false
  local function Step()
    local rows = Favor.GetRows()
    local now, rank = Find(rows, before.itemID)
    local check = {}
    if not VS.Listings.Fresh(now.itemID, RECHECK) then
      check[#check + 1] = now.itemID
    end
    local fill = now.fill
    if fill and fill.source ~= "vendor" and not VS.Listings.Fresh(fill.itemID, RECHECK) then
      check[#check + 1] = fill.itemID
    end
    if #check > 0 then
      if not announced then
        announced = true
        VS.Print("checking the live prices of %s before searching...", now.name)
      end
      VS.Listings.Check(check, nil, function(finished)
        if finished then
          Step()
        end
      end)
      return
    end
    if onChanged then
      onChanged() -- the prices just checked (and maybe a new order)
    end
    if not now.perFavor then
      local why = now.crateNone and "no crate is listed right now"
        or "none of its fills can be bought in full right now"
      VS.Print("%s: %s.", now.name, why)
      return
    end
    if before.perFavor and now.perFavor > before.perFavor * WORSE then
      local reasons = {}
      if before.crate and now.crate and now.crate > before.crate * WORSE then
        reasons[#reasons + 1] = ("the crate costs %s, not %s"):format(Money(now.crate), Money(before.crate))
      end
      local old, new = before.fill, now.fill
      if old and new and new.itemID ~= old.itemID then
        reasons[#reasons + 1] = ("%d %s cost more than the listing showed, so the cheapest fill is now %d %s (%s)")
          :format(old.amount, ItemText(old.itemID), new.amount, ItemText(new.itemID), Money(new.cost))
      elseif old and new and new.cost > old.cost * WORSE then
        reasons[#reasons + 1] = ("%d %s cost %s from today's listings, not %s (the cheapest listing was a lure)")
          :format(new.amount, ItemText(new.itemID), Money(new.cost), Money(old.cost))
      end
      VS.Print("%s wasn't as cheap as it looked: %s. Now %s per Favor, not %s: moved down to #%d. Click it again"
        .. " to search it anyway.", now.name, #reasons > 0 and table.concat(reasons, "; ") or "prices went up",
        Money(now.perFavor), Money(before.perFavor), rank)
      return
    end
    Favor.Search(now)
  end
  Step()
end

-- Opens Auctionator's Shopping tab with a search for the crate and its cheapest bundle (the auction house
-- must be open).
function Favor.Search(row)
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
  local crateName = C_Item.GetItemInfo(row.itemID)
  if crateName then
    terms[1] = { searchString = crateName, isExact = true }
  end
  local fill = row.fill or row.fills[1]
  local fillName = fill and C_Item.GetItemInfo(fill.itemID)
  if fillName and fill.source ~= "vendor" then
    terms[#terms + 1] = { searchString = fillName, isExact = true, quantity = fill.amount }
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
