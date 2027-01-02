local _, ns = ...

-- Totals and averages over the saved runs. No game calls (spec/Stats_spec.lua).
--
-- Open world zone entries (run.world, src/Farm.lua) are kept apart from the runs in
-- the save and put among them here: their gold, loot and time count in every total,
-- but an entry is never a "run" in a count, an average per run or a record.

local Stats = {}
ns.Stats = Stats

local Run = ns.Run

local function RunEnd(run, now)
	if run.world then
		-- Its time is its stays, with other zones in between: not start to end.
		return run.endAt or (run.inside and now) or run.exitAt or run.lastAt
	end
	return run.startAt + Run.Duration(run, now)
end

-- Whether `a` is listed after `b`. Dungeon runs keep the order they were saved in;
-- a zone entry goes by when it started.
local function Later(a, b)
	if not a.world and not b.world then
		return false
	elseif a.startAt ~= b.startAt then
		return a.startAt > b.startAt
	elseif a.world and b.world then
		return a.id > b.id
	end
	return a.world == true
end

-- Puts an open run or entry in its place in `list`.
local function Insert(list, run)
	local at = #list + 1
	while at > 1 and Later(list[at - 1], run) do
		at = at - 1
	end
	table.insert(list, at, run)
end

-- The closed runs and zone entries together, oldest first: db.runs itself when
-- there are no entries, so read only.
local function Merge(db)
	local worldRuns = db.worldRuns
	if not worldRuns or #worldRuns == 0 then
		return db.runs
	end
	local zones = {}
	for i, run in ipairs(worldRuns) do
		zones[i] = run
	end
	table.sort(zones, function(a, b) return Later(b, a) end)
	local list, nextZone = {}, 1
	for _, run in ipairs(db.runs) do
		while zones[nextZone] and Later(run, zones[nextZone]) do
			list[#list + 1] = zones[nextZone]
			nextZone = nextZone + 1
		end
		list[#list + 1] = run
	end
	for i = nextZone, #zones do
		list[#list + 1] = zones[i]
	end
	return list
end

-- The open dungeon run and the open zone entry, either nil. During Farm.Do the entry
-- is in db.open too: it is then only the entry.
local function Open(db)
	local open, zone = db.open, db.farm and db.farm.run
	if open == zone then
		open = nil
	end
	return open, zone
end

local function InsertOpen(list, db, sessionID)
	local open, zone = Open(db)
	if open and (not sessionID or open.session == sessionID) then
		Insert(list, open)
	end
	if zone and (not sessionID or zone.session == sessionID) then
		Insert(list, zone)
	end
	return list
end

-- Every dungeon run and zone entry in `db`, the open ones included, oldest first.
-- With `sessionID`, only that session's. Stats.DungeonRuns leaves the entries out.
function Stats.Runs(db, sessionID)
	local list = {}
	for _, run in ipairs(Stats.Closed(db)) do
		if not sessionID or run.session == sessionID then
			list[#list + 1] = run
		end
	end
	return InsertOpen(list, db, sessionID)
end

-- The breakdown the player asked for: what bosses dropped, what mobs dropped,
-- what each profession gathered, what was pickpocketed and found in boxes, and
-- raw coin picked up. Pickpocket and box coin stays with them (it is most of what
-- they give); "coin" is the rest. "other" is what could not be placed: chests,
-- and every item of a run saved before sources existed.
Stats.BUCKETS = { "boss", "mob", "pick", "box", "skin", "herb", "mine", "coin", "other" }
Stats.LABELS = {
	boss = "Bosses", mob = "Mobs", pick = "Pickpocket", box = "Boxes", skin = "Skinning", herb = "Herbalism",
	mine = "Mining", coin = "Raw gold", other = "Chests & other",
}
-- Sources whose coin is counted in their own bucket, not in "coin".
local OWN_COIN = { pick = true, box = true }

function Stats.NewBuckets()
	local buckets = {}
	for _, key in ipairs(Stats.BUCKETS) do
		buckets[key] = { vendor = 0, market = 0, count = 0 }
	end
	return buckets
end

-- One run's buckets: vendor value, value at auction prices where better, and a
-- count (bosses killed, mobs looted, corpses skinned, herbs picked). They add up
-- to Run.Gold and Run.Market exactly.
-- AddRunBuckets adds them into `into` (buckets from Stats.NewBuckets) without
-- making a table: Compute walks every run every few seconds, and a table per
-- bucket per run was nearly all of its garbage. A run is summed in `scratch`
-- first and then added, so the totals come out the same, to the last bit, as
-- adding up RunBuckets one run at a time.
local scratch = Stats.NewBuckets()

local function Place(key, vendor, market)
	local bucket = scratch[key]
	bucket.vendor = bucket.vendor + vendor
	bucket.market = bucket.market + market
end

function Stats.AddRunBuckets(into, run)
	for _, key in ipairs(Stats.BUCKETS) do
		local bucket = scratch[key]
		bucket.vendor, bucket.market, bucket.count = 0, 0, 0
	end
	local placedVendor, placedMarket = 0, 0
	local by = run.by
	if by then
		for source, bucket in pairs(by) do
			local key = source
			if source == "gather" then
				local gather = run.gather
				local herbsOnly = gather and gather.herb and next(gather.herb)
					and not (gather.skin and next(gather.skin))
				key = herbsOnly and "herb" or "skin"
			end
			if key ~= "other" and scratch[key] then
				Place(key, bucket.items, bucket.market)
				placedVendor = placedVendor + bucket.items
				placedMarket = placedMarket + bucket.market
			end
		end
	end
	local ownCoin = 0
	for key in pairs(OWN_COIN) do
		local coin = by and by[key] and by[key].coin or 0
		Place(key, coin, coin)
		ownCoin = ownCoin + coin
	end
	scratch.coin.vendor, scratch.coin.market = run.coin - ownCoin, run.coin - ownCoin
	scratch.other.vendor = math.max(0, run.itemValue - placedVendor)
	scratch.other.market = math.max(0, (run.marketValue or run.itemValue) - placedMarket)
	scratch.boss.count = #run.kills
	scratch.mob.count = run.trashTotal
	scratch.pick.count = run.picks or 0
	scratch.box.count = run.boxes or 0
	local casts = run.casts
	for _, entry in ipairs(ns.Data.gathering) do
		scratch[entry.key].count = casts and casts[entry.key] or 0
	end
	for _, key in ipairs(Stats.BUCKETS) do
		local total, mine = into[key], scratch[key]
		total.vendor = total.vendor + mine.vendor
		total.market = total.market + mine.market
		total.count = total.count + mine.count
	end
	return into
end

function Stats.RunBuckets(run)
	return Stats.AddRunBuckets(Stats.NewBuckets(), run)
end

-- The rows to show, in order: { key, label, vendor, market, count, share, each }.
-- A profession is listed when it has anything in it or is in `known` (the
-- professions this character has been seen to use); "other" only when it holds
-- something, and pickpocket and boxes only when they hold or count something.
-- `total` is the best-of gold (Stats market) the shares are of; `each` is
-- the best-of value of one counted thing, nil when nothing was counted.
function Stats.Rows(buckets, total, known)
	local rows = {}
	for _, key in ipairs(Stats.BUCKETS) do
		local bucket = buckets[key]
		local used = bucket.vendor > 0 or bucket.market > 0 or bucket.count > 0
		local show = true
		if ns.Data.Gathering(key) then
			show = used or (known and known[key]) or false
		elseif key == "other" then
			show = bucket.vendor > 0 or bucket.market > 0
		elseif key == "pick" or key == "box" then
			show = used -- only for a farm that uses them
		end
		if show then
			rows[#rows + 1] = {
				key = key, label = Stats.LABELS[key],
				vendor = bucket.vendor, market = bucket.market, count = bucket.count,
				share = total > 0 and bucket.market / total or 0,
				each = bucket.count > 0 and bucket.market / bucket.count or nil,
			}
		end
	end
	return rows
end

-- A run's loot as { [id] = { name, q, n, v, w, wt, b, k } }: run.loot when it has one.
-- A run saved before loot was kept has only its notable items (worth as if picked
-- up now, at the 5% cut) and its gather tallies, which are by name and have no
-- price: those come as count-only entries keyed by name (v, w and wt 0,
-- countOnly = true), so they add to counts and never to gold.
local function RunLoot(run)
	if run.loot then
		return run.loot
	end
	local out, byName = {}, {}
	for _, item in ipairs(run.items) do
		local key = item.id or item.name
		local worth = Run.Worth(item)
		local entry = out[key]
		if not entry then
			entry = { name = item.name, q = item.quality, n = 0, v = item.value or 0, w = worth, wt = 0 }
			out[key] = entry
			byName[item.name] = entry
		end
		entry.n = entry.n + item.count
		entry.w = worth
		entry.wt = entry.wt + worth * item.count
	end
	for kind, tally in pairs(run.gather or {}) do
		for name, count in pairs(tally) do
			local entry = byName[name]
			if entry then
				-- A notable gathered item is in both lists: the tally has them all.
				entry.n, entry.k = math.max(entry.n, count), entry.k or kind
			else
				entry = { name = name, n = count, v = 0, w = 0, wt = 0, k = kind, countOnly = true }
				out[name], byName[name] = entry, entry
			end
		end
	end
	return out
end

-- Adds one run's loot into the totals `loot`. Priced entries stay apart by id.
-- A count-only entry (an older run's gather tally) merges by name: into any entry
-- of that name, and a priced entry takes over a count-only one of its name, which
-- moves to its id. `names` = { any = { [name] = key }, only = { [name] = key of a
-- still count-only entry } }. entry.times counts the runs the item came from.
local function AddLoot(loot, names, run)
	local seen = {}
	for id, mine in pairs(RunLoot(run)) do
		local key = id
		if not loot[id] then
			if mine.countOnly then
				key = names.any[mine.name] or id
			elseif names.only[mine.name] then
				local old = names.only[mine.name]
				loot[id], loot[old] = loot[old], nil
				if names.any[mine.name] == old then
					names.any[mine.name] = id
				end
			end
		end
		names.only[mine.name] = nil
		local entry = loot[key]
		if not entry then
			entry = { name = mine.name, n = 0, v = 0, w = 0, wt = 0, times = 0, countOnly = true }
			loot[key] = entry
		end
		names.any[mine.name] = names.any[mine.name] or key
		entry.n = entry.n + mine.n
		entry.wt = entry.wt + (mine.wt or mine.w * mine.n)
		entry.k = entry.k or mine.k
		if not mine.countOnly then
			entry.q, entry.v, entry.w, entry.b, entry.countOnly = mine.q, mine.v, mine.w, mine.b, nil
		end
		if entry.countOnly then
			names.only[mine.name] = key
		end
		if not seen[entry] then
			seen[entry] = true
			entry.times = entry.times + 1
		end
	end
end

-- Returns a table of totals:
--   buckets[key] = { vendor, market, count } for each of Stats.BUCKETS;
--   splitRuns = how many of the runs recorded sources (earlier ones did not,
--   and their items are all in buckets.other)
--   market (gold with auction prices where better), marketPerHour, destroyed
--   gather[key] = { [name] = count }, gathered[key] = totals, casts[key] (key per Data.gathering)
--   runs (dungeon runs), zones (zone entries), clears, gold, coin, itemValue, vendored,
--   spent, repairs, itemCount
--   killTime (run times: entry to last route boss), inside (seconds spent in
--   the instance), both with the zone entries' stays; elapsed (seconds of the sessions,
--   vendor trips and resets included), perHour (gold over elapsed), insidePerHour, killPerHour
--   bestClear / bestClearRun, avgClear, lastClear, avgDuration, avgCycle
--   world = { gold, market, trash, gathered, buckets }, worldTime: the zone entries'
--   part of the totals. Every per-run average (avgGold, avgTime, avgGathered[key], ...)
--   is without it, and nil with no dungeon run.
--   trashTotal, pulls, combat, deaths
--   bosses[id] = { name, kills, sumAt, bestAt, fights, sumFight, bestFight }
--   avgMarket; loot[id] = { name, q, n, v, w, wt, b, k, times } over the runs,
--   lootByKind[profession key] = { [id] = true }; a loot entry with countOnly has no
--   known price (gathered in a run saved before loot was kept)
--   trash[npcID] = corpses looted, items[itemID] = { name, quality, count, value }
-- opts.noLoot leaves loot and lootByKind empty: building them is the costly part,
-- and the glance panel, which rebuilds often, never shows them.
--
-- The result is cached: every table in it (buckets, bosses, loot, ...) is shared
-- with the cache and with every other caller, so it is READ ONLY. Only the top
-- table is the caller's own. How the cache works:
--   * The sums are built in an accumulator (NewSum / AddRun) and the figures that
--     move with the clock (inside, killTime, elapsed and every rate) are worked
--     out from it on each call (Result), so `now` is never part of a key. A run
--     still inside with no endAt (the open run) adds its time there; so does the
--     live session's span.
--   * The closed runs' sums (all time, or one session's) are kept until
--     db.closedRev changes, or db.runs or db.worldRuns or the length of either: a
--     run or zone entry filed or reopened, a new session, a reload's Migrate. The
--     open run and the open zone entry are added on top of a copy of them, kept
--     until db.rev changes (any change at all, ns.Changed) or either of those does.
--   * Stats.Fresh is the same sum without any cache, for the specs to compare.
-- A writer that skips ns.Changed leaves stale figures: everything in src/Run.lua
-- marks it for itself; anything else that edits a run must call it.

local function NewSum(withLoot)
	local s = {
		runs = 0, zones = 0, clears = 0,
		gold = 0, market = 0, destroyed = 0, splitRuns = 0,
		buckets = Stats.NewBuckets(),
		gather = {}, gathered = {}, casts = {},
		coin = 0, itemValue = 0, vendored = 0, spent = 0, repairs = 0, itemCount = 0,
		inside = 0, killTime = 0, elapsed = 0,
		world = { gold = 0, market = 0, trash = 0, gathered = {}, buckets = Stats.NewBuckets() }, worldTime = 0,
		trashTotal = 0, pulls = 0, combat = 0, deaths = 0,
		bosses = {}, trash = {}, items = {}, quality = {},
		loot = {},
	}
	for _, entry in ipairs(ns.Data.gathering) do
		s.gather[entry.key], s.gathered[entry.key], s.casts[entry.key] = {}, 0, 0
		s.world.gathered[entry.key] = 0
	end
	-- spans[session] = { from, to }; dyn = runs whose time runs on with the clock.
	return {
		s = s, withLoot = withLoot, sumClear = 0, cycles = 0, sumCycle = 0,
		spans = {}, previous = nil, lootNames = { any = {}, only = {} }, dyn = {},
	}
end

-- Whether a run's time depends on `now` (Run.Duration): still inside, not ended.
local function Dynamic(run)
	return run.endAt == nil and run.inside and true or false
end

local function AddRun(sum, run)
	local s = sum.s
	if run.world then
		local world = s.world
		s.zones = s.zones + 1
		world.gold = world.gold + Run.Gold(run)
		world.market = world.market + Run.Market(run)
		world.trash = world.trash + run.trashTotal
		Stats.AddRunBuckets(world.buckets, run)
	else
		s.runs = s.runs + 1
		if run.by then
			s.splitRuns = s.splitRuns + 1
		end
	end
	s.gold = s.gold + Run.Gold(run)
	Stats.AddRunBuckets(s.buckets, run)
	s.market = s.market + Run.Market(run)
	s.destroyed = s.destroyed + (run.destroyed or 0)
	if run.casts then
		for key in pairs(s.casts) do
			s.casts[key] = s.casts[key] + (run.casts[key] or 0)
		end
	end
	if run.gather then
		for kind, tally in pairs(run.gather) do
			local totals = s.gather[kind]
			if totals then
				for name, count in pairs(tally) do
					totals[name] = (totals[name] or 0) + count
					s.gathered[kind] = s.gathered[kind] + count
					if run.world then
						s.world.gathered[kind] = s.world.gathered[kind] + count
					end
				end
			end
		end
	end
	s.coin = s.coin + run.coin
	s.itemValue = s.itemValue + run.itemValue
	s.vendored = s.vendored + run.vendored
	s.spent = s.spent + run.spent
	s.repairs = s.repairs + (run.repairs or 0)
	s.itemCount = s.itemCount + run.itemCount
	local dynamic = Dynamic(run)
	local stop
	if dynamic then
		sum.dyn[#sum.dyn + 1] = run
		stop = run.startAt -- Result moves it to RunEnd at `now`
	else
		-- Not dynamic, so Duration and Time do not read `now`.
		s.inside = s.inside + Run.Duration(run)
		s.killTime = s.killTime + Run.Time(run)
		if run.world then
			s.worldTime = s.worldTime + Run.Duration(run)
		end
		stop = RunEnd(run)
	end
	s.trashTotal = s.trashTotal + run.trashTotal
	s.pulls = s.pulls + run.pulls
	s.combat = s.combat + run.combat
	s.deaths = s.deaths + run.deaths

	if run.clearAt then
		s.clears = s.clears + 1
		sum.sumClear = sum.sumClear + run.clearAt
		s.lastClear = run.clearAt
		if not s.bestClear or run.clearAt < s.bestClear then
			s.bestClear, s.bestClearRun = run.clearAt, run.id
		end
	end

	if not run.world then
		local previous = sum.previous
		if previous and previous.session == run.session then
			sum.cycles = sum.cycles + 1
			sum.sumCycle = sum.sumCycle + (run.startAt - previous.startAt)
		end
		sum.previous = run
	end

	local span = sum.spans[run.session]
	if not span then
		sum.spans[run.session] = { from = run.startAt, to = stop }
	else
		span.from = math.min(span.from, run.startAt)
		span.to = math.max(span.to, stop)
	end

	for _, kill in ipairs(run.kills) do
		local boss = s.bosses[kill.id]
		if not boss then
			boss = { name = kill.name, kills = 0, sumAt = 0, fights = 0, sumFight = 0 }
			s.bosses[kill.id] = boss
		end
		boss.kills = boss.kills + 1
		boss.sumAt = boss.sumAt + kill.at
		if not boss.bestAt or kill.at < boss.bestAt then
			boss.bestAt = kill.at
		end
		if kill.fight then
			boss.fights = boss.fights + 1
			boss.sumFight = boss.sumFight + kill.fight
			if not boss.bestFight or kill.fight < boss.bestFight then
				boss.bestFight = kill.fight
			end
		end
	end

	for npc, count in pairs(run.trash) do
		s.trash[npc] = (s.trash[npc] or 0) + count
	end
	for quality, count in pairs(run.quality) do
		s.quality[quality] = (s.quality[quality] or 0) + count
	end
	for _, item in ipairs(run.items) do
		local key = item.id or item.name
		local entry = s.items[key]
		if not entry then
			entry = { name = item.name, quality = item.quality, count = 0, value = item.value, ah = item.ah }
			s.items[key] = entry
		end
		entry.count = entry.count + item.count
	end
	if sum.withLoot then
		AddLoot(s.loot, sum.lootNames, run)
	end
end

-- A copy of a sum that the open ones can be added to without touching the cached
-- one. Every table in a sum holds plain values or tables of them (runs are only
-- referenced from `previous` and `dyn`, which are not copied into).
local function Deep(t)
	local copy = {}
	for k, v in pairs(t) do
		copy[k] = type(v) == "table" and Deep(v) or v
	end
	return copy
end

local function CopySum(sum)
	local dyn = {}
	for i, run in ipairs(sum.dyn) do
		dyn[i] = run
	end
	return {
		s = Deep(sum.s), withLoot = sum.withLoot, sumClear = sum.sumClear, cycles = sum.cycles,
		sumCycle = sum.sumCycle, spans = Deep(sum.spans), previous = sum.previous,
		lootNames = Deep(sum.lootNames), dyn = dyn,
	}
end

-- The part of the result that does not move with the clock, made once per sum:
-- { sum, out }. out is shared by every Result of it.
local function Seal(sum)
	local out = {}
	for k, v in pairs(sum.s) do
		out[k] = v
	end
	out.lootByKind = {}
	for _, entry in ipairs(ns.Data.gathering) do
		out.lootByKind[entry.key] = {}
	end
	for id, entry in pairs(out.loot) do
		if entry.k and out.lootByKind[entry.k] then
			out.lootByKind[entry.k][id] = true
		end
	end
	if out.clears > 0 then
		out.avgClear = sum.sumClear / out.clears
	end
	out.avgGathered = {}
	if out.runs > 0 then
		for kind, count in pairs(out.gathered) do
			out.avgGathered[kind] = (count - out.world.gathered[kind]) / out.runs
		end
		out.avgGold = (out.gold - out.world.gold) / out.runs
		out.avgMarket = (out.market - out.world.market) / out.runs
		out.avgTrash = (out.trashTotal - out.world.trash) / out.runs
	end
	if sum.cycles > 0 then
		out.avgCycle = sum.sumCycle / sum.cycles
	end
	return { sum = sum, out = out }
end

-- Where a session's span ends, given the last moment its runs reach (`to`).
-- A session that was ended keeps the time after its last run, up to
-- SESSION_GAP: older builds saved the moment the flag was pressed even a day
-- later, and that idle day made every other session look +200%.
local function SpanEnd(db, id, to)
	local record = db.sessions and db.sessions[id]
	if record and record.endAt and record.endAt - to <= Run.SESSION_GAP then
		return math.max(to, record.endAt)
	end
	return to
end

-- The figures at `now`: a fresh top table over the sealed sum.
local function Result(sealed, db, now)
	local sum, s = sealed.sum, {}
	for k, v in pairs(sealed.out) do
		s[k] = v
	end
	local inside, killTime, worldTime, ends = s.inside, s.killTime, s.worldTime, nil
	for _, run in ipairs(sum.dyn) do
		if run.world then
			worldTime = worldTime + Run.Duration(run, now)
		end
		inside = inside + Run.Duration(run, now)
		killTime = killTime + Run.Time(run, now)
		local stop = RunEnd(run, now)
		ends = ends or {}
		ends[run.session] = math.max(ends[run.session] or stop, stop)
	end
	-- The session being played keeps running until its next run starts: the
	-- vendor trip and the reset are part of what an hour of farming costs.
	local sessionID = db.session and db.session.id
	local liveID = sessionID ~= nil and db.lastAt and now - db.lastAt <= Run.SESSION_GAP and sessionID
	-- The spans no clock can move (not the live session's, not a dynamic run's)
	-- are summed once per change: all time has one per session.
	local rev = db.rev or 0
	local fixed = sealed.fixed
	if not fixed or fixed.rev ~= rev or fixed.sessionID ~= sessionID then
		fixed = { rev = rev, sessionID = sessionID, elapsed = 0, moving = {} }
		for _, run in ipairs(sum.dyn) do
			fixed.moving[run.session] = true
		end
		if sessionID ~= nil then
			fixed.moving[sessionID] = true
		end
		for id, span in pairs(sum.spans) do
			if not fixed.moving[id] then
				fixed.elapsed = fixed.elapsed + (SpanEnd(db, id, span.to) - span.from)
			end
		end
		sealed.fixed = fixed
	end
	local elapsed = fixed.elapsed
	for id in pairs(fixed.moving) do
		local span = sum.spans[id]
		if span then
			local to = span.to
			if ends and ends[id] then
				to = math.max(to, ends[id])
			end
			if id == liveID then
				to = math.max(to, now)
			end
			elapsed = elapsed + (SpanEnd(db, id, to) - span.from)
		end
	end
	s.inside, s.killTime, s.worldTime, s.elapsed = inside, killTime, worldTime, elapsed
	if s.runs > 0 then
		s.avgDuration = (inside - worldTime) / s.runs
		s.avgTime = (killTime - worldTime) / s.runs
	end
	if elapsed > 0 then
		s.marketPerHour = s.market / elapsed * 3600
		s.perHour = s.gold / elapsed * 3600
	end
	if inside > 0 then
		s.insidePerHour = s.gold / inside * 3600
	end
	if killTime > 0 then
		s.killPerHour = s.gold / killTime * 3600
	end
	return s
end

-- The caches, per saved table (weak: a replaced db lets its cache go).
local caches = setmetatable({}, { __mode = "k" })

local function Cache(db)
	local c = caches[db]
	if not c then
		c = {}
		caches[db] = c
	end
	local runs, worldRuns = db.runs, db.worldRuns
	local zones = worldRuns and #worldRuns
	if c.runs ~= runs or c.count ~= #runs or c.worldRuns ~= worldRuns or c.zones ~= zones
		or c.closedRev ~= db.closedRev then
		c.runs, c.count, c.worldRuns, c.zones, c.closedRev = runs, #runs, worldRuns, zones, db.closedRev
		c.closed, c.groups, c.merged = { [true] = {}, [false] = {} }, nil, nil
		c.rev = -1 -- and everything built on them
	end
	local open, zone = Open(db)
	if c.rev ~= (db.rev or 0) or c.open ~= open or c.openAt ~= (open and open.lastAt)
		or c.zone ~= zone or c.zoneAt ~= (zone and zone.lastAt) then
		c.rev, c.open, c.openAt = db.rev or 0, open, open and open.lastAt
		c.zone, c.zoneAt = zone, zone and zone.lastAt
		c.full, c.memo, c.lists, c.dungeonLists = { [true] = {}, [false] = {} }, {}, {}, {}
	end
	return c
end

-- The closed dungeon runs and zone entries, oldest first, kept until one is filed or
-- reopened: READ ONLY (it can be db.runs itself).
function Stats.Closed(db)
	local c = Cache(db)
	c.merged = c.merged or Merge(db)
	return c.merged
end

-- The closed runs by session, oldest first: { lists = { [id] = runs }, ids }.
local function Groups(c, db)
	local g = c.groups
	if not g then
		g = { lists = {}, ids = {} }
		for _, run in ipairs(Stats.Closed(db)) do
			local id = run.session
			if id ~= nil then
				local list = g.lists[id]
				if not list then
					list = {}
					g.lists[id] = list
					g.ids[#g.ids + 1] = id
				end
				list[#list + 1] = run
			end
		end
		c.groups = g
	end
	return g
end

local NONE = {}
local ALL = {} -- the scope key for all time

-- The sealed sum of the closed runs in scope (sessionID, or every run when nil).
local function Closed(c, db, sessionID, withLoot)
	local scope = sessionID == nil and ALL or sessionID
	local hit = c.closed[withLoot][scope]
	if not hit then
		local sum = NewSum(withLoot)
		for _, run in ipairs(sessionID == nil and Stats.Closed(db) or Groups(c, db).lists[sessionID] or NONE) do
			AddRun(sum, run)
		end
		hit = Seal(sum)
		c.closed[withLoot][scope] = hit
	end
	return hit
end

-- The sealed sum of every run in scope, the open ones included.
local function Sealed(c, db, sessionID, withLoot)
	local open, zone = Open(db)
	if sessionID ~= nil then
		open = open and open.session == sessionID and open or nil
		zone = zone and zone.session == sessionID and zone or nil
	end
	if not open and not zone then
		return Closed(c, db, sessionID, withLoot)
	end
	local scope = sessionID == nil and ALL or sessionID
	local hit = c.full[withLoot][scope]
	if not hit then
		local sum = CopySum(Closed(c, db, sessionID, withLoot).sum)
		if open then
			AddRun(sum, open)
		end
		if zone then
			AddRun(sum, zone)
		end
		hit = Seal(sum)
		c.full[withLoot][scope] = hit
	end
	return hit
end

function Stats.Compute(db, now, sessionID, opts)
	local withLoot = not (opts and opts.noLoot)
	return Result(Sealed(Cache(db), db, sessionID, withLoot), db, now)
end

-- Stats.Compute worked out from scratch, with no cache (for the specs).
function Stats.Fresh(db, now, sessionID, opts)
	local sum = NewSum(not (opts and opts.noLoot))
	local open, zone = Open(db)
	local function Add(run)
		if run and (sessionID == nil or run.session == sessionID) then
			AddRun(sum, run)
		end
	end
	for _, run in ipairs(Merge(db)) do
		Add(run)
	end
	Add(open)
	Add(zone) -- last, as in Sealed: an item's worth is the latest pickup's
	return Result(Seal(sum), db, now)
end

-- Like Stats.Runs, but cached until the next change (ns.Changed): READ ONLY.
-- For the callers that only walk the list.
function Stats.List(db, sessionID)
	local c = Cache(db)
	local scope = sessionID == nil and ALL or sessionID
	local list = c.lists[scope]
	if not list then
		if sessionID == nil then
			list = Stats.Runs(db)
		else
			list = {}
			for i, run in ipairs(Groups(c, db).lists[sessionID] or NONE) do
				list[i] = run
			end
			InsertOpen(list, db, sessionID)
		end
		c.lists[scope] = list
	end
	return list
end

-- Stats.List without the zone entries, for whatever counts, numbers or compares
-- runs. Cached the same way: READ ONLY.
function Stats.DungeonRuns(db, sessionID)
	local c = Cache(db)
	local scope = sessionID == nil and ALL or sessionID
	local list = c.dungeonLists[scope]
	if not list then
		list = {}
		for _, run in ipairs(Stats.List(db, sessionID)) do
			if not run.world then
				list[#list + 1] = run
			end
		end
		c.dungeonLists[scope] = list
	end
	return list
end

-- `build(db)` worked out once until the next change (ns.Changed) and kept under
-- `key` (a string): for a pure function of the runs that is called often. The
-- value is shared: READ ONLY.
function Stats.Memo(db, key, build)
	local c = Cache(db)
	local value = c.memo[key]
	if value == nil then
		value = build(db)
		c.memo[key] = value
	end
	return value
end

-- The zone entries of all time, without the dungeon runs.
local function ZoneEntries(db)
	local list = {}
	for _, run in ipairs(Stats.List(db)) do
		if run.world then
			list[#list + 1] = run
		end
	end
	return list
end

local function LootOf(runs)
	local loot, names = {}, { any = {}, only = {} }
	for _, run in ipairs(runs) do
		AddLoot(loot, names, run)
	end
	return loot
end

local function AddDungeonLoot(db)
	return LootOf(Stats.DungeonRuns(db))
end

-- The all-time loot (as Stats.Compute's) of the dungeon runs alone. READ ONLY.
function Stats.DungeonLoot(db)
	return Stats.Memo(db, "dungeonLoot", AddDungeonLoot)
end

-- Every session that has runs or zone entries, newest first:
-- { { id, startAt, endAt, live, char (of its first run), stats = Stats.Compute
-- for that session } }. opts as Stats.Compute's (noLoot for callers that only
-- read runs, elapsed and market). The runs are grouped in one pass.
function Stats.Sessions(db, now, opts)
	local withLoot = not (opts and opts.noLoot)
	local c = Cache(db)
	local g = Groups(c, db)
	local ids, first = {}, {}
	for i, id in ipairs(g.ids) do
		ids[i] = id
		first[id] = g.lists[id][1]
	end
	local function See(run)
		if not run or run.session == nil then
			return
		end
		local known = first[run.session]
		if not known then
			ids[#ids + 1] = run.session
		end
		if not known or Later(known, run) then
			first[run.session] = run
		end
	end
	local open, zone = Open(db)
	See(open)
	See(zone)
	table.sort(ids, function(a, b)
		return a > b
	end)
	local list = {}
	for _, id in ipairs(ids) do
		local stats = Result(Sealed(c, db, id, withLoot), db, now)
		local startAt = first[id].startAt
		list[#list + 1] = {
			id = id,
			startAt = startAt,
			endAt = startAt + stats.elapsed,
			live = db.session ~= nil and db.session.id == id,
			char = first[id].char,
			stats = stats,
		}
	end
	return list
end

-- The fastest time to `bossID` in any run but `excludeRunID`.
function Stats.BestAt(db, bossID, excludeRunID)
	local best
	for _, run in ipairs(Stats.List(db)) do
		if run.id ~= excludeRunID then
			for _, kill in ipairs(run.kills) do
				if kill.id == bossID and (not best or kill.at < best) then
					best = kill.at
				end
			end
		end
	end
	return best
end

-- A session only counts toward a record when it is long enough to mean something.
Stats.RECORD_MIN_TIME = 1800
Stats.RECORD_MIN_RUNS = 3

-- All-time bests over every saved dungeon run. Gold figures are best-of (Run.Market).
-- Entries are nil when there is nothing to record. With `dungeon`, the fastest
-- clear is that dungeon's (a clear only compares with its own route). For open world
-- (Farm.WORLD) the bests are over the zone entries instead, never against a dungeon
-- run, with no clear and no fight. The lifetime gold and time, and a session's gold
-- per hour, include both whatever `dungeon` is.
function Stats.Records(db, now, dungeon)
	local rec = { fastestFight = {}, lifetime = { gold = 0, runs = 0, elapsed = 0 } }
	local all = Stats.Compute(db, now, nil, { noLoot = true })
	rec.lifetime = { gold = all.market, runs = all.runs, elapsed = all.elapsed }

	for _, session in ipairs(Stats.Sessions(db, now, { noLoot = true })) do
		local stats = session.stats
		if stats.elapsed >= Stats.RECORD_MIN_TIME and stats.runs >= Stats.RECORD_MIN_RUNS then
			local perHour = stats.market / stats.elapsed * 3600
			if not rec.bestSession or perHour > rec.bestSession.perHour then
				rec.bestSession = {
					perHour = perHour, id = session.id, startAt = session.startAt, elapsed = stats.elapsed,
					char = session.char,
				}
			end
		end
	end

	local outdoors = dungeon == ns.Farm.WORLD
	local runs = outdoors and ZoneEntries(db) or Stats.DungeonRuns(db)
	for _, run in ipairs(runs) do
		local here = not outdoors and (not dungeon or Run.In(run, dungeon))
		if here and run.clearAt and (not rec.fastestClear or run.clearAt < rec.fastestClear.time) then
			rec.fastestClear = { time = run.clearAt, runID = run.id, char = run.char }
		end
		local gold = Run.Market(run)
		if not rec.richestRun or gold > rec.richestRun.gold then
			rec.richestRun = { gold = gold, runID = run.id, char = run.char }
		end
		for _, kill in ipairs(run.kills) do
			local best = rec.fastestFight[kill.id]
			if kill.fight and not outdoors and (not best or kill.fight < best.fight) then
				rec.fastestFight[kill.id] = { fight = kill.fight, char = run.char }
			end
		end
		local blues = 0
		for quality, count in pairs(run.quality) do
			if quality >= 3 then
				blues = blues + count
			end
		end
		if blues > 0 and (not rec.luckiestRun or blues > rec.luckiestRun.count) then
			rec.luckiestRun = { count = blues, runID = run.id, char = run.char }
		end
		local skins = run.casts and run.casts.skin or 0
		if skins > 0 and (not rec.mostSkins or skins > rec.mostSkins.count) then
			rec.mostSkins = { count = skins, runID = run.id, char = run.char }
		end
	end

	for id, entry in pairs(outdoors and LootOf(runs) or Stats.DungeonLoot(db)) do
		if not entry.countOnly and (not rec.bestDrop or entry.w > rec.bestDrop.w) then
			rec.bestDrop = { id = id, name = entry.name, q = entry.q, w = entry.w, times = entry.times }
		end
	end
	return rec
end
