local _, ns = ...

-- The Career tab's figures: totals over every saved run, the hunt for the
-- dungeon's prize drop and the next round-number milestones. No game calls
-- (spec/Career_spec.lua).
--
-- The player asked for lifetime kills and total time "like a career tab for all
-- lifetime stats". It celebrates what was done and what dropped; it never ranks
-- or says a run was slow (Records keeps the bests). Kills are boss kills: extra
-- mobs are corpses looted, as everywhere (CLAUDE.md).
--
-- Every figure is a sum over every run, whatever the dungeon; only the boss list's
-- order and the hunt follow the dungeon the screens are about (Run.Focus).
--
-- db.career.milestones = { [key] = last round number cheered } is the only saved
-- state. A key with no entry (older saves, first load) is filled in silently, so
-- an upgrade never cheers for what was done before it.

local Run, Stats, Data = ns.Run, ns.Stats, ns.Data

local Career = {}
ns.Career = Career

Career.RARE = 3 -- item quality counted as a "blue"
Career.EPIC = 4

-- The milestones, in display order. `start` is the first round number.
Career.MILESTONES = {
	{ key = "runs", start = 10 },
	{ key = "hours", start = 1 },
	{ key = "gold", start = 1000000 }, -- 100g, in copper
	{ key = "blues", start = 25 },
}
Career.BOSS_START = 10 -- a boss's kill-count milestones

local STEPS = { 1, 2.5, 5 }

-- Calls fn(x) on each round number (1, 2.5 or 5 times a power of ten) from
-- `start` up, until fn returns true.
local function Ladder(start, fn)
	local base = 10 ^ math.floor(math.log10(start) + 1e-9)
	while true do
		for _, step in ipairs(STEPS) do
			local x = base * step
			if x >= start and fn(x) then
				return
			end
		end
		base = base * 10
	end
end

-- The next round number from `start` above `value`.
function Career.Next(value, start)
	local found
	Ladder(start, function(x)
		found = x
		return x > value
	end)
	return found
end

-- The highest round number reached, or nil below `start`.
function Career.Level(value, start)
	local level
	Ladder(start, function(x)
		if x > value then
			return true
		end
		level = x
	end)
	return level
end

local function Blues(quality)
	local n = 0
	for q, count in pairs(quality) do
		if q >= Career.RARE then
			n = n + count
		end
	end
	return n
end

-- What Compute counts run by run, none of it moving with the clock: { firstAt,
-- chars, sessions, kills, bosses, hunt }. Kept until the next change (Stats.Memo):
-- the milestone check asks every few seconds. Shared, so read only.
local function Walk(db)
	-- The prize of the dungeon the screens are about (only Maraudon has one yet).
	local hunt = Data.Get(Run.Focus(db), db).hunt
	local c = { bosses = {}, kills = 0, chars = 0, sessions = 0, hunt = { kills = 0, id = hunt and hunt.id } }
	local chars, sessions = {}, {}
	for index, run in ipairs(Stats.List(db)) do
		c.firstAt = c.firstAt or run.startAt
		if run.char and not chars[run.char] then
			chars[run.char] = true
			c.chars = c.chars + 1
		end
		if run.session and not sessions[run.session] then
			sessions[run.session] = true
			c.sessions = c.sessions + 1
		end
		for _, kill in ipairs(run.kills) do
			local boss = c.bosses[kill.id]
			if not boss then
				-- Its dungeon is the one it was first killed in: the Kills list is
				-- shown per dungeon.
				boss = {
					name = kill.name, kills = 0, fights = 0, sumFight = 0, firstAt = run.startAt + kill.at,
					dungeon = Run.Dungeon(run),
				}
				c.bosses[kill.id] = boss
			end
			boss.kills = boss.kills + 1
			c.kills = c.kills + 1
			if kill.fight then
				boss.fights = boss.fights + 1
				boss.sumFight = boss.sumFight + kill.fight
			end
			if hunt and kill.id == hunt.boss then
				c.hunt.kills = c.hunt.kills + 1
			end
		end
		if hunt and not c.hunt.found then
			for _, item in ipairs(run.items) do
				if item.id == hunt.id then
					local kill = Run.Killed(run, hunt.boss)
					c.hunt.found = {
						at = kill and (run.startAt + kill.at) or run.startAt, run = index, kills = c.hunt.kills,
					}
					break
				end
			end
		end
	end
	return c
end

-- All-time totals; the tables in them are shared with the caches, so read only.
-- opts.quick skips the loot list and the per-session figures
-- (longest, average): the milestone check runs often and needs neither.
function Career.Compute(db, now, opts)
	local quick = opts and opts.quick
	local all = Stats.Compute(db, now, nil, { noLoot = quick })
	local c = {
		runs = all.runs, gold = all.market, vendor = all.gold, elapsed = all.elapsed,
		combat = all.combat, pulls = all.pulls, deaths = all.deaths, trash = all.trashTotal,
		itemCount = all.itemCount, quality = all.quality, casts = all.casts, loot = all.loot,
	}
	c.blues = Blues(all.quality)
	c.epics = 0
	for q, count in pairs(all.quality) do
		if q >= Career.EPIC then
			c.epics = c.epics + count
		end
	end
	-- Clearing is Run.Time; what is left of the time inside is after the last
	-- boss; the rest of the farming time was spent outside.
	c.clearing = all.killTime
	c.after = math.max(0, all.inside - all.killTime)
	c.outside = math.max(0, all.elapsed - all.inside)

	local walk = Stats.Memo(db, "career", Walk)
	c.firstAt, c.chars, c.sessions, c.kills = walk.firstAt, walk.chars, walk.sessions, walk.kills
	c.bosses, c.hunt = walk.bosses, walk.hunt

	if not quick and c.runs > 0 then
		for _, session in ipairs(Stats.Sessions(db, now, { noLoot = true })) do
			local length = session.stats.elapsed
			if not c.longest or length > c.longest then
				c.longest = length
			end
		end
		c.avgSession = c.sessions > 0 and c.elapsed / c.sessions or nil
	end
	return c
end

local function Value(c, key)
	if key == "runs" then
		return c.runs
	elseif key == "hours" then
		return c.elapsed / 3600
	elseif key == "gold" then
		return c.gold
	elseif key == "blues" then
		return c.blues
	end
	return 0
end

-- The next round number of each milestone: { key, value, next, share (0..1) }.
function Career.Milestones(c)
	local list = {}
	for _, m in ipairs(Career.MILESTONES) do
		local value = Value(c, m.key)
		local nextAt = Career.Next(value, m.start)
		list[#list + 1] = { key = m.key, value = value, next = nextAt, share = math.min(1, value / nextAt) }
	end
	return list
end

-- The milestones passed since `seen` (db.career.milestones), as { key, level },
-- one per kind (the highest, when several were passed at once). Updates `seen`;
-- a kind it has no entry for is filled in without a cheer.
function Career.Passed(seen, c)
	local passed = {}
	for _, m in ipairs(Career.MILESTONES) do
		local level = Career.Level(Value(c, m.key), m.start) or 0
		local last = seen[m.key]
		if last == nil then
			seen[m.key] = level
		elseif level > last then
			seen[m.key] = level
			passed[#passed + 1] = { key = m.key, level = level }
		end
	end
	return passed
end
