local _, VS = ...

-- Key bindings, set in the game's Options > Keybindings > Profiteer (declared in Bindings.xml). Buy and Skip
-- do what clicking their buttons on Vendor Deals or Gear does, on whichever of the two is open (on other tabs
-- they switch to Vendor Deals; on the Mat Sniper tab they check the list and buy from it); Scan works while
-- the auction house is open. A key press counts as a click for the game's purchase rules, so Buy can buy:
-- like the button, it only reads before the purchase call (see Buy.Click).

BINDING_NAME_VENDORSNIPER_BUY = "Buy the current deal (Mat Sniper: next step)"
BINDING_NAME_VENDORSNIPER_SKIP = "Skip the current deal"
BINDING_NAME_VENDORSNIPER_SCAN = "Scan, or stop the scan"
BINDING_NAME_VENDORSNIPER_PROFITS = "Open or close Profits"

local function Press(key)
  -- on the Crafting tab with a recipe open, Buy does Buy missing's next step (CraftBuy.lua)
  local craftBuy = VS.UI.craftBuyButton
  if key == "buy" and craftBuy and craftBuy:IsVisible() then
    if craftBuy:IsEnabled() then
      craftBuy:GetScript("OnClick")(craftBuy, "LeftButton", false)
    end
    return
  end
  -- on the Mat Sniper tab the keys work its shopping list (Shop.lua): Buy does the next step, Skip stops
  if VS.UI.IsSniperTabShown and VS.UI.IsSniperTabShown() and VendorSniperDB.sniperView == "materials" then
    if key == "buy" then
      VS.Shop.Press()
    else
      VS.Shop.Stop()
    end
    return
  end
  local buttons = VS.UI.dealsButtons
  if VendorSniperDB.sniperView == "gear" then
    buttons = VS.UI.gearButtons
  end
  local button = buttons and buttons[key]
  if not (button and button:IsVisible()) then
    if VS.UI.IsSniperTabShown and VS.UI.IsSniperTabShown() then
      VS.UI.ShowSniperView("deals") -- on the Crafting tab: switch to Vendor Deals; press again to buy
    else
      VS.Print("open Vendor Deals in the Profiteer tab of the auction house to use this key.")
    end
    return
  end
  if button:IsEnabled() then
    button:GetScript("OnClick")(button, "LeftButton", false)
  end
end

-- Runs on the key going down and coming up (runOnUp in Bindings.xml). Down does what a click does; up only
-- matters on the Mat Sniper tab, where it confirms the quote the press asked for (Shop.Release).
function VendorSniper_KeyBuy(keystate)
  if keystate == "up" then
    if VS.UI.IsSniperTabShown and VS.UI.IsSniperTabShown() and VendorSniperDB.sniperView == "materials" then
      VS.Shop.Release()
    end
    return
  end
  Press("buy")
end

function VendorSniper_KeySkip()
  Press("skip")
end

function VendorSniper_KeyScan()
  VS.Scan.Toggle()
end

function VendorSniper_KeyProfits()
  VS.UI.ToggleProfits()
end
