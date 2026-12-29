"""Loads the whole add-on with a stand-in Forever Leveling BiS and checks "Upgrades only" in the Gear tab: the main
spec decides first, then each off spec set up there; an upgrade for an off spec only shows that spec's icon and says
so in its tooltip. Older versions of its API, without spec lines, are asked about the main spec alone."""
from harness import ADDON_NAME, GAME, RECORDING_TOOLTIP, Checker, load, new_lua, toc_files

SETUP = r"""
ASKED = 0
-- what helm N gains each spec: a number, "loading", or nil = can't use it; { later = N } = once high enough
GAINS = {
  [1] = { 5, 9, 9 },         -- better for the main spec (and the off specs)
  [2] = { -3, 7, 8 },        -- worse for the main one, better for both off specs
  [3] = { -3, -1, 6 },       -- better for the second off spec only
  [4] = { -3, -1, 0.5 },     -- better for none (0.5 is below UPGRADE_GAIN)
  [5] = { nil, 4, nil },     -- the main spec can't use it
  [6] = { -3, { later = 6 } },
  [7] = { -3, "loading" },
  [8] = { nil, nil, nil },
}
SPECS = {
  { spec = "fury", label = "Fury", icon = 1 },
  { spec = "protection", label = "|cffc69b6dProtection|r", icon = "Interface\\Icons\\Shield" },
  { spec = "arms", label = "Arms", icon = 123 },
}
ForeverLevelingBiS_API = {
  version = 9, UPGRADE_GAIN = 1,
  OnChanged = function(fn) CHANGED = fn end,
  GetSpecLines = function() if LINES_ERROR then error("no lines") end return SPECS end,
  GetGain = function(link, line, opts)
    ASKED = ASKED + 1
    line = line or 1
    if line > #SPECS then return nil end
    local gain = GAINS[tonumber(link:match("item:(%d+)"))][line]
    if gain == "loading" then return nil, true end
    if type(gain) == "table" then return opts and opts.later and gain.later or nil end
    return gain
  end,
}
C_Item.GetItemInfoInstant = function(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = C_Item.GetItemInfoInstant(item)
  if not GAINS[id] then return nil end
  return "Helm" .. id, "|Hitem:" .. id .. "|h[Helm" .. id .. "]|h", 2, 65, 58, "Armor", "Plate", 1, "INVTYPE_HEAD",
    1, 5000, 4, 4
end)
"""

READY = r"""
rawset(_G, "VendorSniperDB", { gearUpgradesOnly = true, gearIncludeCrafts = false })
Fire("ADDON_LOADED", "%s"); Fire("PLAYER_LOGIN"); RunTimers()
VS.Scan.Current = function()
  local scan = { startedAt = 1, order = {}, items = {} }
  for id = 1, 8 do
    scan.order[id], scan.items[id] = id, { price = 4000, onSale = 1, itemKey = { itemID = id } }
  end
  return scan
end
VS.Gear.LevelRange = function() return 1, 60 end
INITIALIZERS = {}
VS.UI.CreateGearTab(CreateFrame("Frame"))
INIT = INITIALIZERS[#INITIALIZERS]
pcall(VS.Gear.SetWatching, true)
function List()
  VS.Gear.Rebuild()
  local ids = {}
  for _, deal in ipairs(VS.gear) do ids[#ids + 1] = deal.itemID .. (deal.offSpec and ":" .. deal.offSpec.line or "") end
  table.sort(ids)
  return table.concat(ids, " ")
end
function Row(id)
  for _, deal in ipairs(VS.gear) do
    if deal.itemID == id then
      local row = CreateFrame("Button")
      rawset(row, "vsBuilt", false)
      local text = VS.UI.Text
      VS.UI.Text = function() return setmetatable({ SetText = function(t, s) t.said = s end },
        { __index = function() return function() end end }) end
      INIT(row, deal)
      VS.UI.Text = text
      row.__scripts.OnEnter(row)
      return row.name.said
    end
  end
end
function Tip(text) for _, l in ipairs(TT.lines) do if l:find(text, 1, true) then return l end end end
""" % ADDON_NAME


def start(before=""):
    lua = new_lua()
    lua.execute(GAME)
    lua.execute(RECORDING_TOOLTIP)
    lua.execute(SETUP)
    lua.execute(before)
    for path in toc_files():
        load(lua, path)
    lua.execute(READY)
    return lua


c = Checker()
lua = start()
L, X = lua.eval, lua.execute
c.check(L("List()") == "1 2:2 3:3 5:2 6:2",
        f"upgrades for the main spec or an off spec are listed, the first off spec it suits ({L('List()')})")
c.check(L("Row(1)") == "|Hitem:1|h[Helm1]|h", "better for the main spec: no mark")
c.check(L("Tip('Upgrade over what you wear: +5.0 points (Forever Leveling BiS)')") is not None
        and L("Tip('off spec')") is None, "and its tooltip gives the main spec's gain")
c.check(L("Row(2)") == "|TInterface\\Icons\\Shield:14|t |Hitem:2|h[Helm2]|h", "for an off spec: that spec's icon first")
c.check(L("Tip('Upgrade for your off spec |cffc69b6dProtection|r: +7.0 points (Forever Leveling BiS)')") is not None,
        "and the tooltip names the spec, with its gain")
c.check(L("Row(3)").startswith("|T123:14|t "), "an icon given as a file number works too")
L("Row(6)")
c.check(L("Tip('+6.0 points, once you can wear it')") is not None, "an off spec's gain for a level to reach")

counts = "(function() local s = '' for _, o in ipairs(VS.Gear.OffSpecCounts()) do s = s .. o.count .. ' ' end return s end)()"
c.check(L(counts) == "3 1 ", f"the Upgrades only tooltip's count for each off spec ({L(counts)})")

X("GAINS[7][2] = 9")
c.check("7:2" in L("List()"), "one still loading is listed once its answer is there")
X("GAINS[7][2] = 'loading'")
c.check("7:2" in L("List()"), "and stays, with its off spec, while it loads again")

X("table.remove(SPECS, 2) for _, g in pairs(GAINS) do g[2], g[3] = g[3], nil end")
c.check(L("List()") == "1 2:2 3:2", f"an off spec removed: its gear goes, the other one moves up ({L('List()')})")
X("SPECS = { SPECS[1] }")
c.check(L("List()") == "1", "no off specs: the main spec's upgrades only, as before")
c.check(L("#VS.Gear.OffSpecCounts()") == 0, "and the tooltip knows there are none")
X("ASKED = 0; List()")
alone = L("ASKED")
X("VendorSniperDB.gearUpgradesOnly = false")
c.check(L("List()") == "1 2 3 4 5 6 7 8", "Upgrades only off: everything, none marked")
c.check(alone <= 16, f"and no off spec is asked about ({alone} questions for 8 items)")

lua = start("SPECS[2].icon = nil")
c.check(lua.eval("List()") != "" and lua.eval("Row(2)").startswith("|cff808080(off spec)|r "), "no icon: it says (off spec)")
lua = start("ForeverLevelingBiS_API.version = 3")
c.check(lua.eval("List()") == "1", "an older API, without spec lines: the main spec only")
lua = start("LINES_ERROR = true")
c.check(lua.eval("List()") == "1" and lua.eval("#ERRORS") == 0, "an error in its spec lines: the main spec only, no error here")
c.done()
