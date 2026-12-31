-- The demo save the marketing images show: two weeks of a made-up player's farm,
-- written through the same model calls the tracker makes (src/Run.lua), so every
-- figure on screen is worked out by the addon itself.
--
-- Demo.Fill(world), after ADDON_LOADED (it writes into world.ns.db, the table
-- LoadSaved installed) and before PLAYER_LOGIN. It also fills world.state: the
-- player, their money, the instance they stand in, and items / auction for every
-- item looted, so links, tooltips and auction prices resolve.
--
-- What it holds: six evenings between Dec 16 and Dec 30 2026, three of them in the
-- week of the last one (Mon Dec 28, Tue Dec 29, Wed Dec 30). Coinsworth (a rogue
-- herbalist: pickpocket, boxes, herbs) farms Maraudon's route; the alt Tillwell
-- skins there one evening; the alt Pennyroyal mines through a few Blackrock Spire
-- and Dire Maul runs, in two sessions (a Spire one, then a "2 dungeons" one). The
-- last evening is still going at World.NOW: Coinsworth is inside the third run of
-- it, just after Rotgrip died. Clear times improve from about 12:20 to 10:30,
-- with one record at 9:11; one Blade of Eternal Darkness.
--
-- The same every time: one seeded generator (Park-Miller, seed 1337, never
-- math.random), and nothing walks a table with pairs.
--
-- Item ids and names are the game's (boss drops as AtlasLoot lists them). Vendor
-- prices of the Maraudon items are the ones the tracker recorded in real runs; the
-- rest (Spire, Dire Maul, herbs, ore, the Blade) and every auction price are
-- plausible guesses. Drops follow the real runs: Princess Theradras gives one or
-- two blues, Gizlock and Rotgrip one each nearly always, so a clear is worth about
-- 10g at the vendor, as in the real save; gold an hour falls where that and the
-- clear times put it. Names of people are made up.

local Demo = {}

Demo.SEED = 1337
Demo.PLAYER = "Coinsworth"
Demo.REALM = "Forever"
Demo.MONEY = 12043715 -- 1204g 37s 15c

local DAY = 86400
local GREY_PRICE = 700 -- copper: about what a common Maraudon grey sells for (155 to 903)
-- Wednesday Dec 30 2026 21:30 UTC: the evening the pictures show (World.NOW).
Demo.NOW = 1798666200
local NOW = Demo.NOW
local MIDNIGHT = NOW - (21 * 3600 + 30 * 60) -- as that day began

-- A multiplicative LCG (Park and Miller's minimal standard): every product stays
-- under 2^53, so it is exact in Lua's doubles.
local function Generator(seed)
	local x = seed
	local g = {}
	function g.Next()
		x = x * 16807 % 2147483647
		return x
	end
	function g.Float()
		return g.Next() / 2147483647
	end
	function g.Int(lo, hi)
		return lo + g.Next() % (hi - lo + 1)
	end
	function g.Chance(p)
		return g.Float() < p
	end
	-- From { { weight, value }, ... }.
	function g.Weighted(list)
		local total = 0
		for _, entry in ipairs(list) do
			total = total + entry[1]
		end
		local roll = g.Float() * total
		for _, entry in ipairs(list) do
			roll = roll - entry[1]
			if roll < 0 then
				return entry[2]
			end
		end
		return list[#list][2]
	end
	return g
end

-- id -> { name, quality, class, subclass, equip, vendor price, bind, auction }.
-- bind 1 is bind on pickup (no auction price), 2 bind on equip.
local W, A = "INVTYPE_WEAPON", "INVTYPE_2HWEAPON"
local ITEMS = {
	-- Greys
	[770] = { "Pointy Crocolisk Tooth", 0, 15, 0, nil, 316 },
	[4552] = { "Smooth Stone Chip", 0, 15, 0, nil, 530 },
	[4554] = { "Shiny Polished Stone", 0, 15, 0, nil, 708 },
	[4555] = { "Thick Scaly Tail", 0, 15, 0, nil, 155 },
	[4556] = { "Speckled Shell Fragment", 0, 15, 0, nil, 903 },
	[5569] = { "Seaweed", 0, 15, 0, nil, 203 },
	[3944] = { "Twill Belt", 0, 4, 1, "INVTYPE_WAIST", 2277 },
	[4005] = { "Overlinked Chain Pants", 0, 4, 3, "INVTYPE_LEGS", 3477 },
	[3951] = { "Twill Vest", 0, 4, 1, "INVTYPE_CHEST", 5897 },
	[4021] = { "Blunting Mace", 0, 2, 4, W, 7198 },
	[13821] = { "Bulky Maul", 0, 2, 5, A, 17993 },
	[13817] = { "Tapered Greatsword", 0, 2, 8, A, 18796 },
	[13819] = { "Balanced War Axe", 0, 2, 1, A, 19880 },
	-- Whites: materials, food, potions, boxes
	[274964] = { "Mote of Unstable Magic", 1, 7, 12, nil, 200, 1 },
	[7912] = { "Solid Stone", 1, 7, 7, nil, 100, 0, 250 },
	[4338] = { "Mageweave Cloth", 1, 7, 5, nil, 250, 0, 395 },
	[14047] = { "Runecloth", 1, 7, 5, nil, 400, 0, 620 },
	[8150] = { "Deeprock Salt", 1, 7, 6, nil, 250, 0, 400 },
	[7067] = { "Elemental Earth", 1, 7, 10, nil, 400, 0, 7999 },
	[7973] = { "Big-mouth Clam", 1, 15, 0, nil, 46 },
	[7974] = { "Zesty Clam Meat", 1, 7, 8, nil, 50, 0, 110 },
	[3712] = { "Turtle Meat", 1, 7, 8, nil, 87, 0, 260 },
	[3928] = { "Superior Healing Potion", 1, 0, 1, nil, 250, 0, 320 },
	[16885] = { "Heavy Junkbox", 1, 15, 0, nil, 0 },
	-- Gathered
	[8838] = { "Sungrass", 1, 7, 9, nil, 60, 0, 520 },
	[8831] = { "Purple Lotus", 1, 7, 9, nil, 300, 0, 720 },
	[8845] = { "Ghost Mushroom", 1, 7, 9, nil, 150, 0, 1350 },
	[4304] = { "Thick Leather", 1, 7, 6, nil, 300, 0, 492 },
	[8170] = { "Rugged Leather", 1, 7, 6, nil, 500, 0, 1414 },
	[8169] = { "Thick Hide", 1, 7, 6, nil, 500, 0, 644 },
	[10620] = { "Thorium Ore", 1, 7, 7, nil, 250, 0, 2150 },
	[12365] = { "Dense Stone", 1, 7, 7, nil, 250, 0, 900 },
	[7911] = { "Truesilver Ore", 1, 7, 7, nil, 500, 0, 3600 },
	-- Greens and gems, bind on equip
	[5498] = { "Small Lustrous Pearl", 2, 7, 11, nil, 200, 0, 248 },
	[5500] = { "Iridescent Pearl", 2, 7, 11, nil, 750, 0, 919 },
	[7971] = { "Black Pearl", 2, 7, 11, nil, 1000, 0, 1386 },
	[7910] = { "Star Ruby", 2, 7, 11, nil, 5000, 0, 6200 },
	[14277] = { "Gaea's Tunic of the Whale", 2, 4, 1, "INVTYPE_CHEST", 10131, 2, 12300 },
	[15981] = { "Lunar Sphere of Agility", 2, 4, 0, "INVTYPE_HOLDABLE", 7215, 2, 10321 },
	[14661] = { "Keeper's Cord", 2, 4, 2, "INVTYPE_WAIST", 5461, 2, 10766 },
	[14794] = { "Protector Ankleguards", 2, 4, 3, "INVTYPE_FEET", 10563, 2, 13044 },
	[15245] = { "Vorpal Dagger of the Channeler", 2, 2, 15, W, 23284, 2, 39900 },
	-- Maraudon's route bosses (bind on pickup): Princess Theradras
	[17714] = { "Bracers of the Stone Princess", 3, 4, 3, "INVTYPE_WRIST", 10721, 1 },
	[17713] = { "Blackstone Ring", 3, 4, 0, "INVTYPE_FINGER", 14295, 1 },
	[17711] = { "Elemental Rockridge Leggings", 3, 4, 3, "INVTYPE_LEGS", 25016, 1 },
	[17707] = { "Gemshard Heart", 3, 4, 0, "INVTYPE_NECK", 14295, 1 },
	[17710] = { "Charstone Dirk", 3, 2, 15, W, 35737, 1 },
	[17715] = { "Eye of Theradras", 3, 4, 1, "INVTYPE_HEAD", 10721, 1 },
	[17766] = { "Princess Theradras' Scepter", 3, 2, 4, "INVTYPE_2HWEAPON", 44671, 1 },
	[17780] = { "Blade of Eternal Darkness", 4, 2, 15, W, 61875, 1 },
	-- Tinkerer Gizlock
	[17718] = { "Gizlock's Hypertech Buckler", 3, 4, 6, "INVTYPE_SHIELD", 21577, 1 },
	[17717] = { "Megashot Rifle", 3, 2, 3, "INVTYPE_RANGEDRIGHT", 25285, 1 },
	[17719] = { "Inventor's Focal Sword", 3, 2, 7, W, 33714, 1 },
	-- Rotgrip
	[17732] = { "Rotgrip Mantle", 3, 4, 1, "INVTYPE_SHOULDER", 10114, 1 },
	[17730] = { "Gatorbite Axe", 3, 2, 1, A, 42142, 1 },
	[17728] = { "Albino Crocscale Boots", 3, 4, 2, "INVTYPE_FEET", 12676, 1 },
	-- Lower Blackrock Spire (bind on equip)
	[13166] = { "Slamshot Shoulders", 3, 4, 4, "INVTYPE_SHOULDER", 16210, 2, 26000 },
	[13170] = { "Skyshroud Leggings", 3, 4, 1, "INVTYPE_LEGS", 18904, 2, 23500 },
	[13167] = { "Fist of Omokk", 3, 2, 5, A, 49120, 2, 52000 },
	[13143] = { "Mark of the Dragon Lord", 3, 4, 0, "INVTYPE_FINGER", 20735, 2, 39000 },
	[13162] = { "Reiver Claws", 3, 4, 4, "INVTYPE_HAND", 9962, 2, 15500 },
	[13148] = { "Chillpike", 3, 2, 6, A, 53381, 2, 56000 },
	-- Dire Maul East
	[18317] = { "Tempest Talisman", 3, 4, 0, "INVTYPE_NECK", 13750, 1 },
	[18322] = { "Waterspout Boots", 3, 4, 1, "INVTYPE_FEET", 10380, 1 },
	[18325] = { "Felhide Cap", 3, 4, 2, "INVTYPE_HEAD", 11870, 1 },
	[18302] = { "Band of Vigor", 3, 4, 0, "INVTYPE_FINGER", 13750, 1 },
	[18328] = { "Shadewood Cloak", 3, 4, 1, "INVTYPE_CLOAK", 12125, 1 },
	[18312] = { "Energized Chestplate", 3, 4, 3, "INVTYPE_CHEST", 22950, 1 },
	[18321] = { "Energetic Rod", 3, 2, 4, W, 41120, 1 },
}

-- Maraudon's trash that leaves a corpse to loot (Data's mob names), and which of
-- it can be skinned.
local MOBS = { 11783, 11784, 12206, 12207, 13141, 13142, 13323 }
local SKINNABLE = { [12207] = true, [13323] = true }
local ROGUE = { [Demo.PLAYER] = true } -- picks pockets and opens junkboxes

-- What a Maraudon corpse drops.
local GREYS = {
	{ 30, 770 }, { 18, 4552 }, { 14, 4554 }, { 14, 4555 }, { 10, 4556 }, { 12, 5569 },
	{ 4, 3944 }, { 3, 4005 }, { 3, 3951 }, { 3, 4021 }, { 0.5, 13821 }, { 0.5, 13817 }, { 0.5, 13819 },
}
local WHITES = { { 30, 7912 }, { 22, 4338 }, { 14, 8150 }, { 16, 7973 }, { 6, 3712 }, { 3, 3928 }, { 1, 7067 } }
local GREENS = { { 1, 14277 }, { 1, 15981 }, { 1, 14661 }, { 1, 14794 }, { 1, 15245 }, { 3, 7910 } }
local CLAM = { { 60, 7974 }, { 25, 5498 }, { 10, 5500 }, { 5, 7971 } }
local HERBS = { { 50, 8838 }, { 30, 8831 }, { 20, 8845 } }
local SKINS = { { 55, 4304 }, { 35, 8170 }, { 10, 8169 } }

local PRINCESS = {
	{ 12, 17714 }, { 10, 17713 }, { 8, 17711 }, { 8, 17707 }, { 6, 17710 }, { 8, 17715 }, { 5, 17766 },
}
local GIZLOCK = { { 1, 17718 }, { 1, 17717 }, { 1, 17719 } }
local ROTGRIP = { { 1, 17732 }, { 1, 17730 }, { 1, 17728 } }

local ROTGRIP_ID, GIZLOCK_ID, PRINCESS_ID = 13596, 13601, 12201

-- The Spire's and Dire Maul's trash in these runs: { creature id, name }.
local TRASH_NAMES = {
	{ 9583, "Bloodaxe Veteran" }, { 9692, "Bloodaxe Raider" }, { 9693, "Bloodaxe Evoker" },
	{ 9716, "Bloodaxe Warmonger" }, { 9717, "Bloodaxe Summoner" },
	{ 11451, "Wildspawn Satyr" }, { 11454, "Wildspawn Betrayer" }, { 11458, "Petrified Treant" },
	{ 11459, "Ironbark Protector" }, { 13022, "Whip Lasher" },
}

-- Blackrock Spire and Dire Maul: the bosses killed, in order, with what each drops.
local BRS = {
	{ 9196, { { 1, 13166 }, { 1, 13170 }, { 1, 13167 } } },
	{ 9237, nil },
	{ 9568, { { 1, 13143 }, { 1, 13162 }, { 1, 13148 } } },
}
local DIRE = {
	{ 11490, nil },
	{ 13280, { { 1, 18317 }, { 1, 18322 } } },
	{ 14327, { { 1, 18325 }, { 1, 18302 } } },
	{ 11492, { { 1, 18328 }, { 1, 18312 }, { 1, 18321 } } },
}

function Demo.Fill(world)
	local ns = world.ns
	local Run, Data = ns.Run, ns.Data
	local db = ns.db
	local g = Generator(Demo.SEED)
	local items, auction = {}, {}
	world.state.items, world.state.auction = items, auction

	local function Note(id)
		local item = ITEMS[id]
		if not items[id] then
			items[id] = {
				name = item[1], quality = item[2], class = item[3], subclass = item[4], equip = item[5] or "",
				price = item[6], bind = item[7] or 0, level = 50, minLevel = 45, stack = item[2] <= 1 and 20 or 1,
			}
			if item[8] then
				auction[id] = item[8]
			end
		end
		return item
	end

	-- The looting a run does: ctx = { key, char, instance, copy, t, spawn }.
	local function Loot(ctx, id, count, source, kind)
		local item = Note(id)
		local bind = item[7] or 0
		local run = Run.Loot(db, ctx.t, {
			id = id, name = item[1], quality = item[2], count = count or 1, value = item[6],
			ah = bind ~= 1 and bind ~= 4 and item[8] or nil, bind = bind, kind = kind, source = source,
			class = item[3], subclass = item[4], slot = item[5] or "",
		})
		-- As the tracker does: a grey looted inside is one the trash can may take.
		if item[2] == 0 and run and run.inside then
			ns.Junk.Note(id)
		end
	end

	local function Coin(ctx, copper, source)
		Run.Money(db, ctx.t, copper, false, { [source] = copper })
	end

	local function Corpse(ctx, npc, bosses)
		ctx.spawn = ctx.spawn + g.Int(1, 40)
		local guid = string.format("Creature-0-4372-%d-%d-%d-%010X", ctx.instance, ctx.copy, npc, ctx.spawn)
		if not ctx.copied then
			ctx.copied = true
			Run.Copy(db, ctx.t, tostring(ctx.copy), "creature", ctx.instance)
		end
		local _, bossIDs = Run.Corpses(db, ctx.t, { { guid = guid, npc = npc } }, bosses)
		for _, boss in ipairs(bossIDs) do
			Run.BossLooted(db, ctx.t, boss)
		end
	end

	local function Fight(ctx, seconds)
		Run.CombatStart(db, ctx.t)
		ctx.t = ctx.t + seconds
		Run.CombatEnd(db, ctx.t)
	end

	local function Gather(ctx, kind, pool, lo, hi)
		ctx.t = ctx.t + g.Int(3, 6)
		Run.Gathered(db, ctx.t, kind)
		Loot(ctx, g.Weighted(pool), g.Int(lo, hi), "other", kind)
	end

	-- A pack of trash: pockets picked, the pull, its corpses looted.
	local function Pack(ctx, mobs, coin, profs)
		if ROGUE[ctx.char] then
			for _ = 1, g.Int(1, 2) do
				ctx.t = ctx.t + g.Int(2, 5)
				Run.Picked(db, ctx.t)
				Coin(ctx, g.Int(180, 640), "pick")
				if g.Chance(0.08) then
					Loot(ctx, 16885, 1, "pick")
					ctx.junkbox = (ctx.junkbox or 0) + 1
				end
			end
		end
		local count = g.Int(1, 3)
		Fight(ctx, g.Int(18, 40))
		for _ = 1, count do
			local npc = mobs[g.Int(1, #mobs)]
			ctx.t = ctx.t + g.Int(2, 4)
			Corpse(ctx, npc)
			if g.Chance(0.5) then
				Coin(ctx, g.Int(coin[1], coin[2]), "mob")
			end
			if g.Chance(0.35) then
				Loot(ctx, g.Weighted(GREYS), 1, "mob")
			end
			if g.Chance(0.3) then
				Loot(ctx, g.Weighted(WHITES), g.Int(1, 2), "mob")
			end
			if g.Chance(0.02) then
				Loot(ctx, g.Weighted(GREENS), 1, "mob")
			end
			if profs.skin and SKINNABLE[npc] then
				Gather(ctx, "skin", SKINS, 1, 2)
			end
		end
	end

	-- Boxes opened from the bags, inside: clams from the mobs, junkboxes picked.
	local function Boxes(ctx)
		if g.Chance(0.25) then
			ctx.t = ctx.t + g.Int(2, 4)
			Run.Boxed(db, ctx.t)
			Loot(ctx, g.Weighted(CLAM), 1, "box")
		end
		if (ctx.junkbox or 0) > 0 then
			ctx.junkbox = ctx.junkbox - 1
			ctx.t = ctx.t + g.Int(2, 4)
			Run.Boxed(db, ctx.t)
			Coin(ctx, g.Int(3000, 6000), "box")
			if g.Chance(0.4) then
				Loot(ctx, 3928, 1, "box")
			end
		end
	end

	local function Boss(ctx, id, fight, route)
		Run.BossStart(db, ctx.t - fight, id)
		Run.CombatStart(db, ctx.t - fight)
		Run.BossKill(db, ctx.t, id, Data.Get(ctx.key, db).bosses[id], route)
		Run.CombatEnd(db, ctx.t)
	end

	local function BossLoot(ctx, id, coin, pool, chance)
		ctx.t = ctx.t + g.Int(4, 9)
		Corpse(ctx, id, Data.Get(ctx.key, db).bosses)
		if coin then
			Coin(ctx, g.Int(coin[1], coin[2]), "boss")
		end
		if pool and g.Chance(chance or 1) then
			Loot(ctx, g.Weighted(pool), 1, "boss")
		end
	end

	local function Enter(ctx, key, t)
		local d = Data.Get(key, db)
		ctx.key, ctx.instance, ctx.t, ctx.copied = key, d.instanceID, t, false
		ctx.copy, ctx.spawn = g.Int(1000, 9999), g.Int(100000, 900000)
		Run.Enter(db, t, ctx.char, false, key)
	end

	local function Out(ctx, t)
		ctx.t = math.max(ctx.t, t)
		Run.Leave(db, ctx.t)
		Run.Reset(db)
	end

	-- One run of the Maraudon farm, cleared in `clear` seconds. With `open` it
	-- stops just after Rotgrip's loot, still inside.
	local function Maraudon(ctx, t0, clear, extra)
		extra = extra or {}
		local route = Data.Route(db, "maraudon")
		Enter(ctx, "maraudon", t0)
		local packs = g.Int(6, 9)
		for i = 1, packs do
			ctx.t = math.max(ctx.t, t0 + math.floor(clear * (0.04 + 0.6 * (i - 1) / packs)))
			Pack(ctx, MOBS, { 250, 950 }, ctx.profs)
			if ctx.profs.herb and g.Chance(0.4) then
				Gather(ctx, "herb", HERBS, 1, 3)
			end
			if i == extra.death then
				Run.Death(db, ctx.t)
			end
		end
		Boxes(ctx)
		-- Rotgrip is pulled first and dragged to Gizlock: the two fights overlap.
		ctx.t = math.max(ctx.t + 20, t0 + math.floor(clear * 0.77))
		if extra.open then
			Boss(ctx, ROTGRIP_ID, g.Int(38, 55), route)
			BossLoot(ctx, ROTGRIP_ID, nil, ROTGRIP, 0.95)
			return
		end
		Run.BossStart(db, ctx.t - 50, ROTGRIP_ID)
		Run.BossStart(db, ctx.t - 44, GIZLOCK_ID)
		Run.CombatStart(db, ctx.t - 50)
		Run.BossKill(db, ctx.t, ROTGRIP_ID, "Rotgrip", route)
		Run.BossKill(db, ctx.t + 12, GIZLOCK_ID, "Tinkerer Gizlock", route)
		Run.CombatEnd(db, ctx.t + 12)
		ctx.t = ctx.t + 12
		BossLoot(ctx, ROTGRIP_ID, nil, ROTGRIP, 0.95)
		BossLoot(ctx, GIZLOCK_ID, { 1500, 2800 }, GIZLOCK, 0.95)
		if g.Chance(0.6) then
			Loot(ctx, 274964, g.Int(1, 6), "boss")
		end
		ctx.t = math.max(ctx.t + 90, t0 + clear)
		Boss(ctx, PRINCESS_ID, g.Int(70, 95), route)
		BossLoot(ctx, PRINCESS_ID, { 2500, 5000 }, extra.epic and { { 1, 17780 } } or PRINCESS, 1)
		-- A second blue from her table, about every other run.
		if g.Chance(0.55) then
			Loot(ctx, g.Weighted(PRINCESS), 1, "boss")
		end
		if ctx.profs.herb and g.Chance(0.5) then
			Gather(ctx, "herb", HERBS, 1, 2)
		end
		-- Drops placed by hand: they take nothing from the generator.
		for _, id in ipairs(extra.finds or {}) do
			Loot(ctx, id, 1, "mob")
		end
		Out(ctx, t0 + clear + g.Int(55, 110))
	end

	-- A run of a dungeon with no route: the bosses killed along the way, timed to
	-- the exit.
	local function Spire(ctx, key, t0, length, bosses, mobs)
		Enter(ctx, key, t0)
		local route = Data.Route(db, key)
		local step = length / (#bosses + 1)
		for i, boss in ipairs(bosses) do
			for _ = 1, g.Int(3, 5) do
				ctx.t = math.max(ctx.t, t0 + math.floor(step * (i - 1)) + 20)
				Pack(ctx, mobs, { 2200, 4800 }, ctx.profs)
				if ctx.profs.mine and g.Chance(0.25) then
					Gather(ctx, "mine", { { 60, 10620 }, { 25, 12365 }, { 15, 7911 } }, 1, 3)
				end
			end
			ctx.t = math.max(ctx.t + 30, t0 + math.floor(step * i))
			Boss(ctx, boss[1], g.Int(40, 80), route)
			BossLoot(ctx, boss[1], { 5000, 9000 }, boss[2], 0.6)
			if g.Chance(0.35) then
				Loot(ctx, 14047, g.Int(1, 3), "boss")
			end
		end
		Out(ctx, t0 + length)
	end

	-- A stop at a vendor, as the tracker reports one: the sale, the repair bill
	-- (which also arrives as money spent), and water and powders bought.
	local function Vendor(t, sold)
		Run.Money(db, t, sold, true)
		local repair = g.Int(14000, 32000)
		Run.Repair(db, t, repair)
		Run.Money(db, t, -repair, true)
		Run.Money(db, t, -g.Int(1200, 4800), true)
	end

	-- The panel's trash can, a click a stack: cheap greys the open run looted.
	local function Destroy(t)
		for _, id in ipairs({ 4555, 5569, 770 }) do
			local entry = db.open.loot and db.open.loot[id]
			if entry then
				Run.Destroyed(db, t, entry.n, ITEMS[id][6], ITEMS[id][6], id)
			end
		end
	end

	-- After the last run: the vendor and the session's end.
	local function Wrap(ctx, sold)
		ctx.t = ctx.t + g.Int(150, 260)
		Vendor(ctx.t, sold)
		ctx.t = ctx.t + g.Int(60, 120)
		Run.EndSession(db, ctx.t)
	end

	-- What an evening sells at the vendor: the kept drops (run.items: rare or
	-- valuable ones) that have no auction price, and every grey at GREY_PRICE
	-- (greys are only counted, not kept one by one), over the runs from `first`
	-- on and the open run.
	local function Sellable(first)
		local runs = {}
		for i = first, #db.runs do
			runs[#runs + 1] = db.runs[i]
		end
		runs[#runs + 1] = db.open
		local total = 0
		for _, run in ipairs(runs) do
			for _, entry in ipairs(run.items or {}) do
				total = total + (entry.ah and 0 or entry.value * entry.count)
			end
			total = total + ((run.quality or {})[0] or 0) * GREY_PRICE
		end
		return total
	end

	local function Clear(mean)
		return math.max(570, math.min(840, mean + g.Int(-75, 75)))
	end

	local function Session(char, start, profs)
		return { char = char, t = start, profs = profs }
	end

	db.profs[Demo.PLAYER] = { herb = true }
	db.profs.Tillwell = { skin = true }
	db.profs.Pennyroyal = { mine = true }

	-- Names for the Spire and Dire Maul trash, which Data has none for. The game's
	-- names (as ForeverDungeonJournal lists them); db.npcNames is where a save
	-- keeps them (/stackin mobs reads it).
	for _, npc in ipairs(TRASH_NAMES) do
		db.npcNames[npc[1]] = npc[2]
	end

	-- One evening on Maraudon: `count` runs from `start`, each cleared near `mean`.
	local function Evening(char, start, count, mean, profs, extra)
		local ctx = Session(char, start, profs)
		local first = #db.runs + 1
		local t = start
		for i = 1, count do
			local clear = (extra[i] and extra[i].clear) or Clear(mean)
			Maraudon(ctx, t, clear, extra[i])
			t = ctx.t + g.Int(65, 115) -- the reset, and back in
		end
		Wrap(ctx, Sellable(first))
	end

	local herb, skin, mine = { herb = true }, { skin = true }, { mine = true }

	Evening(Demo.PLAYER, MIDNIGHT - 14 * DAY + 19 * 3600 + 5 * 60, 10, 740, herb, { [4] = { death = 3 } })
	Evening("Tillwell", MIDNIGHT - 11 * DAY + 20 * 3600 + 20 * 60, 7, 710, skin, {})
	Evening(Demo.PLAYER, MIDNIGHT - 8 * DAY + 18 * 3600 + 40 * 60, 10, 670, herb, { [7] = { epic = true } })

	Evening(Demo.PLAYER, MIDNIGHT - 2 * DAY + 17 * 3600 + 30 * 60, 12, 640, herb, { [6] = { clear = 551 } })

	do -- Pennyroyal's evening: Lower Blackrock Spire, then Dire Maul East
		local ctx = Session("Pennyroyal", MIDNIGHT - 1 * DAY + 19 * 3600 + 15 * 60, mine)
		local first = #db.runs + 1
		local spire = { 9583, 9692, 9693, 9716, 9717 }
		local dire = { 11451, 11454, 11458, 11459, 13022 }
		for i = 1, 3 do
			Spire(ctx, "brs", ctx.t, g.Int(1380, 1620), BRS, spire)
			ctx.t = ctx.t + g.Int(80, 140)
			if i == 2 then
				-- The panel's flag, pressed between runs: the evening is two
				-- sessions, so the picker has a Spire one and a "2 dungeons" one.
				Run.EndSession(db, ctx.t)
			end
		end
		for _ = 1, 3 do
			Spire(ctx, "dire", ctx.t, g.Int(1080, 1300), DIRE, dire)
			ctx.t = ctx.t + g.Int(80, 140)
		end
		Wrap(ctx, Sellable(first))
	end

	do -- Tonight: two runs done, the third under way at NOW
		-- Each run ends at most 110 s after its clear, so the third starts by
		-- NOW - 600 and Rotgrip (77% into a 12:00 run) dies before NOW.
		local clears = { Clear(630), Clear(630) }
		local gaps = { g.Int(80, 120), g.Int(80, 120) }
		local start = NOW - 600 - (clears[1] + 110 + gaps[1]) - (clears[2] + 110 + gaps[2])
		local ctx = Session(Demo.PLAYER, start, herb)
		local t = start
		local first = #db.runs + 1
		for i = 1, 2 do
			-- Three greens in the second run put tonight about a tenth over all time.
			Maraudon(ctx, t, clears[i], i == 2 and { finds = { 15981, 14661, 14794 } } or nil)
			if i == 1 then
				-- Between runs: greys thrown out, then the bags sold.
				Destroy(ctx.t + 20)
				Vendor(ctx.t + 45, Sellable(first))
			end
			t = ctx.t + gaps[i]
		end
		Maraudon(ctx, t, 720, { open = true })
	end

	world.state.player = { name = Demo.PLAYER, realm = Demo.REALM, faction = "Horde" }
	world.state.money = Demo.MONEY
	world.state.instance = { name = "Maraudon", type = "party", mapID = 349, difficulty = 1 }
end

return Demo
