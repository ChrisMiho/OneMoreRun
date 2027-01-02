local _, ns = ...

-- What the tracker knows about the dungeons. No game calls (spec/Data_spec.lua).
--
-- Bosses are keyed by creature (NPC) id everywhere; `encounters` maps the id the
-- encounter events give to that key. Ids are the ones DBM-Party-Vanilla and
-- ForeverDungeonJournal use for this client (read as facts; no code copied).
-- Encounter ids seen firing on this account: Maraudon, Uldaman, ZF, ST, BRD,
-- BRS, Scholomance, Deadmines and SM Graveyard / Library. The rest come from
-- DBM and may be wrong on Forever: a boss whose encounter id is not here is
-- learned when it is fought (Data.Learn), keyed "e<encounter id>", so a wrong
-- or missing id costs a name, never the kill.
--
-- Four instance ids cover more than one wing. SM's wings are separate dungeons,
-- told apart by the player's map id (`map`). Dire Maul, Blackrock Spire and
-- Stratholme are one dungeon each, with the wing in each boss's name, so one
-- route can be any mix (a Dire Maul East jump run ticks three East bosses).

local Data = {}
ns.Data = Data

-- A dungeon from a compact boss list: { npc, name, encounter id or nil, rare }.
local function Dungeon(key, name, instanceID, list, extra)
	local d = { key = key, name = name, instanceID = instanceID, bosses = {}, encounters = {}, order = {}, rare = {} }
	for _, boss in ipairs(list) do
		local npc, bossName, encounter, rare = boss[1], boss[2], boss[3], boss[4]
		d.bosses[npc] = bossName
		d.order[#d.order + 1] = npc
		if encounter then
			d.encounters[encounter] = npc
		end
		if rare then
			d.rare[npc] = true
		end
	end
	for k, v in pairs(extra or {}) do
		d[k] = v
	end
	return d
end

local R = true -- marks a rare or summoned boss (usually no encounter events)

-- Every dungeon the Route tab offers, in list order (low to high, then Forever's own).
Data.dungeons = {
	Dungeon("rfc", "Ragefire Chasm", 389, {
		{ 11517, "Oggleflint", 2732 }, { 11520, "Taragaman the Hungerer", 2733 },
		{ 11518, "Jergosh the Invoker", 2734 }, { 11519, "Bazzalan", 2735 },
	}),
	Dungeon("wc", "Wailing Caverns", 43, {
		{ 3669, "Lord Cobrahn", 586 }, { 3671, "Lady Anacondra", 585 }, { 3653, "Kresh", 587 },
		{ 3670, "Lord Pythas", 588 }, { 3674, "Skum", 589 }, { 3673, "Lord Serpentis", 590 },
		{ 5775, "Verdan the Everliving", 591 }, { 3654, "Mutanus the Devourer", 592 },
		{ 5912, "Deviate Faerie Dragon", nil, R },
	}),
	Dungeon("vc", "The Deadmines", 36, {
		{ 644, "Rhahk'Zor", 2741 }, { 3586, "Miner Johnson", 3676, R }, { 643, "Sneed", 2742 },
		{ 1763, "Gilnid", 2743 }, { 646, "Mr. Smite", 2745 }, { 647, "Captain Greenskin", 2744 },
		{ 639, "Edwin VanCleef", 2747 }, { 645, "Cookie", 2746 },
	}),
	Dungeon("sfk", "Shadowfang Keep", 33, {
		{ 3914, "Rethilgore", 2748 }, { 3886, "Razorclaw the Butcher", 2749 },
		{ 3887, "Baron Silverlaine", 2750 }, { 4278, "Commander Springvale", 2751 },
		{ 4279, "Odo the Blindwatcher", 2752 }, { 3872, "Deathsworn Captain", nil, R },
		{ 4274, "Fenrus the Devourer", 2753 }, { 3927, "Wolf Master Nandos", 2754 },
		{ 4275, "Archmage Arugal", 2755 },
	}),
	Dungeon("bfd", "Blackfathom Deeps", 48, {
		{ 4887, "Ghamoo-ra", 2916 }, { 4831, "Lady Sarevess", 2915 }, { 6243, "Gelihast", 2914 },
		{ 12902, "Lorgus Jett", nil, R }, { 4830, "Old Serra'kis", 2912 },
		{ 4832, "Twilight Lord Kelris", 2911 }, { 4829, "Aku'mai", 2910 },
	}),
	Dungeon("stocks", "The Stockade", 34, {
		{ 1696, "Targorr the Dread", 2756 }, { 1666, "Kam Deepfury", 2757 }, { 1717, "Hamhock", 2758 },
		{ 1663, "Dextren Ward", 2759 }, { 1716, "Bazil Thredd", 2760 }, { 1720, "Bruegal Ironknuckle", nil, R },
	}),
	Dungeon("gnomer", "Gnomeregan", 90, {
		{ 7361, "Grubbis", 2768 }, { 7079, "Viscous Fallout", 2769 }, { 6235, "Electrocutioner 6000", 2770 },
		{ 6229, "Crowd Pummeler 9-60", 2771 }, { 6228, "Dark Iron Ambassador", nil, R },
		{ 7800, "Mekgineer Thermaplugg", 2772 },
	}),
	Dungeon("rfk", "Razorfen Kraul", 47, {
		{ 6168, "Roogug", 2773 }, { 4424, "Aggem Thorncurse", 2774 }, { 4428, "Death Speaker Jargba", 2775 },
		{ 4420, "Overlord Ramtusk", 2776 }, { 4425, "Blind Hunter", nil, R }, { 4842, "Earthcaller Halmgar", nil, R },
		{ 4422, "Agathelos the Raging", 2777 }, { 4421, "Charlga Razorflank", 2778 },
	}),
	-- Scarlet Monastery: one instance id, four wings told apart by map id.
	Dungeon("sm_gy", "SM Graveyard", 189, {
		{ 6490, "Azshir the Sleepless", nil, R }, { 6488, "Fallen Champion", nil, R },
		{ 6489, "Ironspine", nil, R }, { 3983, "Interrogator Vishas", 444 },
		{ 4543, "Bloodmage Thalnos", 2779 },
	}, { map = 302 }),
	Dungeon("sm_lib", "SM Library", 189, {
		{ 3974, "Houndmaster Loksey", 446 }, { 6487, "Arcanist Doan", 447 },
	}, { map = 303 }),
	Dungeon("sm_arm", "SM Armory", 189, {
		{ 3975, "Herod", 448 },
	}, { map = 304 }),
	-- Mograine and Whitemane are one encounter, over when Whitemane dies; Mograine
	-- is listed so looting his corpse never counts him as trash.
	Dungeon("sm_cath", "SM Cathedral", 189, {
		{ 4542, "High Inquisitor Fairbanks", 449 },
		{ 3976, "Scarlet Commander Mograine", nil, R },
		{ 3977, "Mograine & Whitemane", 450 },
	}, { map = 305 }),
	Dungeon("rfd", "Razorfen Downs", 129, {
		{ 7355, "Tuten'kash", 2780 }, { 7356, "Plaguemaw the Rotting", 2781 },
		{ 7357, "Mordresh Fire Eye", 2782 }, { 8567, "Glutton", 2784 },
		{ 7354, "Ragglesnout", 2783, R }, { 7358, "Amnennar the Coldbringer", 2785 },
	}),
	Dungeon("ulda", "Uldaman", 70, {
		{ 6910, "Revelosh", 547 }, { 6906, "The Lost Dwarves", 548 }, { 7228, "Ironaya", 549 },
		{ 7023, "Obsidian Sentinel", 1887 }, { 7206, "Ancient Stone Keeper", 551 },
		{ 7291, "Galgann Firehammer", 552 }, { 4854, "Grimlok", 553 }, { 2748, "Archaedas", 554 },
	}),
	Dungeon("zf", "Zul'Farrak", 209, {
		{ 10082, "Zerillis", nil, R }, { 10080, "Sandarr Dunereaver", nil, R },
		{ 10081, "Dustwraith", nil, R }, { 8127, "Antu'sul", 595 }, { 7272, "Theka the Martyr", 596 },
		{ 7271, "Witch Doctor Zum'rah", 597 }, { 7797, "Ruuzlu", nil, R },
		{ 7796, "Nekrum Gutchewer", 598 }, { 7275, "Shadowpriest Sezz'ziz", 599 },
		{ 7604, "Sergeant Bly", nil, R }, { 7795, "Hydromancer Velratha", 593 },
		{ 7273, "Gahz'rilla", 594 }, { 7267, "Chief Ukorz Sandscalp", 600 },
	}),
	Dungeon("maraudon", "Maraudon", 349, {
		{ 13282, "Noxxion", 422 }, { 12258, "Razorlash", 423 }, { 12236, "Lord Vyletongue", 424 },
		{ 12237, "Meshlok the Harvester", nil, R }, { 12225, "Celebras the Cursed", 425 },
		{ 12203, "Landslide", 426 }, { 13601, "Tinkerer Gizlock", 427 }, { 13596, "Rotgrip", 428 },
		{ 12201, "Princess Theradras", 429 },
	}, {
		-- The bosses a Maraudon farm run kills; every other dungeon starts with none.
		route = { [13601] = true, [13596] = true, [12201] = true },
		-- The drop the player farms for, shown on the Career tab (id and boss as in
		-- the installed AtlasLoot and ForeverDungeonJournal data).
		hunt = { id = 17780, name = "Blade of Eternal Darkness", boss = 12201 },
		-- Names for the trash a corpse can be looted from, by npc id. The client
		-- hides names in the instance, so these cannot be read from the game.
		mobs = {
			[11783] = "Theradrim Shardling",
			[11784] = "Theradrim Guardian",
			[12206] = "Primordial Behemoth",
			[12207] = "Thessala Hydra",
			[13141] = "Deeprot Stomper",
			[13142] = "Deeprot Tangler",
			[13323] = "Subterranean Diemetradon",
		},
	}),
	Dungeon("st", "Sunken Temple", 109, {
		{ 8580, "Atal'alarion", 3582 }, { 5713, "Gasher", nil, R }, { 5715, "Hukku", nil, R },
		{ 5714, "Loro", nil, R }, { 5717, "Mijan", nil, R }, { 5712, "Zolo", nil, R },
		{ 5716, "Zul'Lor", nil, R }, { 8443, "Avatar of Hakkar", 3583, R },
		{ 5710, "Jammal'an the Prophet", 3589 }, { 5721, "Dreamscythe", 3588 }, { 5720, "Weaver", 3587 },
		{ 5719, "Morphaz", 3586 }, { 5722, "Hazzas", 3585 }, { 5709, "Shade of Eranikus", 3584 },
	}),
	Dungeon("brd", "Blackrock Depths", 230, {
		{ 9018, "High Interrogator Gerstahn", 227 }, { 9025, "Lord Roccor", 228 },
		{ 9319, "Houndmaster Grebmar", 229 }, { 9027, "Ring of Law", 230 },
		{ 16059, "Theldren", 3758, R }, { 9024, "Pyromancer Loregrain", 231 },
		{ 9056, "Fineous Darkvire", 234 }, { 9041, "Warder Stilgiss", 233 },
		{ 9017, "Lord Incendius", 232 }, { 9016, "Bael'Gar", 235 },
		{ 9033, "General Angerforge", 236 }, { 8983, "Golem Lord Argelmach", 237 },
		{ 9537, "Hurley Blackbreath", 238 }, { 9502, "Phalanx", 239 },
		{ 9543, "Ribbly Screwspigot", 240 }, { 9499, "Plugger Spazzring", 241 },
		{ 9156, "Ambassador Flamelash", 242 }, { 8923, "Panzor the Invincible", nil, R },
		{ 9034, "The Seven", 243 }, { 9938, "Magmus", 244 }, { 9019, "Emperor Dagran Thaurissan", 2790 },
	}),
	Dungeon("brs", "Blackrock Spire", 229, {
		{ 9196, "Highlord Omokk (Lower)", 267 }, { 9236, "Shadow Hunter Vosh'gajin (Lower)", 268 },
		{ 9237, "War Master Voone (Lower)", 269 }, { 16080, "Mor Grayhoof (Lower)", 3761, R },
		{ 10596, "Mother Smolderweb (Lower)", 270 }, { 10584, "Urok Doomhowl (Lower)", 271 },
		{ 9736, "Quartermaster Zigris (Lower)", 272 }, { 10220, "Halycon (Lower)", 274 },
		{ 10268, "Gizrul the Slavener (Lower)", 273 }, { 9568, "Overlord Wyrmthalak (Lower)", 275 },
		{ 9816, "Pyroguard Emberseer (Upper)", 3062 }, { 10264, "Solakar Flamewreath (Upper)" },
		{ 10509, "Jed Runewatcher (Upper)", nil, R }, { 10899, "Goraluk Anvilcrack (Upper)" },
		{ 10429, "Warchief Rend Blackhand (Upper)", 3063 }, { 10430, "The Beast (Upper)", 3068 },
		{ 16042, "Lord Valthalak (Upper)", 3070, R }, { 10363, "General Drakkisath (Upper)", 3069 },
	}),
	Dungeon("dire", "Dire Maul", 429, {
		{ 14354, "Pusillin (East)", nil, R }, { 11490, "Zevrim Thornhoof (East)", 343 },
		{ 13280, "Hydrospawn (East)", 344 }, { 14327, "Lethtendris (East)", 345 },
		{ 11492, "Alzzin the Wildshaper (East)", 346 }, { 16097, "Isalien (East)", 3759, R },
		{ 11489, "Tendris Warpwood (West)", 350 }, { 11467, "Tsu'zee (West)", nil, R },
		{ 11487, "Magister Kalendris (West)", 348 }, { 11488, "Illyanna Ravenoak (West)", 347 },
		{ 11496, "Immol'thar (West)", 349 }, { 11486, "Prince Tortheldrin (West)", 361 },
		{ 14326, "Guard Mol'dar (North)", 362 }, { 14322, "Stomper Kreeg (North)", 363 },
		{ 14321, "Guard Fengus (North)", 364 }, { 14323, "Guard Slip'kik (North)", 365 },
		{ 14325, "Captain Kromcrush (North)", 366 }, { 14324, "Cho'Rush the Observer (North)", 367 },
		{ 11501, "King Gordok (North)", 368 },
	}),
	Dungeon("strat", "Stratholme", 329, {
		{ 10393, "Skul (Live)", nil, R }, { 10558, "Hearthsinger Forresten (Live)", 473, R },
		{ 10516, "The Unforgiven (Live)", 472 }, { 10808, "Timmy the Cruel (Live)", 474 },
		{ 11032, "Malor the Zealous (Live)", 476 }, { 10997, "Cannon Master Willey (Live)", 475 },
		{ 10811, "Archivist Galford (Live)", 477 }, { 10813, "Balnazzar (Live)", 478 },
		{ 10809, "Stonespine (UD)", nil, R }, { 10437, "Nerub'enkan (UD)", 480 },
		{ 10436, "Baroness Anastari (UD)", 479 }, { 10438, "Maleki the Pallid (UD)", 481 },
		{ 10435, "Magistrate Barthilas (UD)", 482 }, { 10439, "Ramstein the Gorger (UD)", 483 },
		{ 10440, "Baron Rivendare (UD)", 484 },
	}),
	Dungeon("scholo", "Scholomance", 289, {
		{ 10506, "Kirtonos the Herald", 2805 }, { 10503, "Jandice Barov", 2804 },
		{ 11622, "Rattlegore", 2811 }, { 10433, "Marduk Blackpool", 2809 }, { 10432, "Vectus", 2813 },
		{ 10508, "Ras Frostwhisper", 2810 }, { 10505, "Instructor Malicia", 2803 },
		{ 11261, "Doctor Theolen Krastinov", 2802 }, { 10901, "Lorekeeper Polkelt", 2808 },
		{ 10507, "The Ravenian", 2812 }, { 10504, "Lord Alexei Barov", 2807 },
		{ 10502, "Lady Illucia Barov", 2806 }, { 14516, "Death Knight Darkreaver", nil, R },
		{ 16118, "Kormok", 3055, R }, { 1853, "Darkmaster Gandling", 2801 },
	}),
	-- Forever's own dungeons. Their bosses are learned from the encounter events
	-- (DBM-Party-Forever knows them only by encounter id).
	Dungeon("thanes", "Hall of Thanes", 3065, {}),
	Dungeon("lordaeron", "Ruins of Lordaeron", 2999, {}),
	Dungeon("excavation", "Excavation Site: Wetlands", 2998, {}),
	Dungeon("dalaran", "City of Dalaran", 2959, {}),
	Dungeon("drowned", "The Drowned City", 2970, {}),
	Dungeon("kroldok", "Krol'dok Stronghold", 3039, {}),
	Dungeon("alcaz", "Alcaz Prison", 2994, {}),
	Dungeon("blackmaw", "Blackmaw Hold", 2974, {}),
	Dungeon("shapers", "Shaper's Terrace", 3001, {}),
}

-- "sm", the whole monastery, for the moments before the map says which wing
-- this is. Not offered on the Route tab.
do
	local list = {}
	for _, d in ipairs(Data.dungeons) do
		if d.instanceID == 189 then
			local byNpc = {}
			for encounter, npc in pairs(d.encounters) do
				byNpc[npc] = encounter
			end
			for _, npc in ipairs(d.order) do
				list[#list + 1] = { npc, d.bosses[npc], byNpc[npc], d.rare[npc] }
			end
		end
	end
	table.insert(Data.dungeons, 1, Dungeon("sm", "Scarlet Monastery", 189, list, { hidden = true }))
end

Data.byKey = {}
Data.bosses = {} -- every known boss of any dungeon: creature id -> name
Data.mobs = {}   -- every named trash mob of any dungeon: creature id -> name
for _, d in ipairs(Data.dungeons) do
	Data.byKey[d.key] = d
	for npc, name in pairs(d.bosses) do
		Data.bosses[npc] = Data.bosses[npc] or name
	end
	for npc, name in pairs(d.mobs or {}) do
		Data.mobs[npc] = name
	end
end

-- The dungeon of every saved run that has no `dungeon` field.
Data.DEFAULT = "maraudon"
Data.UNKNOWN_ZONE = "zone:unknown" -- open world, where the game gives no zone (src/Farm.lua)
Data.WORLD = "world" -- open world as a whole, where a dungeon key names one dungeon (src/Farm.lua)

-- The gathering professions, in display order. `spell` is the cast the client
-- reports (any rank has the same name), `unit` what one cast yields a count of.
-- Everything that tracks gathering loops over this list, so a new profession is
-- one more row here.
Data.gathering = {
	{ key = "skin", spell = 8613, label = "Skinning", unit = "skin" },
	{ key = "herb", spell = 2366, label = "Herbalism", unit = "herb" },
	{ key = "mine", spell = 2575, label = "Mining", unit = "node" },
}

-- Rogue's Pick Pocket. Recognised by name, as gathering is.
Data.PICK_POCKET = 921

-- The gathering entry for a key ("skin", "herb", "mine"), or nil.
function Data.Gathering(key)
	for _, entry in ipairs(Data.gathering) do
		if entry.key == key then
			return entry
		end
	end
	return nil
end

-- What kind of thing an item is, for the loot bar's "type" view (src/Flavor.lua),
-- in display order. Anything not listed is "other".
Data.TYPES = { "weapon", "armor", "jewel", "cloth", "leather", "herbs", "ore", "cook", "potion", "recipe", "junk" }
Data.TYPE_LABELS = {
	weapon = "Weapons", armor = "Armor", jewel = "Jewelry", cloth = "Cloth", leather = "Leather", herbs = "Herbs",
	ore = "Ore & stone", cook = "Cooking", potion = "Consumables", recipe = "Recipes", junk = "Junk",
}

-- Trade goods (class 7) by subclass, and the slots that make armor jewelry. The
-- ids match what the installed addons use; Forever documents none of them, so
-- the tracker notes the ids of whatever lands in "other".
local TRADE = { [5] = "cloth", [6] = "leather", [7] = "ore", [8] = "cook", [9] = "herbs" }
local JEWEL = { INVTYPE_TRINKET = true, INVTYPE_FINGER = true, INVTYPE_NECK = true }
local GATHERED = { herb = "herbs", mine = "ore", skin = "leather" }

-- The Data.TYPES key (or "other") for an item's class id, subclass id, equip slot
-- and quality. Every grey is junk, whatever it is. An item saved before classes
-- were kept has none: `kind` (how it was gathered, if it was) places it then.
function Data.TypeOf(classID, subclassID, slot, quality, kind)
	if quality == 0 then
		return "junk"
	end
	if classID == 2 then
		return "weapon"
	elseif classID == 4 then
		return JEWEL[slot] and "jewel" or "armor"
	elseif classID == 7 then
		return TRADE[subclassID] or "other"
	elseif classID == 0 then
		return "potion"
	elseif classID == 9 then
		return "recipe"
	elseif type(classID) ~= "number" then
		return GATHERED[kind] or "other"
	end
	return "other"
end

-- The key of the dungeon for an instance id and the player's map id (which
-- tells SM's wings apart). An instance with no entry gets "i<instanceID>": it is
-- still tracked, and its bosses are learned.
function Data.Resolve(instanceID, mapID)
	if type(instanceID) ~= "number" then
		return nil
	end
	local fallback
	for _, d in ipairs(Data.dungeons) do
		if d.instanceID == instanceID then
			if d.map == nil then
				fallback = fallback or d.key
			elseif d.map == mapID then
				return d.key
			end
		end
	end
	return fallback or ("i" .. instanceID)
end

local empties = {} -- Empty(key) per unknown key, so a lookup makes no table

local function Empty(key, name)
	return { key = key, name = name or "Dungeon", bosses = {}, encounters = {}, order = {}, rare = {} }
end

-- The merged tables, by learned entry (weak, so a replaced db lets them go). Each
-- keeps what it was built from; a learned boss or name, or a new bosses list,
-- builds it again. Data.Learn also drops it, since it can rename a boss in place.
local merged = setmetatable({}, { __mode = "k" })

local function Merge(key, base, learned)
	local d = {}
	for k, v in pairs(base or Empty(key)) do
		d[k] = v
	end
	d.name = (base and base.name) or learned.name or "Dungeon"
	d.bosses, d.order = {}, {}
	for npc, name in pairs(base and base.bosses or {}) do
		d.bosses[npc] = name
	end
	for _, npc in ipairs(base and base.order or {}) do
		d.order[#d.order + 1] = npc
	end
	for _, boss in ipairs(learned.bosses or {}) do
		if not d.bosses[boss.id] then
			d.bosses[boss.id] = boss.name
			d.order[#d.order + 1] = boss.id
		end
	end
	return d
end

-- A dungeon by key, with what `db` has learned about it merged in: bosses from
-- encounters the data has no id for, and the name of an instance with no entry.
-- Always returns a table, so callers can index it. The table is shared between
-- calls (the static entry, or a cached merge): callers must never change it.
-- The game's instance id (a GUID's fourth field) for a dungeon key, or nil.
function Data.InstanceID(key)
	local d = Data.byKey[key or Data.DEFAULT]
	if d then
		return d.instanceID
	end
	return type(key) == "string" and tonumber(key:match("^i(%d+)$")) or nil
end

function Data.Get(key, db)
	key = key or Data.DEFAULT
	local base = Data.byKey[key]
	local learned = db and type(db.learned) == "table" and db.learned[key]
	if not learned then
		if base then
			return base
		end
		empties[key] = empties[key] or Empty(key, Data.Name(key))
		return empties[key]
	end
	local list = learned.bosses
	local count = type(list) == "table" and #list or 0
	local hit = merged[learned]
	if hit and hit.key == key and hit.list == list and hit.count == count and hit.name == learned.name then
		return hit.d
	end
	local d = Merge(key, base, learned)
	merged[learned] = { key = key, list = list, count = count, name = learned.name, d = d }
	return d
end

-- The name of a dungeon by key (what Data.Get(key, db).name gives, without a merge).
function Data.Name(key, db)
	key = key or Data.DEFAULT
	local base = Data.byKey[key]
	if base then
		return base.name
	end
	if key == Data.WORLD then
		return "Open World"
	elseif key == Data.UNKNOWN_ZONE then
		return "Unknown zone"
	end
	local learned = db and type(db.learned) == "table" and db.learned[key]
	return learned and learned.name or "Dungeon"
end

-- A boss's name, from the run's dungeon, then any dungeon, then `fallback`.
function Data.BossName(id, key, db, fallback)
	return Data.Get(key, db).bosses[id] or Data.bosses[id] or fallback or ("Boss #" .. tostring(id))
end

-- Every dungeon to offer on the Route tab: the listed ones (not the "sm"
-- stand-in), then any learned instance with no entry, by name. Never a zone, whose
-- name is learned the same way.
function Data.List(db)
	local list = {}
	for _, d in ipairs(Data.dungeons) do
		if not d.hidden then
			list[#list + 1] = Data.Get(d.key, db)
		end
	end
	local extra = {}
	for key in pairs(db and type(db.learned) == "table" and db.learned or {}) do
		if not Data.byKey[key] and not ns.Farm.IsZone(key) then
			extra[#extra + 1] = Data.Get(key, db)
		end
	end
	table.sort(extra, function(a, b) return a.name < b.name end)
	for _, d in ipairs(extra) do
		list[#list + 1] = d
	end
	return list
end

-- The boss key for an encounter id and/or boss name, or nil: dungeon `key`'s
-- own data and what was learned for it first, then any dungeon's.
function Data.Boss(encounterID, name, key, db)
	local d = key and Data.Get(key, db)
	if d and encounterID then
		if d.encounters[encounterID] then
			return d.encounters[encounterID]
		end
		if d.bosses["e" .. tostring(encounterID)] then
			return "e" .. tostring(encounterID)
		end
	end
	if encounterID then
		for _, other in ipairs(Data.dungeons) do
			if other.encounters[encounterID] then
				return other.encounters[encounterID]
			end
		end
	end
	if type(name) == "string" then
		for id, bossName in pairs(d and d.bosses or {}) do
			if bossName == name then
				return id
			end
		end
		for id, bossName in pairs(Data.bosses) do
			if bossName == name then
				return id
			end
		end
	end
	return nil
end

-- Records a boss the data does not know, from its encounter, under dungeon
-- `key`. Returns its boss key ("e<encounter id>"), or nil without an id.
function Data.Learn(db, key, encounterID, name)
	if not db or not key or type(encounterID) ~= "number" then
		return nil
	end
	db.learned = type(db.learned) == "table" and db.learned or {}
	local entry = db.learned[key] or { bosses = {} }
	db.learned[key] = entry
	entry.bosses = entry.bosses or {}
	merged[entry] = nil
	ns.Changed(db)
	local id = "e" .. encounterID
	local named = type(name) == "string" and name ~= ""
	for _, boss in ipairs(entry.bosses) do
		if boss.id == id then
			if named then
				boss.name = name
			end
			return id
		end
	end
	entry.bosses[#entry.bosses + 1] = { id = id, name = named and name or ("Boss " .. encounterID) }
	return id
end

-- Remembers the name the game gives an instance that has no entry here.
function Data.LearnName(db, key, name)
	if not db or not key or Data.byKey[key] or type(name) ~= "string" or name == "" then
		return
	end
	db.learned = type(db.learned) == "table" and db.learned or {}
	db.learned[key] = db.learned[key] or { bosses = {} }
	db.learned[key].name = name
	ns.Changed(db)
end

-- The first boss of dungeon `key` whose name contains `text` (case-insensitive), or nil.
function Data.Find(text, key, db)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	text = text:lower()
	local d = Data.Get(key, db)
	for _, id in ipairs(d.order) do
		if d.bosses[id]:lower():find(text, 1, true) then
			return id
		end
	end
	return nil
end

-- The key of the first dungeon whose key or name contains `text`, or nil.
function Data.FindDungeon(text, db)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	text = text:lower()
	for _, d in ipairs(Data.List(db)) do
		if d.key == text or d.name:lower():find(text, 1, true) then
			return d.key
		end
	end
	return nil
end

-- The route of dungeon `key` (the bosses whose deaths make a clear), kept in
-- db.routes[key]. Made from the dungeon's default the first time it is asked
-- for: Maraudon's farm route, and no bosses for every other dungeon. Open world and
-- its zones have no route: theirs is always empty and never saved.
function Data.Route(db, key)
	key = key or Data.DEFAULT
	if key == Data.WORLD or ns.Farm.IsZone(key) then
		return {}
	end
	if type(db.routes) ~= "table" then
		db.routes = {}
	end
	if type(db.routes[key]) ~= "table" then
		local route = {}
		local base = Data.byKey[key]
		for id in pairs(base and base.route or {}) do
			route[id] = true
		end
		db.routes[key] = route
	end
	return db.routes[key]
end
