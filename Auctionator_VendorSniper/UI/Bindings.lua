local _, VS = ...

-- Key bindings, set in the game's Options > Keybindings > Vendor Sniper (declared in Bindings.xml). Buy and Skip
-- do what clicking their buttons on Vendor Deals does, and only while it's open (on the Crafting tab they
-- switch to Vendor Deals); Scan works while the auction house is open. A key press counts as a click for the game's purchase rules, so Buy can buy:
-- like the button, it only reads before the purchase call (see Buy.Click).

BINDING_NAME_VENDORSNIPER_BUY = "Buy the current deal"
BINDING_NAME_VENDORSNIPER_SKIP = "Skip the current deal"
BINDING_NAME_VENDORSNIPER_SCAN = "Scan, or stop the scan"
BINDING_NAME_VENDORSNIPER_PROFITS = "Open or close Profits"

local function Press(key)
  local buttons = VS.UI.dealsButtons
  local button = buttons and buttons[key]
  if not (button and button:IsVisible()) then
    if VS.UI.IsSniperTabShown and VS.UI.IsSniperTabShown() then
      VS.UI.ShowSniperView("deals") -- on the Crafting tab: switch to Vendor Deals; press again to buy
    else
      VS.Print("open Vendor Deals in the Vendor Sniper tab of the auction house to use this key.")
    end
    return
  end
  if button:IsEnabled() then
    button:GetScript("OnClick")(button, "LeftButton", false)
  end
end

function VendorSniper_KeyBuy()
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
