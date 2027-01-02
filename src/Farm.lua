local _, ns = ...

-- Open world farming: whether a farm is on, and one run per zone farmed. Like the
-- run model (src/Run.lua) it makes no game calls and takes `db` and the time
-- (spec/Farm_spec.lua). A farm starts only when the player says so.
--
-- A zone entry is a run with `world = true`, `dungeon = "zone:<id>"` and `stays`
-- (see the end of the shape in src/Run.lua). There is one per zone, session and
-- character: it is made on the first pickup in the zone, timed from the arrival, so a
-- zone only passed through makes nothing, and coming back to the zone carries it on.
--
-- Zone entries never sit in db.open or db.runs. How a dungeon run is resumed, split
-- or joined (Run.Enter, Run.Copy, Run.Join) is read from those two: with a zone entry
-- in them, stepping out of a dungeon, picking a herb at the entrance and walking back
-- in would close the dungeon run, or leave it no longer the last one and so never
-- joined again. They live beside them instead, and Farm.Do puts the entry in db.open
-- only for the length of one Run.* call, so loot and money are counted by the same code.
--
-- db.farm       { startAt, char, zone, zoneAt, run }, nil when off (and on older saves):
--               zone is the key the player is in (nil in an instance), zoneAt when they
--               arrived, run the open zone entry or nil
-- db.worldRuns  closed zone entries, in the order they were closed (nil on older saves)

local Run, Data = ns.Run, ns.Data

local Farm = {}
ns.Farm = Farm

Farm.UNKNOWN = Data.UNKNOWN_ZONE -- outdoors where the game gives no zone
Farm.WORLD = Data.WORLD          -- every zone as one: what Run.Focus gives for open world

function Farm.IsZone(key)
	return type(key) == "string" and key:sub(1, 5) == "zone:"
end

function Farm.On(db)
	return db.farm ~= nil
end

-- The key of a zone, from its map id or, when only its `name` could be read, from the
-- names learned: the zone the farm is in when it has that name, else the lowest map id
-- that has. So one zone is not filed under two keys. nil with neither.
function Farm.KeyFor(db, id, name)
	if id then
		return "zone:" .. id
	elseif not name then
		return nil
	end
	local learned = type(db.learned) == "table" and db.learned or {}
	local here = db.farm and db.farm.zone
	if here and learned[here] and learned[here].name == name then
		return here
	end
	local found
	for key, entry in pairs(learned) do
		local known = type(key) == "string" and tonumber(key:match("^zone:(%d+)$"))
		if known and entry.name == name and (not found or known < found) then
			found = known
		end
	end
	return "zone:" .. (found or name)
end

-- The player left the entry's zone at `now`: its current stay is added up.
local function EndStay(run, now)
	if not run or not run.inside then
		return
	end
	local at = math.max(now, run.lastEntryAt)
	if run.combatSince then
		run.combat = run.combat + math.max(0, at - run.combatSince)
		run.combatSince = nil
	end
	run.stays = (run.stays or 0) + (at - run.lastEntryAt)
	run.inside = false
	run.exitAt = at
end

-- Closes the open entry and files it; one that made nothing is dropped, and the next
-- run takes its number.
local function Park(db, now)
	local run = db.farm.run
	if not run then
		return
	end
	db.farm.run = nil
	EndStay(run, now)
	run.endAt = run.exitAt
	run.inside, run.seen = nil, nil
	if Run.Market(run) > 0 then
		db.worldRuns = db.worldRuns or {}
		db.worldRuns[#db.worldRuns + 1] = run
	elseif db.runSeq == run.id then -- a dungeon run may have a later number
		db.runSeq = run.id - 1
	end
	ns.Changed(db, true)
end

-- Whether `run` is the entry pickups go to now: this zone's, in the live session, by
-- the character farming.
local function Current(db, run)
	return run.dungeon == db.farm.zone and run.char == db.farm.char
		and db.session ~= nil and run.session == db.session.id
end

-- Whether the zone the player is in already has its open entry. A fight or a death is
-- no pickup: it counts only then, and never makes an entry or closes another zone's.
function Farm.Has(db)
	local farm = db.farm
	return farm ~= nil and farm.zone ~= nil and farm.run ~= nil and Current(db, farm.run)
end

-- Takes the current entry out of the closed ones, or nil when it is not there.
local function Reopen(db)
	local closed = db.worldRuns or {}
	for i = #closed, 1, -1 do
		local run = closed[i]
		if Current(db, run) then
			table.remove(closed, i)
			run.endAt = nil
			ns.Changed(db, true)
			return run
		end
	end
	return nil
end

-- Vendor money from this farm's time that found no entry to go to (Till in src/Run.lua)
-- goes to `run`. What is older waits for the next dungeon run, as with no farm on.
local function TakeCash(db, run)
	local cash = db.cashAhead
	if not cash or cash.at < db.farm.startAt then
		return
	end
	db.cashAhead = nil
	run.vendored = (run.vendored or 0) + cash.vendored
	run.spent = (run.spent or 0) + cash.spent
	if cash.repairs > 0 then
		run.repairs = (run.repairs or 0) + cash.repairs
	end
end

-- Starts a farm in zone `key`, in the live session or a new one. Returns true, or
-- nil when one is already on.
function Farm.Start(db, now, char, key, name)
	if db.farm then
		return nil
	end
	Run.Session(db, now)
	db.lastAt = now
	db.farm = { startAt = now, char = char }
	Farm.Arrive(db, now, key, name)
	return true
end

-- The player is outdoors in zone `key` (Farm.UNKNOWN when nil). Said again for the
-- same zone (a /reload, a sub-area) the stay runs on; only the name is learned, as it
-- can become readable a moment late.
function Farm.Arrive(db, now, key, name)
	local farm = db.farm
	local zone = key or Farm.UNKNOWN
	if not farm then
		return
	end
	Data.LearnName(db, key, name)
	if farm.zone == zone then
		return
	end
	EndStay(farm.run, now)
	farm.zone, farm.zoneAt = zone, now
	ns.Changed(db)
end

-- The player is in an instance: the stay is over, the entry waits for them.
function Farm.Away(db, now)
	local farm = db.farm
	if not farm then
		return
	end
	EndStay(farm.run, now)
	farm.zone, farm.zoneAt = nil, nil
	ns.Changed(db)
end

-- The entry for the zone the player is in, made or carried on when needed; nil with
-- no farm on or inside an instance.
function Farm.Entry(db, now)
	local farm = db.farm
	if not farm or not farm.zone then
		return nil
	end
	local open = farm.run
	if open and not Current(db, open) then
		if open.inside then
			-- Still in its zone, but its session is over: its stay ended with the last
			-- thing it recorded, and the next entry's starts with the new session.
			Park(db, open.lastAt)
			farm.zoneAt = math.max(farm.zoneAt, open.exitAt, db.session and db.session.startAt or now)
		else
			Park(db, now)
		end
	end
	local run = farm.run or Reopen(db)
	if not run then
		run = Run.Blank(db, farm.zoneAt, farm.char, farm.zone)
		run.world, run.stays = true, 0
	elseif not run.inside then
		run.inside = true
		run.lastEntryAt = farm.zoneAt
		run.entries = run.entries + 1
	end
	if not farm.run then
		TakeCash(db, run)
	end
	farm.run = run
	return run
end

-- Puts things back after Farm.Do's call, whether it returned or threw.
local function Restore(db, farm, open, ok, ...)
	farm.run, db.open = db.open, open
	if not ok then
		error((...), 0)
	end
	return ...
end

-- Calls fn(db, now, ...), a Run function, with the zone entry as the open run.
-- Returns what it returns; nil, without calling it, when there is no entry.
function Farm.Do(db, now, fn, ...)
	local run = Farm.Entry(db, now)
	if not run then
		return nil
	end
	local farm, open = db.farm, db.open
	db.open = run
	return Restore(db, farm, open, pcall(fn, db, now, ...))
end

-- The copper in `split` (Source.ClaimCoin's: looted coin by source), 0 for nil. Outdoors
-- this is what a gain counts for, not the gain itself: a quest or the mail pays too.
function Farm.Coin(split)
	local copper = 0
	for _, amount in pairs(split or {}) do
		copper = copper + amount
	end
	return copper
end

-- Stops the farm; the session stays live. Returns the zone entries it touched, the
-- one worth most first, or nil when none was on.
function Farm.Stop(db, now)
	local farm = db.farm
	if not farm then
		return nil
	end
	Park(db, now)
	db.farm = nil
	ns.Changed(db)
	local entries = {}
	for _, run in ipairs(db.worldRuns or {}) do
		if run.lastAt >= farm.startAt then
			entries[#entries + 1] = run
		end
	end
	table.sort(entries, function(a, b)
		local worthA, worthB = Run.Market(a), Run.Market(b)
		if worthA ~= worthB then
			return worthA > worthB
		end
		return a.id < b.id
	end)
	return entries
end

-- A farm nobody touched for Run.STALE was forgotten: it and its session end with the
-- last thing recorded, not at `now`. Returns what Farm.Stop does, or nil.
function Farm.Idle(db, now)
	if not db.farm or not db.lastAt or now - db.lastAt <= Run.STALE then
		return nil
	end
	local at = db.lastAt
	-- First, so that a dungeon run idled in is marked stale and can be rejoined.
	Run.CloseStale(db, now)
	local entries = Farm.Stop(db, at)
	Run.EndSession(db, at)
	return entries
end

-- The player logged in as `char`. Besides Farm.Idle, a farm another character left
-- on is stopped before this one can be credited to it. Returns as Farm.Stop does.
function Farm.Login(db, now, char)
	local entries = Farm.Idle(db, now)
	if entries then
		return entries
	end
	if db.farm and db.farm.char ~= char then
		return Farm.Stop(db, db.lastAt or now)
	end
	return nil
end

-- Ends the farm, then the session. Returns the session's id (nil with none live) and
-- what Farm.Stop returns.
function Farm.EndSession(db, now)
	-- A session already quiet ended when it was last touched (Run.EndSession), and no
	-- stay runs past that.
	local quietAt = db.lastAt and now - db.lastAt > Run.SESSION_GAP and db.lastAt
	local entries = Farm.Stop(db, quietAt or now)
	return Run.EndSession(db, now), entries
end

-- The run the panel draws: while a farm is on and the player is `outdoors`, the entry of
-- the zone they are in (Farm.Has: never the one of the zone before, which stays open until
-- the first pickup here); else the open dungeon run, or nil.
function Farm.Focus(db, outdoors)
	return outdoors and Farm.Has(db) and db.farm.run or db.open
end

-- Open world as a whole, over every zone entry (one session's with `sessionID`):
-- { gold (vendor), market, seconds (of the stays), marketPerHour (nil with no time),
-- buckets (Stats.NewBuckets), gather = { [profession key] = { [name] = count } },
-- zones = { { key, name, gold, market, seconds, entries } } }, the zone worth most
-- first and its entries (the runs themselves: READ ONLY) newest first.
function Farm.Summary(db, now, sessionID)
	local Stats = ns.Stats -- loaded after this file
	local s = { gold = 0, market = 0, seconds = 0, buckets = Stats.NewBuckets(), gather = {}, zones = {} }
	local byKey = {}
	for _, run in ipairs(Stats.List(db, sessionID)) do
		if run.world then
			local zone = byKey[run.dungeon]
			if not zone then
				zone = {
					key = run.dungeon, name = Data.Name(run.dungeon, db), gold = 0, market = 0, seconds = 0, entries = {},
				}
				byKey[run.dungeon] = zone
				s.zones[#s.zones + 1] = zone
			end
			table.insert(zone.entries, 1, run)
			for _, into in ipairs({ s, zone }) do
				into.gold = into.gold + Run.Gold(run)
				into.market = into.market + Run.Market(run)
				into.seconds = into.seconds + Run.Duration(run, now)
			end
			Stats.AddRunBuckets(s.buckets, run)
			for kind, tally in pairs(run.gather or {}) do
				local total = s.gather[kind] or {}
				s.gather[kind] = total
				for name, count in pairs(tally) do
					total[name] = (total[name] or 0) + count
				end
			end
		end
	end
	if s.seconds > 0 then
		s.marketPerHour = s.market / s.seconds * 3600
	end
	table.sort(s.zones, function(a, b)
		if a.market ~= b.market then
			return a.market > b.market
		end
		return a.key < b.key
	end)
	return s
end

-- What the flag button does: "end" a farm or a live session, "start" a farm, or
-- "none". A session quiet longer than Run.SESSION_GAP is not live, though db.session
-- is still set.
function Farm.Flag(db, now, outdoors)
	if db.farm or (db.session and now - (db.lastAt or 0) <= Run.SESSION_GAP) then
		return "end"
	end
	return outdoors and "start" or "none"
end
