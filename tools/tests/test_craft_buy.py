"""Runs the real CraftBuy.lua (Buy missing) against a stand-in auction house: a material only counts as bought once its
gold has left, and what wasn't bought is reported with the reason, so nothing is called done that isn't."""
from harness import Checker, load, new_lua

GAME = r"""
CLOCK, QUEUE, SAID, SHARD, FIRE = 0, {}, {}, 11177, 7078
C_Timer = { After = function(s, f) QUEUE[#QUEUE + 1] = { CLOCK + s, f } end }
function Advance(seconds)
  local stop = CLOCK + seconds
  while true do
    local k
    for i, t in ipairs(QUEUE) do if t[1] <= stop and (not k or t[1] < QUEUE[k][1]) then k = i end end
    if not k then break end
    local t = table.remove(QUEUE, k)
    CLOCK = math.max(CLOCK, t[1]); t[2]()
  end
  CLOCK = stop
end
function CreateFrame() FRAME = { SetScript = function(_, _, fn) FRAME.fn = fn end, RegisterEvent = function() end } return FRAME end
function Fire(...) FRAME.fn(FRAME, ...) end
MONEY, BAGS, CONFIRMS, BROWSED = 1000000, {}, 0, {}
SAVED, AGE = { [SHARD] = 12000, [FIRE] = 10000 }, { [SHARD] = 0, [FIRE] = 0 } -- Auctionator's prices and their days
SAVES = true
function GetMoney() return MONEY end
function Pay(copper) MONEY = MONEY - copper; Fire("PLAYER_MONEY") end
ROWS = { [SHARD] = { { unitPrice = 12000, quantity = 5 } }, [FIRE] = { { unitPrice = 10000, quantity = 5 } } }
AuctionHouseFrame = { IsShown = function() return true end }
C_Item = { GetItemInfo = function(i) return i == SHARD and "Shard" or "Fire" end, GetItemCount = function(i) return BAGS[i] or 0 end }
C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return true end, MakeItemKey = function(i) return { itemID = i } end,
  SendSearchQuery = function(k) C_Timer.After(0.4, function() Fire("COMMODITY_SEARCH_RESULTS_UPDATED", k.itemID) end) end,
  SendBrowseQuery = function(q)
    local id = q.searchString == "Shard" and SHARD or FIRE
    BROWSED[#BROWSED + 1] = q.searchString
    C_Timer.After(0.4, function()
      if SILENT then return end
      Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
      if SAVES and ROWS[id][1] then C_Timer.After(0.1, function() SAVED[id], AGE[id] = ROWS[id][1].unitPrice, 0 end) end
    end)
  end,
  GetNumCommoditySearchResults = function(i) return #ROWS[i] end, HasFullCommoditySearchResults = function() return true end,
  GetCommoditySearchResultInfo = function(i, n) return ROWS[i][n] end,
  StartCommoditiesPurchase = function(i, q) C_Timer.After(0.3, function()
    local price = ROWS[i][1].unitPrice; Fire("COMMODITY_PRICE_UPDATED", price, price * q) end) end,
  ConfirmCommoditiesPurchase = function(i, q) CONFIRMS = CONFIRMS + 1
    C_Timer.After(0.5, function() Answer(i, q, ROWS[i][1].unitPrice * q) end) end,
  CancelCommoditiesPurchase = function() end,
}
function Sell(i, q) local row = ROWS[i][1]; row.quantity = row.quantity - q; if row.quantity <= 0 then table.remove(ROWS[i], 1) end end
function Answer(i, q, cost) Sell(i, q); Pay(cost); Fire("COMMODITY_PURCHASE_SUCCEEDED") end
VS = { session = { spent = 0 }, Scan = { IsReceiving = function() return false end },
  Prices = { Auction = function(i) return SAVED[i] end, AgeDays = function(i) return SAVED[i] and AGE[i] or nil end,
    StopLookUp = function() end }, SafeRegister = function() end, On = function() end }
function VS.Fire(name, skipped) if name == "CRAFT_BUY_DONE" then DONE = skipped end end
function VS.FormatMoney(c) return c .. "c" end
function VS.Print(text, ...) SAID[#SAID + 1] = text:format(...) end
function Run(seconds)
  DONE = nil
  VS.CraftBuy.Start({ { itemID = SHARD, quantity = 2 }, { itemID = FIRE, quantity = 1 } })
  for _ = 1, seconds or 90 do Advance(1); VS.CraftBuy.Click() end
end
function Skips() local out = {} for _, s in ipairs(DONE or {}) do out[#out + 1] = s.name .. ": " .. s.why .. (s.unclear and "!" or "") end
  return DONE and table.concat(out, ", ") or "still going" end
"""
c = Checker()


def game(setup=""):
    lua = new_lua()
    lua.execute(GAME)
    load(lua, "CraftBuy.lua")
    lua.execute(setup)
    return lua


lua = game("Run()")
L = lua.eval
c.check(L("Skips()") == "" and L("MONEY") == 966000 and L("VS.session.spent") == 34000, "both bought: nothing skipped, the gold counted")
c.check(L("SAID[1]") == "all 2 missing materials bought." and L("VS.CraftBuy.Coming(SHARD)") == 0, "and it says so")

lua = game("ROWS[SHARD][1].unitPrice = 15000; Run()")
L = lua.eval
c.check(L("Skips()") == "Shard: costs over 14400c" and L("MONEY") == 990000, f"one far dearer than its last price: not bought, and said why ({L('Skips()')})")
c.check(L("VS.CraftBuy.Coming(FIRE)") == 1, "the other one was bought and counts while it's in the mail, so it isn't bought twice")
lua.execute("BAGS[FIRE] = 1")
c.check(L("VS.CraftBuy.Coming(FIRE)") == 0, "until it's in the bags")

lua = game("function Answer() Fire('COMMODITY_PURCHASE_SUCCEEDED') end; Run()")
L = lua.eval
c.check(L("Skips()") == "Shard: no gold was spent!, Fire: no gold was spent!" and L("VS.session.spent") == 0,
        "the game says bought but no gold leaves: not counted as bought")
c.check("0 bought" in L("SAID[1]") and L("CONFIRMS") == 2, "chat says so too, and neither was tried a second time")

lua = game("function Answer(_, _, cost) Fire('COMMODITY_PURCHASE_SUCCEEDED'); C_Timer.After(2, function() Pay(cost) end) end; Run()")
c.check(lua.eval("Skips()") == "" and lua.eval("MONEY") == 966000, "the gold leaves two seconds after the message: bought")
lua = game("function Answer(_, _, cost) Pay(cost) end; Run()")
c.check(lua.eval("Skips()") == "" and lua.eval("MONEY") == 966000, "the gold leaves without a message: bought")

lua = game("function Answer() end; Run(20)")
c.check(lua.eval("Skips()") == "still going" and lua.eval("CONFIRMS") == 1, "no answer: it waits, and doesn't buy it again meanwhile")
lua = game("function Answer() end; Run()")
c.check("Shard: no answer: check your mailbox!" in lua.eval("Skips()"), "after 30 seconds it gives up on it and says to check the mailbox")

lua = game("function Answer() Fire('COMMODITY_PURCHASE_FAILED') end; Run()")
c.check(lua.eval("Skips()") == "Shard: the auction house refused the purchase, Fire: the auction house refused the purchase"
        and lua.eval("CONFIRMS") == 6, "refused each time: three tries, then the real reason")
lua = game("ROWS[SHARD] = {}; MONEY = 5000; Run()")
c.check(lua.eval("Skips()") == "Shard: none on sale, Fire: not enough gold", "none on sale, and not enough gold")

# prices that aren't from today are looked up first
lua = game("Run()")
c.check(lua.eval("#BROWSED") == 0, "prices from today: nothing extra to look up")
lua = game("AGE[FIRE] = 2; ROWS[FIRE][1].unitPrice = 16000; Run()")
c.check(lua.eval("Skips()") == "" and lua.eval("MONEY") == 1000000 - 24000 - 16000,
        "a price of two days ago, and it costs 60% more now: looked up, and bought at today's price")
c.check(lua.eval("table.concat(BROWSED, ' ')") == "Fire" and lua.eval("SAVED[FIRE]") == 16000, "only that one, once, and Auctionator has the new price")
lua = game("AGE[FIRE] = 2; SAVES = false; ROWS[FIRE] = { { unitPrice = 16000, quantity = 1 } }; Run()")
c.check(lua.eval("Skips()") == "", "Auctionator didn't save it: the cheapest on sale counts as the price")
lua = game("SAVED[SHARD] = nil; SAVES = false; ROWS[SHARD] = { { unitPrice = 12000, quantity = 1 }, { unitPrice = 90000, quantity = 9 } }; Run()")
c.check(lua.eval("Skips()") == "Shard: costs over 14400c" and lua.eval("MONEY") == 1000000 - 12000 - 10000,
        f"no price at all: the cheapest unit, but not the ones far above it ({lua.eval('Skips()')})")
lua = game("AGE[FIRE] = 2; ROWS[FIRE][1].unitPrice = 16000; VS.CraftBuy.Start({ { itemID = FIRE, quantity = 1 } }); Advance(3)")
c.check(lua.eval("(select(3, VS.CraftBuy.GetStep()))") == "1 Fire for 16000c (1 of 1) - was 10000c each", "the button's text says it went up a lot")
lua = game("AGE[FIRE] = 2; ROWS[FIRE][1].unitPrice = 10500; VS.CraftBuy.Start({ { itemID = FIRE, quantity = 1 } }); Advance(3)")
c.check(lua.eval("(select(3, VS.CraftBuy.GetStep()))") == "1 Fire for 10500c (1 of 1)", "but not when it hardly changed")
lua = game("AGE[FIRE] = 2; SILENT = true; Run()")
c.check(lua.eval("Skips()") == "" and lua.eval("#BROWSED") == 1, "no answer to that: it goes on after 5 seconds, without asking again")
c.done()
