# Profiteer API

For add-on authors: read what Auctionator: Profiteer knows about an item from your own add-on. It covers what
Profiteer works out or records itself. For auction prices, use
[Auctionator](https://www.curseforge.com/wow/addons/auctionator)'s own API (described in its folder, in
`Source/API/v1/README.md`), which is where Profiteer gets them.

`Profiteer.API.v1` is meant to stay stable: functions, results and events may be added, not changed or removed.
Anything else inside Profiteer can change in any release. The API is read only: it can't buy, scan or change a
setting.

## Setup

Make Profiteer load first if it's installed, in your TOC:

```
## OptionalDeps: Auctionator_VendorSniper
```

Then check that it's there:

```lua
local api = Profiteer and Profiteer.API and Profiteer.API.v1
if api then
  local price, character, where = api.GetMerchantPrice(14341) -- Rune Thread
end
```

- `item` is an item ID or an item link. Use a link for gear, so its item level and "of the ..." suffix count.
- Money is in copper, and chances and rates are from 0 to 1.
- What isn't known is `nil`: an unknown item, one the game hasn't loaded yet, or a call before `PLAYER_LOGIN`.
- Tables are made for you, so you can change them freely.

## Functions

### GetMerchantPrice(item)

Returns `price, character, where`: the cheapest price a merchant has charged any of the player's characters for
one, reputation discount included, which character that was (`"Name-Realm"`), and the merchant
(`"Borya, Orgrimmar"`). `character` and `where` are nil when the price is only from Auctionator, and `where` can be
nil for prices recorded by older versions.

### GetCheapestSource(item)

Returns `price, source, character, where`: the cheapest way to get one. `source` is `"auction"` or `"vendor"`;
`character` and `where` are as above, for a vendor.

### GetDisenchantInfo(item)

Returns nil if the item can't be disenchanted, else a table:

| Field | |
|---|---|
| `value` | what one disenchant's materials are worth on average |
| `valueAfterCut` | the same after the auction house's 5% cut |
| `unpriced` | true if a material has no price, so the value is too low |
| `materials` | list of `{ itemID, min, max, chance }` |

### GetDisenchantRisk(item, price, units)

Returns `chance, unpriced`: how likely disenchanting `units` of them (1 if left out), bought at `price` each, is to
lose money after the auction house's cut. If `unpriced` is true, a material without a price counted as worthless,
so the real risk is lower.

### GetSellRate(item)

Returns `rate, sold, ended`: how much of what the player put up for auction sold, on this realm and faction. `sold`
and `ended` (sold or expired) are units. `rate` is nil while too few have ended to call it a rate. Counted from
auction mail when the player opens a mailbox.

### GetCraftInfo(recipeID)

`recipeID` is the recipe's spell ID. Covers the current character's professions, once each one's window has been
opened. Returns nil for an unknown recipe, else a table:

| Field | |
|---|---|
| `recipeID`, `name`, `profession`, `learned` | the recipe |
| `itemID`, `made` | what one craft makes, and how many on average (for cooking, with the Master Chef talent) |
| `cost` | the reagents at their cheapest, without the `unpriced` ones |
| `unpriced` | how many reagents have no price |
| `revenue` | what one craft sells for at its best, after the auction house's cut |
| `soldBy` | how: `"auction"`, `"vendor"` or `"disenchant"` (for a Bind on Pickup item, only when this character can disenchant) |
| `profit` | `revenue - cost`, nil when a price is missing |
| `reagents` | list of `{ itemID, quantity, price, source }` |

A recipe that makes no item, like an enchant, has no `itemID`, `made`, `revenue`, `soldBy` or `profit`.

## Callbacks

```lua
local function Update(event)
  -- read again whatever you show
end
api.RegisterCallback("SALES_CHANGED", Update)
api.UnregisterCallback("SALES_CHANGED", Update)
```

| Event | When |
|---|---|
| `PRICES_CHANGED` | Auctionator has new auction prices |
| `MERCHANT_PRICES_CHANGED` | a merchant's price was recorded or changed |
| `SALES_CHANGED` | auction mail was counted, so sell rates changed |
| `RECIPES_CHANGED` | the character's saved recipes changed |

They can come several times in a row, so wait a moment before doing a lot of work. An unknown event name, or a
callback that isn't a function, is an error.

Missing something? Ask on [Discord](https://discord.gg/N4DDkD7UK9).
