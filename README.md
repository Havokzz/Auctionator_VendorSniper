# Auctionator: Profiteer (Vendor Sniper & Crafting)

[![Support on Ko-fi](https://img.shields.io/badge/SUPPORT-KO--FI-ff5e5b?style=for-the-badge&logo=kofi&logoColor=white&labelColor=555555)](https://ko-fi.com/havokzz) [![Discord: get help](https://img.shields.io/badge/DISCORD-GET%20HELP-add8e6?style=for-the-badge&logo=discord&logoColor=5865F2&labelColor=555555)](https://discord.gg/N4DDkD7UK9) [![Pmail: a better mailbox, by the same author](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/badges/pmail.png "Pmail: a better mailbox for WoW Forever, by the same author")](https://www.curseforge.com/projects/1858125 "Pmail: a better mailbox for WoW Forever, by the same author") [![Profiteer Services: find customers for your professions in WoW Forever, by the same author](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@main/media/badges/profiteer-services.png "Profiteer Services: find customers for your professions in WoW Forever, by the same author")](https://www.curseforge.com/projects/1901856 "Profiteer Services: find customers for your professions in WoW Forever, by the same author")

*Formerly Auctionator: Vendor Sniper & Crafting.*

An unofficial companion add-on for [Auctionator](https://www.curseforge.com/wow/addons/auctionator) on **WoW Forever**. It finds auctions you can resell to a vendor for a profit, snipes crafting materials listed below your price, shows which of your crafts make money and how well your auctions sell, and handles the merchant chores around them. **Auctionator is required.**

**Money saved is money made:** Profiteer doesn't just help you earn gold, much of it is about spending less. It finds the cheapest crafting materials, Merchant's Favor, supply reputation and Darkmoon Prize Tickets, leveling gear you can wear and sell back for about what you paid, and shows whether an item is cheaper from a merchant or on the auction house.

**Highly customisable:** most features can be turned on or off in the options, so you only get the parts you want.

The add-on adds one **Profiteer** tab to the auction house, with **Vendor Deals**, **Gear**, **Crafting**, **Mat Sniper**, **Writs & Favor** and **Darkmoon** as tabs inside it.

![The Mat Sniper tab: a shopping list of materials with a max price each, one ticked for sniping](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/mat-sniper.png)

## Vendor Deals

Lists every auction selling for less than a vendor will pay for it, or less than its disenchant materials are worth, with the risk that a disenchant comes out at a loss.

![The Vendor Deals tab after a scan, with the disenchant risk of each deal](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/vendor-deals.png)

- **Scan** runs a quick summary scan of the whole auction house. It's Auctionator's own scan, so Auctionator's prices update at the same time, and scans started from Auctionator's button fill this list too. Click it again to stop the scan; the deals found so far stay.
- Deals are sorted by profit per item, with how much each item earns and the total for every unit on sale. The **Sort** dropdown can put the best **return on gold** first instead (most profit for the gold spent), or the **lowest risk**.
- **Buy** buys the selected deal. It checks the live price again first, so you never pay more than the item is worth. The game allows one purchase per click.
- The **Deals** dropdown picks what auctions are compared with: **Vendor only**, **Disenchant only** (gear against its disenchant materials, shown as "DE", even when a vendor would pay more) or **Both** (whichever is worth more). Min profit and Max risk apply to disenchant deals.
- While a scan runs, disenchant deals show at once at the materials' prices from before, marked with a **~**. They're corrected as soon as the scan reaches the materials, and the add-on looks the materials up before it lets you buy one.
- **Disenchant risk**: most gear disenchants into dust most of the time, and the rarer essences and shards make up its average value. The **Risk** column shows how often disenchanting one item is worth less than you paid. Hover a deal to see every possible result and the risk when you buy several, which evens out the luck. Set a **max risk** on the tab to skip the gambles.
- **Sell to vendor**: what you buy is sold automatically the next time you talk to a merchant. Only the units you bought are sold, never copies you already had.
- Set a minimum profit per item (click it on the tab) and an optional spending cap per session.
- **Key bindings** for Buy, Skip, Scan/Stop and the Profits window, under **Options > Keybindings > Profiteer**.

## Gear

Finds leveling gear on the auction house for about what a vendor pays for it, so you can wear it for a few levels and sell it back for nearly what you paid.

![The Gear tab: leveling gear at or near vendor price, sorted by required level](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/gear-tab.png)

- Uses the same scan as Vendor Deals. Set the **required level** range (auto is your level -5 to +5; type a range like 20-30 for an alt) and how much above vendor price you'll **pay up to** (for example vendor price + 10%). The **Vs vendor** column shows what wearing a piece really costs you.
- **Upgrades only**: just gear better than what you're wearing. With [Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis) installed (pick your main spec and off specs with /bis), its scores for your specs decide, and gear that's only an upgrade for an off spec shows that spec's icon; without it, Polestar's or the item level.
- **Suffix**: each "of the ..." version is listed on its own, with its stats in the tooltip. Pick the suffixes your class wants, like of the Eagle. Gear with fixed stats always shows.
- **Usable only** hides gear your class can never wear. Gear you can learn to use now or within 5 levels (a weapon skill, or mail or plate at 40) stays, marked (learn), and its tooltip says where to learn it.
- **Crafts**: gear you or your alts can craft for no more than that is listed too, marked (c). Click it to search the materials.
- Click a column header to sort. **Buy** and the Buy key buy from this list, checking the live price first. Gear bought here is never sold to a vendor automatically.

## Profits

A window that keeps track of what your Vendor Deals purchases earned, day by day.

![The Profits window: profit per day for vendor flips and disenchants, with a running total](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/profits-window.png)

- **Vendor flips** count as soon as you buy them, since a vendor always pays the same. **Disenchants** count when you disenchant the item: the materials that came out, at their auction price after the 5% cut, against what you paid.
- A chart of the profit per day, split into vendor flips and disenchants, with a line for the running total. Show the last 7, 30 or 90 days, and point at a day to see its numbers.
- The latest purchases, with what each cost, what it was worth and the profit.
- Open it with the **Profits** button on Vendor Deals, from the add-on button by the minimap, with `/vsnipe profits` or with a key binding.

## Crafting

Lists your recipes by profit, or by any column you click: material cost (from the auction house or a vendor, whichever is cheaper) against what the crafted item sells for.

![The Crafting tab, recipes sorted by profit](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/crafting-tab.png)

- **Update prices** searches every product and material again.
- **Click a recipe** to open it: a line for each material with how many your crafts need, how many you have in your bags and bank, how many to buy and what they cost. Set how many you want to craft with the **Crafts** box.
- **Buy missing** buys what you're short of, one material at a time (a click to buy, a click to confirm the quoted price), never more than 20% over today's price. A price that isn't from today is looked up first. Untick a material to leave it out; vendor materials are left for a vendor. **Check prices** looks up today's price of just this craft and its materials.
- **Enchants** are listed after everything else, whatever the order, since they can't be sold: open one to buy its materials.
- **Search** finds a craft by its name or its recipe's name, so "transmute" lists all your transmutes.
- A recipe **on cooldown**, like Mooncloth or a transmute, has a clock before its name, and **In bags** shows how long until you can craft it again. You can still buy its materials.
- **Cooking** profits count the extra food from your Master Chef talent.
- **Skill-up colours**: the **Prof.** column is orange, yellow, green or grey, as in the profession window. Click its header to put the recipes that still give skill points first.
- Click a **column header** to sort by it, and again to reverse. **By profession** lists each profession under its own heading; click a heading to fold it up.
- **Sells for** is the best of the auction house (AH), a vendor and disenchanting (DE). For Bind on Pickup items, disenchanting only counts on a character with Enchanting.
- Point at a recipe's **Sells for** or **Profit** to see how the profit adds up, including the auction house's 5% cut. For a craft that sells best disenchanted, the tooltip also shows the chance of a loss.
- **Sold** shows how much of that item you've sold when you put it up for auction (see Your sell rate under Tooltips).
- Recipes are learned when you open a profession window.
- In the profession window itself, every recipe shows its profit, or its loss in red. A profit's colour is the best way to sell the item: green for the auction house, blue for a vendor, purple for disenchanting. Click a recipe to see what each of them pays. Enchants show what their materials cost.

![Profit and loss next to each recipe in the profession window](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/profession-window.png)

![Enchants show what their materials cost](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/enchanting-costs.png)

## Mat Sniper

A shopping list for crafting materials that get listed far below their usual price and sell out within seconds.

- Add items with the search bar: type a name and pick it from the list that appears, or click the bar and Shift+click an item. Set the most you'll pay for each unit in its gold, silver and copper boxes (for example 4 silver for Runecloth), and optionally how many you want in **To buy**. It counts down as you buy, and the item is done at 0. Untick an item to keep it on the list without sniping it: fewer ticked items are each checked more often, which matters when cheap listings sell within seconds.
- Press **Start sniping**: the add-on searches just the items on your list, over and over, until something is at or below your price. Then one press of the button, or the **Buy** key binding, buys every unit under your price at once. WoW needs a press for each purchase, so it can't buy entirely on its own.
- A **sound** plays as soon as it finds something. Turn it on or off with the speaker button on the tab.
- The price is checked again before every purchase, so it never pays more than your limit. If some of the cheap ones sell first (12 seen, 10 left), it buys the 10 that are left. Purchases count towards the max spend per session.
- A line under the list shows how much you've sniped this session and all time, with a rough profit and ROI: what the mats would sell for at the going rate, after the auction house's 5%, against what you paid. Item tooltips show how many of that item you've sniped and the average price.
- The **Keybinds** button takes you to the key bindings, to put Buy on a key you can press quickly.
- **Min units**: only buy once at least this many units are under your price, so a lone cheap unit (often a lure listed over and over) doesn't trigger a buy. Off by default.

## Merchant's Favor

In the **Writs & Favor** tab. Ranks every Waylaid Crate by what a point of Merchant's Favor costs, so you know which crates to buy and fill.

![The Merchant's Favor tab: Waylaid Crates with their cheapest fill, ranked by gold per Favor](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/merchants-favor.png)

- For each crate: its auction house price, the cheapest bundle that fills it (from the auction house or a vendor), the total, and the gold **per Favor**.
- Click **Crate** or **Per Favor** to sort by them. Hover a crate to see every bundle that fills it and what each costs; click it to search the crate and its fill in Auctionator.
- Crates nobody is selling show what the fill alone costs per Favor, for a crate you already have.
- Favor per crate is from player reports, as Blizzard doesn't publish it.

## Craftsman's Writs

Also in the **Writs & Favor** tab. Ranks Craftsman's Writ orders by what a point of supply faction reputation costs, counting the coin from the Coin Pouch.

![The Writs tab: writ orders with their zone, reputation and gold per reputation](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/craftsman-writs.png)

- For each order: the zone where it's handed in, the reputation, the order's auction house price, the cheapest way to get the item it asks for (auction house, vendor, or crafting it yourself), the Coin Pouch, and the gold **per rep**. A green + means the coin pays more than the order costs.
- Run **Update prices** once so the add-on learns the items the orders ask for. Each order counts once per character: orders you've done fade out at the bottom. Click **Zone** to group the orders by zone, to buy everything for one zone in one go.

## Darkmoon

Ranks the Darkmoon Faire turn-in items by gold per ticket, so you know the cheapest way to Darkmoon Prize Tickets.

- For each turn-in item: its tier, how many make one hand-in, the auction house price each and per turn-in, and the gold per ticket. Tiers you can't use any more (your level or Faire reputation) are greyed out.
- Pick a goal (the Storage Box, the epic neck, or your own number of tickets) and the planner lists the cheapest turn-ins to buy for it. **Search the plan** opens them in Auctionator.
- The top line says whether the Faire is up, where, and how long is left, or when and where the next one opens, from the game's calendar.

## Merchants

- **Sell junk automatically**: grey items are sold as soon as you open a merchant (off by default).
- **Vendor and disenchant icons in bags**: see at a glance what to vendor, what to disenchant and what to list.
  - A small gold coin when an item is better sold to a vendor, and on junk (grey items). An item only counts as worth listing when the auction house, after its 5% cut, pays at least 15% more than a vendor, since a listing that doesn't sell loses its deposit. The 15% can be changed in the options. Disenchanting only has to pay more than a vendor, as materials cost next to nothing to list.
  - The disenchant icon (the one from loot rolls) when the item's disenchant materials are worth more than the item itself.
  - A green + on lesser essences worth combining into a greater one, and an orange - on greater essences worth splitting into three lesser ones, when that sells for at least 1% more. The essence's tooltip shows how much.
  - Soulbound gear is only compared on a character who can disenchant it.
  - Shows in the default bags and in Baganator (in Baganator, top right of the item; move it in Baganator's icon corner settings).
- **Buy any amount**: right-click a stackable item at a merchant to buy several stacks at once. An item sold in bundles is rounded up, so you get at least what you typed. The amount is capped by your money and bag space.

![Buying any amount of thread from a merchant](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/merchant-bulk-buy.png)

## Tooltips

- **Disenchant value** of gear, with each material, its chance and its auction price. Each line is green when that result is worth more than selling the item, red when it's worth less, and orange when it depends on how many you get. It's white, not red, when the auction house would pay more for the item, but no more than the deposit you'd lose if it doesn't sell. Soulbound gear is only compared with its vendor price.
- **Item counts on your characters**: how many each of your characters has in bags, bank and mail.
- **Merchant price**: what a merchant charges for the item, and whether the auction house is cheaper. Auctionator's own Vendor line is what a merchant pays you. Shows for items you've seen at a merchant. Each character remembers its own merchant prices, since reputation discounts differ: the cheapest is used, here and in crafting costs, with the character who gets it.
- **Your sell rate**: how much of what you put up for auction actually sold, for example "80% (8 of 10 sold)". It's counted from the auction house's mail when you visit a mailbox: sold and expired auctions count, cancelled ones don't. The Crafting tab shows it too, in its **Sold** column, so a profitable craft that rarely sells stands out.
- **Recipe profit before you learn it**: at a profession trainer, and on recipe items (Pattern:, Plans:, Recipe: and so on) in the auction house, the tooltip shows the craft's profit, what it sells for and what its reagents cost, so you know before you buy or learn it. Open each profession window once so the add-on knows its recipes.

![A gear tooltip with disenchant value and item counts](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/tooltip.png)

## Disenchanting

Hold **Alt** and click a bag item to disenchant it (needs Enchanting). On a mage, Alt+click an untranslated scroll to decipher it with Comprehend Scroll.

## Options

Everything can be changed in **Options > AddOns > Auctionator: Profiteer**, or with `/vsnipe options`. Type `/vsnipe` for the chat commands.

![The options page](https://cdn.jsdelivr.net/gh/Havokzz/Auctionator_VendorSniper@v2.14.1/media/screenshots/options.png)

## For add-on authors

Other add-ons can read merchant prices, sell rates, disenchant values and risks, and crafting costs from Profiteer. See the [API documentation](https://github.com/Havokzz/Auctionator_VendorSniper/blob/main/API.md).

---

This add-on is not affiliated with or endorsed by the authors of Auctionator. All Rights Reserved.
