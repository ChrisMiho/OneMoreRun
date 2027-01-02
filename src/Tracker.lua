local _, ns = ...

-- Turns what the game reports into calls on the run model (src/Run.lua).
--
-- This client blocks the combat log, so nothing here reads it:
--   * boss kills come from ENCOUNTER_END, which real runs showed to be prompt
--     and reliable for Gizlock, Rotgrip and Theradras. Looting a boss's corpse
--     is the fallback (Meshlok has no encounter events);
--   * "mobs dragged along" is the number of non-boss corpses looted, each
--     counted once. Three real runs showed that inside the instance the client
--     gives nil for the GUID and name of nameplate and mouseover units, so a
--     dead mob cannot be recognised by looking at it, and its name cannot be
--     learned: /stackin mobs lists creature ids;
--   * gold is the change in the player's money, sorted by where it happened.
--   * entries into raids, resets and the game's "too many instances" message feed
--     src/Lockout.lua (the hourly entry cap); dungeon entries are the runs;
--   * every party instance is a dungeon run (src/Data.lua says which; one it has
--     no entry for is tracked under its instance id, and its bosses are learned
--     from the encounter events);
--   * a Pick Pocket cast makes the next loot window a pickpocket, which counts no
--     corpse and no boss kill; a window whose source is an item is a box opened
--     from the bags, credited to the open run even after walking out;
--   * creature GUIDs carry the instance copy, which tells a reset instance from a
--     re-entry into the same one (Run.Copy).
-- The Maraudon parts are confirmed by real runs; the rest is not yet (written for
-- the any-dungeon change, Dec 18); /stackin debug prints each event as it is handled.

local Run, Data = ns.Run, ns.Data

local Tracker = {}
ns.Tracker = Tracker

local lastMoney      -- nil until there is a baseline, so logging in is not a gain
local pool = ns.Source.New() -- what recent loot windows showed (src/Source.lua)
local atMerchant = false

local function Char()
	return ns.Call(UnitName, "player")
end

local function Changed()
	if ns.UI then
		ns.UI.Refresh()
	end
end

--------------------------------------------------------------------------
-- Where the player is
--------------------------------------------------------------------------

-- The player's map id, which tells Scarlet Monastery's wings apart, or nil.
local function MapID()
	if not (C_Map and C_Map.GetBestMapForUnit) then
		return nil
	end
	local id = ns.Plain(ns.Call(C_Map.GetBestMapForUnit, "player"))
	return type(id) == "number" and id or nil
end

-- The dungeon the player is in, as a Data key, and the instance's name; nil
-- outside a dungeon (raids are not runs).
local function CurrentDungeon()
	local ok, name, kind, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
	if not ok then
		return nil
	end
	instanceID, kind, name = ns.Plain(instanceID), ns.Plain(kind), ns.Plain(name)
	if kind ~= "party" then
		return nil
	end
	local key = Data.Resolve(instanceID, MapID())
	if key then
		Data.LearnName(ns.db, key, name)
	end
	return key, type(name) == "string" and name or nil
end

-- The dungeon the player is in now (the settings' "you're here"), or nil.
Tracker.CurrentDungeon = CurrentDungeon

-- The route of the open run's dungeon.
local function OpenRoute()
	return Data.Route(ns.db, Run.Dungeon(ns.db.open))
end

local function Announce(closed)
	if not closed then
		return
	end
	local key = Run.Dungeon(closed)
	local line = string.format("Run #%d, %s: %s in %s", closed.id, Data.Name(key, ns.db), ns.Money(Run.Gold(closed)),
		ns.Duration(Run.Time(closed, closed.endAt)))
	if not closed.clearAt and next(Data.Route(ns.db, key)) then
		line = line .. " (not a full clear)"
	end
	ns.Print(line .. ".")
end

-- A run split mid-instance (a creature from a new copy, or a boss it killed up
-- again): the closed run's summary, then which run this is now, as Nova Instance
-- Tracker says so for a new instance id.
local function AnnounceSplit(closed, why)
	if not closed then
		return
	end
	Announce(closed)
	local open = ns.db.open
	if open then
		ns.Debug("split:", why, "- run", closed.id, "closed, run", open.id, "started")
		ns.Print("New instance (" .. why .. "): run #" .. open.id .. " started.")
	end
end

-- A copy id was seen inside: from a looted creature, or (`source` "cast") from a
-- spell the player cast. It settles a "maybe" run either way, keeps the run's
-- first copy, or splits the run when the instance was reset (Run.Copy).
local function SawCopy(guid, source)
	local db = ns.db
	local copy, map = ns.CopyID(guid)
	if not (copy and db.open and db.open.inside) then
		return
	end
	local maybe = db.open.maybe
	local had = db.open[source == "cast" and "castCopy" or "copy"]
	local key = Run.Dungeon(db.open)
	local loose = Run.Loose(db, key)
	local run, closed, joined = Run.Copy(db, ns.Now(), copy, source, map)
	if Run.Loose(db, key) then
		if not loose then
			ns.Debug("copy", copy, "differs from", had, "in one stay: copies say nothing in", key)
		end
		return
	end
	if closed then
		AnnounceSplit(closed, "a new copy")
	elseif joined then
		ns.Debug("same instance copy (" .. (source or "loot") .. "): joined run", maybe, "to run", run.id)
		ns.Print("Same instance as before: carrying on with run #" .. run.id .. ".")
	elseif maybe and not run.maybe then
		ns.Debug("new instance copy (" .. (source or "loot") .. "): run", run.id, "is a new run")
		ns.Print("New instance: run #" .. run.id .. " is a new run.")
	elseif not had then
		ns.Debug("copy", copy, "from", source or "loot", "for run", run.id)
		return
	else
		return
	end
	Changed()
end

-- The copy-like field of a cast inside the run's dungeon, logged when it changes
-- (with the spell and the run's own copy) to learn whether casts can be trusted.
-- Only the first few of a run: on Jan 1 2027 every cast had its own, and a note
-- per cast pushed the run's entries and splits out of the saved log.
local CAST_NOTES = 5
local lastCast, castRun, castNotes
local function NoteCast(guid, spellID)
	local run = ns.db.open
	local copy, map = ns.CopyID(guid)
	if not (copy and run and run.inside) or copy == lastCast then
		return
	end
	lastCast = copy
	if castRun ~= run.id then
		castRun, castNotes = run.id, 0
	end
	if castNotes >= CAST_NOTES then
		return
	end
	castNotes = castNotes + 1
	ns.Debug("cast copy", copy, "map", map, "spell", spellID, "run", run.id, "copy", run.copy)
end

local smWaits = 0 -- times CheckZone has waited for SM's map id (see below)
local SM_WAITS = 3
-- Until a zone check has found the player in a dungeon since this login or
-- /reload: that check counts as walking in again (Run.Enter's `login`).
local justLoaded = true

function Tracker.CheckZone()
	local db = ns.db
	local now = ns.Now()
	local key, instanceName = CurrentDungeon()
	-- Walking into SM with a run of one wing open: until the map id says which
	-- wing this is, it could be that wing again or another. Wait a little for it
	-- rather than resume the wrong run; if it never comes, carry on as "sm" (a
	-- new copy still splits the run, Run.Copy).
	local open = db.open
	if key == "sm" and open and not open.inside and Run.Dungeon(open):find("^sm_") and smWaits < SM_WAITS then
		smWaits = smWaits + 1
		ns.After(1, Tracker.CheckZone)
		return
	end
	smWaits = 0
	-- ZONE_CHANGED_INDOORS fires on every indoor/outdoor step, cities included:
	-- the panel and window are redrawn only when something here changed.
	local changed = false
	if key then
		local ghost = ns.Call(UnitIsDeadOrGhost, "player") and true or false -- 1 on some clients
		local before = open and open.inside and Run.Dungeon(open)
		local login = justLoaded
		justLoaded = false
		local run, what, closed = Run.Enter(db, now, Char(), ghost, key, login)
		local name = instanceName or run.instanceName
		changed = (what ~= "same" and what ~= "login") or Run.Dungeon(run) ~= before or name ~= run.instanceName
		if run.instanceName ~= name then
			run.instanceName = name
			ns.Changed(db)
		end
		if what ~= "same" then
			ns.Debug("enter", what, "run", run.id, key)
			Announce(closed)
			if what == "new" then
				local line = "Run #" .. run.id .. " started in " .. Data.Name(run.dungeon, db) .. "."
				if run.maybe then
					line = line .. " Same instance as run #" .. run.maybe
						.. "? It joins it on your first loot here, or click \"Same run?\" on the panel."
				end
				ns.Print(line)
				if ns.UI and db.hud.auto then
					ns.UI.Show()
				end
			end
		end
	else
		if Run.Leave(db, now) then
			ns.Debug("left the instance")
			changed = true
		end
		-- A raid counts against the hourly cap too (src/Lockout.lua); dungeons are
		-- counted by their runs.
		local ok, name, kind = pcall(GetInstanceInfo)
		if ok then
			name, kind = ns.Plain(name), ns.Plain(kind)
			if kind == "raid" and type(name) == "string" and name ~= "" then
				local counted = ns.Lockout.Note(db, now, Char(), name)
				ns.Debug("instance entry", name, counted)
				changed = changed or counted
			end
		end
	end
	if changed then
		Changed()
	end
end

--------------------------------------------------------------------------
-- Bosses
--------------------------------------------------------------------------

-- `via` is how the kill was noticed; kept on the kill so a late or missing
-- event can be told apart afterwards.
local function BossKilled(bossID, name, soft, via)
	local db = ns.db
	local run, kill, closed = Run.BossKill(db, ns.Now(), bossID, name, OpenRoute(), soft)
	AnnounceSplit(closed, tostring(name) .. " killed again")
	if not kill then
		return
	end
	kill.via = via
	ns.Debug("boss kill", name, ns.Duration(kill.at), "via", via)
	if run.clearAt == kill.at then
		local best
		for _, other in ipairs(db.runs) do
			if other.clearAt and Run.Dungeon(other) == run.dungeon and (not best or other.clearAt < best) then
				best = other.clearAt
			end
		end
		local line = "Run #" .. run.id .. " cleared in " .. ns.Duration(run.clearAt)
		if best and run.clearAt < best then
			line = line .. " - new best (was " .. ns.Duration(best) .. ")"
		elseif best then
			line = line .. " (best " .. ns.Duration(best) .. ")"
		end
		ns.Print(line .. ".")
	end
	Changed()
end

-- The boss key for an encounter in the open run's dungeon. One the data does not
-- know is learned, so it can be put on a route and shows up by name.
local function EncounterBoss(encounterID, name)
	local run = ns.db.open
	if not (run and run.inside) then
		return nil
	end
	local key = Run.Dungeon(run)
	local bossID = Data.Boss(encounterID, name, key, ns.db)
	if not bossID then
		bossID = Data.Learn(ns.db, key, encounterID, name)
		if bossID then
			ns.Debug("learned boss", bossID, name, "in", key)
		end
	end
	return bossID, bossID and Data.BossName(bossID, key, ns.db, name)
end

local function OnEncounterStart(encounterID, name)
	encounterID, name = ns.Plain(encounterID), ns.Plain(name)
	ns.Debug("ENCOUNTER_START", encounterID, name)
	local bossID = EncounterBoss(encounterID, name)
	if not bossID then
		return
	end
	local _, closed = Run.BossStart(ns.db, ns.Now(), bossID)
	AnnounceSplit(closed, tostring(name) .. " up again")
	Changed()
end

local function OnEncounterEnd(encounterID, name, _, _, success)
	encounterID, name, success = ns.Plain(encounterID), ns.Plain(name), ns.Plain(success)
	ns.Debug("ENCOUNTER_END", encounterID, name, "success", success)
	if success ~= 1 and success ~= true then
		return
	end
	local bossID, bossName = EncounterBoss(encounterID, name)
	if bossID then
		BossKilled(bossID, bossName, false, "encounter")
	end
end

local function OnBossKill(encounterID, name)
	encounterID, name = ns.Plain(encounterID), ns.Plain(name)
	ns.Debug("BOSS_KILL", encounterID, name)
	local bossID, bossName = EncounterBoss(encounterID, name)
	if bossID then
		BossKilled(bossID, bossName, false, "bosskill")
	end
end

--------------------------------------------------------------------------
-- Loot
--------------------------------------------------------------------------

local GetItem = ns.ItemInfo

-- What Auctionator last saw one of this item sell for, in copper, or nil:
-- nothing for an item that binds when picked up or belongs to a quest, when
-- the setting is off, or when Auctionator is absent or has no price.
function Tracker.AuctionPrice(link, bindType)
	if not ns.db.useAuction or bindType == 1 or bindType == 4 then
		return nil
	end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if type(api) ~= "table" or type(api.GetAuctionPriceByItemLink) ~= "function" then
		return nil
	end
	local ok, price = pcall(api.GetAuctionPriceByItemLink, ns.name, link)
	price = ok and ns.Plain(price)
	if type(price) == "number" and price > 0 then
		return price
	end
	return nil
end

-- Trade goods the player gathers. Ids are the item class / subclass the
-- client reports (7 = trade goods; 9 = herb, 6 = leather); the English type
-- names are a fallback in case this client numbers them differently.
-- The item's class says "leather" for more than skins: Deeprock Salt, which
-- mobs drop, is class 7 / 6 too, and was counted as a skin in a real run. So
-- gathering is recognised by the player's own cast instead: the first loot
-- window to open after a Skinning or Herb Gathering cast is that cast's, and
-- the items it shows are that kind (not whatever else is looted in the same
-- few seconds). Herbs are also taken by class, which has not been seen to
-- misfire.
local GATHER_WINDOW = 4                -- seconds after the cast its loot window opens in
local GATHER_KEEP = 10                 -- seconds that window's items wait for their loot lines
local gather = { at = 0, items = {} }

-- Pick Pocket opens a loot window on a living creature. The first window after
-- the cast is the pocket's, and so is the second report of that same window
-- (LOOT_READY, then LOOT_OPENED, before LOOT_CLOSED). Without this the mob would
-- count as a looted corpse, and a pickpocketed boss as a kill.
local PICK_WINDOW = 3 -- seconds after the cast its loot window opens in
local pick = { at = 0, waiting = false } -- window: the loot window that was the pocket's
local window = 0 -- counts loot windows; LOOT_READY and LOOT_OPENED of one share it

-- Names are compared, not ids, so every rank of a spell matches. A spell's name
-- does not change in a session, so each is asked for once; a nil (the client
-- not ready yet) is not kept, and the next cast asks again.
local spellNames = {}
local function SpellName(spellID)
	local name = spellNames[spellID]
	if name then
		return name
	end
	local get = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
	name = ns.Call(get, spellID)
	if type(name) ~= "string" then
		return nil
	end
	spellNames[spellID] = name
	return name
end

local function OnSpellcast(unit, castGUID, spellID)
	unit, spellID = ns.Plain(unit), ns.Plain(spellID)
	if unit ~= "player" then
		return
	end
	-- A cast GUID has a copy-like field, but on Dec 30 two casts in one instance
	-- gave different values (7042060 right after logging in, then 2611538), so casts
	-- only note what they show and never split or join a run. Loot and boss pulls
	-- decide. Run.Copy keeps its "cast" support for when the log shows which casts
	-- can be trusted.
	ns.Protect(NoteCast, ns.Plain(castGUID), spellID)
	if type(spellID) ~= "number" then
		return
	end
	local name = SpellName(spellID)
	if name and name == SpellName(Data.PICK_POCKET) then
		pick.at, pick.waiting = ns.Now(), true
		Run.Picked(ns.db, ns.Now())
		ns.Debug("picked a pocket")
		Changed()
		return
	end
	local kind
	for _, entry in ipairs(Data.gathering) do
		if name and name == SpellName(entry.spell) then
			kind = entry.key
			break
		end
	end
	if not kind then
		return
	end
	gather.kind, gather.at, gather.waiting = kind, ns.Now(), true
	-- Remember that this character has the profession, so its row is shown
	-- even in a run where nothing has been gathered yet.
	local me = Char()
	if me then
		ns.db.profs[me] = ns.db.profs[me] or {}
		ns.db.profs[me][kind] = true -- Run.Gathered below marks the change
	end
	Run.Gathered(ns.db, ns.Now(), kind)
	ns.Debug("gathered", kind)
	Changed()
end

-- The loot window that just opened shows these item ids. If a gathering cast
-- is waiting for its window, this is it.
local function GatherWindow(itemIDs)
	local now = ns.Now()
	if not gather.waiting or #itemIDs == 0 then
		return
	end
	gather.waiting = false
	if now - gather.at > GATHER_WINDOW then
		return
	end
	for _, itemID in ipairs(itemIDs) do
		gather.items[itemID] = { kind = gather.kind, at = now }
	end
end

local function GatherKind(itemID, classID, subclassID, subType)
	local entry = itemID and gather.items[itemID]
	if entry then
		gather.items[itemID] = nil
		if ns.Now() - entry.at <= GATHER_KEEP then
			return entry.kind
		end
	end
	if (classID == 7 and subclassID == 9) or subType == "Herb" then
		return "herb"
	end
	return nil
end

local untyped = {} -- item ids already noted as of no known type (this session)

local function RecordItem(link, count, retried, source, gathering, bossNpc)
	-- Claim the source now: by the time a retry runs, the loot window's
	-- contents may have expired. A boss item keeps which boss it came from.
	if not source then
		source, bossNpc = ns.Source.ClaimItem(pool, ns.Now(), ns.ItemID(link), count)
	end
	local ok, name, _, quality, _, _, _, subType, _, slot, _, price, classID, subclassID, bindType
		= pcall(GetItem, link)
	name, quality, price = ns.Plain(name), ns.Plain(quality), ns.Plain(price)
	subType, slot = ns.Plain(subType), ns.Plain(slot)
	classID, subclassID, bindType = ns.Plain(classID), ns.Plain(subclassID), ns.Plain(bindType)
	-- false once decided "not gathered", so a retry does not ask again later
	if gathering == nil then
		gathering = GatherKind(ns.ItemID(link), classID, subclassID, subType) or false
	end
	if (not ok or not name) and not retried then
		-- Not in the client's item cache yet; it will be a moment after looting.
		ns.After(1, function()
			RecordItem(link, count, true, source, gathering, bossNpc)
		end)
		return
	end
	local item = {
		id = ns.ItemID(link),
		name = name or link:match("%[(.-)%]") or "?",
		quality = type(quality) == "number" and quality or 1,
		count = count,
		value = type(price) == "number" and price or 0,
		ah = Tracker.AuctionPrice(link, bindType),
		bind = bindType,
		kind = gathering or nil,
		source = source,
		class = classID, subclass = subclassID, slot = slot,
	}
	local run = Run.Loot(ns.db, ns.Now(), item)
	if not run then
		return -- not the farm's: looted outside, and not from a box
	end
	-- The loot bar's type view (Data.TypeOf) rests on ids Forever documents nowhere:
	-- note, once per item, what it could not place, so a wrong id shows in the log.
	if item.id and not untyped[item.id]
		and ns.Data.TypeOf(classID, subclassID, slot, item.quality, item.kind) == "other" then
		untyped[item.id] = true
		ns.Debug("type other", item.name, "class", tostring(classID), "subclass", tostring(subclassID),
			"slot", tostring(slot))
	end
	local worth = Run.Worth(item)
	if ns.UI then
		-- The bucket Run.Loot put it in: the gathering kind, else where it dropped.
		-- Protected: a drawing error must not cost the sound or the junk check below.
		ns.Protect(ns.UI.Gained, item.kind or item.source or "other", worth * count, item)
		if source == "boss" and bossNpc then
			-- Every boss item goes on that boss's card (which folds the commons);
			-- if the card is gone, the row is dropped.
			ns.Protect(ns.UI.CardItem, bossNpc, item, worth, count)
		elseif item.quality >= Run.KEEP_QUALITY or worth * count >= Run.KEEP_WORTH then
			ns.Protect(ns.UI.Drop, item, worth)
		end
	end
	ns.Debug("loot", item.name, "x" .. count, ns.Coins(item.value * count), "ah", tostring(item.ah),
		"class", tostring(classID), tostring(subclassID), "bind", tostring(bindType), tostring(item.kind), "from", source,
		bossNpc and ("npc " .. tostring(bossNpc)) or "")
	local note = worth > item.value and " at auction" or nil
	if ns.Sound.Heard(item.source, item.kind) then
		ns.Sound.Drop(quality, worth * count, link, note)
	end
	-- Junk only takes greys looted inside (src/Junk.lua): not a box's, opened outside.
	if item.quality == 0 and run.inside then
		ns.Junk.Note(item.id)
	end
	Changed()
end

local function OnLootMessage(text)
	text = ns.Plain(text)
	-- Outside, an open run still takes a box's loot (Run.Loot decides).
	if type(text) ~= "string" or not ns.db.open then
		return
	end
	local link, count = ns.ParseLoot(text, LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_SELF)
	if link and link:find("item:", 1, true) then
		RecordItem(link, count)
	end
end

-- A group loot roll started: the item arrives only once it is won (CHAT_MSG_LOOT),
-- up to a minute later, so its source is held until then (Source.Hold) and it
-- still counts as the boss's, with its sound and card row. rollTime is in ms; an
-- unreadable one is taken as a minute. ROLL_SLACK covers the item's arrival.
local ROLL_SLACK = 15
local function OnLootRoll(rollID, rollTime)
	if not ns.db.open then
		return
	end
	local link = ns.Plain(ns.Call(GetLootRollItemLink, ns.Plain(rollID)))
	local itemID = type(link) == "string" and ns.ItemID(link) or nil
	rollTime = ns.Plain(rollTime)
	local seconds = type(rollTime) == "number" and rollTime > 0 and math.min(rollTime / 1000, 300) or 60
	ns.Source.Hold(pool, ns.Now(), itemID, seconds + ROLL_SLACK)
	ns.Debug("roll", tostring(rollID), tostring(link), "held", math.floor(seconds + ROLL_SLACK), "s")
end

-- Dead creatures, from the loot window or from a unit seen dead. Each GUID is
-- counted once per run however often it is reported.
function Tracker.Count(corpses, via)
	local key = Run.Dungeon(ns.db.open)
	local bosses = Data.Get(key, ns.db).bosses
	local added, bossIDs = Run.Corpses(ns.db, ns.Now(), corpses, bosses)
	for _, bossID in ipairs(bossIDs) do
		BossKilled(bossID, Data.BossName(bossID, key, ns.db), true, via)
	end
	if added > 0 then
		ns.Debug("counted", added, "extra mob(s) via", via)
		Changed()
	end
end

local oddGuids = 0

-- A GUID that is a string but not one we can read: note a few, so the client's
-- GUID format can be checked from the saved log. Chests (GameObject) and boxes
-- (Item) are expected.
local function NoteOdd(guid, where)
	if type(guid) == "string" and oddGuids < 5 and not guid:find("^Player")
		and not guid:find("^GameObject") and not guid:find("^Item") then
		oddGuids = oddGuids + 1
		ns.Debug("unreadable guid from", where, guid)
	end
end

-- The corpses the open loot window is for. One loot window covers every corpse
-- in reach, and one slot can come from several of them.
-- Whether this window is a pickpocket: the first one after the cast (which
-- disarms the cast, whatever the window shows), or the same window reported
-- again. pick.window is cleared when the loot window closes, so a corpse looted
-- from the same creature afterwards is a corpse.
local function IsPickpocket(now)
	if pick.waiting then
		pick.waiting = false
		if now - pick.at <= PICK_WINDOW then
			pick.window = window
			return true
		end
	end
	return pick.window == window
end

local boxesSeen = {} -- [window] = true: each opened box counted once
local carded = {}    -- [npc] = window: the boss cards opened, one per boss per window

-- Opens a card on the panel for each boss among the window's corpses, once per
-- window (LOOT_READY and LOOT_OPENED both report it). Its items and coin arrive
-- later and find the card by the boss's creature id.
local function OpenCards(corpses, bosses)
	if not ns.UI then
		return
	end
	for _, corpse in ipairs(corpses) do
		local npc = corpse.npc
		if bosses[npc] and carded[npc] ~= window then
			carded[npc] = window
			ns.Protect(ns.UI.BossCard, npc, bosses[npc] or Data.bosses[npc])
		end
	end
end

local function OnLootOpened()
	local db = ns.db
	if not db.open or not GetLootSourceInfo then
		return
	end
	local now = ns.Now()
	local corpses, shown, items = {}, {}, {}
	local slots = ns.Call(GetNumLootItems) or 0
	local unread = 0
	for slot = 1, slots do
		-- A slot with no item link is the money.
		local entry = { item = ns.ItemID(ns.Call(GetLootSlotLink, slot)), sources = {} }
		local sources = { pcall(GetLootSourceInfo, slot) }
		if sources[1] then
			for i = 2, #sources, 2 do
				local guid = ns.Plain(sources[i])
				local npc = ns.NpcID(guid)
				if npc then
					corpses[#corpses + 1] = { guid = guid, npc = npc }
				elseif type(guid) == "string" and guid:find("^Item%-") then
					items[guid] = true
				elseif type(guid) ~= "string" or not guid:find("^GameObject") then
					unread = unread + 1
					NoteOdd(guid, "loot")
				end
				if type(guid) == "string" then
					entry.sources[#entry.sources + 1] = { guid = guid, npc = npc, quantity = ns.Plain(sources[i + 1]) }
				end
			end
		else
			unread = unread + 1
		end
		shown[#shown + 1] = entry
	end
	local inside = db.open.inside
	local box = next(items) ~= nil and #corpses == 0
	-- Outside, only a box opened from the bags belongs to the run.
	if not inside and not box then
		return
	end
	local pocket = inside and IsPickpocket(now)
	-- The first creature says which instance copy this is (src/Run.lua).
	if inside and corpses[1] then
		SawCopy(corpses[1].guid)
	end
	local bosses = Data.Get(Run.Dungeon(db.open), db).bosses
	ns.Source.Add(pool, now, shown, bosses, pocket and "pick" or nil, window)
	if box and not boxesSeen[window] then
		boxesSeen[window] = true
		if Run.Boxed(db, now) then
			ns.Debug("opened a box")
		end
	end
	if pocket then
		ns.Debug("pickpocket window:", slots, "slot(s)")
		Changed()
		return -- a living creature: no corpse, no kill, no gathering
	end
	local itemIDs = {}
	for _, entry in ipairs(shown) do
		itemIDs[#itemIDs + 1] = entry.item
	end
	GatherWindow(itemIDs)
	OpenCards(corpses, bosses)
	if unread > 0 or (slots > 0 and #corpses == 0 and not box) then
		ns.Debug("loot window:", slots, "slot(s),", #corpses, "creature source(s),", unread, "unreadable")
	end
	Tracker.Count(corpses, "loot")
	-- A boss shown as a source is looted (after Count, so its kill and its loot are
	-- on the same run): once every route boss is, the run lands (src/Landing.lua,
	-- checked on the panel's rebuild).
	local looted = false
	for _, corpse in ipairs(corpses) do
		local loot = db.open and db.open.bossLoot
		if db.open and bosses[corpse.npc] and not (loot and loot[corpse.npc]) then
			Run.BossLooted(db, now, corpse.npc)
			ns.Debug("boss looted", corpse.npc)
			looted = true
		end
	end
	if looted then
		Changed()
		-- The run lands only once the boss's items and coin are in (Landing.SETTLE):
		-- rebuild again then, so the moment plays without waiting for the slow rebuild.
		ns.After(ns.Landing.SETTLE + 0.1, Changed)
	end
end

--------------------------------------------------------------------------
-- Money
--------------------------------------------------------------------------

local function OnMoney()
	local money = ns.Call(GetMoney)
	if type(money) ~= "number" then
		return
	end
	-- Moved on first, so a change that throws below is never counted twice.
	local before = lastMoney
	lastMoney = money
	if before then
		local delta = money - before
		local split, bosses
		local open = ns.db.open
		local pendingBox = ns.Source.Pending(pool, ns.Now(), "box")
		if not atMerchant and delta > 0 and open and (open.inside or pendingBox > 0) then
			split, bosses = ns.Source.ClaimCoin(pool, ns.Now(), delta)
			-- Outside, no more than the box showed: mail or a quest reward landing
			-- in the same moment is not the box's. (A window that gave a count, not
			-- copper, shows 1: no cap then.)
			if not open.inside and pendingBox > 1 then
				split.box = math.min(split.box, pendingBox)
			end
		end
		if Run.Money(ns.db, ns.Now(), delta, atMerchant, split) then
			local parts = {}
			for _, kind in ipairs(ns.Source.KINDS) do
				if split and (split[kind] or 0) > 0 then
					parts[#parts + 1] = kind .. " " .. split[kind]
				end
			end
			ns.Debug(atMerchant and "merchant" or "coin", ns.Coins(delta), table.concat(parts, " "))
			if not atMerchant and delta > 0 and ns.UI then
				ns.Protect(ns.UI.Gained, "coin", delta)
				for npc, copper in pairs(bosses or {}) do
					ns.Protect(ns.UI.CardCoin, npc, copper)
				end
			end
			Changed()
		end
	end
end

--------------------------------------------------------------------------
-- The panel's buttons
--------------------------------------------------------------------------

-- The player says the open run is the same instance as the run before (the panel's
-- "Same run?", /stackin same): the two are joined (Run.Join).
function Tracker.SameRun()
	local db = ns.db
	local maybe = db.open and db.open.maybe
	local run = Run.Join(db, ns.Now(), OpenRoute())
	if run then
		ns.Debug("joined run", maybe, "to run", run.id, "by hand")
		ns.Print("Joined: run #" .. run.id .. " carries on.")
	else
		ns.Print("Nothing to join: that is for a run started by walking back into the same dungeon.")
	end
	Changed()
end

-- The player says this instance is a new run (/stackin split): split the open run
-- at the last entry (Run.SplitHere). For a reset the tracker missed.
function Tracker.SplitRun()
	local db = ns.db
	local run, closed = Run.SplitHere(db, ns.Now())
	if run then
		-- `closed` is nil when the run before had nothing in it (dropped).
		ns.Debug("split by hand: run", closed and closed.id, "closed, run", run.id, "started")
		Announce(closed)
		ns.Print("Split: run #" .. run.id .. " started when you came in.")
	elseif closed == "outside" then
		ns.Print("Nothing to split: go into the dungeon first.")
	else
		ns.Print("Nothing to split: run #" .. db.open.id .. " already started when you came in.")
	end
	Changed()
end

function Tracker.NewSession()
	local db = ns.db
	if not db.session then
		ns.Print("No session is running. One starts with your next run.")
		return
	end
	local s = ns.Stats.Compute(db, ns.Now(), db.session.id, { noLoot = true })
	Run.EndSession(db, ns.Now())
	-- Best of vendor and auction, as the screens show it; "est" when auction prices raised it.
	local est = s.market > s.gold and " est" or ""
	ns.Print(string.format("Session ended: %s in %s, %s%s, %s%s an hour. Your next run starts a new one.",
		ns.Count(s.runs, "run"), ns.Duration(s.elapsed), ns.Money(s.market), est,
		s.marketPerHour and ns.Money(s.marketPerHour) or "-", s.marketPerHour and est or ""))
	-- Still inside: the rest of this instance is the new session's first run.
	Tracker.CheckZone()
end

function Tracker.ResetInstance()
	if CurrentDungeon() then
		ns.Print("You are inside a dungeon. Leave first, then reset.")
		return
	end
	if type(ResetInstances) ~= "function" then
		ns.Print("This client does not let addons reset instances. Use your portrait menu.")
		return
	end
	-- The game answers in chat ("<dungeon> has been reset"), which is also what
	-- tells the tracker that the next entry is a new run.
	if not pcall(ResetInstances) then
		ns.Print("The game refused the reset. Use your portrait menu.")
	end
end

--------------------------------------------------------------------------
-- Wiring
--------------------------------------------------------------------------

function Tracker.Start()
	ns.On("PLAYER_ENTERING_WORLD", function()
		lastMoney = ns.Call(GetMoney) or lastMoney
		ns.Protect(ns.Sound.LeaderCheck, true) -- a sound must not stop the zone check
		Tracker.CheckZone()
		Changed() -- after a loading screen, whether or not the zone check saw a change
		-- The instance id is not always ready on the first frame of a load screen.
		ns.After(2, function()
			Tracker.CheckZone()
			ns.LeadBar.Check() -- walking out is when the lead countdown can show
		end)
		ns.Protect(ns.LeadBar.Check)
	end)
	ns.On("ZONE_CHANGED_NEW_AREA", function()
		Tracker.CheckZone()
		ns.LeadBar.Check()
	end)
	-- Moving about inside: the map id that tells SM's wings apart can arrive late.
	-- It fires everywhere; CheckZone redraws only when something changed.
	ns.On("ZONE_CHANGED_INDOORS", Tracker.CheckZone)

	ns.On("CHAT_MSG_SYSTEM", function(text)
		text = ns.Plain(text)
		local instance = ns.MatchFormat(text, INSTANCE_RESET_SUCCESS)
		if instance then
			ns.Lockout.Reset(ns.db, instance)
		end
		if type(text) == "string" and type(TRANSFER_ABORT_TOO_MANY_INSTANCES) == "string"
			and TRANSFER_ABORT_TOO_MANY_INSTANCES ~= ""
			and text:find(TRANSFER_ABORT_TOO_MANY_INSTANCES, 1, true) then
			local isNew = ns.Lockout.Block(ns.db, ns.Now(), Char())
			ns.Debug("too many instances", isNew)
			Changed()
		end
		-- Only a reset of the open run's instance makes its next entry a new run.
		if instance then
			ns.Protect(ns.LeadBar.Reset)
		end
		local open = ns.db.open
		if instance and open and (not open.instanceName or instance == open.instanceName) then
			Run.Reset(ns.db)
			ns.Debug("reset seen:", instance)
		end
	end)

	ns.On("ENCOUNTER_START", OnEncounterStart)
	ns.On("ENCOUNTER_END", OnEncounterEnd)
	ns.On("BOSS_KILL", OnBossKill)

	ns.On("CHAT_MSG_LOOT", OnLootMessage)
	-- LOOT_READY as well: a fast-loot addon (Leatrix Plus) empties the window on
	-- LOOT_READY, so by LOOT_OPENED there is nothing left to read. Corpses are
	-- counted once by GUID, so hearing both is harmless.
	ns.On("LOOT_READY", OnLootOpened)
	ns.On("LOOT_OPENED", OnLootOpened)
	ns.On("START_LOOT_ROLL", OnLootRoll)
	-- The next window is a new one, even from the same creature or box stack.
	ns.On("LOOT_CLOSED", function()
		window = window + 1
		pick.window = nil
	end)


	-- Only the player's casts: Pick Pocket and the gathering spells.
	ns.OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", OnSpellcast)

	ns.On("PLAYER_MONEY", OnMoney)
	local visits = 0
	-- Repairs: the bill is the repair-all cost when Repair All is clicked (by the
	-- vendor's button or another addon's auto-repair: both call RepairAllItems).
	-- The cost is read again in the hook, and taken from when the vendor opened if
	-- the game has already cleared it. A guild-bank repair is not the player's gold.
	-- Its money still arrives as spending (Run.Money); Run.Repair says how much of
	-- that was repairs. A single item repaired with the repair cursor is not seen.
	-- Seen working: GetRepairAllCost and RepairAllItems in Leatrix_Plus and Mastercraft QoL.lua.
	local repairCost = 0
	local function ReadCost()
		local cost = ns.Plain(ns.Call(GetRepairAllCost))
		return type(cost) == "number" and cost or 0
	end
	if type(hooksecurefunc) == "function" and type(RepairAllItems) == "function" then
		hooksecurefunc("RepairAllItems", function(guild)
			ns.Protect(function()
				if guild then
					ns.Debug("repair", "from the guild bank: not counted")
					return
				end
				local cost = ReadCost()
				if cost <= 0 then
					cost = repairCost
				end
				repairCost = 0
				if Run.Repair(ns.db, ns.Now(), cost) then
					ns.Debug("repair", ns.Coins(cost))
				end
			end)
		end)
	end
	ns.On("MERCHANT_SHOW", function()
		visits = visits + 1
		atMerchant = true
		repairCost = ReadCost()
	end)
	ns.On("MERCHANT_CLOSED", function()
		-- The money for the last sale can land just after the window closes.
		local visit = visits
		ns.After(0.5, function()
			if visit == visits then
				atMerchant = false
			end
		end)
	end)

	-- Lead passing to the character that will reset. The first check only
	-- takes a baseline, so logging in as leader makes no sound.
	ns.On("PARTY_LEADER_CHANGED", function()
		ns.Sound.LeaderCheck()
		ns.LeadBar.Check()
	end)
	ns.On("GROUP_ROSTER_UPDATE", function()
		ns.Sound.LeaderCheck()
		ns.LeadBar.Check()
	end)
	-- The leader going offline: the start of the wait for lead (src/LeadBar.lua).
	ns.On("UNIT_CONNECTION", ns.LeadBar.Check)
	ns.On("PLAYER_LOGOUT", ns.LeadBar.Logout)

	ns.On("PLAYER_REGEN_DISABLED", function()
		Run.CombatStart(ns.db, ns.Now())
	end)
	ns.On("PLAYER_REGEN_ENABLED", function()
		if Run.CombatEnd(ns.db, ns.Now()) then
			Changed()
		end
	end)
	ns.On("PLAYER_DEAD", function()
		if Run.Death(ns.db, ns.Now()) then
			Changed()
		end
	end)
end
