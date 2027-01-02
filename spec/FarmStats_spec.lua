-- What the statistics, names, the hourly cap and the focus make of zone entries
-- (src/Farm.lua): their gold and time count, but they are never a run.
describe("Farm stats", function()
	local ns, Run, Stats, Farm, db
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201
	local route = { [GIZLOCK] = true, [ROTGRIP] = true, [PRINCESS] = true }
	local T = 1000000
	local HERB = { id = 8846, name = "Gromsblood", quality = 1, count = 2, value = 250, source = "herb" }

	local function clear(startAt)
		Run.Enter(db, startAt, "Me", false)
		Run.Money(db, startAt + 10, 500, false)
		Run.BossKill(db, startAt + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, startAt + 150, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, startAt + 240, PRINCESS, "Princess Theradras", route)
		Run.Leave(db, startAt + 270)
	end

	local function pick(at, item)
		return Farm.Do(db, at, Run.Loot, item or HERB)
	end

	-- Maraudon (500 copper, 270 s), then Un'Goro (500 copper, 400 s), both closed.
	before_each(function()
		ns = LoadModel()
		Run, Stats, Farm = ns.Run, ns.Stats, ns.Farm
		db = { runs = {} }
		clear(T)
		Farm.Start(db, T + 300, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 400)
		Farm.Stop(db, T + 700)
		Run.Finish(db)
	end)

	it("tells a zone key from any other", function()
		assert.is_true(Farm.IsZone("zone:1449"))
		assert.is_true(Farm.IsZone(Farm.UNKNOWN))
		assert.is_false(Farm.IsZone("maraudon"))
		assert.is_false(Farm.IsZone(Farm.WORLD))
		assert.is_false(Farm.IsZone(nil))
		assert.is_false(Farm.IsZone(1449))
	end)

	it("lists zone entries with the runs, oldest first", function()
		local list = Stats.Runs(db)
		assert.equal(2, #list)
		assert.is_nil(list[1].world)
		assert.is_true(list[2].world)
	end)

	it("places open and closed entries by when they started", function()
		-- A dungeon run left open, one zone filed after it, and one still open.
		clear(T + 1000)
		Farm.Start(db, T + 1300, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 1310)
		Farm.Arrive(db, T + 1400, "zone:1446", "Tanaris")
		pick(T + 1410)
		local function places(list)
			local keys = {}
			for i, run in ipairs(list) do
				keys[i] = run.dungeon
			end
			return keys
		end
		local want = { "maraudon", "zone:1449", "maraudon", "zone:1446" }
		assert.same(want, places(Stats.Runs(db)))
		assert.same(want, places(Stats.List(db)))
		assert.same(want, places(Stats.List(db, 1)))
		assert.same({ "maraudon", "maraudon" }, places(Stats.DungeonRuns(db)))
		assert.same({ "maraudon", "maraudon" }, places(Stats.DungeonRuns(db, 1)))
	end)

	it("counts dungeon runs only, and gold and time for everything", function()
		local s = Stats.Compute(db, T + 2000, db.sessions and 1)
		assert.equal(1, s.runs)
		assert.equal(1, s.zones)
		assert.equal(1000, s.gold)
		assert.equal(670, s.inside)
		assert.equal(2000, s.elapsed)
		assert.equal(1000 / 2000 * 3600, s.perHour)
	end)

	it("averages dungeon runs only", function()
		local s = Stats.Compute(db, T + 2000)
		assert.equal(500, s.avgGold)
		assert.equal(500, s.avgMarket)
		assert.equal(270, s.avgDuration)
		assert.equal(240, s.avgTime)
		assert.is_nil(s.avgCycle) -- from a run to a zone entry is no cycle
	end)

	it("runs a session to the end of its last stay", function()
		Run.EndSession(db, T + 800)
		db.sessions[1].endAt = nil
		assert.equal(700, Stats.Compute(db, T + 9000, 1).elapsed)
	end)

	it("starts a session with a zone entry older than its runs", function()
		db = { runs = {} }
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 10)
		Farm.Away(db, T + 100)
		clear(T + 200)
		Run.Finish(db)
		assert.equal(T, Stats.Sessions(db, T + 500)[1].startAt)
	end)

	it("keeps its caches right while entries open, close and reopen", function()
		local function same(now)
			for _, id in ipairs({ false, 1 }) do
				assert.same(Stats.Fresh(db, now, id or nil), Stats.Compute(db, now, id or nil))
			end
		end
		same(T + 800)
		Farm.Start(db, T + 1000, "Me", "zone:1446", "Tanaris")
		same(T + 1001)
		pick(T + 1010)
		same(T + 1020)
		assert.equal(2, Stats.Compute(db, T + 1020).zones)
		assert.equal(690, Stats.Compute(db, T + 1020).inside)
		Farm.Arrive(db, T + 1100, "zone:1449", "Un'Goro Crater")
		pick(T + 1110) -- files Tanaris, and carries Un'Goro on
		same(T + 1120)
		assert.equal(2, Stats.Compute(db, T + 1120).zones)
		assert.equal(2000, Stats.Compute(db, T + 1120).gold)
		Farm.Away(db, T + 1200)
		clear(T + 1210)
		same(T + 1500)
		Farm.Stop(db, T + 1600)
		same(T + 1700)
		assert.equal(2, Stats.Compute(db, T + 1700).zones)
	end)

	it("never counts an entry twice while it stands in for the open run", function()
		Farm.Start(db, T + 1000, "Me", "zone:1446", "Tanaris")
		pick(T + 1010)
		local zones, count, used
		Farm.Do(db, T + 1020, function()
			zones, count = Stats.Compute(db, T + 1020).zones, #Stats.Runs(db)
			used = ns.Lockout.State(db, T + 1020, "Me").used
		end)
		assert.equal(2, zones)
		assert.equal(3, count)
		assert.equal(1, used)
	end)

	it("keeps zone entries out of the hourly cap", function()
		local state = ns.Lockout.State(db, T + 2000, "Me")
		assert.equal(1, state.used)
		assert.same({ T }, ns.Lockout.Entries(db, "Me"))
	end)

	it("keeps zone entries out of the pace", function()
		clear(T + 1000)
		local pace = ns.Lockout.Pace(db, 1, T + 1300)
		assert.equal(2, pace.runs)
		assert.equal(1000, pace.avgCycle)
		assert.same({ [db.runs[1].id] = 1000 }, pace.cycles)
	end)

	it("focuses on open world as a whole, with no records to clear", function()
		assert.equal("world", Run.Focus(db))
		assert.equal("Open World", ns.Data.Name("world", db))
		assert.equal("Open World", ns.Data.Get("world", db).name)
		assert.is_true(Run.In(db.worldRuns[1], "world"))
		assert.is_false(Run.In(db.runs[1], "world"))
		assert.is_true(Run.In(db.runs[1], "maraudon"))
		assert.is_false(Run.In(db.runs[1], "brd"))
		assert.is_false(Run.In(db.worldRuns[1], "maraudon"))
		assert.same({}, ns.Data.Route(db, "world"))
	end)

	it("keeps no route for open world or a zone", function()
		ns.Data.Route(db, "world")[GIZLOCK] = true
		ns.Data.Route(db, "zone:1449")[GIZLOCK] = true
		assert.same({}, ns.Data.Route(db, "world"))
		assert.same({}, ns.Data.Route(db, "zone:1449"))
	end)

	it("moves the focus with the player", function()
		clear(T + 1000)
		assert.equal("maraudon", Run.Focus(db)) -- the newest
		Farm.Start(db, T + 1300, "Me", "zone:1446", "Tanaris")
		assert.equal("maraudon", Run.Focus(db)) -- nothing picked up yet
		pick(T + 1310)
		assert.equal("world", Run.Focus(db))
		Farm.Away(db, T + 1400)
		Run.Enter(db, T + 1400, "Me", false)
		assert.equal("maraudon", Run.Focus(db))
		-- The route shown is still a dungeon's, whatever the focus.
		assert.equal("maraudon", Run.LastDungeon(db))
	end)

	it("never offers a zone as a dungeon", function()
		for _, d in ipairs(ns.Data.List(db)) do
			assert.is_false(ns.Farm.IsZone(d.key))
		end
	end)

	it("keeps records to dungeon runs", function()
		-- The richest, luckiest and best single drop all happen outdoors.
		Farm.Start(db, T + 1000, "Me", "zone:1446", "Tanaris")
		pick(T + 1010, { id = 1, name = "Blue", quality = 3, count = 1, value = 90000, source = "mob" })
		Farm.Stop(db, T + 1100)
		local r = Stats.Records(db, T + 1200, "maraudon")
		assert.equal(500, r.richestRun.gold)
		assert.is_nil(r.luckiestRun)
		assert.is_nil(r.bestDrop)
		assert.equal(240, r.fastestClear.time)
		assert.equal(1, r.lifetime.runs)
		assert.equal(91000, r.lifetime.gold)
	end)

	it("keeps open world records to zone entries", function()
		-- A dungeon run richer, luckier and with a better drop than any zone entry.
		Run.Enter(db, T + 1000, "Me", false)
		Run.BossStart(db, T + 1010, GIZLOCK)
		Run.Loot(db, T + 1020, { id = 2, name = "Epic", quality = 4, count = 2, value = 90000, source = "boss" })
		Run.Gathered(db, T + 1030, "skin")
		clear(T + 1000)
		Run.Finish(db)
		Farm.Start(db, T + 1300, "Alt", "zone:1446", "Tanaris")
		pick(T + 1310, { id = 1, name = "Blue", quality = 3, count = 1, value = 7000, source = "mob" })
		local r = Stats.Records(db, T + 1400, "world")
		assert.equal("Blue", r.bestDrop.name)
		assert.equal(1, r.bestDrop.times)
		assert.equal(7000, r.richestRun.gold)
		assert.equal("Alt", r.richestRun.char)
		assert.equal(1, r.luckiestRun.count)
		assert.is_nil(r.mostSkins)
		assert.is_nil(r.fastestClear)
		assert.same({}, r.fastestFight)
	end)

	it("gives a dungeon the same records with zone entries as without", function()
		clear(T + 1000)
		Farm.Start(db, T + 1300, "Alt", "zone:1446", "Tanaris")
		pick(T + 1310, { id = 1, name = "Blue", quality = 3, count = 1, value = 90000, source = "mob" })
		local with = Stats.Records(db, T + 1400, "maraudon")
		db.worldRuns, db.farm = nil, nil
		ns.Changed(db, true)
		local without = Stats.Records(db, T + 1400, "maraudon")
		with.lifetime, without.lifetime = nil, nil -- its gold and time include open world
		assert.is_not_nil(without.richestRun)
		assert.same(without, with)
	end)

	it("averages what was gathered over dungeon runs only", function()
		local function herbs(count)
			return { id = 8846, name = "Gromsblood", quality = 1, count = count, value = 250, kind = "herb" }
		end
		Farm.Start(db, T + 800, "Me", "zone:1446", "Tanaris")
		pick(T + 810, herbs(2))
		Farm.Stop(db, T + 900)
		Run.Enter(db, T + 1000, "Me", false)
		Run.Loot(db, T + 1010, herbs(3))
		local s = Stats.Compute(db, T + 1030)
		assert.equal(2, s.runs)
		assert.equal(5, s.gathered.herb)
		assert.equal(2, s.world.gathered.herb)
		assert.equal(1.5, s.avgGathered.herb)
		-- With no dungeon run there is no average, rather than one over nothing.
		db.runs, db.open = {}, nil
		ns.Changed(db, true)
		s = Stats.Compute(db, T + 1030)
		assert.equal(2, s.gathered.herb)
		assert.is_nil(s.avgGathered.herb)
	end)

	it("takes Scarlet Monastery before its wing is known for any wing", function()
		assert.is_true(Run.In({ dungeon = "sm" }, "sm_arm"))
		assert.is_true(Run.In({ dungeon = "sm_arm" }, "sm"))
		assert.is_false(Run.In({ dungeon = "sm_lib" }, "sm_arm"))
	end)

	it("has the career count dungeon runs, and the gold and time of both", function()
		Farm.Start(db, T + 1000, "Me", "zone:1446", "Tanaris")
		pick(T + 1010, { id = 1, name = "Blue", quality = 3, count = 1, value = 90000, source = "mob" })
		Farm.Stop(db, T + 1100)
		Run.EndSession(db, T + 1100)
		local c = ns.Career.Compute(db, T + 1200)
		assert.equal(1, c.runs)
		assert.equal(91000, c.gold)
		assert.equal(1100, c.elapsed)
		assert.equal(0, c.blues)
		assert.equal(0, c.itemCount)
		assert.same({}, c.loot)
		assert.equal(1, c.sessions)
		-- Open world time is time outside the instance; the three add up to all of it.
		assert.equal(240, c.clearing)
		assert.equal(30, c.after)
		assert.equal(830, c.outside)
	end)

	it("judges a landing against dungeon runs only", function()
		Farm.Start(db, T + 1000, "Me", "zone:1446", "Tanaris")
		pick(T + 1010, { id = 1, name = "Blue", quality = 3, count = 1, value = 90000, source = "mob" })
		Farm.Away(db, T + 1100)
		Run.Enter(db, T + 1200, "Me", false)
		Run.Money(db, T + 1201, 100, false)
		clear(T + 1200)
		local moment = ns.Landing.Check(db, T + 1500, route, "Me")
		assert.equal(ns.Landing.RICHEST, moment.tier)
		assert.equal(500, moment.avg)
	end)

	it("keeps zone entries out of gold per run on the screens", function()
		clear(T + 1000)
		local g = ns.Graph.Points(db, T + 1300, { session = 1, panel = true })
		assert.equal(2, #g.points)
		assert.equal(500, g.avg)
		assert.equal("RUN 2", ns.View.Panel(db, T + 1300, "Me").title)
		assert.equal(2, #ns.View.Runs(db, T + 1300, 1).chart.runs)
		local rows = ns.View.Runs(db, T + 1300, 1).rows
		assert.equal("#1", rows[1].number)
		assert.equal("", rows[2].number)
		assert.equal("#2", rows[3].number)
		local perRun = {}
		for _, row in ipairs(ns.View.Overview(db, T + 1300, 1, {}).sources) do
			perRun[row.key] = row.perRun:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		end
		assert.equal("5s 00c", perRun.coin)
		assert.equal("0c", perRun.herb) -- the herbs are all from the zone
	end)

	it("computes an older save exactly as before", function() -- Review Focus 3
		local old = { runs = {} }
		db = old
		clear(T)
		Run.Reset(old)
		clear(T + 600)
		local s = Stats.Compute(old, T + 5000)
		assert.equal(2, s.runs)
		assert.equal(0, s.zones)
		assert.equal(Run.Gold(old.runs[1]) + Run.Gold(old.open), s.gold)
		assert.equal(2, #Stats.Runs(old))
		-- Not at T + 5000: both slots, left at T + 270 and T + 870, are free by then.
		assert.equal(2, ns.Lockout.State(old, T + 2000, "Me").used)
		assert.equal(0, ns.Lockout.State(old, T + 5000, "Me").used)
	end)
end)

-- What the panel and the window show of open world farming (src/View.lua).
describe("Farm screens", function()
	local ns, Run, Farm, View, db
	local T = 1000000
	local HERB = {
		id = 8846, name = "Gromsblood", quality = 1, count = 2, value = 250, source = "herb", kind = "herb",
	}

	local function pick(at, item)
		return Farm.Do(db, at, Run.Loot, item or HERB)
	end

	local function plain(text)
		return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
	end

	-- A cleared Maraudon run worth 500 copper (session 1 when nothing came before).
	local function clear(startAt)
		Run.Enter(db, startAt, "Me", false)
		Run.Money(db, startAt + 10, 500, false)
		Run.BossKill(db, startAt + 240, 12201, "Princess Theradras", { [12201] = true })
		Run.Leave(db, startAt + 270)
	end

	-- A live farm: Un'Goro 1000 copper over 700 s in two stays, Tanaris 500 over 200 s
	-- between them. At NOW the player is back in Un'Goro.
	local NOW = T + 900
	before_each(function()
		ns = LoadModel()
		Run, Farm, View = ns.Run, ns.Farm, ns.View
		db = { runs = {} }
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		Farm.Arrive(db, T + 600, "zone:1446", "Tanaris")
		pick(T + 700)
		Farm.Arrive(db, T + 800, "zone:1449", "Un'Goro Crater")
		pick(NOW)
	end)

	it("sums open world by zone, largest first", function()
		local s = Farm.Summary(db, NOW)
		assert.equal(1500, s.gold)
		assert.equal(1500, s.market)
		assert.equal(900, s.seconds)
		assert.equal(1500 / 900 * 3600, s.marketPerHour)
		assert.equal(2, #s.zones)
		assert.equal("zone:1449", s.zones[1].key)
		assert.equal("Un'Goro Crater", s.zones[1].name)
		assert.equal(1000, s.zones[1].market)
		assert.equal(700, s.zones[1].seconds)
		assert.same({ db.farm.run }, s.zones[1].entries)
		assert.equal("Tanaris", s.zones[2].name)
		assert.equal(1500, s.buckets.herb.market)
		assert.same({ herb = { Gromsblood = 6 } }, s.gather)
	end)

	it("sums one session's entries, and a zone's entries newest first", function()
		Farm.EndSession(db, NOW)
		Farm.Start(db, T + 9000, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 9100)
		clear(T + 9200)
		assert.equal(1500, Farm.Summary(db, T + 9500, 1).market)
		assert.equal(500, Farm.Summary(db, T + 9500, 2).market) -- the dungeon run is not in it
		local zone = Farm.Summary(db, T + 9500).zones[1]
		assert.equal(1500, zone.market)
		assert.equal(2, #zone.entries)
		assert.equal(T + 9000, zone.entries[1].startAt)
	end)

	it("has no rate for open world with no time in it", function()
		local s = Farm.Summary({ runs = {} }, T)
		assert.equal(0, s.seconds)
		assert.is_nil(s.marketPerHour)
		assert.same({}, s.zones)
	end)

	it("focuses the panel on the zone entry outdoors only", function()
		clear(T + 910)
		assert.is_not_nil(db.open)
		assert.equal(db.farm.run, Farm.Focus(db, true))
		assert.equal(db.open, Farm.Focus(db, false))
		Farm.Stop(db, T + 1200)
		assert.equal(db.open, Farm.Focus(db, true))
	end)

	it("draws the zone entry on the panel while farming outdoors", function()
		local p = View.Panel(db, NOW, "Me", true)
		assert.equal("UN'GORO CRATER", p.title)
		assert.equal(db.farm.run.id, p.runID)
		assert.equal("11:40", p.timer)
		assert.equal(1000, p.runValue)
		assert.equal(1500 / 900 * 3600, p.perHourValue)
		assert.is_true(p.world)
		assert.is_false(p.cleared)
		assert.equal("This zone by source", p.barTitle)
		assert.is_nil(p.split)
		assert.is_nil(p.rhythm) -- a zone holds no slot of the hourly cap
		assert.is_nil(p.kickoff)
	end)

	it("draws the dungeon run unless told the player is outdoors", function()
		clear(T + 910)
		assert.equal("RUN 1", View.Panel(db, T + 1200, "Me").title)
		local p = View.Panel(db, T + 1200, "Me", true)
		assert.equal("UN'GORO CRATER", p.title)
		assert.is_nil(p.kickoff)
		assert.is_nil(p.ghost)
	end)

	it("shows a farm with nothing picked up yet, not the last session", function()
		db = { runs = {} }
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		local p = View.Panel(db, T + 5, "Me", true)
		assert.is_nil(p.empty)
		assert.equal("UN'GORO CRATER", p.title)
		assert.equal("0:05", p.timer)
		assert.is_nil(p.runID)
		-- The same with an older session in the save.
		db = { runs = {} }
		clear(T)
		Run.EndSession(db, T + 300)
		Farm.Start(db, T + 9000, "Me", "zone:1449", "Un'Goro Crater")
		p = View.Panel(db, T + 9005, "Me", true)
		assert.equal("UN'GORO CRATER", p.title)
		assert.is_nil(p.perHourValue)
		assert.is_nil(p.delta)
		assert.is_true(View.Graph(db, T + 9005, nil, true).empty)
	end)

	it("shows the zone the player is in, never the one before it", function()
		Farm.Arrive(db, T + 1000, "zone:1446", "Tanaris")
		assert.is_nil(Farm.Focus(db, true))
		for _, wait in ipairs({ 10, 300 }) do
			local p = View.Panel(db, T + 1000 + wait, "Me", true)
			assert.equal("TANARIS", p.title)
			assert.equal(ns.Duration(wait), p.timer) -- since the arrival, not Un'Goro's
			assert.equal(T + 1000, p.zoneAt)
			assert.is_nil(p.runID)
			assert.is_nil(p.runValue)
			assert.equal(1500 / (1000 + wait) * 3600, p.perHourValue) -- the session's, as ever
			assert.is_nil(p.delta)
			assert.is_nil(p.cheer)
		end
		pick(T + 1310)
		local p = View.Panel(db, T + 1320, "Me", true)
		assert.equal("TANARIS", p.title)
		assert.equal(db.farm.run.id, p.runID)
		assert.equal(1000, p.runValue) -- with what it held from earlier in the session
	end)

	it("has no name to show for a zone the game does not name", function()
		Farm.Arrive(db, T + 1000, nil, nil)
		assert.equal("OPEN WORLD", View.Panel(db, T + 1010, "Me", true).title)
		Farm.Arrive(db, T + 1020, "zone:99", nil)
		assert.equal("OPEN WORLD", View.Panel(db, T + 1030, "Me", true).title)
	end)

	it("draws an open dungeon run until something is picked up in the zone", function()
		Farm.Away(db, T + 905)
		clear(T + 910)
		Farm.Arrive(db, T + 1180, "zone:1446", "Tanaris")
		local p = View.Panel(db, T + 1200, "Me", true)
		assert.equal("RUN 1", p.title)
		assert.equal(db.open.id, p.runID)
		assert.is_nil(p.hidePips)
		pick(T + 1210)
		p = View.Panel(db, T + 1220, "Me", true)
		assert.equal("TANARIS", p.title)
		assert.is_true(p.hidePips)
	end)

	it("gives a zone's name the room of the hourly cap's pips", function()
		assert.is_true(View.Panel(db, NOW, "Me", true).hidePips)
		Farm.Arrive(db, T + 1000, "zone:1446", "Tanaris")
		assert.is_true(View.Panel(db, T + 1010, "Me", true).hidePips)
		Farm.EndSession(db, T + 1020)
		local p = View.Panel(db, T + 1030, "Me", true)
		assert.is_not_nil(p.idle)
		assert.is_not_nil(p.lockout)
		assert.is_nil(p.hidePips)
	end)

	it("keeps a zone's time in place of the cap's countdown", function()
		for i = 1, 5 do
			clear(T + 900 + i * 300)
			Run.Reset(db)
		end
		Run.Finish(db)
		Farm.Arrive(db, T + 2700, "zone:1446", "Tanaris")
		local p = View.Panel(db, T + 2710, "Me", true)
		assert.is_true(p.lockout.capped)
		assert.is_nil(p.countdown)
		assert.equal("0:10", p.timer)
	end)

	it("cheers a slow farming session by its zones", function()
		Farm.EndSession(db, NOW)
		Farm.Start(db, T + 9000, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 9000)
		local p = View.Panel(db, T + 10500, "Me", true)
		assert.is_nil(p.delta)
		assert.equal("1 zone \194\183 best 5s 00c", plain(p.cheer))
	end)

	it("never shows a farming session as empty", function()
		local label = View.SessionInfo(db, NOW).list[1].label
		assert.is_truthy(label:find(", 2 zones (now)", 1, true))
		assert.is_nil(label:find("run", 1, true))
		local h = View.Header(db, NOW, 1)
		assert.is_nil(h.empty)
		assert.equal("2 zones", h.runs)
		local v = View.Overview(db, NOW, 1, {})
		assert.is_nil(v.empty)
		assert.equal("2 zones", v.header.runs)
		for _, row in ipairs(v.sources) do
			assert.is_not.equal("boss", row.key)
		end
		assert.is_nil(View.Loot(db, NOW, 1).empty)
		assert.is_truthy(View.ShareLine(db, NOW, 1):find("2 zones", 1, true))
		assert.equal("2 zones", View.Idle(db, NOW).chars[1].runs)
	end)

	it("names the zone of a session that stayed in one", function()
		Farm.EndSession(db, NOW)
		Farm.Start(db, T + 9000, "Me", "zone:1446", "Tanaris")
		pick(T + 9100)
		local label = View.SessionInfo(db, T + 9200).list[1].label
		assert.is_truthy(label:find(", Tanaris (now)", 1, true))
	end)

	it("counts a session's dungeons and zones apart", function()
		clear(T + 910)
		local label = View.SessionInfo(db, T + 1200).list[1].label
		assert.is_truthy(label:find(", Maraudon + 2 zones, 1 run", 1, true))
		assert.equal("1 run, 2 zones", View.Header(db, T + 1200, 1).runs)
	end)

	it("counts a zone farmed on two evenings once", function()
		Farm.EndSession(db, NOW)
		Farm.Start(db, T + 9000, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 9100)
		assert.equal("2 zones", View.Header(db, T + 9200, "all").runs)
	end)

	it("says what the last session was before a first run, farming included", function()
		Farm.EndSession(db, NOW)
		Run.Enter(db, T + 9000, "Me", false)
		local k = View.Kickoff(db, T + 9010)
		assert.is_truthy(k.last:find("2 zones", 1, true))
		assert.is_nil(k.ghost)
	end)

	it("gives a zone's row its name and no clear or split columns", function()
		clear(T + 910)
		Farm.Stop(db, T + 1200)
		clear(T + 1300) -- the newest, so the columns are Maraudon's
		local v = View.Runs(db, T + 1600, 1)
		assert.is_true(#v.columns > 0)
		assert.equal("Runs and zones", v.title)
		local row = v.rows[1]
		assert.equal("Un'Goro Crater", row.zone)
		assert.equal("", row.number)
		assert.same({}, row.splits)
		assert.equal("", row.cycle)
		assert.is_false(row.cleared)
		assert.is_nil(row.elsewhere)
		assert.is_nil(v.rows[3].zone)
		assert.equal(#v.columns, #v.rows[3].splits)
	end)

	it("lists only zones for a farming session", function()
		local v = View.Runs(db, NOW, 1)
		assert.is_nil(v.empty)
		assert.equal("Zones", v.title)
		assert.same({}, v.columns)
		assert.is_nil(v.killTimes)
		assert.same({}, v.chart.runs)
		assert.is_true(v.rows[1].open) -- Un'Goro's, which started first and is farmed now
		assert.is_false(v.rows[2].open)
		Farm.Away(db, NOW + 10) -- in a dungeon the entry waits
		assert.is_false(View.Runs(db, NOW + 20, 1).rows[1].open)
	end)

	it("keeps a session's kill times after farming, and says nothing of columns it lacks", function()
		clear(T + 910)
		Run.Finish(db)
		pick(T + 1200)
		assert.equal("world", Run.Focus(db))
		local v = View.Runs(db, T + 1210, 1)
		assert.is_true(#v.killTimes.rows > 0)
		assert.same({}, v.columns)
		assert.is_nil(v.rows[3].zone)
		assert.is_nil(v.rows[3].elsewhere)
	end)

	it("names kill times from the run's own dungeon", function()
		db.learned["inst:1"] = { name = "New Place", bosses = { { id = "e9", name = "Newcomer" } } }
		ns.Data.Route(db, "inst:1").e9 = true
		Run.Enter(db, T + 910, "Me", false, "inst:1")
		Run.BossKill(db, T + 950, "e9", "Newcomer", ns.Data.Route(db, "inst:1"))
		Run.Leave(db, T + 960)
		Run.Finish(db)
		pick(T + 1200)
		assert.equal("Newcomer", View.Runs(db, T + 1210, 1).killTimes.rows[1].name)
	end)

	it("shows no clear records for open world", function()
		clear(T - 5000)
		Run.Finish(db)
		pick(NOW + 10, { id = 1, name = "Blue", quality = 3, count = 1, value = 7000, source = "mob" })
		assert.equal("world", Run.Focus(db))
		local r = View.Records(db, NOW + 20)
		assert.is_nil(r.empty)
		assert.same({}, r.fights)
		local rows = {}
		for _, row in ipairs(r.rows) do
			rows[row.key] = row
		end
		assert.is_nil(rows.fastestClear)
		assert.equal("-", rows.bestSession.value)
		assert.is_nil(rows.bestSession.sub) -- "3 runs" is nothing a farm can reach
		assert.equal("Blue", rows.bestDrop.value)
		assert.equal("Richest zone visit", rows.richestRun.label)
		assert.equal("Un'Goro Crater, Me", rows.richestRun.sub)
	end)

	it("offers Open World once in the career, and only when there is some", function()
		clear(T + 910)
		local function worlds(v)
			local n = 0
			for _, chip in ipairs(v.chips) do
				n = n + (chip.key == "world" and 1 or 0)
			end
			return n
		end
		assert.equal(1, worlds(View.Career(db, T + 1200)))
		assert.equal("top", View.Career(db, T + 1200).pick)
		db.worldRuns, db.farm = nil, nil
		ns.Changed(db, true)
		local v = View.Career(db, T + 1200, "world")
		assert.equal(0, worlds(v))
		assert.equal("top", v.pick)
	end)

	it("rolls every zone up in the career's Open World page", function()
		clear(T + 910)
		local v = View.Career(db, NOW, "world")
		assert.equal("world", v.pick)
		assert.equal("Open World", v.title)
		assert.equal("15s 00c", plain(v.gold))
		assert.equal("2 zones - 1 session - 1 character", v.sub)
		assert.same({}, v.bosses)
		assert.equal("herb", v.world.gathered[1].key)
		assert.equal("Gromsblood x6", v.world.gathered[1].text)
		assert.equal("6", v.world.gathered[1].count)
		local sum = 0
		for _, row in ipairs(v.world.sources) do
			assert.is_not.equal("boss", row.key)
			assert.is_nil(row.perRun)
			sum = sum + row.share
		end
		assert.equal(1, sum)
		local zone = v.world.zones[1]
		assert.equal("Un'Goro Crater", zone.name)
		assert.equal("11:40", zone.time)
		assert.equal("10s 00c", plain(zone.gold))
		assert.equal(1, #zone.entries)
		assert.equal("Me", zone.entries[1].char)
		assert.is_true(zone.entries[1].open)
	end)

	it("opens the career on Open World when that is all there is", function()
		local v = View.Career(db, NOW)
		assert.is_nil(v.empty)
		assert.equal("world", v.pick)
		assert.equal(1, #v.chips)
	end)
end)
