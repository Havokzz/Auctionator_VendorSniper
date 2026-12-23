local _, VS = ...

-- Craftsman's Writs: the cheapest reputation from writ orders (the Craftsman's Writs tab).
--
-- A Sealed Journeyman's/Expert's/Artisan's Writ opens into a random order of its tier: deliver the crafted
-- item it names to its customer for reputation with your side's supply faction (Azeroth Commerce Authority /
-- Durotar Supply and Logistics) and a Coin Pouch. Orders and sealed writs are both sold on the auction house.
-- Since the 8 Dec 2026 hotfix each order is a one-time quest: it counts once per character.
--
-- The orders, customers and zones are from conquestcapped.com's guide (updated 15 Nov 2026); it knows 44 of
-- 44 Journeyman, 60 of 60 Expert (6 without a customer) and 16 of 45 Artisan orders. Reputation and coin are
-- from the 8 Dec 2026 hotfix: 175 / 225 / 300 reputation, and a Coin Pouch of up to 1 gold / 2g 50s / 6 gold.
-- A pouch is random below that; turn-ins have given 72-90% of the top (Expert: 2g 06s and 2g 29s after the
-- hotfix, 72s and 88s of 1 gold before), so the coin is counted at 80% of the top.
--
-- The orders are kept by the crafted item's English name, as the guide writes it. That name is only a key into
-- the tables below: what's shown and searched is the item's name from the game, by its ID, in the player's
-- language. Every order's item has its ID in KNOWN_ITEMS. One added without an ID is looked for by name, which
-- only works on an English client; IDs found are kept in VendorSniperDB.writItems[name].

VS.Writs = {}
local Writs = VS.Writs

local TIERS = {
  journeyman = { rep = 175, coin = 8000, label = "Journeyman" },
  expert = { rep = 225, coin = 20000, label = "Expert" },
  artisan = { rep = 300, coin = 48000, label = "Artisan" },
}

-- { order item ID, crafted item name, tier, customer, zone, amount (when not 1) }
local ORDERS = {
  -- Journeyman
  { 264016, "Elixir of Lesser Agility", "journeyman", "Ziz Fizziks", "Stonetalon Mountains" },
  { 264025, "Rough Bronze Leggings", "journeyman", "Ziz Fizziks", "Stonetalon Mountains" },
  { 264034, "Shadow Goggles", "journeyman", "Ziz Fizziks", "Stonetalon Mountains" },
  { 264043, "Heavy Quiver", "journeyman", "Ziz Fizziks", "Stonetalon Mountains" },
  { 264052, "Red Woolen Boots", "journeyman", "Ziz Fizziks", "Stonetalon Mountains" },
  { 264019, "Draught of Water Breathing", "journeyman", "Kixxle", "Wetlands" },
  { 264028, "Green Iron Boots", "journeyman", "Kixxle", "Wetlands" },
  { 264037, "Crafted Solid Shot", "journeyman", "Kixxle", "Wetlands", 200 },
  { 264046, "Red Whelp Gloves", "journeyman", "Kixxle", "Wetlands" },
  { 264055, "Spider Silk Slippers", "journeyman", "Kixxle", "Wetlands" },
  { 264014, "Shadow Protection Potion", "journeyman", "Kzixx", "Duskwood" },
  { 264032, "Minor Recombobulator", "journeyman", "Kzixx", "Duskwood" },
  { 264041, "Dark Leather Tunic", "journeyman", "Kzixx", "Duskwood" },
  { 264050, "Small Silk Pack", "journeyman", "Kzixx", "Duskwood" },
  { 264023, "Silver Skeleton Key", "journeyman", "Battered Trunk", "Duskwood" },
  { 264018, "Elixir of Defense", "journeyman", "Rizzle Brassbolts", "Thousand Needles" },
  { 264027, "Big Bronze Knife", "journeyman", "\"Plucky\" Johnson", "Thousand Needles" },
  { 264036, "Big Bronze Bomb", "journeyman", "Razzeric", "Thousand Needles" },
  { 264045, "Barbaric Gloves", "journeyman", "Goblin Pit Boss", "Thousand Needles" },
  { 264054, "Greater Adept's Robe", "journeyman", "Magus Tirth", "Thousand Needles" },
  { 264012, "Elixir of Wisdom", "journeyman", "Muggol Breezebeard", "Arathi Highlands" },
  { 264021, "Golden Rod", "journeyman", "Muggol Breezebeard", "Arathi Highlands" },
  { 264030, "Explosive Sheep", "journeyman", "Alyce", "Arathi Highlands" },
  { 264039, "Fine Leather Pants", "journeyman", "Alyce", "Arathi Highlands" },
  { 264048, "Blue Overalls", "journeyman", "Alyce", "Arathi Highlands" },
  { 264013, "Lesser Mana Potion", "journeyman", "Ash'alari", "Ashenvale" },
  { 264022, "Iridescent Hammer", "journeyman", "Cowardly Peon", "Ashenvale" },
  { 264049, "Azure Silk Hood", "journeyman", "Cowardly Peon", "Ashenvale" },
  { 264031, "Moonsight Rifle", "journeyman", "Grembly", "Ashenvale" },
  { 264040, "Herbalist's Gloves", "journeyman", "Murache", "Ashenvale" },
  { 264017, "Lesser Troll's Blood Elixir", "journeyman", "Short John Mithril", "Stranglethorn Vale" },
  { 264026, "Green Iron Gauntlets", "journeyman", "\"Sea Wolf\" MacKinley", "Stranglethorn Vale" },
  { 264035, "Gnomish Universal Remote", "journeyman", "Scooty", "Stranglethorn Vale" },
  { 264044, "Dark Leather Shoulders", "journeyman", "Narkk", "Stranglethorn Vale" },
  { 264053, "Colorful Kilt", "journeyman", "Hekshi", "Stranglethorn Vale" },
  { 264020, "Pearl-Handled Dagger", "journeyman", "Alan Sneeks", "Alterac Mountains" },
  { 264029, "Ornate Spyglass", "journeyman", "Alan Sneeks", "Alterac Mountains" },
  { 264047, "Lesser Wizard's Robe", "journeyman", "Alan Sneeks", "Alterac Mountains" },
  { 264038, "Heavy Leather Ball", "journeyman", "Sos'mol", "Alterac Mountains" },
  { 264051, "Phoenix Pants", "journeyman", "Bath'rah the Windwatcher", "Alterac Mountains" },
  { 264015, "Free Action Potion", "journeyman", "Webbed Mudsnout Gnoll", "Hillsbrad Foothills" },
  { 264024, "Heavy Bronze Mace", "journeyman", "Gorgrash", "Hillsbrad Foothills" },
  { 264033, "Practice Lock", "journeyman", "Gorgrash", "Hillsbrad Foothills" },
  { 264042, "Pilferer's Gloves", "journeyman", "Kris Legace", "Hillsbrad Foothills" },
  -- Expert
  { 264057, "Lesser Invisibility Potion", "expert", "Centaur Pariah", "Desolace" },
  { 264069, "Inlaid Mithril Cylinder", "expert", "Bibbly F'utzbuckle", "Desolace" },
  { 264081, "Advanced Target Dummy", "expert", "Bibbly F'utzbuckle", "Desolace" },
  { 264093, "Guardian Cloak", "expert", "Azore Aldamort", "Desolace" },
  { 264105, "Shadoweave Gloves", "expert", "Willow", "Desolace" },
  { 264058, "Lesser Stoneshield Potion", "expert", "Mudcrush Durtfeet", "Dustwallow Marsh" },
  { 264070, "Steel Weapon Chain", "expert", "Ugbert", "Dustwallow Marsh" },
  { 264082, "Craftsman's Monocle", "expert", "The Ravenous", "Dustwallow Marsh" },
  { 264094, "Dusky Bracers", "expert", "The Ravenous", "Dustwallow Marsh" },
  { 264106, "Crimson Silk Robe", "expert", "Tabetha", "Dustwallow Marsh" },
  { 264059, "Nature Protection Potion", "expert", "Greta Mosshoof", "Felwood" },
  { 264071, "Ornate Mithril Shoulders", "expert", "Taronn Redfeather", "Felwood" },
  { 264083, "Goblin Land Mine", "expert", "Jessir Moonbow", "Felwood" },
  { 264095, "Wild Leather Helmet", "expert", "Ivy Leafrunner", "Felwood" },
  { 264107, "Shadoweave Robe", "expert", "Eridan Bluewind", "Felwood" },
  { 264061, "Great Rage Potion", "expert", "Dendrite Starblaze", "Moonglade" },
  { 264073, "Moonsteel Broadsword", "expert", "Meliri", "Moonglade" },
  { 264085, "Unstable Trigger", "expert", "Narianna", "Moonglade" },
  { 264097, "Quickdraw Quiver", "expert", "Narianna", "Moonglade" },
  { 264109, "Star Belt", "expert", "Mylentha Riverbend", "Moonglade" },
  { 264062, "Mana Potion", "expert", "Spek", "Riverglades" },
  { 264074, "Golden Scale Coif", "expert", "Spek", "Riverglades" },
  { 264086, "Flash Bomb", "expert", "Spek", "Riverglades" },
  { 264098, "Swift Boots", "expert", "Spek", "Riverglades" },
  { 264110, "Black Mageweave Vest", "expert", "Spek", "Riverglades" },
  { 264063, "Fire Protection Potion", "expert", "Durganon", "Searing Gorge" },
  { 264075, "Solid Sharpening Stone", "expert", "Master Smith Burninate", "Searing Gorge" },
  { 264087, "Fire Goggles", "expert", "Durganon", "Searing Gorge" },
  { 264099, "Nightscape Shoulders", "expert", "Evonice Sootsmoker", "Searing Gorge" },
  { 264111, "Red Mageweave Pants", "expert", "Lookout Captain Lolo Longstriker", "Searing Gorge" },
  { 264065, "Goblin Rocket Fuel", "expert", "Alchemist Pestlezugg", "Tanaris" },
  { 264077, "Truesilver Rod", "expert", "Spigot Operator Luglunket", "Tanaris" },
  { 264089, "Gyromatic Micro-Adjuster", "expert", "Jhordy Lapforge", "Tanaris" },
  { 264101, "Big Voodoo Robe", "expert", "Yeh'kinya", "Tanaris" },
  { 264113, "White Bandit Mask", "expert", "Vizzklick", "Tanaris" },
  { 264056, "Frost Protection Potion", "expert", "Lotwil Veriatus", "Badlands" },
  { 264068, "Steel Plate Helm", "expert", "Furious Shadowforge Digger", "Badlands" },
  { 264092, "Comfortable Leather Hat", "expert", "Garek", "Badlands" },
  { 264104, "Mageweave Bag", "expert", "Rigglefuzz", "Badlands" },
  { 264080, "Mechanical Dragonling", "expert", nil, "Badlands" },
  { 264064, "Shadow Oil", "expert", "Mukomonji", "Swamp of Sorrows" },
  { 264088, "Mithril Frag Bomb", "expert", "Bullets Bigblast", "Swamp of Sorrows" },
  { 264100, "Big Voodoo Mask", "expert", "Mukomonji", "Swamp of Sorrows" },
  { 264112, "Orange Martial Shirt", "expert", "Bullets Bigblast", "Swamp of Sorrows" },
  { 264066, "Elixir of Agility", "expert", "Juo", "The Hinterlands" },
  { 264090, "Mechanical Repair Kit", "expert", "Rhapsody Shindigger", "The Hinterlands" },
  { 264102, "Turtle Scale Breastplate", "expert", "Juo", "The Hinterlands" },
  { 264114, "Cindercloth Robe", "expert", "Atal'ai Exile", "The Hinterlands" },
  { 264067, "Wildvine Potion", "expert", "Spark Nilminer", "Un'Goro Crater" },
  { 264079, "Heavy Mithril Axe", "expert", "Torwa Pathfinder", "Un'Goro Crater" },
  { 264103, "Thick Leather Ammo Pouch", "expert", "Nergal", "Un'Goro Crater" },
  { 264115, "Earthen Silk Belt", "expert", "Petra Grossen", "Un'Goro Crater" },
  { 264060, "Catseye Draught", "expert", "Scout Raroul", "Feralas" },
  { 264072, "Blue Glittering Axe", "expert", "Scout Raroul", "Feralas" },
  { 264084, "Catseye Ultra Goggles", "expert", "Scout Raroul", "Feralas" },
  { 264096, "Wild Leather Shoulders", "expert", nil, "Feralas" },
  { 264108, "Enchanted Mageweave Pouch", "expert", nil, "Felwood" },
  { 264076, "Wicked Mithril Blade", "expert", nil, nil },
  { 264078, "Golden Scale Gauntlets", "expert", nil, nil },
  { 264091, "Dark Iron Bomb", "expert", nil, nil },
  -- Artisan (16 of 45 known)
  { 264117, "Dreamless Sleep Potion", "artisan", "Kum'isha the Collector", "Blasted Lands" },
  { 264126, "Radiant Belt", "artisan", "Kum'isha the Collector", "Blasted Lands" },
  { 264153, "Runecloth Bag", "artisan", "Kum'isha the Collector", "Blasted Lands" },
  { 264119, "Draught of Detect Demon", "artisan", "Hastings", "Deadwind Pass" },
  { 264146, "Runic Leather Headband", "artisan", "Hastings", "Deadwind Pass" },
  { 264155, "Tuxedo Jacket", "artisan", "Hastings", "Deadwind Pass" },
  { 264128, "Mithril Spurs", "artisan", nil, "Deadwind Pass" },
  { 264120, "Gift of Arthas", "artisan", "Adon", "Eastern Plaguelands" },
  { 264147, "Wicked Leather Bracers", "artisan", "Quartermaster Miranda Breechlock", "Eastern Plaguelands" },
  { 264140, "Truesilver Transformer", "artisan", "Khur Hornstriker", "Silithus" },
  { 264158, "Shadoweave Mask", "artisan", "Hermit Ortell", "Silithus" },
  { 264116, "Potion of Demonslaying", "artisan", "Archmage Xylem", "Azshara" },
  { 264154, "Runecloth Boots", "artisan", "Gorzeeki Wildeyes", "Burning Steppes" },
  { 264150, "Runic Leather Bracers", "artisan", "Fallen Adventurer", "Western Plaguelands" },
  { 264160, "Soul Pouch", "artisan", nil, "Winterspring" },
  { 264121, "Flask of Chromatic Resistance", "artisan", nil, nil },
}

-- The crafted items' IDs, as matched in game (Dec 2026): looked up first, before the saved ones and the
-- lookups by name. Forever uses today's names: "Elixir of Defense" is 8951 (3389 is now "Elixir of Lesser
-- Defense"). The first four are spelled differently in game or couldn't be matched: they're from the orders'
-- quests on Wowhead Forever, which link the item.
local KNOWN_ITEMS = {
  ["Pearl-Handled Dagger"] = 5540, -- "Pearl-handled Dagger" in game
  ["Craftsman's Monocle"] = 4393,
  ["Gyromatic Micro-Adjuster"] = 10498, -- "Gyromatic Micro-Adjustor" in game
  ["Potion of Demonslaying"] = 9224, -- "Potion of Demon Slaying" in game
  ["Elixir of Lesser Agility"] = 3390,
  ["Shadow Goggles"] = 4373,
  ["Heavy Quiver"] = 7371,
  ["Red Woolen Boots"] = 4313,
  ["Draught of Water Breathing"] = 5996,
  ["Red Whelp Gloves"] = 7284,
  ["Spider Silk Slippers"] = 4321,
  ["Shadow Protection Potion"] = 6048,
  ["Minor Recombobulator"] = 4381,
  ["Small Silk Pack"] = 4245,
  ["Silver Skeleton Key"] = 15869,
  ["Elixir of Defense"] = 8951,
  ["Greater Adept's Robe"] = 6264,
  ["Elixir of Wisdom"] = 3383,
  ["Golden Rod"] = 11128,
  ["Blue Overalls"] = 6263,
  ["Azure Silk Hood"] = 7048,
  ["Moonsight Rifle"] = 4383,
  ["Herbalist's Gloves"] = 7349,
  ["Green Iron Gauntlets"] = 3485,
  ["Gnomish Universal Remote"] = 7506,
  ["Colorful Kilt"] = 10048,
  ["Ornate Spyglass"] = 5507,
  ["Lesser Wizard's Robe"] = 5766,
  ["Phoenix Pants"] = 4317,
  ["Free Action Potion"] = 5634,
  ["Heavy Bronze Mace"] = 3491,
  ["Practice Lock"] = 6712,
  ["Pilferer's Gloves"] = 7358,
  ["Lesser Invisibility Potion"] = 3823,
  ["Inlaid Mithril Cylinder"] = 9060,
  ["Shadoweave Gloves"] = 10023,
  ["Lesser Stoneshield Potion"] = 4623,
  ["Steel Weapon Chain"] = 6041,
  ["Dusky Bracers"] = 7378,
  ["Crimson Silk Robe"] = 7063,
  ["Goblin Land Mine"] = 4395,
  ["Wild Leather Helmet"] = 8214,
  ["Shadoweave Robe"] = 10004,
  ["Great Rage Potion"] = 5633,
  ["Unstable Trigger"] = 10560,
  ["Star Belt"] = 4329,
  ["Mana Potion"] = 3827,
  ["Swift Boots"] = 7391,
  ["Black Mageweave Vest"] = 9998,
  ["Solid Sharpening Stone"] = 7964,
  ["Fire Goggles"] = 10500,
  ["Nightscape Shoulders"] = 8192,
  ["Red Mageweave Pants"] = 10009,
  ["Goblin Rocket Fuel"] = 9061,
  ["Truesilver Rod"] = 11144,
  ["White Bandit Mask"] = 10008,
  ["Steel Plate Helm"] = 7922,
  ["Mageweave Bag"] = 10050,
  ["Shadow Oil"] = 3824,
  ["Orange Martial Shirt"] = 10052,
  ["Elixir of Agility"] = 8949,
  ["Mechanical Repair Kit"] = 11590,
  ["Turtle Scale Breastplate"] = 8189,
  ["Cindercloth Robe"] = 10042,
  ["Wildvine Potion"] = 9144,
  ["Heavy Mithril Axe"] = 7941,
  ["Thick Leather Ammo Pouch"] = 8218,
  ["Earthen Silk Belt"] = 7061,
  ["Wild Leather Shoulders"] = 8210,
  ["Enchanted Mageweave Pouch"] = 22246,
  ["Wicked Mithril Blade"] = 7943,
  ["Runecloth Bag"] = 14046,
  ["Draught of Detect Demon"] = 9233,
  ["Runic Leather Headband"] = 15094,
  ["Tuxedo Jacket"] = 10036,
  ["Mithril Spurs"] = 7969,
  ["Wicked Leather Bracers"] = 15084,
  ["Truesilver Transformer"] = 18631,
  ["Shadoweave Mask"] = 10025,
  ["Runecloth Boots"] = 13864,
  ["Soul Pouch"] = 21340,
  ["Flask of Chromatic Resistance"] = 13513,
  ["Rough Bronze Leggings"] = 2865,
  ["Big Bronze Knife"] = 3848,
  ["Big Bronze Bomb"] = 4380,
  ["Barbaric Gloves"] = 4254,
  ["Explosive Sheep"] = 4384,
  ["Fine Leather Pants"] = 5958,
  ["Lesser Mana Potion"] = 3385,
  ["Iridescent Hammer"] = 5541,
  ["Lesser Troll's Blood Elixir"] = 3388,
  ["Heavy Leather Ball"] = 18662,
  ["Advanced Target Dummy"] = 4392,
  ["Guardian Cloak"] = 5965,
  ["Nature Protection Potion"] = 6052,
  ["Ornate Mithril Shoulders"] = 7928,
  ["Moonsteel Broadsword"] = 3853,
  ["Quickdraw Quiver"] = 8217,
  ["Golden Scale Coif"] = 3837,
  ["Flash Bomb"] = 4852,
  ["Fire Protection Potion"] = 6049,
  ["Big Voodoo Robe"] = 8200,
  ["Frost Protection Potion"] = 6050,
  ["Comfortable Leather Hat"] = 8174,
  ["Mechanical Dragonling"] = 4396,
  ["Mithril Frag Bomb"] = 10514,
  ["Big Voodoo Mask"] = 8201,
  ["Catseye Draught"] = 10592,
  ["Blue Glittering Axe"] = 7942,
  ["Catseye Ultra Goggles"] = 10501,
  ["Golden Scale Gauntlets"] = 9366,
  ["Dreamless Sleep Potion"] = 12190,
  ["Radiant Belt"] = 12416,
  ["Gift of Arthas"] = 9088,
  ["Runic Leather Bracers"] = 15092,
  ["Green Iron Boots"] = 3484,
  ["Crafted Solid Shot"] = 8069,
  ["Dark Leather Tunic"] = 2317,
  ["Dark Leather Shoulders"] = 4252,
  ["Dark Iron Bomb"] = 16005,
}

-- Every order and the item it asks for, so the tab can ask the game to load them (their names and icons).
function Writs.ItemsToLoad()
  local ids = {}
  for _, order in ipairs(ORDERS) do
    ids[#ids + 1] = order[1]
    ids[#ids + 1] = KNOWN_ITEMS[order[2]]
  end
  return ids
end

-- The crafted item's ID: a built-in one, a saved one (see LearnFromScan and LearnFromAuctionator), else from
-- the item cache by name, which is then saved. Nil when unknown so far.
local function ItemID(name)
  if KNOWN_ITEMS[name] then
    return KNOWN_ITEMS[name]
  end
  VendorSniperDB.writItems = VendorSniperDB.writItems or {}
  local saved = VendorSniperDB.writItems[name]
  if saved then
    return saved
  end
  local _, link = C_Item.GetItemInfo(name)
  local id = link and C_Item.GetItemInfoInstant(link)
  if id then
    VendorSniperDB.writItems[name] = id
  end
  return id
end

-- Looking items up by name only works for items the game holds by name (in practice, ones you've had), so most
-- orders' items stayed unknown although they were on sale. Auctionator's price database holds every item it
-- has seen on the auction house by ID, and an item's name by ID is known once the game has loaded it: match
-- the unknown names against it. At most once a minute (the database is large); IDs found are saved.
local lastLearn = -60

-- After a scan: every item on sale is in the browse results, by ID, and the scan has loaded them all (their
-- names are known). The surest way to match the names: it doesn't depend on how Auctionator keys its database.
local function LearnFromScan()
  VendorSniperDB.writItems = VendorSniperDB.writItems or {}
  local wanted, any = {}, false
  for _, order in ipairs(ORDERS) do
    if not KNOWN_ITEMS[order[2]] and not VendorSniperDB.writItems[order[2]] then
      wanted[order[2]:lower()], any = order[2], true -- case ignored: "Pearl-handled Dagger" in game
    end
  end
  if not any then
    return
  end
  for _, result in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
    local id = result.itemKey and result.itemKey.itemID
    local name = id and C_Item.GetItemInfo(id)
    local order = name and wanted[name:lower()]
    if order then
      VendorSniperDB.writItems[order] = id
      wanted[name:lower()] = nil
    end
  end
end

VS.On("SCAN_DONE", function()
  pcall(LearnFromScan)
  lastLearn = -60 -- and look through Auctionator's database again at once
end)
local function LearnFromAuctionator()
  if GetTime() - lastLearn < 60 then
    return
  end
  lastLearn = GetTime()
  local database = Auctionator and Auctionator.Database and Auctionator.Database.db
  if type(database) ~= "table" then
    return
  end
  VendorSniperDB.writItems = VendorSniperDB.writItems or {}
  local wanted, any = {}, false
  for _, order in ipairs(ORDERS) do
    if not KNOWN_ITEMS[order[2]] and not VendorSniperDB.writItems[order[2]] then
      wanted[order[2]:lower()], any = order[2], true -- case ignored: "Pearl-handled Dagger" in game
    end
  end
  if not any then
    return
  end
  local cached = C_Item.IsItemDataCachedByID
  local checked = {}
  for key in pairs(database) do
    -- plain items are keyed by their ID; gear by "g:ID:level" or "gr:ID:level" (priced per item level), which
    -- most writ orders are
    local id = tonumber(key) or tonumber(tostring(key):match("^%a+:(%d+)"))
    -- only items already loaded: asking about the rest would send the server thousands of requests
    if id and not checked[id] and (not cached or cached(id)) then
      checked[id] = true
      local name = C_Item.GetItemInfo(id)
      local order = name and wanted[name:lower()]
      if order then
        VendorSniperDB.writItems[order] = id
        wanted[name:lower()] = nil
      end
    end
  end
end

-- What this character pays to craft one of each item it knows the recipe of: itemID -> copper (only recipes
-- with every reagent priced). Also teaches item IDs by name from the recipes' outputs.
local function CraftCosts()
  local costs = {}
  for _, row in ipairs(VS.Crafting.GetRows()) do
    if row.output and row.unpriced == 0 and row.made and row.made > 0 then
      local each = row.cost / row.made
      if not costs[row.output] or each < costs[row.output] then
        costs[row.output] = each
      end
    end
    if row.name and row.output then
      VendorSniperDB.writItems = VendorSniperDB.writItems or {}
      VendorSniperDB.writItems[row.name] = VendorSniperDB.writItems[row.name] or row.output
    end
  end
  return costs
end

-- Each order's quest ("Craftsman's Writ: <item>"), by the crafted item's name, so the game can say whether this
-- character has done it (orders are one-time quests). From Wowhead's Forever quest list, Dec 2026: all 150,
-- including Artisan orders the order list above doesn't have yet.
local QUEST_IDS = {
  ["Advanced Target Dummy"] = 94281, ["Arcanite Skeleton Key"] = 94332, ["Azure Silk Hood"] = 94249,
  ["Barbaric Gloves"] = 94245, ["Big Bronze Bomb"] = 94236, ["Big Bronze Knife"] = 94227, ["Big Voodoo Mask"] = 94300,
  ["Big Voodoo Robe"] = 94301, ["Black Mageweave Vest"] = 94310, ["Blue Glittering Axe"] = 94272,
  ["Blue Overalls"] = 94248, ["Catseye Draught"] = 94260, ["Catseye Ultra Goggles"] = 94284,
  ["Cenarion Herb Bag"] = 94357, ["Chimeric Vest"] = 94348, ["Cindercloth Robe"] = 94314, ["Colorful Kilt"] = 94253,
  ["Comfortable Leather Hat"] = 94292, ["Crafted Solid Shot"] = 94237, ["Craftsman's Monocle"] = 94282,
  ["Crimson Silk Robe"] = 94306, ["Dark Iron Bomb"] = 94291, ["Dark Leather Shoulders"] = 94244,
  ["Dark Leather Tunic"] = 94241, ["Darkrune Gauntlets"] = 94330, ["Distilled Firewater"] = 94324,
  ["Draught of Detect Demon"] = 94319, ["Draught of Water Breathing"] = 94219, ["Dreamless Sleep Potion"] = 94317,
  ["Dusky Bracers"] = 94294, ["Earthen Silk Belt"] = 94315, ["Ebon Shiv"] = 94333, ["Elixir of Agility"] = 94266,
  ["Elixir of Defense"] = 94218, ["Elixir of Lesser Agility"] = 94216, ["Elixir of Ogre's Strength"] = 94004,
  ["Elixir of Wisdom"] = 94212, ["Enchanted Mageweave Pouch"] = 94308, ["Explosive Sheep"] = 94230,
  ["Felcloth Boots"] = 94356, ["Field Repair Bot 74A"] = 94339, ["Fine Leather Pants"] = 94239,
  ["Fire Goggles"] = 94287, ["Fire Protection Potion"] = 94263, ["Flash Bomb"] = 94286,
  ["Flask of Chromatic Resistance"] = 94321, ["Free Action Potion"] = 94215, ["Frost Protection Potion"] = 94256,
  ["Frostsaber Boots"] = 94351, ["Ghostweave Vest"] = 94359, ["Gift of Arthas"] = 94320,
  ["Gnomish Alarm-O-Bot"] = 94337, ["Gnomish Universal Remote"] = 94235, ["Goblin Jumper Cables XL"] = 94338,
  ["Goblin Land Mine"] = 94283, ["Goblin Rocket Fuel"] = 94265, ["Golden Rod"] = 94221, ["Golden Scale Coif"] = 94274,
  ["Golden Scale Gauntlets"] = 94278, ["Gordok Ogre Suit"] = 94344, ["Great Rage Potion"] = 94261,
  ["Greater Adept's Robe"] = 94254, ["Greater Fire Protection Potion"] = 94318, ["Green Iron Boots"] = 94228,
  ["Green Iron Gauntlets"] = 94226, ["Green Lens"] = 94335, ["Guardian Cloak"] = 94293,
  ["Gyromatic Micro-Adjuster"] = 94289, ["Heavy Bronze Mace"] = 94224, ["Heavy Leather Ball"] = 94238,
  ["Heavy Mithril Axe"] = 94279, ["Heavy Quiver"] = 94243, ["Heavy Scorpid Helm"] = 94349,
  ["Herbalist's Gloves"] = 94240, ["Huge Thorium Battleaxe"] = 94331, ["Imperial Plate Chest"] = 94329,
  ["Inlaid Mithril Cylinder"] = 94269, ["Iridescent Hammer"] = 94222, ["Lesser Invisibility Potion"] = 94257,
  ["Lesser Mana Potion"] = 94213, ["Lesser Stoneshield Potion"] = 94258, ["Lesser Troll's Blood Elixir"] = 94217,
  ["Lesser Wizard's Robe"] = 94247, ["Lifelike Mechanical Toad"] = 94336, ["Limited Invulnerability Potion"] = 94322,
  ["Mageweave Bag"] = 94304, ["Major Rejuvenation Potion"] = 94323, ["Mana Potion"] = 94262,
  ["Masterwork Target Dummy"] = 94334, ["Mechanical Dragonling"] = 94280, ["Mechanical Repair Kit"] = 94290,
  ["Minor Recombobulator"] = 94232, ["Mithril Frag Bomb"] = 94288, ["Mithril Spurs"] = 94328,
  ["Moonsight Rifle"] = 94231, ["Moonsteel Broadsword"] = 94273, ["Nature Protection Potion"] = 94259,
  ["Nightscape Shoulders"] = 94299, ["Orange Martial Shirt"] = 94312, ["Orcish War Leggings"] = 94327,
  ["Ornate Mithril Shoulders"] = 94271, ["Ornate Spyglass"] = 94229, ["Pearl-Handled Dagger"] = 94220,
  ["Phoenix Pants"] = 94251, ["Pilferer's Gloves"] = 94242, ["Potion of Demonslaying"] = 94316,
  ["Practice Lock"] = 94233, ["Quickdraw Quiver"] = 94297, ["Radiant Belt"] = 94326, ["Radiant Circlet"] = 94325,
  ["Red Mageweave Pants"] = 94311, ["Red Whelp Gloves"] = 94246, ["Red Woolen Boots"] = 94252,
  ["Rough Bronze Leggings"] = 94225, ["Runecloth Bag"] = 94353, ["Runecloth Boots"] = 94354,
  ["Runic Leather Bracers"] = 94350, ["Runic Leather Headband"] = 94346, ["Shadow Goggles"] = 94234,
  ["Shadow Oil"] = 94264, ["Shadow Protection Potion"] = 94214, ["Shadoweave Gloves"] = 94305,
  ["Shadoweave Mask"] = 94358, ["Shadoweave Robe"] = 94307, ["Silver Skeleton Key"] = 94223,
  ["Small Silk Pack"] = 94250, ["Sniper Scope"] = 94341, ["Solid Sharpening Stone"] = 94275, ["Soul Pouch"] = 94360,
  ["Spider Silk Slippers"] = 94255, ["Star Belt"] = 94309, ["Steel Plate Helm"] = 94268,
  ["Steel Weapon Chain"] = 94270, ["Swift Boots"] = 94298, ["Thick Leather Ammo Pouch"] = 94303,
  ["Tranquil Mechanical Yeti"] = 94342, ["Truesilver Rod"] = 94277, ["Truesilver Transformer"] = 94340,
  ["Turtle Scale Breastplate"] = 94302, ["Tuxedo Jacket"] = 94355, ["Unstable Trigger"] = 94285,
  ["Volcanic Breastplate"] = 94345, ["White Bandit Mask"] = 94313, ["Wicked Leather Bracers"] = 94347,
  ["Wicked Leather Pants"] = 94343, ["Wicked Mithril Blade"] = 94276, ["Wild Leather Helmet"] = 94295,
  ["Wild Leather Shoulders"] = 94296, ["Wildvine Potion"] = 94267, ["Wizardweave Turban"] = 94352,
}

local IsQuestDone = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted

-- One row per order: { orderID, name (the crafted item's, as the game gives it; English until it has loaded),
-- itemID (or nil), tier, tierLabel, rep, coin, customer, zone, amount, order (the order's auction price, or
-- nil), age, item (the cheapest way to get the crafted items, all of them, or nil), via ("AH", "vendor" or
-- "craft"), cost (order + items - coin), perRep, ownPerRep (the same for an order you already have: items -
-- coin), questID, done (this character has done the order) }. Sorted by perRep, then ownPerRep; orders already
-- done go last.
function Writs.GetRows()
  local crafts = CraftCosts()
  pcall(LearnFromAuctionator)
  local rows = {}
  for _, order in ipairs(ORDERS) do
    local tier = TIERS[order[3]]
    local row = {
      orderID = order[1], name = order[2], tier = order[3], tierLabel = tier.label, rep = tier.rep,
      coin = tier.coin, customer = order[4], zone = order[5], amount = order[6] or 1,
      order = VS.Prices.Auction(order[1]), age = VS.Prices.AgeDays(order[1]),
    }
    row.questID = QUEST_IDS[order[2]]
    row.done = row.questID and IsQuestDone and IsQuestDone(row.questID) or false
    row.itemID = ItemID(order[2])
    if row.itemID then
      row.name = C_Item.GetItemInfo(row.itemID) or row.name
      local price, source = VS.Prices.Cheapest(row.itemID)
      if not price then
        -- gear: Auctionator prices it per item level, which the item's link finds and its ID may not
        local _, link = C_Item.GetItemInfo(row.itemID)
        price = link and VS.Prices.AuctionByLink(link)
        source = price and "AH" or nil
      end
      local craft = crafts[row.itemID]
      if craft and (not price or craft < price) then
        price, source = craft, "craft"
      end
      if price then
        row.item, row.via = math.floor(price * row.amount + 0.5), source
      end
    end
    if row.item then
      row.ownPerRep = (row.item - row.coin) / row.rep
      if row.order then
        row.cost = row.order + row.item - row.coin
        row.perRep = row.cost / row.rep
      end
    end
    rows[#rows + 1] = row
  end
  table.sort(rows, function(a, b)
    if a.done ~= b.done then
      return b.done
    end
    if (a.perRep ~= nil) ~= (b.perRep ~= nil) then
      return a.perRep ~= nil
    end
    if a.perRep and a.perRep ~= b.perRep then
      return a.perRep < b.perRep
    end
    if (a.ownPerRep ~= nil) ~= (b.ownPerRep ~= nil) then
      return a.ownPerRep ~= nil
    end
    if a.ownPerRep and a.ownPerRep ~= b.ownPerRep then
      return a.ownPerRep < b.ownPerRep
    end
    return a.name < b.name
  end)
  return rows
end

-- Opens Auctionator's Shopping tab with a search for the order and the crafted item (the auction house must be
-- open).
function Writs.Search(row)
  if VS.Scan.IsReceiving() then
    -- a search replaces the browse results the scan is reading, which would leave it stuck at 93%
    VS.Print("wait until the scan reaches 95%, then click again (a search now would break the scan).")
    return
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.MultiSearchAdvanced) then
    VS.Print("Auctionator's search isn't available.")
    return
  end
  -- the names must be the game's own (the auction house is searched in the player's language), so nothing is
  -- searched until they've loaded
  local searchItem = row.itemID and row.via ~= "vendor"
  local orderName = C_Item.GetItemInfo(row.orderID)
  local itemName = searchItem and C_Item.GetItemInfo(row.itemID)
  if not orderName or (searchItem and not itemName) then
    C_Item.RequestLoadItemDataByID(row.orderID)
    if searchItem then
      C_Item.RequestLoadItemDataByID(row.itemID)
    end
    VS.Print("the names of this order's items are still loading: click again in a moment.")
    return
  end
  local terms = { { searchString = orderName, isExact = true } }
  if itemName then
    terms[2] = { searchString = itemName, isExact = true, quantity = row.amount }
  end
  local ok, err = pcall(api.MultiSearchAdvanced, VS.callerID, terms)
  if not ok then
    VS.Print("Auctionator's search failed: %s", tostring(err))
  end
end
