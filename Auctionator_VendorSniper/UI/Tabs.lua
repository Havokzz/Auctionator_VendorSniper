local _, VS = ...

-- Adds our tab to the auction house window: one Vendor Sniper tab, with Vendor Deals and Crafting as tabs
-- inside it. LibAHTab (shipped with Auctionator) adds tabs without tainting the auction house; if it's
-- missing, a toggle button is used instead.

local UI = VS.UI
local created = false
local ourTabs = {} -- our auction house tab button; any LibAHTab tab added after it follows it

-- Some add-ons place their own auction house tab by hand, right after Auctionator's tabs, which is where
-- LibAHTab puts ours. These find a shown button, other than ours, sitting on top of one of our tabs.
local MIN_OVERLAP_X = 20 -- pixels; tabs that only touch, or overlap at the edges by design, don't count

-- left, right, top, bottom in screen pixels, so frames with a different scale compare correctly
local function ScreenRect(region)
  local left, right, top, bottom = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
  if not (left and right and top and bottom) then
    return nil
  end
  local scale = region:GetEffectiveScale()
  return left * scale, right * scale, top * scale, bottom * scale
end

-- True when `frame` covers `tab`: across more than a few pixels, and most of the tab's height, so a
-- button near the bottom edge of the auction house window that just touches the tab row isn't a tab.
local function Covers(frame, tab)
  local left, right, top, bottom = ScreenRect(frame)
  local tabLeft, tabRight, tabTop, tabBottom = ScreenRect(tab)
  if not (left and tabLeft) then
    return false
  end
  return math.min(right, tabRight) - math.max(left, tabLeft) > MIN_OVERLAP_X
    and math.min(top, tabTop) - math.max(bottom, tabBottom) > (tabTop - tabBottom) / 2
end

-- True when `region` is inside `target` or positioned from it (directly or through other frames).
-- Our tab can't be placed after such a frame: the game refuses circular anchors.
local function DependsOn(region, target, seen)
  if region == target then
    return true
  end
  seen = seen or {}
  if not region or seen[region] then
    return false
  end
  seen[region] = true
  if region.GetParent and DependsOn(region:GetParent(), target, seen) then
    return true
  end
  for i = 1, region.GetNumPoints and region:GetNumPoints() or 0 do
    local _, relativeTo = region:GetPoint(i)
    if relativeTo and DependsOn(relativeTo, target, seen) then
      return true
    end
  end
  return false
end

local function IsOurs(frame)
  for _, tab in ipairs(ourTabs) do
    if frame == tab then
      return true
    end
  end
  return false
end

-- The rightmost shown button covering one of our tabs, searching `depth` levels of `parent`'s children.
local function FindCovering(parent, depth, found)
  for _, child in ipairs({ parent:GetChildren() }) do
    local forbidden = child.IsForbidden and child:IsForbidden()
    if not forbidden and not IsOurs(child) and child:IsShown() then
      if child:IsObjectType("Button") then
        local covers = false
        for _, tab in ipairs(ourTabs) do
          covers = covers or Covers(child, tab)
        end
        if covers and not DependsOn(child, ourTabs[1])
          and (not found or select(2, ScreenRect(child)) > select(2, ScreenRect(found))) then
          found = child
        end
      end
      if depth > 1 then
        found = FindCovering(child, depth - 1, found)
      end
    end
  end
  return found
end

-- Moves our tabs to the right of any tab sitting on top of them, at the same height as before. Only our
-- first tab is moved; tabs LibAHTab placed after ours (often Auctionator's) follow it, and the other
-- add-on's tab stays where it is.
local function AvoidOtherTabs()
  local first = ourTabs[1]
  if not (first and AuctionHouseFrame and AuctionHouseFrame:IsShown() and first:GetTop()) then
    return
  end
  for _ = 1, 5 do -- after moving, another tab may be in the way
    local other = FindCovering(AuctionHouseFrame, 3)
    if not other then
      return
    end
    local points = {}
    for i = 1, first:GetNumPoints() do
      points[i] = { first:GetPoint(i) }
    end
    local _, _, otherTop = ScreenRect(other)
    local _, _, firstTop = ScreenRect(first)
    local yOffset = (firstTop - otherTop) / first:GetEffectiveScale()
    first:ClearAllPoints()
    local ok = pcall(first.SetPoint, first, "TOPLEFT", other, "TOPRIGHT", 3, yOffset)
    if not ok then -- put it back where it was rather than leave it without a position
      first:ClearAllPoints()
      for _, point in ipairs(points) do
        first:SetPoint(unpack(point))
      end
      VS.Debug("tabs: couldn't move our tabs past %s", other:GetName() or "another tab")
      return
    end
    VS.Debug("tabs: %s covered our tabs, moved them after it", other:GetName() or "another tab")
  end
end

-- Other add-ons may add their tab when the auction house opens too, after us.
local function CheckTabs()
  local ok, err = pcall(AvoidOtherTabs)
  if not ok then
    VS.Debug("tabs: couldn't check for other tabs: %s", tostring(err))
  end
end

local function CheckTabsSoon()
  C_Timer.After(0, CheckTabs)
  C_Timer.After(1, CheckTabs)
end

-- The Vendor Sniper tab -------------------------------------------------------------------------------
-- One auction house tab, so we take one place on the auction house's tab bar. Inside it, a row of tabs
-- along the top switches between the Vendor Deals and Crafting panels; the panel shown last is shown
-- again next time (VendorSniperDB.sniperView).

local INNER_TABS_HEIGHT = 30 -- the row of inner tabs; the panels start below it
local INSET_OVERLAP = 3      -- the inner tabs reach this far over the inset's top border, so they join it
local PANEL_PADDING = { left = 6, right = 4, bottom = 4 } -- keeps the panels inside the inset's border
local VIEWS = {
  { key = "deals", label = "Vendor Deals", title = "Profiteer: Vendor Deals" },
  { key = "gear", label = "Gear", title = "Profiteer: Leveling Gear" },
  { key = "crafting", label = "Crafting", title = "Profiteer: Crafting Profits" },
  { key = "materials", label = "Mat Sniper", title = "Profiteer: Mat Sniper" },
  { key = "supply", label = "Writs & Favor", title = "Profiteer: Writs & Favor" },
  { key = "darkmoon", label = "Darkmoon", title = "Profiteer: Darkmoon Faire Tickets" },
}

-- Views that live inside a tab (UI.CreateViewHost): their tab, and the setting that remembers which view it
-- shows. Saved tabs from before they moved (VendorSniperDB.sniperView = "writs") open that view.
local SUBVIEWS = {
  favor = { "supply", "supplyView" },
  writs = { "supply", "supplyView" },
}

local container -- the frame the auction house tab shows; holds the inner tabs and both panels
local extraPanels = {} -- key -> function(parent, VS) returning a panel, from Profiteer_AddTab

-- For companion add-ons (the author's own tools): adds an inner tab. view = { key, label, title, after = the key of
-- the tab to put it next to (optional; else it goes last) }; create(parent, VS) builds and returns its panel, hidden,
-- the first time the auction house opens. Must be called before that, e.g. when the companion add-on loads (it
-- should depend on this add-on).
function Profiteer_AddTab(view, create)
  if container or type(view) ~= "table" or type(create) ~= "function" or extraPanels[view.key] then
    return false
  end
  local place = #VIEWS + 1
  for i, other in ipairs(VIEWS) do
    if view.after and other.key == view.after then
      place = i + 1
    end
  end
  table.insert(VIEWS, place, { key = view.key, label = view.label,
    title = view.title or ("Profiteer: " .. view.label) })
  extraPanels[view.key] = create
  return true
end

local function ViewIndex(key)
  for i, view in ipairs(VIEWS) do
    if view.key == key then
      return i
    end
  end
  return 1
end

-- Shows one panel ("deals" or "crafting") and selects its inner tab.
function UI.ShowSniperView(key)
  if not container then
    return
  end
  local inside = SUBVIEWS[key]
  if inside then
    VendorSniperDB[inside[2]] = key
    key = inside[1]
  end
  local index = ViewIndex(key)
  VendorSniperDB.sniperView = VIEWS[index].key
  if container.blizzardTabs then
    PanelTemplates_SetTab(container, index)
  else
    for i, tab in ipairs(container.Tabs) do
      if i == index then
        tab:LockHighlight()
      else
        tab:UnlockHighlight()
      end
    end
  end
  for i, view in ipairs(VIEWS) do
    container.panels[view.key]:SetShown(i == index)
  end
  if container:IsShown() and AuctionHouseFrame.SetTitle then
    AuctionHouseFrame:SetTitle(VIEWS[index].title)
    if VIEWS[index].key == "supply" then
      container.panels.supply.RefreshTitle() -- the name of the view inside it
    end
  end
end

-- True while the Vendor Sniper tab is open in the auction house.
function UI.IsSniperTabShown()
  return container ~= nil and container:IsVisible()
end

-- An inner tab: Blizzard's top tab when the game has it (true as the second value), else a plain button.
local function CreateInnerTab(index, view)
  local name = container:GetName() .. "Tab" .. index -- the name Blizzard's tab functions look for
  local ok, tab = pcall(CreateFrame, "Button", name, container, "PanelTopTabButtonTemplate")
  local blizzard = ok and tab and PanelTemplates_TabResize and PanelTemplates_SetTab and PanelTemplates_SetNumTabs
  if blizzard then
    tab:SetText(view.label)
    local function Resize()
      PanelTemplates_TabResize(tab, 20, nil, 70)
    end
    Resize()
    tab:HookScript("OnShow", Resize) -- the text's width is only right once it's shown
  else
    tab = UI.Button(container, view.label, 110, 22)
  end
  tab:SetID(index)
  tab:SetScript("OnClick", function()
    UI.ShowSniperView(view.key)
    if PlaySound and SOUNDKIT then
      PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
    end
  end)
  return tab, blizzard and true or false
end

local function CreateContainer()
  container = CreateFrame("Frame", "VendorSniperTab", AuctionHouseFrame)
  UI.AnchorInAuctionHouse(container)
  -- a bordered inset behind the panels, which the inner tabs stand on, as in Blizzard's own windows
  local ok, inset = pcall(CreateFrame, "Frame", nil, container, "InsetFrameTemplate")
  if ok and inset then
    inset:SetFrameLevel(container:GetFrameLevel()) -- under the panels and the tabs
    inset:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -INNER_TABS_HEIGHT + INSET_OVERLAP)
    inset:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT")
  else
    local line = container:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -INNER_TABS_HEIGHT)
    line:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, -INNER_TABS_HEIGHT)
  end
  container.panels = {
    deals = UI.CreateDealsTab(container),
    gear = UI.CreateGearTab(container),
    crafting = UI.CreateCraftingTab(container),
    materials = UI.CreateMaterialsTab(container),
    supply = UI.CreateViewHost(container, "ProfiteerSupplyHost", {
      { key = "writs", label = "Writs", width = 56, title = "Profiteer: Craftsman's Writs",
        create = UI.CreateWritsTab },
      { key = "favor", label = "Merchant's Favor", width = 112, title = "Profiteer: Merchant's Favor",
        create = UI.CreateFavorTab },
    }, "supplyView"),
    darkmoon = UI.CreateDarkmoonTab(container),
  }
  for key, create in pairs(extraPanels) do
    local ok, panel = pcall(create, container, VS)
    if ok and panel then
      container.panels[key] = panel
    else
      VS.Print("an add-on's tab couldn't be made: %s", tostring(panel))
      for i = #VIEWS, 1, -1 do
        if VIEWS[i].key == key then
          table.remove(VIEWS, i)
        end
      end
    end
  end
  for _, panel in pairs(container.panels) do
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", container, "TOPLEFT", PANEL_PADDING.left, -INNER_TABS_HEIGHT)
    panel:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -PANEL_PADDING.right, PANEL_PADDING.bottom)
  end
  container:Hide() -- hidden until its auction house tab is clicked (and so the window title stays as it is)
  container.Tabs = {}
  container.blizzardTabs = true
  local previous
  for i, view in ipairs(VIEWS) do
    local tab, blizzard = CreateInnerTab(i, view)
    container.blizzardTabs = container.blizzardTabs and blizzard
    if previous then
      tab:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", 2, 0)
    else
      -- right of the character portrait in the auction house's top-left corner
      tab:SetPoint("BOTTOMLEFT", container, "TOPLEFT", 58, -INNER_TABS_HEIGHT)
    end
    container.Tabs[i] = tab
    previous = tab
  end
  if container.blizzardTabs then
    PanelTemplates_SetNumTabs(container, #VIEWS)
  end
  -- the auction house tab sets the window title when it's clicked; this shows the inner tab's instead
  container:SetScript("OnShow", function()
    UI.ShowSniperView(VendorSniperDB.sniperView)
  end)
  UI.ShowSniperView(VendorSniperDB.sniperView)
  return container
end

local function CreateFallbackToggle()
  UI.Background(container, 0.05, 0.05, 0.05, 0.97)
  container:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 20)
  local toggle = UI.Button(AuctionHouseFrame, "Profiteer", 110, 22)
  toggle:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -30, -2)
  toggle:SetScript("OnClick", function()
    container:SetShown(not container:IsShown())
  end)
  VS.Print("LibAHTab wasn't found, so Profiteer opens from a button at the top of the auction house instead of a"
    .. " tab.")
end

local function CreateTabs()
  if created or not AuctionHouseFrame then
    return
  end
  created = true
  CreateContainer()

  local LibAHTab = LibStub and LibStub("LibAHTab-1-0", true)
  if LibAHTab then
    -- the ID stays "VendorSniper" (GetButton and the overlap check use it); only the shown name changed
    LibAHTab:CreateTab("VendorSniper", container, "Profiteer", "Profiteer")
    if LibAHTab.GetButton then
      ourTabs = { LibAHTab:GetButton("VendorSniper") }
    end
  else
    CreateFallbackToggle()
  end
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:SetScript("OnEvent", function()
  local ok, err = pcall(CreateTabs)
  if not ok then
    VS.Print("couldn't add the auction house tabs: %s", tostring(err))
  end
  CheckTabsSoon()
end)
