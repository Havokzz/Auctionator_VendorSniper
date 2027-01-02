# Changelog

## Unreleased

- Crafting profit: cooking counts the extra food from your Master Chef talent.
- Fixed: some recipe items showed no crafting profit, like Elixir of Superior Defense and the transmutes.

## 2.18.0

- Vendor Deals: disenchant deals show while the scan runs (a ~ marks an estimate), and no longer vanish in a rescan.
- Crafting tab: enchants are listed too, at the bottom, so you can buy their materials. Open the Enchanting window once.
- Crafting tab: item names have more room.
- Crafting tab: Check prices replaces Search under an opened craft. It updates its prices without leaving the tab.
- Mat Sniper: a sound plays when it finds something under your price. The speaker button on the tab turns it on or off.
- Buying any amount at a merchant rounds up for items sold in bundles: type 88 and you get 90, not 85.
- Fixed: Buy missing could say it was done when nothing was bought. It now says what it didn't buy and why.
- Fixed: Buy missing skipped materials as too expensive when its price for them was out of date. It now looks it up first.
- Fixed: the text in the "Buy several stacks" window at merchants ran under its buttons.

Thanks to Kimblee_NA for the sound idea!

## 2.17.0

Happy New Year! Thank you all for your ideas and bug reports in 2026.

- Merchant's Favor and Writs now share one tab, Writs & Favor, with a switch at the top.
- Profession window: under a recipe, the best way to sell is green for a profit and red for a loss.
- Crafting tab: a search box finds a craft by its name or its recipe's name.
- Crafting tab: a recipe on cooldown (Mooncloth, transmutes) shows a clock and how long until it's ready.

## 2.16.0

- Gear tab: Upgrades only also lists upgrades for your off specs in Forever Leveling BiS, marked with the spec's icon.
- "Of the ..." gear shows its stats right away in the Gear and Vendor Deals tooltips, without selecting it first.
- Vendor Deals: item names have more than twice the room. Prices from 10g up leave out the copper.
- Fixed: Upgrades only could miss "of the ..." gear, because its suffix stats weren't counted.
- Fixed: the profession window's profits no longer cover TrainerSpells' text. They now sit beside it.
- Fixed: recipe names in the profession window could stay cut short after a price change or with profits turned off.

Thanks to pendan for the off spec idea, and to kprovine for finding the two profession window bugs!

## 2.15.2

- Fixed: Mat Sniper's silver and copper boxes could cut off a digit of your max price with a wider font.

## 2.15.1

- Fixed: crafts are valued by disenchanting on every character again. Only Bind on Pickup crafts need Enchanting.

## 2.15.0

- Crafting: disenchanting only counts towards a craft's profit when your character has Enchanting.
- Crafting tab: AH, vendor and DE (disenchant) in the Sells for column each have their own colour.
- Profession window: click a recipe to compare what the auction house, a vendor and disenchanting pay for it.
- Profession window: a profit's colour shows the best way to sell: green AH, blue vendor, purple DE. Losses stay red.

Thanks to mootank for the idea!

## 2.14.1

- Last scan times are shorter: only hours after 1 hour, only days after 1 day.
- Fixed: the Darkmoon tab said "ago" twice.
- Fixed: Vendor Deals tooltips left out the bonus stats on "of the ..." gear. Select an item to load them.
- Bag icons: the + and - on essences show from a 1% gain instead of 5%.

Thanks to waywatcher and mootank for the reports!

## 2.14.0

- Bag icons: a green + on lesser essences worth combining, an orange - on greater ones worth splitting.
- Crafting tab: the Prof. column shows each recipe's skill-up colour. Open each profession window once to see it.
- Crafting tab: click a column header to sort, or tick By profession to group the list.
- Crafting tab: crafts that sell best disenchanted show the chance of a loss in their tooltip.
- Disenchant tooltip: white instead of red when selling the item gains less than the deposit you'd lose if it doesn't sell.
- Fixed: bag icons showed the vendor coin on gear worth a little more disenchanted; it now gets the disenchant icon.
- Fixed: the Disenchant tooltip compared soulbound gear with its auction price; now only with its vendor price.
- Fixed: the Gear tab's Usable only listed mail and plate long before level 40.
- Fixed: Mat Sniper waited 4 seconds when the auction house dropped a search; it now searches again right away.

Thanks to mootank, ElloEllo, pendan and GreenBaguette for the ideas and reports!

## 2.13.0

- Disenchant tooltip: every line is now green or red, by whether that result beats selling the item (orange: depends on the amount).
- Fixed: Vendor Deals scans could miss deals, which only showed up after changing a setting such as Min profit.
- Fixed: the Gear tab could be missing gear for a while after a scan.

## 2.12.1

- Fixed: the Writs tab showed and searched its items by their English names in other languages (thanks Manikoul).
- Fixed: the Writs tab never found the items for the Gyromatic Micro-Adjuster and Potion of Demonslaying orders.

## 2.12.0

- For add-on authors: an API to read Profiteer's merchant prices, sell rates, disenchant values and crafting costs.

## 2.11.0

- Mat Sniper: profiles, saved lists to switch between (Profile dropdown or /vsnipe profile); your list becomes Default.
- Merchant's Favor tab: the Favor a crate gives is colour-coded, with its icon; its tooltip leads with it.

## 2.10.0

- Profits window: items shown as "item 12345" now load their names when you open it.
- Tooltips: the disenchant value is green when disenchanting pays more than selling the item, red when less (option).
- Gear tab: "of the ..." gear shows its own stats; ones not loaded yet load when you select them.

## 2.9.1

- Fixed: the Crafting tab kept professions your character had dropped; they're now forgotten at login, and `/vsnipe forgetprofessions` clears them by hand.

## 2.9.0

- Professions window: your sell rate under a recipe's reagents (with To Craft and Profit if Auctionator's are off).
- Prices you see in Auctionator's Selling tab, or set by posting, now update Profiteer's tabs straight away.

## 2.8.3

- Fixed: with Deals on Disenchant only, scans hit a Lua error on items that can't be disenchanted (thanks n00broob).

## 2.8.2

- Tooltips: the merchant price says which merchant charges it, and where.
- Fixed: merchant prices your characters saw were forgotten at every login, so tooltips and crafting costs fell back to the undiscounted price.

## 2.8.1

- Fixed: a Lua error at login from the Deals dropdown in Options (thanks Jassade).

## 2.8.0

- Vendor Deals: a Deals dropdown (also in Options) replaces the Include disenchant value checkbox: Vendor only, Disenchant only or Both. Disenchant only lists gear at its disenchant value even when a vendor pays more; deals over Max risk are dropped. /vsnipe deals sets it.
- Vendor Deals: Min profit and Max risk are underlined, and their edit boxes have short labels so nothing is covered when you click them.
- Vendor Deals: Auto-scan, beside Skip: scans again on its own every 60 seconds while the tab is open (change it in Options). Buying still takes your click.
- Vendor Deals: a new scan updates the list instead of emptying it; deals that are gone drop out when it ends.
- Vendor Deals: an Options button at the top right.
- Mat Sniper: point at Last check to see the lowest price seen since you started sniping.
- Options: shorter descriptions, so they no longer run into each other.
- Fixed: your sell rate counted each sold auction twice, so it showed too high; past counts are corrected at login.

## 2.7.2

- Fixed: Mat Sniper split a recipe's or gear's price over identical auctions (14g 98s for 3 showed as 4g 99s 33c), so Last check was wrong and it could buy above your max; bid-only auctions no longer show as 0c.
- Fixed: Dreambough Wand and other wands made by enchanters counted as disenchant deals, though they can't be disenchanted.
- Fixed: blues up to item level 20 disenchant into 2-3 dust or essence, not 1-2, so their disenchant value was too low.
- Green gear from item level 26 to 45 gives a shard slightly more often (6.5%).
- Crafting tab: after Buy missing finishes, Crafts goes back to 0, so extra clicks can't start another round of buying.

## 2.7.1

- Fixed: Mat Sniper's Last check cut off the cheapest price when nothing was under yours.

## 2.7.0

- Crafting tab: click a recipe to see its materials, how many you have and what's missing for as many crafts as you like, and buy them, one click per purchase and never more than 20% over Auctionator's price.
- Darkmoon tab: shows whether the Faire is up, where, and how long is left, or when and where the next one opens.
- Fixed: Mat Sniper stopped at your own listings and missed other sellers' units after them, up to your max price.
- Fixed: some Crafting tab item names showed white until the list was rebuilt.

## 2.6.1

- Mat Sniper: Min units replaces Grab single units. Only buy once at least this many units are under your price, so a lone cheap lure doesn't trigger a buy (ignored when fewer are left to buy).
- Bag icons now show in Baganator (top right corner, movable in Baganator's icon settings).

## 2.6.0

- New: Gear tab. Leveling gear on the auction house for about what a vendor pays for it, so wearing it for a few levels costs little or nothing. Filter by required level, set how much above vendor price you'll pay, and sort by level, item level or price. The Buy button and key buy from it, and gear bought there is never auto-sold.
- Gear tab: Upgrades only shows just gear better than what you wear. Install Forever Leveling BiS and pick your spec with /bis for upgrades scored for your spec; without it, Polestar or item level decides.
- Gear tab: each "of the ..." version is listed on its own with its stats, and the Suffix filter shows only the ones you want (e.g. of the Eagle).
- Gear tab: gear you or your alts can craft for about vendor price is listed too, marked (c). Click it to search the materials.
- Gear tab: gear your class can learn to use (a weapon skill, mail or plate at 40) shows with where to learn it.

## 2.5.2

- Fixed: when several cheap auctions of an item had already been bought, Vendor Deals kept trying them one by one ("no longer for sale"). It now checks the item again and only offers what's still listed.

## 2.5.1

- Craftsman's Writs: click the Zone header to group orders by zone, so you can buy everything for one zone in one go.
- Craftsman's Writs: the tooltip shows what you pay in red and what you get back in green.
- Mat Sniper: keeps trying for cheap single listings after a missed buy.
- Mat Sniper: moves on faster when the auction house returns an error.

## 2.5.0

- Disenchant values checked against real Forever disenchant results and corrected: green weapons of item level 21–30, shard chances, low-level blues, some blues that disenchant like greens, and epics' Nexus Crystals.
- Craftsman's Writs: updated for the December 8 hotfix (new reputation and Coin Pouch amounts). Orders you've already done on a character are faded out at the bottom.
- Mat Sniper: profit uses the item's usual price, so a flooded market no longer makes snipes look worse than they are.
- Gear in an equipment set no longer gets the vendor coin icon and is never auto-sold.
- Fixed: an error in the Profits window when switching views during a Mat Sniper scan.

## 2.4.0

- New: Darkmoon tab. The cheapest way to buy Darkmoon Prize Tickets on the auction house: every turn-in item ranked by gold per ticket, the cheapest one you can use highlighted, and tiers locked by your level or reputation greyed out.
- Darkmoon tab: pick a goal (the Storage Box, an epic neck or trinket, or any number of tickets) and it plans the cheapest mix of turn-ins, in the order to hand them in, minus the tickets and items you already have. Search the plan sends it all to Auctionator.
- Darkmoon tab: Update prices checks just the turn-in items, so it's quick, and prices the plan from what's really listed.
- Darkmoon tab: counts the Diplomat legacy talent's extra reputation, which closes each tier sooner.
- New: Mat Sniper profits. A Profits button on the Mat Sniper tab shows your sniping profit by day, with a graph, and the profit per sniped item.
- Merchant's Favor: clicking a crate checks its live prices first. If a cheap "lure" listing made it look better than it is, it moves to its real place and chat says why.
- Fixed: for some players, Mat Sniper kept retrying a blocked price check every 10 seconds instead of waiting for your key press.
- Mat Sniper: numbers in the price boxes no longer touch the box's edge.

## 2.3.1

- Fixed: item IDs for the Writs tab, so it now finds the item each order asks for and shows its price and the cost per reputation. Before, many showed "not known" even when the item was on sale.

## 2.3.0

- New: Merchant's Favor tab. Every Waylaid Crate with its cheapest fill, ranked by the gold each point of Favor costs. Click Crate or Per Favor to sort.
- New: Writs tab. Craftsman's Writ orders ranked by the gold each point of reputation costs, counting the Coin Pouch, with the zone to hand them in.
- Mages: Alt+click an untranslated scroll in your bags to decipher it with Comprehend Scroll.
- Mat Sniper: improved buying of large batches, now that more players are sniping the same deals.
- Fixed: scrolling the Mat Sniper list with the mouse wheel caused an error.
- Fixed: a scan could get stuck at 93% if you searched while it ran. Searching from the add-on now waits for the scan, and any other search stops it with a message.

## 2.2.0

- Mat Sniper: improved buying of large batches.
- Merchant prices are now remembered per character, since reputation discounts differ. Crafting costs and tooltips use the cheapest, and say which character gets that price.
- Mat Sniper: the totals line is shorter, so it fits on one line.

## 2.1.1

- Mat Sniper: the totals line shows ROI instead of profit margin.

## 2.1.0

- Mat Sniper: a new line shows how much you've sniped this session and all time, with a rough profit and profit margin against the going rate.
- Mat Sniper: a Keybinds button takes you to the key bindings, and its tooltip shows your Buy and Stop keys.
- Mat Sniper: while sniping, the button pulses and counts its checks, so you can see it's working.
- Mat Sniper: item tooltips show how many you've sniped and the average price you paid.
- Mat Sniper: new experimental option, Grab single units. Off by default; try it if you keep missing deals.

## 2.0.1

- Mat Sniper: improved buying, so you get more of the deals it finds.

## 2.0.0

- Renamed to Auctionator: Profiteer. The auction house tab and the key binding section are now called Profiteer too. Your settings, history and key bindings carry over.
- New: Mat Sniper tab. Keep a shopping list of crafting materials with your max price and how many you want, and tick the ones to snipe. It keeps checking the auction house, and one press buys whatever is at or below your price.
- New: your sell rate. Tooltips and a new Sold column on the Crafting tab show how much of what you put up for auction sold, counted from auction house mail.
- Fixed: epics above item level 60 were counted as giving 1-2 Nexus Crystals. On Forever they give 1.
- Crafting: shorter Profession and Age columns, so item names have more room.
- The Profits window and the merchant Buy any amount box have new flat dark buttons.

## 1.7.3

- Fixed: gear with a suffix ("of the Beast") could get the vendor coin when another suffix of it sold for less.

## 1.7.2

- Fixed: Vendor Deals listed items vendors won't buy, like Blinding Powder. They're now left out from the start, before you've bought any.

## 1.7.1

- Bag icons now count disenchant value. Gear worth more disenchanted gets a Disenchant icon. On soulbound gear, this only shows on characters who can disenchant.
- Fixed: gear with a suffix ("of the Eagle") ignored its auction price in the bag icons.
- Fixed: Crafting profits after a scan sometimes used old prices.

## 1.7.0

- **Coin on items to sell to a vendor**: bag items get a small gold coin in the corner when they're better sold to a vendor than listed on the auction house, so you can see at a glance what to vendor and what to list.
  - An item only counts as worth listing when the auction house, after its 5% cut, pays at least 15% more than a vendor, since a listing that doesn't sell loses its deposit. Change the 15% under Merchants in the options.
  - Junk (grey items) always gets the coin.
  - Uses Auctionator's latest prices, so scan first. Soulbound items and items vendors won't buy get no coin. Works with the game's own bags.
- Sell to vendor: items bought from Vendor Deals that sat in the reagent bag were never sold. They're sold now.
- Buy any amount from merchants: stacks you already have in the reagent bag now count towards your bag space, so you can buy as much as actually fits.

## 1.6.0

- **Profits window**: what your Vendor Deals purchases earned, day by day.
  - Vendor flips count when you buy them. Disenchants count when you disenchant the item: the materials that came out, at their auction price after the 5% cut, against what you paid.
  - A chart of the profit per day, split into vendor flips and disenchants, with the running total. Show the last 7, 30 or 90 days, and point at a day to see its numbers.
  - The latest purchases, with what each cost, what it was worth and the profit.
  - If vendors turn out not to buy an item you flipped, its profit is taken back.
  - Open it with the Profits button on Vendor Deals, the add-on button by the minimap, `/vsnipe profits` or a new key binding.
- **One Vendor Sniper tab**: the add-on now takes one place on the auction house's tab bar instead of two. Vendor Deals and Crafting are tabs inside it, and it opens on the one you used last. The Buy and Skip keys switch to Vendor Deals when pressed on Crafting.

## 1.5.3

- Sell to vendor: some items have a vendor price, but vendors won't buy them (Blinding Powder). Vendor Deals kept buying them, and the tooltip's "will be sold" count kept climbing. Now the first merchant visit clears their marks on all your characters, even with Sell to vendor off, says so in chat, and Vendor Deals stops listing them.
- Sell to vendor: bought units that merged with a stack you already had (a rogue's Blinding Powder, a tailor's cloth) were never sold. The bought amount is now split off into a free bag slot and sold, and your own units stay.

## 1.5.2

- Recipe items (Pattern:, Plans:, Recipe: and so on) now show the craft's profit, what it sells for and what its reagents cost, as 1.5.0 meant them to. The lines sit right under Auctionator's.
- Recipe items find the recipe on any of your characters, so you can check a pattern for your tailor while shopping on another character. The profit line names that character, and says when they already know the recipe.

## 1.5.1

- The Vendor Deals and Crafting tabs no longer sit underneath another add-on's auction house tab. When the auction house opens and another tab is in their place, they move to its right.

## 1.5.0

- **Recipe profit before you learn it**: at a profession trainer, and on recipe items (Pattern:, Plans:, Recipe: and so on) in the auction house, your bags or a vendor, the tooltip shows the craft's profit, what it sells for and what its reagents cost. Enchanting formulas show what their materials cost. Open each profession window once so the add-on knows its recipes. Recipes you haven't learned don't appear on the Crafting tab.
- **Merchant price** in item tooltips: what a merchant charges for the item, right under Auctionator's lines, and whether the auction house is cheaper. Auctionator's own Vendor line is what a merchant pays you. Shows for items you've seen at a merchant.
- Both can be turned off in the options.

## 1.4.1

- Crafting: point at a recipe's **Sells for** or **Profit** to see how the profit adds up: the auction house price, the auction house's 5% cut, what you get, the reagents and the profit.

## 1.4.0

- Vendor Deals: a **Sort** dropdown sets the list's order, which is also the order the Buy button buys in:
  - **Profit per item**: biggest profit first (as before).
  - **Return on gold**: the most profit for the gold spent first, so a 2s item making 6c comes before a 20s item making 7c. Best when your gold or your max spend runs out before the deals do.
  - **Lowest risk**: vendor deals and the safest disenchant deals first.
- Vendor Deals: **Max risk** is now on the tab, beside the Sort dropdown. Click it to change it.
- A scan started right after stopping one no longer begins at the stopped scan's percentage and sits there. It starts from 0%.

## 1.3.1

- Vendor Deals: the session total beside the Buy button is no longer cut off. It shows on two lines, with the profit on its own line (red if it's a loss).

## 1.3.0

- Stop a scan: while a scan runs, the Scan button (and Update prices on the Crafting tab) reads "Stop" and stops it. The deals found so far stay in the list. `/vsnipe stop` does the same.
- Key bindings: a new **Vendor Sniper** section in the game's key bindings has keys to buy the current deal, skip it, and start or stop a scan.

## 1.2.1

- Vendor Deals: every deal is valued at the finished scan's prices. With "Include disenchant value" on, some rows kept a value from the first pages of the scan. Two items that disenchant into the same materials could show a different worth and risk.
- Disenchant risk near 0% or 100% shows one decimal: a 0.5% risk reads 0.5% instead of 1%, and 99.5% instead of 100%.

## 1.2.0

- Disenchant risk: most gear disenchants into dust most of the time, and the rarer essences and shards make up its average value. A deal can be profitable on average and still lose money on most single items. Vendor Deals now shows how often that happens.
  - A new **Risk** column shows the chance that disenchanting one item is worth less than you paid, in green, yellow or red. Vendor deals show no risk.
  - Hovering a disenchant deal lists every possible result with its chance and value. It also shows the chance of a loss on one item and on all the units one click buys, since buying several evens out the luck.
  - The Buy button shows the risk of the auction it's about to buy.
  - New option **Max disenchant risk** (options page, or `/vsnipe maxrisk 50`): disenchant deals more likely than this to lose money aren't listed or bought. Off by default.
- Gear tooltips show what the most likely disenchant result is worth after the auction house cut. It's in orange when that's below the average.

## 1.1.0

- Buy any amount from merchants: the "how many" box starts at 1 instead of a full stack.
- Update notice: when someone in your guild or group runs a newer version of the add-on, chat says it's available.
- Scan progress moves steadily from start to finish, instead of sitting at 58% for most of the scan and then jumping to the end. The auction house can be closed once it reaches 95%.

## 1.0.2

- Vendor Deals: after an item sells out at its current price, the deal that takes its place in the list is selected, instead of following the same item as its price goes up.
- Vendor Deals: purchases are no longer lost or miscounted when the auction house reports an error during a scan. Every confirmed purchase counts towards the session and is sold to a vendor when that option is on.
- Vendor Deals: a scan no longer stops when you buy while it runs.
- Vendor Deals: deals you can't afford are passed over, and the Buy button says when none are affordable.
- Vendor Deals: clicking a deal that gets removed says why in chat, and the list keeps the selected row in view.
- Turning off "Include disenchant value" after a scan now removes every disenchant-only deal.

## 1.0.1

- New options to turn off the disenchant value in tooltips and the profit numbers in the profession window.
- The options page scrolls when its settings don't fit the window.

## 1.0.0

First public release.

- **Vendor Deals tab** in the auction house: finds auctions listed below what a vendor pays, or below their disenchant value, and buys them one click at a time. Scans are shared with Auctionator.
- **Crafting tab**: your most profitable recipes, priced from Auctionator's data, with an "Update prices" button. Clicking a recipe searches the crafted item and its materials.
- **Profession window**: each recipe shows its profit or loss; enchants show what their materials cost.
- **Sell to vendor**: items bought from Vendor Deals are sold automatically at the next merchant.
- **Sell junk automatically**: grey items are sold whenever you open a merchant.
- **Buy any amount from merchants**: right-click a stackable item to buy more than one stack at once.
- **Tooltips**: disenchant value and materials, and how many of an item each of your characters has.
- **Alt+click to disenchant** a bag item.
- **Options page** under Options > AddOns, or `/vsnipe options`.
