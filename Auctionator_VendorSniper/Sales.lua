local _, VS = ...

-- Your own sell rate: how much of what you put up for auction sold, read from the auction house's mail.
-- Every auction ends in a mail: "Auction successful: Name (5)" when it sold, "Auction expired: Name (5)"
-- with the items back when nobody bought them, "Auction cancelled: Name" when you took it down. They're
-- read at the mailbox (MAIL_INBOX_UPDATE), from the mail list only (no mail is opened), and each is
-- counted once, in units, by item name:
--   VendorSniperDB.sales[market][itemName] = { s = units sold, e = units expired, c = units cancelled,
--                                              t = when the last one was counted }
-- market is the realm and faction, as Auctionator keeps its prices. Cancelled units count neither way:
-- auctions are mostly cancelled to post them again cheaper.
--
-- A mail is told apart from the ones already counted by its subject and when it runs out (now + the days it
-- has left, which stays the same each time it's read):
--   VendorSniperDB.salesSeen[market][subject] = { expiry, ... }
-- Several identical mails each match one remembered expiry, so two equal sales in a row both count. (Its gold
-- isn't part of it: a sold mail reads 0 gold once the gold is taken, and was counted a second time. Mails
-- remembered that way, before Dec 2026, are merged once at login; see MergeSeen.)

VS.Sales = {}
local Sales = VS.Sales

local SAME_MAIL_SECONDS = 60 -- expiries this close belong to the same mail (it's worked out from a fraction)
local MIN_UNITS = 3          -- fewer ended units than this: too few to call it a rate

local KINDS = {
  { key = "s", template = AUCTION_SOLD_MAIL_SUBJECT },
  { key = "e", template = AUCTION_EXPIRED_MAIL_SUBJECT },
  { key = "c", template = AUCTION_REMOVED_MAIL_SUBJECT },
}

local function Market()
  return ("%s %s"):format(GetRealmName() or "?", UnitFactionGroup("player") or "?")
end

local function Store(name, create)
  local root = VendorSniperDB[name]
  if not root and create then
    root = {}
    VendorSniperDB[name] = root
  end
  local market = root and root[Market()]
  if not market and create then
    market = {}
    root[Market()] = market
  end
  return market
end

-- The text a subject template has before and after its "%s" (plain text, never a pattern).
local function Split(template)
  if type(template) ~= "string" then
    return nil
  end
  local at = template:find("%s", 1, true)
  if not at then
    return nil
  end
  return template:sub(1, at - 1), template:sub(at + 2)
end

for _, kind in ipairs(KINDS) do
  kind.before, kind.after = Split(kind.template)
end

-- An auction mail's subject: kind key ("s", "e" or "c"), item name, units; or nil for any other mail.
local function ReadSubject(subject)
  for _, kind in ipairs(KINDS) do
    local before, after = kind.before, kind.after
    if before and #subject > #before + #after and subject:sub(1, #before) == before
      and (after == "" or subject:sub(-#after) == after) then
      local item = subject:sub(#before + 1, #subject - #after)
      local name, count = item:match("^(.-) %((%d+)%)$")
      return kind.key, name or item, tonumber(count) or 1
    end
  end
end

-- True if the mail (key, expiry) is one already counted; remembers it otherwise. `matched` holds the
-- remembered expiries already paired with a mail in this pass of the inbox.
local function AlreadyCounted(seen, key, expiry, matched)
  local list = seen[key]
  if not list then
    list = {}
    seen[key] = list
  end
  matched[list] = matched[list] or {}
  for i, remembered in ipairs(list) do
    if not matched[list][i] and math.abs(remembered - expiry) <= SAME_MAIL_SECONDS then
      matched[list][i] = true
      return true
    end
  end
  list[#list + 1] = expiry
  matched[list][#list] = true
  return false
end

local function ForgetExpired(seen)
  local now = time()
  for key, list in pairs(seen) do
    for i = #list, 1, -1 do
      if list[i] < now then
        table.remove(list, i)
      end
    end
    if #list == 0 then
      seen[key] = nil
    end
  end
end

local function ReadInbox()
  local count = GetInboxNumItems and GetInboxNumItems() or 0
  if count == 0 then
    return
  end
  local sales, seen = Store("sales", true), Store("salesSeen", true)
  local matched, now, counted = {}, time(), 0
  for index = 1, count do
    local _, _, _, subject, _, _, daysLeft, _, _, _, _, canReply = GetInboxHeaderInfo(index)
    local kind, name, units
    if type(subject) == "string" and not canReply and daysLeft then
      kind, name, units = ReadSubject(subject)
    end
    if kind then
      local expiry = now + daysLeft * 86400
      if not AlreadyCounted(seen, subject, expiry, matched) then
        local entry = sales[name] or { s = 0, e = 0, c = 0 }
        entry[kind] = entry[kind] + units
        entry.t = now
        sales[name] = entry
        counted = counted + 1
        VS.Debug("sell rate: %s, %d %s", name, units, kind == "s" and "sold" or kind == "e" and "expired"
          or "cancelled")
      end
    end
  end
  ForgetExpired(seen)
  if counted > 0 then
    VS.Fire("SALES_CHANGED")
  end
end

-- What you sold of an item, by its name (or link): units sold, units expired, units cancelled; nil if
-- none of its auctions have ended yet.
function Sales.Counts(item)
  local name = item
  if type(item) == "string" and item:find("|H", 1, true) then
    name = C_Item.GetItemInfo(item)
  elseif type(item) == "number" then
    name = C_Item.GetItemInfo(item)
  end
  local sales = name and VendorSniperDB and Store("sales", false)
  local entry = sales and sales[name]
  if not entry then
    return nil
  end
  return entry.s, entry.e, entry.c
end

-- The share of the units you put up that sold (0-1), units sold and units that ended (sold or expired);
-- the rate is nil while fewer than MIN_UNITS have ended. Nothing at all: nil.
function Sales.Rate(item)
  local sold, expired = Sales.Counts(item)
  if not sold then
    return nil
  end
  local ended = sold + expired
  return ended >= MIN_UNITS and sold / ended or nil, sold, ended
end

-- The sell rate as shown in item tooltips and the Professions window: "64% (16 of 25 sold)", the rate
-- coloured (green from 60%, yellow from 30%, red below), or "2 of 3 sold" while too few have ended to call it a
-- rate. nil when nothing of it has sold or expired yet.
function Sales.RateText(item)
  local rate, sold, ended = Sales.Rate(item)
  if not sold or ended == 0 then -- nothing yet, or only cancelled
    return nil
  end
  if not rate then
    return ("%d of %d sold"):format(sold, ended)
  end
  local color = rate >= 0.6 and GREEN_FONT_COLOR or rate >= 0.3 and YELLOW_FONT_COLOR or RED_FONT_COLOR
  return color:WrapTextInColorCode(("%d%%"):format(rate * 100 + 0.5)) .. (" (%d of %d sold)"):format(sold, ended)
end

-- Once, for mails remembered with their gold ("subject|money"): one list per subject. A sold mail remembered
-- both with its gold and with 0 gold at the same expiry (within SAME_MAIL_SECONDS) is the same mail counted
-- twice: its units come off the item's sold count. Two mails under the same key are two mails, as before.
local function MergeSeen()
  if VendorSniperDB.salesSeenMerged then
    return
  end
  local soldBefore = KINDS[1].before
  for market, seen in pairs(VendorSniperDB.salesSeen or {}) do
    local bySubject = {}
    for key, list in pairs(seen) do
      local subject, money = key:match("^(.*)|(%d+)$")
      if subject then
        local group = bySubject[subject] or { gold = {}, zero = {} }
        bySubject[subject] = group
        for _, expiry in ipairs(list) do
          table.insert(tonumber(money) > 0 and group.gold or group.zero, expiry)
        end
        seen[key] = nil
      end
    end
    local sales = VendorSniperDB.sales and VendorSniperDB.sales[market]
    for subject, group in pairs(bySubject) do
      local merged, used = {}, {}
      for _, expiry in ipairs(group.gold) do
        merged[#merged + 1] = expiry
      end
      local kind, name, units = ReadSubject(subject)
      for _, expiry in ipairs(group.zero) do
        local twin
        if kind == "s" and soldBefore then
          for i, other in ipairs(group.gold) do
            if not used[i] and math.abs(other - expiry) <= SAME_MAIL_SECONDS then
              twin = i
              break
            end
          end
        end
        if twin then
          used[twin] = true -- the same sale counted twice
          local entry = sales and sales[name]
          if entry then
            entry.s = math.max(0, entry.s - units)
          end
        else
          merged[#merged + 1] = expiry
        end
      end
      seen[subject] = merged
    end
  end
  VendorSniperDB.salesSeenMerged = true
end
Sales.MergeSeen = MergeSeen -- for the offline test

local events = CreateFrame("Frame")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    if VendorSniperDB then
      local ok, err = pcall(MergeSeen)
      if not ok then
        VS.Debug("sell rate: merging the remembered mails failed: %s", tostring(err))
      end
    end
    return
  end
  if VendorSniperDB then
    local ok, err = pcall(ReadInbox)
    if not ok then
      VS.Debug("sell rate: reading the mail failed: %s", tostring(err))
    end
  end
end)
