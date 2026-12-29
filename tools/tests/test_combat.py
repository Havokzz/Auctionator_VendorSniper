"""Profiteer in combat: the whole add-on against harness.py's game with combat.py on top.

Most of Profiteer works at an auction house or a vendor, where a fight can still start, and its tooltips and events
run anywhere. The one secure frame is the Alt+click disenchant button, which can't be touched in combat. Cooldowns,
auras and casts can be hidden from add-ons then.
"""
from combat import COMBAT, EVERYTHING
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

# An enchanter pointing at a green sword in the first bag slot.
WORLD = r"""
CAPTURED = {}
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) CAPTURED[#CAPTURED + 1] = fn end }
SWORD = "|cff1eff00|Hitem:2000::::::::60:::::::|h[Sword]|h|r"
casting, cooling, alt = false, false, false
function IsPlayerSpell(id) return id == 13262 end
function IsAltKeyDown() return alt end
function SpellIsTargeting() return false end
function UnitCastingInfo() if casting then return "Disenchant", "Disenchant", 1, 1, 2, false, "cast-1", false, 13262 end end
function UnitChannelInfo() return nil end
function UnitClassBase() return "WARRIOR" end
C_Spell.GetSpellName = function(id) return id == 13262 and "Disenchant" or "Spell" .. tostring(id) end
C_Spell.GetSpellCooldown = function() return { startTime = cooling and 990 or 0, duration = cooling and 30 or 0 } end
C_UnitAuras = { GetAuraDataByIndex = function(_, i) if i <= 2 then return { name = "Aura" .. i, spellId = i } end end }
C_Item.GetItemInfoInstant = function() return 2000, "Weapon", "Sword", "INVTYPE_WEAPON", 1, 2, 7 end
C_Container.GetContainerItemID = function(bag, slot) if bag == 0 and slot == 1 then return 2000 end end
C_Container.GetContainerItemInfo = function() return { itemID = 2000, stackCount = 1, isLocked = false, hyperlink = SWORD } end
Cover("C_Spell.GetSpellCooldown", "C_UnitAuras.GetAuraDataByIndex", "UnitCastingInfo")
slotFrame = CreateFrame("Button", "TestBagSlot")
slotFrame.GetID = function() return 1 end
slotFrame.GetBagID = function() return 0 end
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
GameTooltip.GetOwner = function() return slotFrame end
GameTooltip.GetItem = function() return "Sword", SWORD end
GameTooltip.NumLines = function() return 0 end
GameTooltip.AddLine = function(_, text) TIP = tostring(text) end
TooltipUtil = { GetDisplayedItem = function() return "Sword", SWORD, 2000 end }

local function H(v) if COMBAT.hidden then return Secret(v) end return v end
PAYLOAD = {
  MODIFIER_STATE_CHANGED = function() return "LALT", 1 end,
  UI_ERROR_MESSAGE = function() return 1, "Out of range." end,
  UNIT_SPELLCAST_SENT = function() return "player", H("Sword"), H("cast-1"), H(13262) end,
  GET_ITEM_INFO_RECEIVED = function() return 2000, true end,
  ITEM_DATA_LOAD_RESULT = function() return 2000, true end,
  ADDON_ACTION_BLOCKED = function() return "Other", "Something()" end,
  ADDON_ACTION_FORBIDDEN = function() return "Other", "Something()" end,
}
for _, e in ipairs({ "START", "STOP", "FAILED", "INTERRUPTED", "SUCCEEDED" }) do
  PAYLOAD["UNIT_SPELLCAST_" .. e] = function() return "player", H("cast-1"), H(13262) end
end
function Hover() for _, fn in ipairs(CAPTURED) do fn(GameTooltip) end end
function Armed() return VendorSniperDisenchantButton:IsShown() end
function Click()
  local s = VendorSniperDisenchantButton.__scripts
  s.PreClick(VendorSniperDisenchantButton, "LeftButton", true)
  s.PostClick(VendorSniperDisenchantButton, "LeftButton", true)
end
function Everything()
  for _, on in ipairs({ false, true }) do
    alt, casting = on, on
    Hover(); EveryEvent(); Tick(1); Click(); Tick(3)
    for _, script in ipairs({ "OnEnter", "OnLeave" }) do
      VendorSniperDisenchantButton.__scripts[script](VendorSniperDisenchantButton)
    end
    EveryEvent()
  end
  alt, casting = false, false
  VS.OpenOptions()
end
"""
SAVED = "{ dealSource = 'both', minItemProfit = 100, autoScan = true }"

c = Checker()


def profiteer(saved=SAVED, combat=None):
    """Loaded and logged in. combat: (hidden, says) for a login during a fight; the lockdown starts after the files."""
    lua = new_lua()
    lua.execute(GAME)
    lua.execute(COMBAT)
    lua.execute(EVERYTHING)
    lua.execute(WORLD)
    if combat:
        lua.execute("COMBAT.hidden, COMBAT.says = {}, {}".format(*(str(v).lower() for v in combat)))
    for path in toc_files():
        load(lua, path)
    lua.execute("VS.Disenchant.GetMaterials = function() return { { 10940, 1 } } end")
    lua.execute(f"rawset(_G, 'VendorSniperDB', {saved})")
    if combat:
        lua.execute("COMBAT.on = true")
    lua.execute(f"""
      Fire("ADDON_LOADED", "Auctionator"); Fire("ADDON_LOADED", "{ADDON_NAME}")
      Fire("PLAYER_LOGIN"); Fire("PLAYER_ENTERING_WORLD", true, false); RunTimers()
    """)
    return lua


def found(lua):
    errors = sorted({str(e).splitlines()[0] for e in lua.globals().ERRORS.values()})
    return errors, sorted(set(lua.globals().COMBAT.blocked.values()))


def clean(lua, label, known=()):
    errors, blocked = found(lua)
    errors = [e for e in errors if e not in known]
    for line in errors + blocked:
        print("   ", line)
    c.check(not errors, f"{label}: no errors")
    c.check(not blocked, f"{label}: nothing the game blocks")


def passes(lua, what, code):
    """One Lua check; its error is shown when it fails."""
    try:
        lua.execute(code)
        c.check(True, what)
    except Exception as error:  # noqa: BLE001 - a failed assert or an error in the add-on
        print("   ", str(error).splitlines()[0])
        c.check(False, what)


# what the permissive stand-in itself trips over, fight or no fight
calm = profiteer()
calm.execute("Everything()")
KNOWN = found(calm)[0]
clean(calm, "out of combat")

for label, mode in (("values hidden", (True, True)), ("hidden without the game saying so", (True, False)),
                    ("nothing hidden", (False, True))):
    lua = profiteer()
    lua.execute("Everything(); EnterCombat({}, {}); Everything(); LeaveCombat(); Everything()".format(
        *(str(v).lower() for v in mode)))
    clean(lua, f"everything in combat, {label}", KNOWN)

    lua = profiteer("nil", mode)
    lua.execute("Everything(); LeaveCombat(); Tick(1)")
    clean(lua, f"logging in during a fight, {label}", KNOWN)
    c.check(lua.eval("not Dump(VendorSniperDB):find('HIDDEN')"), f"logging in during a fight, {label}: "
            "nothing hidden is saved")

lua = profiteer()
passes(lua, "Alt over a green sword puts the disenchant button there", "alt = true; Hover(); assert(Armed())")
passes(lua, "it goes as the fight starts", "EnterCombat(false); assert(not Armed(), 'left over the bag slot')")
passes(lua, "it stays away in combat, and the tooltip says why",
       "TIP = nil; Hover(); Fire('MODIFIER_STATE_CHANGED', 'LALT', 1); assert(not Armed(), 'shown in combat')"
       "assert(tostring(TIP):find('not in combat'), 'tooltip: ' .. tostring(TIP))")
passes(lua, "it's back after the fight", "LeaveCombat(); Hover(); assert(Armed())")
passes(lua, "a click does nothing while Disenchant is cooling down",
       "cooling = true; Click(); assert(VendorSniperDisenchantButton:GetAttribute('*type1') ~= 'spell')")
clean(lua, "the disenchant button", KNOWN)

lua = profiteer()
lua.execute("Everything(); saved = Dump(VendorSniperDB); EnterCombat(true, false); Fire('PLAYER_LOGOUT')")
c.check(lua.eval("Dump(VendorSniperDB) == saved"), "logging out in combat leaves the saved data alone")
clean(lua, "logging out in combat", KNOWN)
c.done()
