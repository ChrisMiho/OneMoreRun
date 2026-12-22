local _, ns = ...

-- Totals and averages over the saved runs. No game calls (spec/Stats_spec.lua).

local Stats = {}
ns.Stats = Stats

local Run = ns.Run

local function RunEnd(run, now)
	return run.startAt + Run.Duration(run, now)
end

-- Every run in `db`, the open one included, oldest first. With `sessionID`,
-- only that session's runs.
function Stats.Runs(db, sessionID)
	local list = {}
	for _, run in ipairs(db.runs) do
		if not sessionID or run.session == sessionID then
			list[#list + 1] = run
		end
	end
	local open = db.open
	if open and (not sessionID or open.session == sessionID) then
		list[#list + 1] = open
	end
	return list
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
--   runs, clears, gold, coin, itemValue, vendored, spent, repairs, itemCount
--   killTime (run times: entry to last route boss), inside (seconds spent in
--   the instance), elapsed (seconds of the sessions,
--   vendor trips and resets included), perHour (gold over elapsed), insidePerHour, killPerHour
--   bestClear / bestClearRun, avgClear, lastClear, avgDuration, avgCycle
--   trashTotal, pulls, combat, deaths
--   bosses[id] = { name, kills, sumAt, bestAt, fights, sumFight, bestFight }
--   avgMarket; loot[id] = { name, q, n, v, w, wt, b, k, times } over the runs,
--   lootByKind[profession key] = { [id] = true }; a loot entry with countOnly has no
--   known price (gathered in a run saved before loot was kept)
--   trash[npcID] = corpses looted, items[itemID] = { name, quality, count, value }
-- opts.noLoot leaves loot and lootByKind empty: building them is the costly part,
-- and the glance panel, which rebuilds often, never shows them.
function Stats.Compute(db, now, sessionID, opts)
	local withLoot = not (opts and opts.noLoot)
	local s = {
		runs = 0, clears = 0,
		gold = 0, market = 0, destroyed = 0, splitRuns = 0,
		buckets = Stats.NewBuckets(),
		gather = {}, gathered = {}, casts = {},
		coin = 0, itemValue = 0, vendored = 0, spent = 0, repairs = 0, itemCount = 0,
		inside = 0, killTime = 0, elapsed = 0,
		trashTotal = 0, pulls = 0, combat = 0, deaths = 0,
		bosses = {}, trash = {}, items = {}, quality = {},
		loot = {}, lootByKind = {},
	}
	for _, entry in ipairs(ns.Data.gathering) do
		s.gather[entry.key], s.gathered[entry.key], s.casts[entry.key] = {}, 0, 0
		s.lootByKind[entry.key] = {}
	end
	local sumClear, cycles, sumCycle = 0, 0, 0
	local spans, previous, lootNames = {}, nil, { any = {}, only = {} }

	for _, run in ipairs(Stats.Runs(db, sessionID)) do
		s.runs = s.runs + 1
		s.gold = s.gold + Run.Gold(run)
		Stats.AddRunBuckets(s.buckets, run)
		if run.by then
			s.splitRuns = s.splitRuns + 1
		end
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
		s.inside = s.inside + Run.Duration(run, now)
		s.killTime = s.killTime + Run.Time(run, now)
		s.trashTotal = s.trashTotal + run.trashTotal
		s.pulls = s.pulls + run.pulls
		s.combat = s.combat + run.combat
		s.deaths = s.deaths + run.deaths

		if run.clearAt then
			s.clears = s.clears + 1
			sumClear = sumClear + run.clearAt
			s.lastClear = run.clearAt
			if not s.bestClear or run.clearAt < s.bestClear then
				s.bestClear, s.bestClearRun = run.clearAt, run.id
			end
		end

		if previous and previous.session == run.session then
			cycles = cycles + 1
			sumCycle = sumCycle + (run.startAt - previous.startAt)
		end
		previous = run

		local span = spans[run.session]
		local stop = RunEnd(run, now)
		if not span then
			spans[run.session] = { from = run.startAt, to = stop }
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
		if withLoot then
			AddLoot(s.loot, lootNames, run)
		end
	end

	-- The session being played keeps running until its next run starts: the
	-- vendor trip and the reset are part of what an hour of farming costs.
	local live = db.session and db.lastAt and now - db.lastAt <= Run.SESSION_GAP and spans[db.session.id]
	if live then
		live.to = math.max(live.to, now)
	end
	-- A session that was ended keeps the time after its last run, up to
	-- SESSION_GAP: older builds saved the moment the flag was pressed even a day
	-- later, and that idle day made every other session look +200%.
	for id, span in pairs(spans) do
		local record = db.sessions and db.sessions[id]
		if record and record.endAt and record.endAt - span.to <= Run.SESSION_GAP then
			span.to = math.max(span.to, record.endAt)
		end
	end
	for _, span in pairs(spans) do
		s.elapsed = s.elapsed + (span.to - span.from)
	end

	for id, entry in pairs(s.loot) do
		if entry.k and s.lootByKind[entry.k] then
			s.lootByKind[entry.k][id] = true
		end
	end

	if s.clears > 0 then
		s.avgClear = sumClear / s.clears
	end
	if s.runs > 0 then
		s.avgDuration = s.inside / s.runs
		s.avgTime = s.killTime / s.runs
		s.avgGold = s.gold / s.runs
		s.avgMarket = s.market / s.runs
		s.avgTrash = s.trashTotal / s.runs
	end
	if cycles > 0 then
		s.avgCycle = sumCycle / cycles
	end
	if s.elapsed > 0 then
		s.marketPerHour = s.market / s.elapsed * 3600
		s.perHour = s.gold / s.elapsed * 3600
	end
	if s.inside > 0 then
		s.insidePerHour = s.gold / s.inside * 3600
	end
	if s.killTime > 0 then
		s.killPerHour = s.gold / s.killTime * 3600
	end
	return s
end

-- Every session that has runs, newest first:
-- { { id, startAt, endAt, live, stats = Stats.Compute for that session } }
function Stats.Sessions(db, now)
	local ids, seen = {}, {}
	for _, run in ipairs(Stats.Runs(db)) do
		if not seen[run.session] then
			seen[run.session] = run.startAt
			ids[#ids + 1] = run.session
		end
	end
	table.sort(ids, function(a, b)
		return a > b
	end)
	local list = {}
	for _, id in ipairs(ids) do
		local stats = Stats.Compute(db, now, id)
		local live = db.session ~= nil and db.session.id == id
		list[#list + 1] = {
			id = id,
			startAt = seen[id],
			endAt = seen[id] + stats.elapsed,
			live = live,
			stats = stats,
		}
	end
	return list
end

-- The fastest time to `bossID` in any run but `excludeRunID`.
function Stats.BestAt(db, bossID, excludeRunID)
	local best
	for _, run in ipairs(Stats.Runs(db)) do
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

-- All-time bests over every saved run. Gold figures are best-of (Run.Market).
-- Entries are nil when there is nothing to record. With `dungeon`, the fastest
-- clear is that dungeon's (a clear only compares with its own route).
function Stats.Records(db, now, dungeon)
	local rec = { fastestFight = {}, lifetime = { gold = 0, runs = 0, elapsed = 0 } }
	local all = Stats.Compute(db, now)
	rec.lifetime = { gold = all.market, runs = all.runs, elapsed = all.elapsed }

	for _, session in ipairs(Stats.Sessions(db, now)) do
		local stats = session.stats
		if stats.elapsed >= Stats.RECORD_MIN_TIME and stats.runs >= Stats.RECORD_MIN_RUNS then
			local perHour = stats.market / stats.elapsed * 3600
			if not rec.bestSession or perHour > rec.bestSession.perHour then
				rec.bestSession = {
					perHour = perHour, id = session.id, startAt = session.startAt, elapsed = stats.elapsed,
					char = Stats.Runs(db, session.id)[1].char,
				}
			end
		end
	end

	for _, run in ipairs(Stats.Runs(db)) do
		local here = not dungeon or Run.Dungeon(run) == dungeon
		if here and run.clearAt and (not rec.fastestClear or run.clearAt < rec.fastestClear.time) then
			rec.fastestClear = { time = run.clearAt, runID = run.id, char = run.char }
		end
		local gold = Run.Market(run)
		if not rec.richestRun or gold > rec.richestRun.gold then
			rec.richestRun = { gold = gold, runID = run.id, char = run.char }
		end
		for _, kill in ipairs(run.kills) do
			local best = rec.fastestFight[kill.id]
			if kill.fight and (not best or kill.fight < best.fight) then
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

	for id, entry in pairs(all.loot) do
		if not entry.countOnly and (not rec.bestDrop or entry.w > rec.bestDrop.w) then
			rec.bestDrop = { id = id, name = entry.name, q = entry.q, w = entry.w, times = entry.times }
		end
	end
	return rec
end
