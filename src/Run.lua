local _, ns = ...

-- The run model. No game calls in this file: every function takes the saved
-- table (`db`) and the time, so it can be unit-tested (spec/Run_spec.lua).
--
-- A run starts when the player walks into a dungeon (run.dungeon, a Data key;
-- runs saved before there was one are Maraudon). Its timer stops when the last
-- boss on that dungeon's route dies (clearAt); a dungeon with no route (a
-- pickpocket or trash farm) has no clear, and its run is timed to the exit. A
-- run stays "open" after that and after they walk out, so later loot, boxes
-- opened outside and the vendor trip are still credited to it. It is closed
-- when the next run starts. Nothing tells a party member that the instance was
-- reset, so a new run is recognised by any of:
--   * the "<instance> has been reset" message, when the client shows it;
--   * walking into a different dungeon;
--   * walking back in alive after at least one boss kill (walking in as a ghost
--     is a corpse run, and resumes the same run). That new run is a "maybe"
--     (run.maybe = the id of the run before) while it could be the player only
--     stepping out: the first creature looted from the run before's copy joins
--     the two again (Run.Copy, Run.Join); another copy, or a boss the run before
--     killed coming up again, settles it as new. The player can join it by hand
--     too (the panel's "Same run?", /stackin same). Walking back into the same dungeon
--     soon after ending the session outside makes a "maybe" run as well; joined,
--     the ended session is live again;
--   * a boss dying that this run has already killed, when the player has walked
--     in again since that kill (the run is split at that entry). Without a new
--     entry it is the same kill reported again: the encounter event can arrive
--     minutes after the boss was seen dead;
--   * a creature from a different instance copy (Run.Copy) after walking in
--     again, or after logging in inside (a party member can reset the instance
--     while the player is logged out in it; Run.Enter's `login`): the copy id in
--     a creature's GUID changes when the instance is reset. Not in a dungeon where
--     every creature has its own (Run.Loose): there the id is ignored.
--     This is what splits a farm with no bosses (pickpocket, trash) when the
--     reset message was missed; walking back into the same copy resumes the run.
--
-- db.open      the open run, or nil
-- db.runs      closed runs, oldest first
-- db.session   { id, startAt, kicked }: runs less than SESSION_GAP apart share a
--              session; kicked once its kickoff ribbon showed (src/UI.lua; nil on
--              older saves, whose sessions with a closed run never show one)
-- db.sessions  [id] = { startAt, endAt }: endAt is set when a session is over, so
--              the time after its last run (vendor, bank alt) is still counted
-- db.lastAt    when anything was last recorded
-- db.carryEntry { at, char, by }: the session was ended inside at `by`; the zone
--              check right after starts the new session's first run in the same
--              instance, which takes `at` as its entryAt (Run.Enter). Cleared there.
-- db.cashAhead { vendored, spent, repairs, at }: vendor money while no session was
--              live, waiting for the next run to start (Run.Money), or with a farm
--              on and no zone entry yet, for the first one (Farm.Entry)
-- db.career    { milestones = { [key] = last round number cheered } } (src/Career.lua)
-- db.loose     { [dungeon] = true }: dungeons whose creatures do not share a copy id
--              (Run.Loose; nil on older saves: none)
-- db.farm, db.worldRuns  the open world farm and its closed zone entries (src/Farm.lua)
-- db.rev, db.closedRev  change counters for the stats caches (ns.Changed; nil on
--              older saves, read as 0)
--
-- A run: id, dungeon, copy (instance copy id, from creature GUIDs), castCopy (the
-- same from the player's spell casts; nil on runs saved before), stale (closed idle
-- while the player was inside, so it can be rejoined: Run.CloseStale), session, char,
-- startAt, endAt, exitAt, lastEntryAt, lastAt, inside,
-- entryAt (when the instance was walked into, if before startAt: the run began
-- mid-instance when a session was ended inside; nil on most runs, read as startAt),
-- loginAt / awayAt (the last login inside, and when the run was last seen before
-- it; nil when never logged in inside), entries, kills = { { id, name, at, fight } } (at = seconds after startAt),
-- clearAt (seconds to the last route boss), coin (looted money), itemValue
-- (vendor price of looted items), vendored / spent (real money at a merchant),
-- repairs (the part of spent that was repair bills; nil on older runs),
-- marketValue (the same with auction prices where better), itemCount,
-- quality = { [quality] = count }, items = { blue-or-better or valuable drops },
-- gather = { herb = { [name] = count }, skin = { ... }, mine = { ... } } (what was gathered),
-- casts = { skin, herb, mine } (how many corpses skinned / nodes picked),
-- destroyed / destroyedValue,
-- loot = { [itemID] = { name, q (quality), n (count), v (vendor each), w (worth each, latest pickup),
-- wt (worth total, exact against marketValue),
-- b (bind type or nil), k (gathering kind or nil), s (the run.by bucket it went in),
-- c / sc (item class and subclass ids) and e (equip slot, e.g. "INVTYPE_FINGER"), each nil
-- when the game gave none and on entries saved before they were kept } }
-- (absent on older runs; partial on a run open across an upgrade),
-- trash = { [npcID] = corpses looted }, trashTotal, pulls, combat, deaths,
-- picks (successful Pick Pocket casts), boxes (boxes opened from the bags),
-- bossLoot = { [npcID] = when looted } (route bosses a loot window showed as a
-- source; `true` from an early build reads as long ago; absent on older runs: none),
-- landed (the tier its landing moment played, src/Landing.lua; nil until it lands),
-- world (true for an open world farm; nil on dungeon runs and older saves) and, on a
-- world run, stays (seconds of finished stays, 0 at first): its time is those plus
-- the current stay while inside, not start to end, and no copy id splits it.

local Run = {}
ns.Run = Run

Run.SESSION_GAP = 30 * 60 -- a longer pause than this starts a new session
Run.STALE = 30 * 60       -- an open run untouched for this long is closed
Run.REJOIN = 24 * 60 * 60 -- the longest break after which a stale run can be rejoined
Run.DUPLICATE = 20        -- two kill reports for one boss inside this are one kill
Run.KEEP_QUALITY = 3      -- item quality (rare) from which single drops are listed
Run.KEEP_WORTH = 20000    -- ...and any drop worth this much copper, whatever its colour
Run.BOX_AFTER = 15 * 60   -- a box opened this long after walking out still counts

-- Whether a box opened now, outside, still belongs to the run: on the way to the
-- vendor, not a lockbox bought and opened in town hours later.
local function BoxTime(run, now)
	return not run.inside and run.exitAt ~= nil and now - run.exitAt <= Run.BOX_AFTER
end
Run.BoxTime = BoxTime

local function Touch(db, now)
	db.lastAt = now
	if db.open then
		db.open.lastAt = now
	end
end

-- Gold the run is certain of: coin plus what its loot sells for at a vendor.
function Run.Gold(run)
	return (run.coin or 0) + (run.itemValue or 0)
end

-- Gold counting auction prices where an item has a better one.
function Run.Market(run)
	return (run.coin or 0) + (run.marketValue or run.itemValue or 0)
end

-- Seconds from walking in to walking out (or to `now` while still inside).
function Run.Duration(run, now)
	if run.world then
		return (run.stays or 0) + (run.inside and math.max(0, now - run.lastEntryAt) or 0)
	end
	local stop = run.endAt or (run.inside and now) or run.exitAt or run.lastAt or run.startAt
	return math.max(0, stop - run.startAt)
end

-- The dungeon last played: the open run's, else the latest run's, else Maraudon.
function Run.LastDungeon(db)
	return Run.Dungeon(db.open or db.runs and db.runs[#db.runs])
end

-- What the screens are about: Farm.WORLD (open world as a whole) while the player is
-- outdoors with a farm on and something picked up, or when the newest run is a zone
-- entry; else the dungeon last played. Route columns, clear records and the Career
-- boss list are its. Compare a run with it through Run.In.
function Run.Focus(db)
	local open, farm = db.open, db.farm
	if farm and farm.zone and farm.run and not (open and open.inside and not open.world) then
		return ns.Farm.WORLD
	end
	local last = open or db.runs and db.runs[#db.runs]
	local lastAt = last and (last.lastAt or last.startAt or 0) or -1
	for _, run in ipairs(db.worldRuns or {}) do
		if run.lastAt > lastAt then
			return ns.Farm.WORLD
		end
	end
	return Run.Dungeon(last)
end

-- Whether `run` is one of those `focus` (Run.Focus) is about.
function Run.In(run, focus)
	if focus == ns.Farm.WORLD then
		return run.world == true
	end
	return not run.world and Run.SameDungeon(Run.Dungeon(run), focus)
end

function Run.Killed(run, bossID)
	for i = #run.kills, 1, -1 do
		if run.kills[i].id == bossID then
			return run.kills[i]
		end
	end
	return nil
end

-- The dungeon a run is in.
function Run.Dungeon(run)
	return run and run.dungeon or ns.Data.DEFAULT
end

-- Whether two dungeon keys are the same place. "sm" is Scarlet Monastery before
-- the map says which wing, so it matches every wing.
local function Same(a, b)
	if a == b then
		return true
	end
	local da, dbase = ns.Data.byKey[a], ns.Data.byKey[b]
	return (a == "sm" or b == "sm") and da ~= nil and dbase ~= nil and da.instanceID == dbase.instanceID
end
Run.SameDungeon = Same

-- Whether two dungeon keys share an instance id (SM's wings and its stand-in).
local function Family(a, b)
	local da, dbase = ns.Data.byKey[a], ns.Data.byKey[b]
	return a == b or (da ~= nil and dbase ~= nil and da.instanceID == dbase.instanceID)
end

-- The session a run started at `now` belongs to: the live one, or a new one when
-- there is none or it has been quiet for longer than SESSION_GAP.
function Run.Session(db, now)
	db.sessions = db.sessions or {}
	if not db.session or not db.lastAt or now - db.lastAt > Run.SESSION_GAP then
		if db.session and db.lastAt then
			-- The old session went quiet: it ended when it was last touched.
			local old = db.sessions[db.session.id] or { startAt = db.session.startAt }
			old.endAt = old.endAt or db.lastAt
			db.sessions[db.session.id] = old
		end
		db.sessionSeq = (db.sessionSeq or 0) + 1
		db.session = { id = db.sessionSeq, startAt = now }
		db.sessions[db.session.id] = { startAt = now }
	end
	return db.session
end

-- A new run with its number taken, not placed in db.open. It is in db.session,
-- whatever its age (Run.Session rolls a quiet one); with none, one is started.
function Run.Blank(db, now, char, dungeon)
	local session = db.session or Run.Session(db, now)
	db.runSeq = (db.runSeq or 0) + 1
	return {
		id = db.runSeq,
		dungeon = dungeon or ns.Data.DEFAULT,
		session = session.id,
		char = char,
		startAt = now,
		lastEntryAt = now,
		lastAt = now,
		inside = true,
		entries = 1,
		kills = {},
		coin = 0,
		itemValue = 0,
		vendored = 0,
		spent = 0,
		itemCount = 0,
		quality = {},
		items = {},
		trash = {},
		trashTotal = 0,
		pulls = 0,
		combat = 0,
		deaths = 0,
	}
end

local function Start(db, now, char, dungeon)
	-- The vendor money waiting in db.cashAhead can go to the last closed run.
	ns.Changed(db, true)
	Run.Session(db, now)
	local run = Run.Blank(db, now, char, dungeon)
	db.open = run
	db.resetSeen = nil
	local cash = db.cashAhead
	db.cashAhead = nil
	-- Vendor money from while no session was live: a repair just before this run is
	-- this session's; selling long before it (after ending the last session) was the
	-- last session's wrap-up, so it goes to the run before.
	if cash then
		local to = now - cash.at <= Run.SESSION_GAP and db.open or db.runs[#db.runs]
		if to then
			to.vendored = (to.vendored or 0) + cash.vendored
			to.spent = (to.spent or 0) + cash.spent
			if cash.repairs > 0 then
				to.repairs = (to.repairs or 0) + cash.repairs
			end
		end
	end
	return db.open
end

-- Closes the open run and files it. A run in which nothing happened (walked in
-- and out) is dropped. Returns the filed run, or nil.
function Run.Finish(db, endAt)
	local run = db.open
	if not run then
		return nil
	end
	db.open = nil
	ns.Changed(db, true)
	run.endAt = endAt or (not run.inside and run.exitAt) or run.lastAt
	if run.combatSince then
		run.combat = run.combat + math.max(0, run.endAt - run.combatSince)
	end
	run.inside, run.seen, run.combatSince, run.fights = nil, nil, nil, nil
	run.maybe = nil -- a saved run is settled: only the open one can be joined
	-- Market, not Gold: loot with only an auction price is still a gain.
	if #run.kills == 0 and Run.Market(run) == 0 then
		-- Dropped from the history, but the entry still used an instance slot.
		db.instances = db.instances or {}
		db.instances[#db.instances + 1] = {
			at = run.entryAt or run.startAt, left = run.endAt, char = run.char,
			name = ns.Data.Name(Run.Dungeon(run), db),
		}
		return nil
	end
	db.runs[#db.runs + 1] = run
	return run
end

-- Ends the session now: the open run is closed, and the next run starts a new
-- session. Returns the id of the session that ended, or nil if there was none.
function Run.EndSession(db, now)
	local session = db.session
	if not session then
		return nil
	end
	-- A session already quiet for longer than SESSION_GAP ended when it was last
	-- touched, as in Start: the flag pressed the next day must not add the day.
	local quietAt = db.lastAt and now - db.lastAt > Run.SESSION_GAP and db.lastAt or nil
	local run = db.open
	if run then
		if run.inside then
			-- Still the same instance for the hourly cap: see db.carryEntry.
			db.carryEntry = { at = run.entryAt or run.startAt, char = run.char, by = now }
		end
		Run.Finish(db, (run.inside and now) or run.exitAt or quietAt or now)
	end
	db.sessions = db.sessions or {}
	local record = db.sessions[session.id] or { startAt = session.startAt }
	record.endAt = quietAt or now
	db.sessions[session.id] = record
	db.session, db.resetSeen = nil, nil
	db.lastAt = now
	return session.id
end

-- The run's time: walking in to the last route boss dying. The run is over as
-- a timed thing at that kill; herbing, looting and the trip out afterwards
-- still belong to the run's gold and to the session's clock, not to this.
-- A run that never cleared is timed to when the player left.
function Run.Time(run, now)
	if run.world then
		return Run.Duration(run, now)
	end
	return run.clearAt or Run.Duration(run, now)
end

-- Brings a save from before runs knew their dungeon up to date: every run
-- without one was Maraudon, the one route was Maraudon's (db.route becomes
-- db.routes.maraudon, kept as the player left it, even empty), and the one
-- instance name was the open run's. Safe to run on every load.
function Run.Migrate(db)
	ns.Changed(db, true)
	for _, run in ipairs(type(db.runs) == "table" and db.runs or {}) do
		run.dungeon = run.dungeon or ns.Data.DEFAULT
	end
	if db.open then
		db.open.dungeon = db.open.dungeon or ns.Data.DEFAULT
		db.open.instanceName = db.open.instanceName or db.instanceName
	end
	if type(db.route) == "table" then
		db.routes = type(db.routes) == "table" and db.routes or {}
		db.routes[ns.Data.DEFAULT] = db.routes[ns.Data.DEFAULT] or db.route
	end
	db.route, db.instanceName = nil, nil
	-- An open run saved before Run.Loose: the corpses it looted (run.seen) already
	-- say whether its dungeon's creatures share a copy id. Two that differ were never
	-- a reset, which would have split the run; known now, the reload that brought
	-- this (an entry) does not split it on the next corpse.
	local open = db.open
	local first
	for guid in pairs(open and type(open.seen) == "table" and open.seen or {}) do
		local copy = ns.CopyID(guid)
		first = first or copy
		if copy and copy ~= first then
			db.loose = type(db.loose) == "table" and db.loose or {}
			db.loose[Run.Dungeon(open)] = true
			break
		end
	end
end

-- Closes an open run nobody has touched for a long time (logged out mid-run).
function Run.CloseStale(db, now)
	local run = db.open
	if run and now - (run.lastAt or run.startAt) > Run.STALE then
		-- Closed while the player was still inside (logged out in it, or idle): they
		-- may come back to the same instance after the break, and rejoin it (Run.Enter).
		local inside = run.inside
		local closed = Run.Finish(db)
		if closed and inside then
			closed.stale = true
		end
		return closed
	end
	return nil
end

-- The player is inside dungeon `dungeon` (a Data key; Maraudon when nil).
-- Returns the run, what happened ("same", "login", "resume" or "new") and the run
-- that was closed to make room, if any.
-- `login` is the first zone check after a login or /reload. Found inside the open
-- run's dungeon, it counts as walking in again ("login"): a party member may have
-- reset the instance while the player was logged out inside, and the game then
-- puts them straight into the new copy, with no exit and no reset message. The
-- run carries on, and a creature from another copy or a boss it killed coming up
-- again splits it at the login (Run.Copy, Run.BossStart), as after any entry.
-- Still inside, the map can only make the dungeon more exact: "sm" becomes its
-- wing, and a run with no kill yet takes the wing reported. A run with kills
-- keeps its wing, so a stray map id mid-clear never splits or relabels it.
Run.CARRY = 5 -- seconds from ending a session inside to the zone check that follows

function Run.Enter(db, now, char, ghost, dungeon, login)
	dungeon = dungeon or ns.Data.DEFAULT
	local carryEntry = db.carryEntry
	db.carryEntry = nil
	local run = db.open
	local same = run and Same(Run.Dungeon(run), dungeon)
	if run and run.inside and Family(Run.Dungeon(run), dungeon) then
		if dungeon ~= "sm" and Run.Dungeon(run) ~= dungeon and (run.dungeon == "sm" or #run.kills == 0) then
			run.dungeon = dungeon
		end
		if login then
			run.awayAt = run.lastAt -- last seen before logging out: where a split ends it
			run.loginAt = now
			run.lastEntryAt = now
			run.entries = run.entries + 1
		end
		Touch(db, now)
		return run, login and "login" or "same"
	end
	local closed, maybe
	-- No open run and no session: the session was ended (the flag). Ended outside and
	-- back in the same dungeon soon after, the player may be carrying on in the same
	-- instance, so the new run is a "maybe" too, settled as below. Ended inside, the
	-- rest of the instance is meant to be the new session's first run
	-- (Tracker.NewSession): the run was closed at that moment, after its last exit.
	-- A run closed by hand (/stackin end) leaves the session live, and stays closed.
	local last = not run and not db.session and db.runs[#db.runs]
	local carry = last and Same(Run.Dungeon(last), dungeon) and last.exitAt ~= nil
		and last.endAt == last.exitAt and now - (last.lastAt or last.endAt) <= Run.STALE
	-- Back after a long break: the run before was closed idle while the player was
	-- inside it. However long the break, the copy decides (Run.Copy): the same one
	-- rejoins it, without the break (Run.Join); another one makes this a new run.
	local idle = not run and db.runs[#db.runs]
	local back = idle and idle.stale and Same(Run.Dungeon(idle), dungeon) and (idle.copy or idle.castCopy)
		and now - idle.endAt <= Run.REJOIN and idle
	if run then
		local stale = now - (run.lastAt or run.startAt) > Run.STALE
		local alive = #run.kills > 0 and not ghost
		local fresh = db.resetSeen or not same or alive or stale
		-- Walking back in alive is the one reason that can be wrong: the player may
		-- only have stepped out (vendor, mail). The new run is a "maybe" until the
		-- first creature looted says which copy this is (Run.Copy), a boss the last
		-- run killed dies again, or the player joins it by hand (Run.Join).
		maybe = alive and not db.resetSeen and same and not stale
		if not fresh then
			if dungeon ~= "sm" then
				run.dungeon = dungeon -- the stand-in, now known
			end
			run.inside = true
			run.lastEntryAt = now
			run.entries = run.entries + 1
			Touch(db, now)
			return run, "resume"
		end
		if run.inside then
			Run.Leave(db, now)
		end
		closed = Run.Finish(db)
	end
	run = Start(db, now, char, dungeon)
	if carryEntry and carryEntry.char == char and now - carryEntry.by <= Run.CARRY then
		run.entryAt = carryEntry.at
	end
	if maybe and closed and closed.session == run.session then
		run.maybe = closed.id
	elseif carry then
		run.maybe = last.id
	elseif back then
		run.maybe = back.id
	end
	Touch(db, now)
	return run, "new", closed
end

function Run.Leave(db, now)
	local run = db.open
	if not run or not run.inside then
		return nil
	end
	if run.combatSince then
		run.combat = run.combat + math.max(0, now - run.combatSince)
		run.combatSince = nil
	end
	run.inside = false
	run.exitAt = now
	run.fights = nil
	Touch(db, now)
	return run
end

-- The instance was reset: the next time the player walks in is a new run.
function Run.Reset(db)
	if db.open and not db.open.inside then
		db.resetSeen = true
	end
end

-- Whether a report of `kill`'s boss at `now` is that same kill again. An
-- instance cannot reset under the player, so it is unless they have walked in
-- again since. After a login inside, only a pull (`start`) says the boss is up
-- again: a kill report can be the old kill arriving late across a /reload, and
-- the new copy is told by its first creature anyway (Run.Copy).
local function Repeat(run, kill, now, start)
	if not start and run.loginAt and run.loginAt == run.lastEntryAt then
		return true
	end
	return now - (run.startAt + kill.at) <= Run.DUPLICATE or run.lastEntryAt <= run.startAt + kill.at
end

-- A boss this run already killed is up again: the instance was reset without
-- us noticing. Close the run and start the next one from the last entry.
local function Split(db, now)
	local old = db.open
	local startAt = old.lastEntryAt
	-- It ended at its last exit, or when last seen before a login inside (awayAt),
	-- whichever came last before this entry: never across time logged out.
	local endAt
	for _, at in ipairs({ old.exitAt or false, old.awayAt or false }) do
		if at and at <= startAt and (not endAt or at > endAt) then
			endAt = at
		end
	end
	local closed = Run.Finish(db, endAt or startAt)
	if not closed and db.runSeq == old.id then -- a zone entry may have a later number (src/Farm.lua)
		db.runSeq = old.id - 1 -- dropped (nothing in it): the new run takes its number
	end
	local run = Start(db, startAt, old.char, old.dungeon)
	Touch(db, now)
	return run, closed
end

-- The player says this instance is a new run (/stackin split): the reset was
-- missed and nothing has split the run yet. It is split at the last entry, as a
-- new copy or a repeat boss would split it (a login inside counts as an entry).
-- Returns the new run and the closed one, or nil and why: "outside" (not in the
-- dungeon), "start" (no entry since the run started: it is already this instance).
-- Loot picked up since that entry stays with the run before; split straight away.
function Run.SplitHere(db, now)
	local run = db.open
	if not run or not run.inside then
		return nil, "outside"
	end
	if run.lastEntryAt <= run.startAt then
		return nil, "start"
	end
	return Split(db, now)
end

-- The saved run a "maybe" run may be joined to: the newest one, when it is the
-- one the open run was started after.
local function Previous(db, run)
	local last = db.runs[#db.runs]
	return run and run.maybe ~= nil and last and last.id == run.maybe and last or nil
end

-- A boss the run before already killed is up again in a "maybe" run: the instance
-- was reset, so this is a new run after all.
local function Settle(db, run, bossID)
	local before = run.maybe and Previous(db, run)
	if before and Run.Killed(before, bossID) then
		run.maybe = nil
	end
end

-- Adds `from`'s counts into `into`: numbers are summed and tables of counts
-- merged key by key (quality, trash, by.<source>, gather.<kind>, casts).
local function AddCounts(into, from)
	for key, value in pairs(from) do
		if type(value) == "number" then
			into[key] = (into[key] or 0) + value
		elseif type(value) == "table" then
			into[key] = into[key] or {}
			AddCounts(into[key], value)
		end
	end
end

-- What a run holds that is not a count, so Run.Join does not add it up.
local NOT_COUNTS = {
	id = true, dungeon = true, session = true, char = true, startAt = true, endAt = true,
	exitAt = true, lastEntryAt = true, lastAt = true, inside = true, kills = true,
	clearAt = true, items = true, loot = true, copy = true, seen = true, fights = true,
	combatSince = true, landed = true, maybe = true, instanceName = true, bossLoot = true,
	marketValue = true, entries = true, loginAt = true, awayAt = true, castCopy = true,
	entryAt = true, stale = true, copyAt = true,
}

-- When the last open world zone entry of `session` ended (an open one: was last
-- touched), or nil when it has none. They are not in db.runs (src/Farm.lua).
local function ZoneEnd(db, session)
	local last
	local function See(run)
		if run and run.session == session then
			last = math.max(last or 0, run.endAt or run.lastAt or run.startAt)
		end
	end
	for _, run in ipairs(db.worldRuns or {}) do
		See(run)
	end
	See(db.farm and db.farm.run)
	return last
end

-- Joins the open run to the saved run it was started after (it must be a "maybe"
-- run, see Run.Enter): the player only stepped out and walked back into the same
-- instance. The saved run is opened again with everything the newer one had (its
-- loot, kills, money and time inside) and the newer one is gone, as if the player
-- had never left. `route` (Data.Route) lets the joined kills time the clear.
-- When the player had ended the session in between, the newer run is the first of
-- a new session: that session goes and the ended one is live again, so its run,
-- its clock and its kickoff are as they were. Not when the new session has an open
-- world zone entry: it has farming of its own, so it stays and nothing is joined.
-- Returns the run, or nil when there is nothing to join.
function Run.Join(db, now, route)
	local run = db.open
	local before = Previous(db, run)
	if not before then
		return nil
	end
	if before.stale then
		-- Back after a long break (Run.CloseStale): the run carries on from where it
		-- stopped, so the break is neither run time nor session time. It moves into
		-- the session it is finished in, and keeps when it entered the instance
		-- (entryAt: the hourly slot).
		local gap = run.startAt - before.endAt
		if gap > 0 then
			before.entryAt = before.entryAt or before.startAt
			before.startAt = before.startAt + gap
		end
		-- The session it leaves now ends with its last other run or zone entry, or goes
		-- if it had none, so the time before the break is not counted there as well.
		local old = before.session
		before.session = run.session
		before.stale = nil
		db.sessions = db.sessions or {}
		if old ~= run.session and db.sessions[old] then
			local lastEnd = ZoneEnd(db, old)
			for i = 1, #db.runs - 1 do -- the last saved run is `before` itself
				local other = db.runs[i]
				if other.session == old and other.endAt and (not lastEnd or other.endAt > lastEnd) then
					lastEnd = other.endAt
				end
			end
			if lastEnd then
				db.sessions[old].endAt = lastEnd
			else
				db.sessions[old] = nil
			end
		end
	elseif before.session ~= run.session then
		db.sessions = db.sessions or {}
		local ended = db.sessions[before.session]
		if not ended or not db.session or db.session.id ~= run.session or ZoneEnd(db, run.session) then
			return nil
		end
		ended.endAt = nil
		db.sessions[run.session] = nil
		if db.sessionSeq == run.session then
			db.sessionSeq = run.session - 1
		end
		db.session = { id = before.session, startAt = ended.startAt, kicked = true }
	end
	table.remove(db.runs)
	ns.Changed(db, true)
	-- Market first: either side may lack it (saved before auction prices), and
	-- then its vendor total stands in, as in Run.Loot.
	if before.marketValue or run.marketValue then
		before.marketValue = (before.marketValue or before.itemValue or 0) + (run.marketValue or run.itemValue or 0)
	end
	for key, value in pairs(run) do
		if not NOT_COUNTS[key] then
			if type(value) == "number" then
				before[key] = (before[key] or 0) + value
			elseif type(value) == "table" then
				before[key] = before[key] or {}
				AddCounts(before[key], value)
			end
		end
	end
	for id, entry in pairs(run.loot or {}) do
		before.loot = before.loot or {}
		local mine = before.loot[id]
		if mine then
			mine.n, mine.wt, mine.w = mine.n + entry.n, mine.wt + entry.wt, entry.w
		else
			before.loot[id] = entry
		end
	end
	for _, item in ipairs(run.items) do
		before.items[#before.items + 1] = item
	end
	for npc, at in pairs(run.bossLoot or {}) do
		before.bossLoot = before.bossLoot or {}
		before.bossLoot[npc] = at
	end
	local shift = run.startAt - before.startAt
	for _, kill in ipairs(run.kills) do
		kill.at = kill.at + shift
		before.kills[#before.kills + 1] = kill
	end
	if not before.clearAt and run.clearAt then
		before.clearAt = run.clearAt + shift
	elseif not before.clearAt and route and next(route) then
		local last = 0
		for id in pairs(route) do
			local kill = Run.Killed(before, id)
			if not kill then
				last = nil
				break
			end
			last = math.max(last, kill.at)
		end
		before.clearAt = last
	end
	before.entries = (before.entries or 1) + (run.entries or 1)
	before.endAt = nil
	before.inside, before.exitAt, before.lastEntryAt = run.inside, run.exitAt, run.lastEntryAt
	before.loginAt, before.awayAt = run.loginAt, run.awayAt
	before.lastAt = math.max(before.lastAt or 0, run.lastAt or 0)
	before.seen, before.fights, before.combatSince = run.seen, run.fights, run.combatSince
	before.copy = before.copy or run.copy
	before.castCopy = before.castCopy or run.castCopy
	before.instanceName = before.instanceName or run.instanceName
	db.open = before
	if db.runSeq == run.id then
		db.runSeq = run.id - 1 -- the next run takes the number this one had
	end
	Touch(db, now)
	return before
end

-- Whether creatures in `dungeon` have been seen not to share a copy id: two looted
-- in one stay, with no entry between them, gave different ones (Dire Maul, Jan 1
-- 2027: a different value on every creature). There the id cannot tell a reset
-- from a corpse run, so Run.Copy neither splits, joins nor settles by it; the
-- reset message, a repeat boss and the player still do.
function Run.Loose(db, dungeon)
	return (db.loose and db.loose[dungeon]) == true
end

-- A creature from instance copy `copy` was seen (a loot window's GUID), or, with
-- `source` "cast", a spell the player cast (its cast GUID). The run keeps the first
-- copy of each kind it sees. A different copy after the player walked in
-- again means the instance was reset while they were out: the run is split at
-- that entry, as a repeat boss kill splits it. Returns the open run and the run
-- closed by a split, if any.
function Run.Copy(db, now, copy, source, map)
	local run = db.open
	-- A world run has no instance, so a copy id says nothing about it.
	if not run or not run.inside or run.world or copy == nil then
		return run
	end
	-- From another map: a cast just after zoning out, before the zone check has
	-- noticed. Only the run's own dungeon says anything about its copy.
	local own = ns.Data.InstanceID(Run.Dungeon(run))
	if map and own and map ~= own then
		return run
	end
	-- Casts and creatures each keep their own copy, compared only with their own
	-- kind: the two are read from different GUIDs (src/Util.lua, ns.CopyID).
	local field = source == "cast" and "castCopy" or "copy"
	local key = Run.Dungeon(run)
	if field == "copy" then
		-- Two creatures of one stay with different copies: here the field is not the
		-- copy at all, and says nothing from now on (Run.Loose).
		local readAt = run.copyAt
		run.copyAt = now
		if not Run.Loose(db, key) and run.copy and run.copy ~= copy and readAt and readAt >= run.lastEntryAt then
			db.loose = db.loose or {}
			db.loose[key] = true
		end
		if Run.Loose(db, key) then
			return run
		end
	end
	-- A "maybe" run (walked back in alive, or back after a long break) is settled by
	-- its first copy: the copy the run before saw means the same instance, and the
	-- two are one run again; another copy means the instance was reset.
	local before = run.maybe and Previous(db, run)
	if before and not run[field] and before[field] ~= nil then
		if before[field] == copy then
			local joined = Run.Join(db, now)
			if joined then
				return joined, nil, true
			end
		end
		run.maybe = nil
		before.stale = nil -- settled: a later entry never offers it again
	end
	if not run[field] then
		run[field] = copy
		return run
	end
	if run[field] == copy or run.lastEntryAt <= run.startAt then
		return run
	end
	local closed
	run, closed = Split(db, now)
	run[field] = copy
	if field == "copy" then
		run.copyAt = now
	end
	return run, closed
end

function Run.BossStart(db, now, bossID)
	local run = db.open
	if not run or not run.inside then
		return nil
	end
	Settle(db, run, bossID)
	local closed
	local kill = Run.Killed(run, bossID)
	if kill then
		if Repeat(run, kill, now, true) then
			return run
		end
		run, closed = Split(db, now)
	end
	-- Several fights can be under way at once: Rotgrip is pulled first and
	-- dragged to Gizlock, so each boss keeps its own start time.
	run.fights = run.fights or {}
	run.fights[bossID] = run.fights[bossID] or now
	Touch(db, now)
	return run, closed
end

-- Records a boss kill. `soft` kills come from looting the corpse, which can be
-- long after the kill, so they never count as a second kill. Returns the run,
-- the kill (nil when it was a repeat report), and a run closed by a split.
function Run.BossKill(db, now, bossID, name, route, soft)
	local run = db.open
	if not run or not run.inside then
		return nil
	end
	if not soft then
		Settle(db, run, bossID)
	end
	local closed
	local kill = Run.Killed(run, bossID)
	if kill then
		if soft or Repeat(run, kill, now) then
			return run, nil
		end
		run, closed = Split(db, now)
	end
	kill = { id = bossID, name = name, at = now - run.startAt }
	if run.fights and run.fights[bossID] then
		kill.fight = now - run.fights[bossID]
		run.fights[bossID] = nil
	end
	run.kills[#run.kills + 1] = kill
	if not run.clearAt and route and next(route) then
		local cleared = true
		for id in pairs(route) do
			if not Run.Killed(run, id) then
				cleared = false
				break
			end
		end
		if cleared then
			run.clearAt = kill.at
		end
	end
	Touch(db, now)
	return run, kill, closed
end

-- A run's loot by where it came from: by.boss, by.mob, by.skin, by.herb and by.mine (the
-- professions) and by.other (chests, anything unattributed), each { coin, items
-- (vendor value), market (auction prices where better), count }. A run from the
-- first build of this has by.gather for skins and herbs together.

local function Bucket(run, source)
	run.by = run.by or {}
	local bucket = run.by[source]
	if not bucket then
		bucket = { coin = 0, items = 0, market = 0, count = 0 }
		run.by[source] = bucket
	end
	return bucket
end

-- The auction house keeps 5% of a sale, so a listing is worth 95% of its price.
Run.AH_CUT = 0.95

-- What one of an item is worth: its auction price after the cut when that beats
-- the vendor, else the vendor price. Bind on pickup (1) and quest (4) items
-- cannot be listed, so they are only ever worth the vendor price.
function Run.Worth(item)
	local vendor = item.value or 0
	if item.bind == 1 or item.bind == 4 then
		return vendor
	end
	return math.max(vendor, math.floor((item.ah or 0) * Run.AH_CUT))
end

-- item = { id, name, quality, count, value, ah, kind, source, class, subclass, slot }: value is the
-- vendor price of one, ah its auction price when it can be sold there, kind
-- "skin", "herb" or "mine" for gathered materials, source "boss" / "mob" / "other" for
-- what it was looted from. Gathered materials are their own source, whatever
-- corpse they were skinned from.
function Run.Loot(db, now, item)
	local run = db.open
	-- A box opened after walking out still belongs to the run it came from.
	if not run or not (run.inside or (item.source == "box" and BoxTime(run, now))) then
		return nil
	end
	local count = item.count or 1
	local quality = item.quality or 1
	local worth = Run.Worth(item)
	run.itemCount = run.itemCount + count
	run.itemValue = run.itemValue + (item.value or 0) * count
	-- Runs saved before auction prices existed have no marketValue: start it
	-- from the vendor total so the two never disagree about earlier loot.
	run.marketValue = (run.marketValue or (run.itemValue - (item.value or 0) * count)) + worth * count
	run.quality[quality] = (run.quality[quality] or 0) + count
	local gathered = item.kind ~= nil and ns.Data.Gathering(item.kind) ~= nil
	local key = gathered and item.kind or item.source or "other"
	local bucket = Bucket(run, key)
	bucket.items = bucket.items + (item.value or 0) * count
	bucket.market = bucket.market + worth * count
	bucket.count = bucket.count + count
	if gathered then
		run.gather = run.gather or {}
		run.gather[item.kind] = run.gather[item.kind] or {}
		local tally = run.gather[item.kind]
		tally[item.name] = (tally[item.name] or 0) + count
	end
	if item.id then
		run.loot = run.loot or {}
		local entry = run.loot[item.id]
		if not entry then
			entry = {
				name = item.name, q = quality, n = 0, v = item.value or 0, w = worth, wt = 0,
				b = item.bind, k = item.kind, s = key,
				c = type(item.class) == "number" and item.class or nil,
				sc = type(item.class) == "number" and type(item.subclass) == "number" and item.subclass or nil,
				e = type(item.slot) == "string" and item.slot ~= "" and item.slot or nil,
			}
			run.loot[item.id] = entry
		end
		entry.n = entry.n + count
		entry.w = worth
		entry.wt = entry.wt + worth * count
	end
	if quality >= Run.KEEP_QUALITY or worth * count >= Run.KEEP_WORTH then
		run.items[#run.items + 1] = {
			id = item.id, name = item.name, quality = quality, count = count, value = item.value or 0,
			ah = item.ah,
		}
	end
	Touch(db, now)
	return run
end

-- The player skinned a corpse or picked a herb (one successful cast).
function Run.Gathered(db, now, kind)
	local run = db.open
	if not run or not run.inside then
		return nil
	end
	if not run.casts then
		run.casts = {}
		for _, entry in ipairs(ns.Data.gathering) do
			run.casts[entry.key] = 0
		end
	end
	run.casts[kind] = (run.casts[kind] or 0) + 1
	Touch(db, now)
	return run
end

-- Takes `count` of an item off one run: its gold, its worth, the bucket of the
-- source it was looted from and, with `entry` (its loot entry), the item count.
-- The worth taken off is the entry's own where it has one (all of what is left
-- when the last of the item goes), so marketValue stays the sum of the entries' wt.
local function TakeOff(run, count, value, worth, entry, itemID)
	local lost = (worth or value) * count
	if entry then
		entry.n = entry.n - count
		if entry.n <= 0 then
			lost = entry.wt
			run.loot[itemID] = nil
		else
			lost = math.min(lost, entry.wt)
			entry.wt = entry.wt - lost
		end
	end
	run.destroyed = (run.destroyed or 0) + count
	run.destroyedValue = (run.destroyedValue or 0) + value * count
	run.itemValue = math.max(0, run.itemValue - value * count)
	-- They come off the share of the source they were looted from (`s` on the
	-- loot entry); greys of a run saved before that came from mobs. "other" is
	-- what is left over (Stats.RunBuckets), so it needs no change.
	local key = entry and entry.s or "mob"
	if key ~= "other" then
		local bucket = Bucket(run, key)
		bucket.items = math.max(0, bucket.items - value * count)
		bucket.market = math.max(0, bucket.market - lost)
	end
	if run.marketValue then
		run.marketValue = math.max(0, run.marketValue - lost)
	end
end

-- `count` of a looted item worth `value` (vendor) and `worth` (best price)
-- each were destroyed to make bag space: they no longer count as gold.
-- The trash can clears greys looted in any run, and a stack can hold several
-- runs' worth, so with `itemID` each piece comes off the run that looted it: the
-- open run first, then the newest earlier ones, no more than each one holds.
-- Pieces no run holds were never counted as gold: they are only counted as
-- destroyed. Without `itemID` (older callers) it all comes off the open run.
function Run.Destroyed(db, now, count, value, worth, itemID)
	local open = db.open
	if not open then
		return nil
	end
	if not itemID then
		TakeOff(open, count, value, worth)
		Touch(db, now)
		return open
	end
	local left, closed = count, false
	local function From(run)
		local entry = run.loot and run.loot[itemID]
		if left > 0 and entry and (entry.n or 0) > 0 then
			local taken = math.min(left, entry.n)
			TakeOff(run, taken, value, worth, entry, itemID)
			left = left - taken
			return true
		end
	end
	From(open)
	local runs = db.runs or {}
	for i = #runs, 1, -1 do
		if runs[i] ~= open and From(runs[i]) then
			closed = true
		end
	end
	if left > 0 then
		open.destroyed = (open.destroyed or 0) + left
		open.destroyedValue = (open.destroyedValue or 0) + value * left
	end
	if closed then
		-- A saved run lost gold: the all-time sums built from db.runs are stale.
		ns.Changed(db, true)
	end
	Touch(db, now)
	return open
end

-- Where vendor money goes, and whether a session is live: the open run while its
-- session is, else db.cashAhead until the next run starts (see Start). Before,
-- money with no open run was lost, and a sale or repair the next day touched the
-- old session and kept it alive, so the evening's runs joined yesterday's session.
-- With an open world farm on (src/Farm.lua) and no live dungeon run, it goes to the
-- open zone entry, else to the session's newest closed one, else it waits in
-- db.cashAhead for the next one; a vendor makes no entry, or every city would have
-- one. Whichever it is, the vendor counts as activity, so the farm does not go idle.
local function Till(db, now)
	local run = db.open
	if run and db.session and db.lastAt and now - db.lastAt <= Run.SESSION_GAP then
		return run, true
	end
	local farm = db.farm
	if farm then
		db.lastAt = now -- not Touch: an open dungeon run here is not the one being played
		if farm.run then
			return farm.run, false
		end
		local closed = db.worldRuns or {}
		for i = #closed, 1, -1 do
			if db.session and closed[i].session == db.session.id then
				ns.Changed(db, true)
				return closed[i], false
			end
		end
	end
	local cash = db.cashAhead or { vendored = 0, spent = 0, repairs = 0 }
	cash.at = now
	db.cashAhead = cash
	return cash, false
end

-- A repair bill of `cost` copper (the game's repair-all cost when it was clicked).
-- Its money also arrives through Run.Money as spending; this says how much of
-- that spending was repairs.
function Run.Repair(db, now, cost)
	if type(cost) ~= "number" or cost <= 0 then
		return nil
	end
	local till, live = Till(db, now)
	till.repairs = (till.repairs or 0) + cost
	if live then
		Touch(db, now)
	end
	return till
end

-- The player's money changed by `delta` copper. At a merchant it is a sale
-- (or a repair bill, or a purchase); inside the instance a gain is looted coin.
-- Anything else (mail, trades, the auction house) is not the farm's doing and is
-- ignored. `split` = { boss, mob, pick, box, other } says how looted coin divides
-- by source. Outside, only a box's coin counts (a box opened on the way out).
function Run.Money(db, now, delta, atMerchant, split)
	if delta == 0 then
		return nil
	end
	if atMerchant then
		local till, live = Till(db, now)
		if delta > 0 then
			till.vendored = till.vendored + delta
		else
			till.spent = till.spent - delta
		end
		if live then
			Touch(db, now)
		end
		return till
	end
	local run = db.open
	if not run then
		return nil
	end
	if delta > 0 and (run.inside or (split and (split.box or 0) > 0 and BoxTime(run, now))) then
		if not run.inside then
			split = { box = split.box }
			delta = split.box
		end
		run.coin = run.coin + delta
		split = split or { other = delta }
		for source, amount in pairs(split) do
			if amount > 0 then
				local bucket = Bucket(run, source)
				bucket.coin = bucket.coin + amount
			end
		end
	else
		return nil
	end
	Touch(db, now)
	return run
end

-- corpses = { { guid, npc } }: the creatures a loot window was opened on. Each
-- corpse counts once. Returns how many were new trash and a list of boss ids
-- among the new ones.
function Run.Corpses(db, now, corpses, bosses)
	local run = db.open
	if not run or not run.inside then
		return 0, {}
	end
	run.seen = run.seen or {}
	local added, bossIDs = 0, {}
	for _, corpse in ipairs(corpses) do
		if corpse.guid and corpse.npc and not run.seen[corpse.guid] then
			run.seen[corpse.guid] = true
			if bosses and bosses[corpse.npc] then
				bossIDs[#bossIDs + 1] = corpse.npc
			else
				run.trash[corpse.npc] = (run.trash[corpse.npc] or 0) + 1
				run.trashTotal = run.trashTotal + 1
				added = added + 1
			end
		end
	end
	if added > 0 then
		Touch(db, now)
	end
	return added, bossIDs
end

-- A loot window showed boss `npc` as a source at `now`: the boss is looted
-- (src/Landing.lua waits a moment after it for the items and coin to arrive).
function Run.BossLooted(db, now, npc)
	local run = db.open
	if not run or not npc then
		return
	end
	run.bossLoot = run.bossLoot or {}
	run.bossLoot[npc] = now
	Touch(db, now)
end

-- The player picked a pocket (one successful Pick Pocket cast).
function Run.Picked(db, now)
	local run = db.open
	if run and run.inside then
		run.picks = (run.picks or 0) + 1
		Touch(db, now)
	end
	return run
end

-- The player opened a box from their bags (a loot window from an item).
-- Returns the run that counted it, or nil (none open, or too long after the exit).
function Run.Boxed(db, now)
	local run = db.open
	if not run or not (run.inside or BoxTime(run, now)) then
		return nil
	end
	run.boxes = (run.boxes or 0) + 1
	Touch(db, now)
	return run
end

function Run.CombatStart(db, now)
	local run = db.open
	if run and run.inside and not run.combatSince then
		run.combatSince = now
		run.pulls = run.pulls + 1
		Touch(db, now)
	end
end

-- Whether a fight of the open run ended (false out of combat or with no run).
function Run.CombatEnd(db, now)
	local run = db.open
	if run and run.combatSince then
		run.combat = run.combat + math.max(0, now - run.combatSince)
		run.combatSince = nil
		Touch(db, now)
		return true
	end
	return false
end

-- Whether the death was counted: only inside the open run's instance.
function Run.Death(db, now)
	local run = db.open
	if run and run.inside then
		run.deaths = run.deaths + 1
		Touch(db, now)
		return true
	end
	return false
end

-- Every Run function that takes `db` changes it, except these readers: each of
-- the others marks the save changed (ns.Changed) when it returns, so the stats
-- caches (src/Stats.lua) never serve figures from before the change. Done here,
-- in one place, so a new mutator cannot forget it; a new reader that takes `db`
-- belongs in this list, or it empties the caches each time it is called. Start,
-- Finish and Migrate also mark the closed runs changed themselves. CloseStale is
-- asked every second by the panel and changes nothing unless it calls Run.Finish,
-- which marks the change itself, so it counts as a reader.
local READERS = {
	Gold = true, Market = true, Duration = true, Focus = true, Killed = true, Dungeon = true,
	SameDungeon = true, LastDungeon = true, In = true, Time = true, Worth = true, CloseStale = true,
	BoxTime = true,
}

local function After(db, ...)
	ns.Changed(db)
	return ...
end

for name, fn in pairs(Run) do
	if type(fn) == "function" and not READERS[name] then
		Run[name] = function(db, ...)
			return After(db, fn(db, ...))
		end
	end
end
