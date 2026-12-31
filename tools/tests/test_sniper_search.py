"""Loads the whole add-on and snipes two items with Mat Sniper on a clock the test moves: a search the auction house
drops is sent again shortly, isn't counted as "not on sale", and can't hold up the rest of the list. And a second
result for the item just searched, which the game sends by itself, is read and bought from."""
import os

from harness import ADDON, ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(r"""
-- timers that run when the clock gets there
CLOCK, QUEUE, READY = 0, {}, true
function GetTime() return CLOCK end
C_Timer.After = function(delay, fn) QUEUE[#QUEUE + 1] = { at = CLOCK + delay, fn = fn } end
function Wait(seconds)
  local stop = CLOCK + seconds + 1e-6
  while true do
    local first
    for i, timer in ipairs(QUEUE) do
      if timer.at <= stop and (not first or timer.at < QUEUE[first].at) then first = i end
    end
    if not first then break end
    local timer = table.remove(QUEUE, first)
    CLOCK = math.max(CLOCK, timer.at)
    timer.fn()
  end
  CLOCK = stop
end
SENT, ROWS = {}, {}
C_AuctionHouse = setmetatable({
  IsThrottledMessageSystemReady = function() return READY end,
  MakeItemKey = function(id) return { itemID = id } end,
  SendSearchQuery = function(key) SENT[#SENT + 1] = key.itemID end,
  GetNumCommoditySearchResults = function(id) return ROWS[id] and #ROWS[id] or 0 end,
  GetCommoditySearchResultInfo = function(id, i) return ROWS[id] and ROWS[id][i] end,
  HasFullCommoditySearchResults = function() return true end,
}, { __index = function() return function() end end })
AuctionHouseFrame = CreateFrame("Frame")
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{ shopStartNeedsPress = true }})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); Wait(30)
Shop = VS.Shop
for i, id in ipairs({{ 11, 22 }}) do Shop.Add(id); Shop.SetPrice(i, 100); Shop.SetSniping(i, true) end
""")
lua.execute(r"""
function Start()
  Shop.SetActive(false); Wait(30)
  SENT, READY = {}, true
  ROWS = { [11] = { { unitPrice = 500, quantity = 3 } }, [22] = { { unitPrice = 500, quantity = 3 } } }
  Shop.SetActive(true)
  if not Shop.IsSniping() then Shop.Press() end
end
function Sent() return table.concat(SENT, " ") end
function Answer(id) Fire("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
function Drop() Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") end
""")
c = Checker()
L, X = lua.eval, lua.execute


def sent(expected, what):
    seen = L("Sent()")
    c.check(seen == expected, f"{what} (searched: {seen})")


order = L("table.concat({ Shop.GetList()[1].itemID, Shop.GetList()[2].itemID }, ' ')")
c.check(order == "11 22", f"two items to snipe ({order})")

X("Start()")
sent("11", "sniping starts with the first item")
X("Answer(11)")
sent("11 22", "an answer goes straight on to the next")

X("Start(); Answer(11); Start(); Drop(); Wait(0.1)")
sent("11", "dropped: the answer still has a moment to come")
X("Wait(0.15)")
sent("11 11", "then the same item is searched again, after 0.2 seconds instead of 4")
c.check(not L("Shop.GetResult(11).none"), "it isn't called not on sale: the last result stays")
X("Answer(11)")
sent("11 11 22", "its answer goes on to the next")

X("Start(); Drop(); Wait(0.1); Answer(11); Wait(0.15)")
sent("11 22", "an answer after all (another message was dropped): not searched twice")

X("Start(); Drop(); Drop(); Drop(); Wait(0.25)")
sent("11 11", "several drops at once: one search again")

X("Start(); for _ = 1, 4 do Drop(); Wait(0.25) end; Wait(0.3)")
sent("11 11 11 11 22", "dropped every time: three tries again, then the next item gets its turn")
X("Answer(22); Wait(0.35)")
sent("11 11 11 11 22 11", "and the dropped one is back in the next round")

X("Start(); Drop(); Wait(0.25); Answer(11); Answer(22); Wait(0.35); for _ = 1, 3 do Drop(); Wait(0.25) end")
sent("11 11 22 11 11 11 11", "an answer in between: it gets its three tries again")

X("Start(); Drop(); READY = false; Wait(1)")
sent("11", "the auction house isn't ready: it waits")
X("READY = true; Wait(0.25)")
sent("11 11", "and searches the same item once it is")

X("Start(); Drop(); Shop.Stop(); Wait(5)")
sent("11", "stopped meanwhile: no more searches")
X("Start(); Drop(); Shop.SetActive(false); Wait(5)")
sent("11", "left the tab meanwhile: no more searches")

X("Start(); ROWS[11] = { { unitPrice = 50, quantity = 3 } }; Answer(11); Drop(); Wait(1)")
c.check(L("Shop.GetStep()")[0] == "ready", "a buy on offer isn't disturbed by a drop")
sent("11", "and nothing is searched under it")

X("Start(); Wait(3.9)")
sent("11", "no answer and no drop: as before, it waits 4 seconds")
X("Wait(0.2)")
sent("11 22", "and goes on")
c.check(L("Shop.GetResult(11).none") is True, "as not on sale")
# the second result the game sends for the item just searched
X("function Cheap(id, n) ROWS[id] = { { unitPrice = 50, quantity = n or 3 }, { unitPrice = 500, quantity = 3 } } end")
X("function Step() local s, id, n, cost = Shop.GetStep(); return table.concat({ s, tostring(id), tostring(n),"
  " tostring(cost) }, ' ') end")


def step(expected, what):
    seen = L("Step()")
    c.check(seen == expected, f"{what} ({seen})")


X("Start(); READY = false; Answer(11); ROWS[11][1].unitPrice = 450; Answer(11)")
step("watching nil nil nil", "a second result with nothing under the price: carries on")
c.check(L("Shop.GetResult(11).cheapest") == 450, "Last check shows its price")
X("READY = true; Wait(0.25)")
sent("11 22", "and the next item is searched as usual")

X("Start(); READY = false; Answer(11); Cheap(11); Answer(11)")
step("ready 11 3 150", "a second result with 3 under the price, while the next search waits: offered at once")
X("READY = true; Wait(1)")
sent("11", "and no search goes out under the offer")

X("Start(); Answer(11); Cheap(11); Answer(11)")
step("ready 11 3 150", "the same while the next item is being searched")
X("Answer(22)")
step("ready 11 3 150", "that item's answer doesn't disturb the offer")
X("Shop.Press(); Fire('COMMODITY_PRICE_UPDATED', 50, 150); CLOCK = CLOCK + 0.2; Shop.Press();"
  " Fire('COMMODITY_PURCHASE_SUCCEEDED')")
sent("11 22 11", "bought: the same item is looked at again")
X("ROWS[11] = { { unitPrice = 500, quantity = 3 } }; Answer(11)")
sent("11 22 11 22", "then the item that was interrupted")

X("Start(); Answer(11); Answer(22); Cheap(11); Answer(11)")
step("watching nil nil nil", "a late result for an item searched before the last one: left for its next turn")
X("Start(); Answer(11); ROWS[11] = nil; Answer(11)")
step("watching nil nil nil", "a second result without rows: ignored")
X("Start(); Answer(11); Cheap(11); Shop.SetSniping(1, false); Answer(11)")
step("watching nil nil nil", "an item unticked meanwhile: not offered")
X("Shop.SetSniping(1, true); Start(); Answer(11); Cheap(11); Shop.SetToBuy(1, 0); Answer(11)")
step("watching nil nil nil", "nor one with nothing left to buy")
X("Shop.SetToBuy(1, nil); Shop.SetMinUnits(5); Start(); Answer(11); Cheap(11); Answer(11)")
step("watching nil nil nil", "fewer than Min units: not offered")
X("Shop.SetMinUnits(1); Start(); Answer(11); Cheap(11); Shop.Stop(); Answer(11)")
step("idle nil nil nil", "stopped meanwhile: nothing")

X("Start(); Answer(11); Cheap(11); Answer(11); Shop.Press(); Fire('COMMODITY_PRICE_UPDATED', 500, 1500); Answer(11)")
step("watching nil nil nil", "gone by the time of the quote: the next result doesn't offer it again without a search")

# the sound for a find
X("""HEARD = {}; SOUNDKIT = { READY_CHECK = 8960 }
PlaySound = function(id, channel) HEARD[#HEARD + 1] = id .. " " .. tostring(channel) end
PlaySoundFile = function(file, channel) if NOFILE then return false end
  FILE = file; HEARD[#HEARD + 1] = file:match("[^\\\\]+$") .. " " .. tostring(channel); return true end
ROWS[11] = nil; Wait(60)
function Heard() local out = table.concat(HEARD, ", "); HEARD = {}; return out end""")
X("Start(); Answer(11)")
c.check(L("Heard()") == "", "nothing under the price: no sound")
X("Start(); Cheap(11); Answer(11)")
c.check(L("Heard()") == "Find.ogg Master", "a find: its sound, on the master volume")
path = ADDON + L("FILE").replace("\\", "/").split("Auctionator_VendorSniper/", 1)[1]
c.check(os.path.getsize(path) > 5000, "and the file is there")
X("local at = CLOCK; Start(); CLOCK = at + 1; Cheap(11); Answer(11)") # (Start waits 30 seconds)
c.check(L("Heard()") == "", "the same item again a second later: no second one")
X("Start(); Cheap(11); Answer(11)")
c.check(L("Heard()") == "Find.ogg Master", "half a minute later: a new find")
X("NOFILE = true; Start(); Cheap(11); Answer(11); NOFILE = nil")
c.check(L("Heard()") == "8960 Master", "the file can't be played: the ready check instead")
X("VS.SetSetting('shopSound', false); Start(); Cheap(11); Answer(11)")
step("ready 11 3 150", "turned off: the find is offered all the same")
c.check(L("Heard()") == "", "without a sound")
X("VS.SetSetting('shopSound', true)")
c.check(L("Heard()") == "Find.ogg Master", "ticked in the options: it plays once, to hear what it is")
# the speaker button on the tab
X("""Heard(); PANEL = VS.UI.CreateMaterialsTab(CreateFrame("Frame"))
BUTTON, TITLE = ProfiteerSnipeSound, nil
rawset(BUTTON.icon, "SetAtlas", function(_, a) ICON = a:match("[^-]+$") end)
GameTooltip = setmetatable({ SetText = function(_, t) TITLE = t end }, { __index = function() return function() end end })
function Toggle() BUTTON.__scripts.OnClick(BUTTON) end""")
X("Toggle()")
c.check(L("VS.GetSetting('shopSound')") is False and L("ICON") == "off" and L("TITLE") == "Sound: off" and L("Heard()") == "",
        "the speaker button: a click turns the sound off, and it looks it")
X("Toggle()")
c.check(L("VS.GetSetting('shopSound')") is True and L("ICON") == "on" and L("TITLE") == "Sound: on" and L("Heard()") == "Find.ogg Master",
        "another turns it on, and plays it once")
X("VS.SetSetting('shopSound', false)")
c.check(L("ICON") == "off", "changed in the options: the button follows")
# the first time, the game's help box points at it
X("""TIPS = 0
HelpTip = { ButtonStyle = { GotIt = 4 }, Point = { BottomEdgeCenter = 5 }, Alignment = { Left = 1 } }
function HelpTip:Show(parent, info, at) TIPS, TIP, AT = TIPS + 1, info, at; UP = true end
function HelpTip:Hide(_, text) if TIP and text == TIP.text then UP = false end end
function Open() PANEL.__scripts.OnShow(PANEL) end
VendorSniperDB.shopSoundTip = nil; Open()""")
c.check(L("TIPS") == 1 and L("AT == ProfiteerSnipeSound") and "plays a sound" in L("TIP.text"), "opening Mat Sniper the first time: a box points at the speaker")
X("Open()")
c.check(L("TIPS") == 2, "not closed yet: it's there again the next time")
X("TIP.onAcknowledgeCallback(); Open()")
c.check(L("TIPS") == 2 and L("VendorSniperDB.shopSoundTip") is True, "closed: never again")
X("VendorSniperDB.shopSoundTip = nil; Open(); Toggle(); Open()")
c.check(L("TIPS") == 3 and L("UP") is False, "clicking the speaker closes it for good too")
X("VendorSniperDB.shopSoundTip = nil; HelpTip = false; Open()")
c.check(L("VendorSniperDB.shopSoundTip") is None, "a client without that help box: the tab opens as always")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
c.done()
