local assertions = 0

local function Equal(actual, expected, label)
  assertions = assertions + 1
  if actual ~= expected then
    error(("%s: expected %s, got %s"):format(label, tostring(expected), tostring(actual)))
  end
end

local timers = {}
local frames = {}
C_Timer = {
  After = function(delay, callback)
    table.insert(timers, { delay = delay, callback = callback })
  end,
}

local function NewFrame(name, parent, objectType)
  local frame = {
    name = name,
    parent = parent,
    objectType = objectType,
    children = {},
    points = {},
    shown = true,
  }
  table.insert(frames, frame)
  if parent and parent.children then
    table.insert(parent.children, frame)
  end
  function frame:RegisterEvent(event) self.event = event end
  function frame:SetScript(script, callback) self[script] = callback end
  function frame:HookScript(script, callback) self[script .. "Hooks"] = callback end
  function frame:GetName() return self.name end
  function frame:GetParent() return self.parent end
  function frame:GetChildren() return unpack(self.children) end
  function frame:GetNumPoints() return #self.points end
  function frame:GetPoint(index) return unpack(self.points[index] or {}) end
  function frame:ClearAllPoints() self.points = {} end
  function frame:SetPoint(...) table.insert(self.points, { ... }) end
  function frame:IsShown() return self.shown end
  function frame:IsVisible() return self.shown end
  function frame:IsForbidden() return false end
  function frame:IsObjectType(kind) return self.objectType == kind end
  function frame:GetTop() return 100 end
  function frame:GetBottom() return 80 end
  function frame:GetLeft() return nil end
  function frame:GetRight() return nil end
  function frame:GetEffectiveScale() return 1 end
  function frame:GetFrameLevel() return 1 end
  function frame:SetFrameLevel() end
  function frame:SetSize() end
  function frame:SetHeight() end
  function frame:SetColorTexture() end
  function frame:SetID(id) self.id = id end
  function frame:SetText(text) self.text = text end
  function frame:SetShown(value) self.shown = value end
  function frame:Hide() self.shown = false end
  function frame:Show() self.shown = true end
  function frame:LockHighlight() end
  function frame:UnlockHighlight() end
  function frame:CreateTexture() return NewFrame(nil, self, "Texture") end
  return frame
end

AuctionHouseFrame = NewFrame("AuctionHouseFrame", nil, "Frame")
function AuctionHouseFrame:SetTitle(title) self.title = title end
function CreateFrame(kind, name, parent)
  return NewFrame(name, parent, kind)
end

local function Panel(parent)
  return NewFrame(nil, parent, "Frame")
end

local VS = {
  UI = {
    AnchorInAuctionHouse = function() end,
    CreateDealsTab = Panel,
    CreateCraftingTab = Panel,
    CreateMaterialsTab = Panel,
    CreateFavorTab = Panel,
    CreateWritsTab = Panel,
    CreateDarkmoonTab = Panel,
    Button = function(parent, label) return NewFrame(label, parent, "Button") end,
  },
  Print = function() end,
  Debug = function() end,
}
VendorSniperDB = { sniperView = "deals" }

local auctionTab = NewFrame("AuctionatorTab", AuctionHouseFrame, "Button")
LibStub = function()
  return {
    CreateTab = function() end,
    GetButton = function() return auctionTab end,
  }
end

local chunk = assert(loadfile("Auctionator_VendorSniper/UI/Tabs.lua"))
chunk("Auctionator_VendorSniper", VS)
local eventFrame
for _, child in ipairs(frames) do
  if child.event == "AUCTION_HOUSE_SHOW" then
    eventFrame = child
    break
  end
end
Equal(eventFrame ~= nil, true, "auction-house show event is registered")

for _ = 1, 20 do
  eventFrame.OnEvent(eventFrame, "AUCTION_HOUSE_SHOW")
end
Equal(#timers, 2, "repeated opens coalesce to one quick and one delayed tab check")
Equal(timers[1].delay, 0, "the first tab check remains immediate")
Equal(timers[2].delay, 1, "the follow-up tab check remains delayed")

local quick = table.remove(timers, 1)
quick.callback()
for _ = 1, 20 do
  eventFrame.OnEvent(eventFrame, "AUCTION_HOUSE_SHOW")
end
Equal(#timers, 2, "a pending delayed check prevents timer accumulation after another open")

while #timers > 0 do
  local timer = table.remove(timers, 1)
  timer.callback()
end
for _ = 1, 20 do
  eventFrame.OnEvent(eventFrame, "AUCTION_HOUSE_SHOW")
end
Equal(#timers, 2, "a fresh open schedules only the bounded pair after prior checks finish")

return assertions
