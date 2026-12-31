describe("View", function()
	local ns, Run, View, db
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201
	local route = { [GIZLOCK] = true, [ROTGRIP] = true, [PRINCESS] = true }
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Run, View = ns.Run, ns.View
		db = { runs = {} }
	end)

	-- One full run: `clearAt` seconds to the last boss, out 30 seconds later.
	local function clear(startAt, clearAt, coin, drop)
		Run.Enter(db, startAt, "Me", false)
		Run.BossStart(db, startAt + 20, GIZLOCK)
		Run.BossKill(db, startAt + 50, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, startAt + 100, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, startAt + clearAt, PRINCESS, "Princess Theradras", route)
		Run.Money(db, startAt + clearAt, coin, false)
		Run.Loot(db, startAt + clearAt, drop or { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 10000 })
		Run.Corpses(db, startAt + clearAt, { { guid = "g" .. startAt, npc = 13323 } }, ns.Data.bosses)
		Run.Leave(db, startAt + clearAt + 30)
	end

	it("clamps and rounds the panel scale", function()
		assert.equal(1, View.Scale(nil))
		assert.equal(0.8, View.Scale(0.5))
		assert.equal(2, View.Scale(3))
		assert.equal(1.25, View.Scale(1.27))
	end)

	it("keeps the dragged panel width between the designed width and the most", function()
		assert.equal(View.PANEL_WIDTH, View.PanelWidth(nil))
		assert.equal(View.PANEL_WIDTH, View.PanelWidth(0 / 0))
		assert.equal(View.PANEL_WIDTH, View.PanelWidth(100))
		assert.equal(View.PANEL_MAX_WIDTH, View.PanelWidth(9000))
		assert.equal(301, View.PanelWidth(300.6))
	end)

	it("is an empty state with no runs", function()
		db = { runs = {} }
		assert.is_true(View.Panel(db, T).empty)
		assert.equal("all", View.DefaultSession(db, T))
		assert.has_no.errors(function()
			View.Overview(db, T, "all", {}); View.Loot(db, T, "all")
			View.Runs(db, T, "all"); View.Records(db, T); View.Header(db, T, "all")
			View.Career(db, T)
		end)
		assert.is_true(View.Overview(db, T, "all").empty)
		assert.equal("all", View.SessionInfo(db, T).list[1].id)
	end)

	it("shows the open run's split against the previous best", function()
		clear(T, 240, 0)
		Run.Enter(db, T + 600, "Me", false)
		Run.BossKill(db, T + 640, GIZLOCK, "Tinkerer Gizlock", route)
		local p = View.Panel(db, T + 650)
		assert.equal("Gizlock", p.split.name)
		assert.equal("0:40", p.split.at)
		assert.equal("-0:10", p.split.delta)
		assert.is_true(p.split.ahead)
		assert.equal(db.open.id, p.runID)
		assert.is_false(p.cleared)
	end)

	it("shows the next route boss's best before any kill", function()
		clear(T, 240, 0)
		Run.Enter(db, T + 600, "Me", false)
		local p = View.Panel(db, T + 610)
		assert.equal("Gizlock", p.split.name)
		assert.equal("0:50", p.split.at)
		assert.is_nil(p.split.delta)
		assert.equal("0:10", p.timer)
	end)

	it("puts the run's gold in the bar, adding up to the run", function()
		clear(T, 240, 5000)
		local p, sum = View.Panel(db, T + 250), 0
		for _, seg in ipairs(p.bar) do
			sum = sum + seg.value
			assert.is_string(seg.colourKey)
		end
		assert.equal(ns.Run.Market(db.open), sum)
		assert.is_true(p.cleared)
		assert.equal("4:00", p.timer)
	end)

	it("splits the bar the way the chosen flavor does", function()
		clear(T, 240, 5000)
		db.hud = { flavor = "rarity" }
		local p, sum = View.Panel(db, T + 250), 0
		for _, seg in ipairs(p.bar) do
			sum = sum + seg.value
			assert.is_string(seg.gold)
			assert.is_string(seg.pct)
		end
		assert.equal("rarity", p.flavor)
		assert.equal("This run by rarity", p.barTitle)
		assert.equal("q3", p.bar[1].key)
		assert.equal(ns.Run.Market(db.open), sum)
	end)

	it("shows the bar by source until a flavor is chosen, or when it is not one", function()
		clear(T, 240, 5000)
		local p = View.Panel(db, T + 250)
		assert.equal("source", p.flavor)
		assert.equal("This run by source", p.barTitle)
		assert.equal("coin", p.bar[1].key)
		db.hud = { flavor = "bogus" }
		assert.equal("source", View.Panel(db, T + 250).flavor)
	end)

	it("marks the run's gold as an estimate when auction prices raise it", function()
		Run.Enter(db, T, "Me", false)
		assert.is_false(View.Panel(db, T + 10).est)
		Run.Loot(db, T + 10, { id = 5, name = "Ore", quality = 1, count = 2, value = 100, ah = 1000, kind = "mine" })
		local p = View.Panel(db, T + 20)
		assert.is_true(p.est)
		assert.equal(ns.Gold(1900, { colour = true }), p.runGold)
		assert.equal(1900, p.runValue)
		assert.equal(ns.Gold(200, { colour = true }), p.vendorOnly)
	end)

	it("compares the session's rate with all time", function()
		clear(T, 240, 5000)
		clear(T + 270 + Run.SESSION_GAP + 100, 200, 50000)
		db.open.landed = 0 -- before its first run lands a session shows the kickoff
		local p = View.Panel(db, T + 270 + Run.SESSION_GAP + 400)
		assert.is_table(p.delta)
		assert.is_true(p.delta.up)
		assert.equal("+", p.delta.pct:sub(1, 1))
	end)

	it("has no comparison while there is only one session", function()
		clear(T, 240, 5000)
		clear(T + 400, 240, 7000)
		assert.is_nil(View.Panel(db, T + 700).delta)
		assert.is_nil(View.Overview(db, T + 700, View.DefaultSession(db)).header.delta)
	end)

	it("shows a change that rounds to 0% as flat, with no direction", function()
		clear(T, 240, 5000)
		local later = T + 270 + Run.SESSION_GAP + 100
		clear(later, 240, 5000)
		db.open.landed = 0
		-- The live session runs 2 s past the first one's length: -0.4%, shown as 0%.
		local d = View.Panel(db, later + 272).delta
		assert.is_table(d)
		assert.is_true(d.flat)
		assert.is_falsy(d.up)
		assert.equal("0%", d.pct)
	end)

	describe("behind", function()
		local DOT = " \194\183 "

		it("shows the session's runs and best run in place of a fall", function()
			clear(T, 240, 50000)
			local later = T + 270 + Run.SESSION_GAP + 100
			clear(later, 240, 5000)
			db.open.landed = 0
			local p = View.Panel(db, later + 272)
			assert.is_nil(p.delta)
			assert.equal("1 run" .. DOT .. "best " .. ns.Gold(Run.Market(db.open), { colour = true }), p.cheer)
		end)

		it("keeps a rise as it was, with no cheer", function()
			clear(T, 240, 5000)
			clear(T + 270 + Run.SESSION_GAP + 100, 200, 50000)
			db.open.landed = 0
			local p = View.Panel(db, T + 270 + Run.SESSION_GAP + 400)
			assert.is_true(p.delta.up)
			assert.is_nil(p.cheer)
		end)

		it("drops a slower split's delta but keeps a faster one", function()
			clear(T, 240, 0)
			Run.Enter(db, T + 600, "Me", false)
			Run.BossKill(db, T + 680, GIZLOCK, "Tinkerer Gizlock", route)
			local p = View.Panel(db, T + 690)
			assert.equal("1:20", p.split.at)
			assert.is_nil(p.split.delta)
			assert.is_falsy(p.split.ahead)
		end)
	end)

	describe("idle ledger", function()
		local function at(day, hour)
			return os.time({ year = 2026, month = 12, day = day, hour = hour })
		end
		local NOW = at(16, 12) -- a Wednesday

		local function farm(startAt, char, coin)
			Run.Enter(db, startAt, char, false)
			Run.Money(db, startAt + 10, coin, false)
			Run.Leave(db, startAt + 60)
		end

		local function threeRuns()
			farm(at(9, 10), "Alt", 30000)  -- the week before
			farm(at(14, 10), "Me", 20000)  -- Monday
			farm(at(16, 9), "Me", 10000)   -- today
		end

		it("sums today, this week and all time", function()
			threeRuns()
			local idle = View.Idle(db, NOW)
			assert.equal(10000, idle.todayValue)
			assert.equal(30000, idle.weekValue)
			assert.equal(60000, idle.allValue)
			assert.equal(ns.Gold(30000, { colour = true }), idle.week)
		end)

		it("splits by character, latest played first", function()
			threeRuns()
			local chars = View.Idle(db, NOW).chars
			assert.equal(2, #chars)
			assert.equal("Me", chars[1].name)
			assert.equal(ns.Gold(10000, { colour = true }), chars[1].today)
			assert.equal("2 runs", chars[1].runs)
			assert.equal("Alt", chars[2].name)
			assert.equal("-", chars[2].today)
			assert.equal("-", chars[2].week)
			assert.equal(ns.Gold(30000, { colour = true }), chars[2].all)
		end)

		it("shortens 10,000g and over", function()
			farm(at(16, 9), "Me", 245000000) -- 24,500g
			assert.equal("24.5k", View.Idle(db, NOW).all)
			db = { runs = {} }
			farm(at(16, 9), "Me", 2450000000) -- 245,000g
			assert.equal("245k", View.Idle(db, NOW).all)
			db = { runs = {} }
			farm(at(16, 9), "Me", 99990000) -- 9,999g
			assert.equal(ns.Gold(99990000, { colour = true }), View.Idle(db, NOW).all)
		end)

		it("is the panel once the session is over, and not while it is live", function()
			threeRuns()
			assert.is_nil(View.Panel(db, at(16, 9) + 600).idle)
			local p = View.Panel(db, NOW, "Me")
			assert.is_table(p.idle)
			assert.is_nil(p.perHour)
			assert.is_nil(p.delta)
			assert.is_nil(p.runID)
			Run.EndSession(db, at(16, 9) + 120)
			assert.is_table(View.Panel(db, at(16, 9) + 130).idle)
		end)
	end)

	describe("session kickoff", function()
		local DOT = " \194\183 "
		local LATER = T + 700 + Run.SESSION_GAP + 100

		-- Session 1: two runs. Session 2: its first run, just walked in.
		local function twoSessions()
			clear(T, 240, 5000)
			clear(T + 400, 240, 7000)
			Run.Enter(db, LATER, "Me", false)
		end

		it("names the session and the dungeon, with last session's rate and graph", function()
			twoSessions()
			local k = View.Kickoff(db, LATER + 10)
			assert.equal("SESSION 2" .. DOT .. "MARAUDON", k.title)
			local s = ns.Stats.Compute(db, LATER + 10, 1, { noLoot = true })
			assert.equal(ns.Gold(s.marketPerHour, { colour = true }) .. "/hr" .. DOT .. "2 runs", k.last)
			assert.equal(2, #k.ghost.points)
			assert.equal(Run.Market(db.runs[1]), k.ghost.points[1].value)
			assert.is_number(k.ghost.lo)
			assert.is_number(k.ghost.hi)
		end)

		it("says first session, with no ghost, the first time ever", function()
			Run.Enter(db, T, "Me", false)
			local k = View.Kickoff(db, T + 10)
			assert.equal("SESSION 1" .. DOT .. "MARAUDON", k.title)
			assert.equal("first session", k.last)
			assert.is_nil(k.ghost)
		end)

		it("takes the previous session in any dungeon, and the current one's name", function()
			clear(T, 240, 5000)
			Run.Enter(db, LATER, "Me", false, "zf")
			local k = View.Kickoff(db, LATER + 10)
			assert.equal("SESSION 2" .. DOT .. "ZUL'FARRAK", k.title)
			assert.equal(1, #k.ghost.points)
		end)

		it("numbers sessions by when they started", function()
			twoSessions()
			Run.Money(db, LATER + 20, 3000, false) -- a run with nothing in it is dropped
			Run.Leave(db, LATER + 30)
			Run.Enter(db, LATER + 400 + Run.SESSION_GAP, "Me", false)
			assert.equal("SESSION 3" .. DOT .. "MARAUDON", View.Kickoff(db, LATER + 500 + Run.SESSION_GAP).title)
		end)

		it("is nil with no run open", function()
			clear(T, 240, 5000)
			Run.Finish(db, T + 300)
			assert.is_nil(View.Kickoff(db, T + 400))
		end)

		it("stands in for the rate and its change until the first run lands", function()
			twoSessions()
			local p = View.Panel(db, LATER + 10)
			assert.equal("SESSION 2" .. DOT .. "MARAUDON", p.kickoff.title)
			assert.is_nil(p.delta)
			assert.is_nil(p.cheer)
			assert.equal(2, #p.ghost.points)
			db.open.landed = 0
			p = View.Panel(db, LATER + 10)
			assert.is_nil(p.kickoff)
			-- No loot yet: behind all time, so the cheer and not a fall.
			assert.is_string(p.cheer)
			-- The ghost stays until the session's own graph has two points.
			assert.equal(2, #p.ghost.points)
		end)

		it("is over once the session has a closed run", function()
			twoSessions()
			Run.Money(db, LATER + 20, 3000, false)
			Run.Enter(db, LATER + 300, "Me", false, "zf")
			local p = View.Panel(db, LATER + 310)
			assert.is_nil(p.kickoff)
			assert.is_nil(p.ghost)
		end)
	end)

	it("titles the panel with the run number alone", function()
		clear(T, 240, 5000)
		Run.Enter(db, T + 600, "Me", false)
		assert.equal("RUN 2", View.Panel(db, T + 610).title)
	end)

	it("shows only the session line outside the instance with no open run", function()
		clear(T, 240, 5000)
		Run.Finish(db, T + 300)
		local p = View.Panel(db, T + 400)
		assert.is_nil(p.runID)
		assert.is_nil(p.empty)
		assert.is_string(p.perHour)
		assert.is_number(p.perHourValue)
		assert.is_nil(p.bar)
	end)

	describe("session labels name the dungeon", function()
		it("for a session in one dungeon", function()
			clear(T, 240, 5000)
			local label = View.SessionInfo(db, T + 400).list[1].label
			assert.is_truthy(label:find(", Maraudon, 1 run", 1, true))
		end)

		it("as a count when the session mixed dungeons", function()
			clear(T, 240, 5000)
			Run.Enter(db, T + 600, "Me", false, "zf")
			Run.BossKill(db, T + 660, 7267, "Chief Ukorz Sandscalp", { [7267] = true })
			Run.Leave(db, T + 700)
			local list = View.SessionInfo(db, T + 800).list
			assert.equal(2, #list)
			assert.is_truthy(list[1].label:find(", 2 dungeons, 2 runs", 1, true))
		end)

		it("for a session whose only run is still open", function()
			Run.Enter(db, T, "Me", false, "zf")
			local label = View.SessionInfo(db, T + 10).list[1].label
			assert.is_truthy(label:find(", Zul'Farrak, ", 1, true))
		end)
	end)

	it("lists sessions newest first, then all time", function()
		clear(T, 240, 5000)
		clear(T + 270 + Run.SESSION_GAP + 100, 200, 7000)
		local list = View.SessionInfo(db, T + 270 + Run.SESSION_GAP + 400).list
		assert.equal(3, #list)
		assert.is_true(list[1].id > list[2].id)
		assert.equal("all", list[3].id)
		assert.equal(list[1].id, View.DefaultSession(db, T + 270 + Run.SESSION_GAP + 400))
	end)

	it("names a mob outside Maraudon from the stored names before its id", function()
		db.npcNames = { [9583] = "Bloodaxe Veteran" }
		Run.Enter(db, T, "Me", false)
		Run.Corpses(db, T + 10, { { guid = "a", npc = 9583 }, { guid = "b", npc = 999998 } }, {})
		Run.Money(db, T + 10, 100, false)
		local v = View.Overview(db, T + 100, View.DefaultSession(db, T + 100), {})
		local names = {}
		for _, row in ipairs(v.sources) do
			if row.key == "mob" then
				for _, m in ipairs(row.expand) do names[m.name] = m.count end
			end
		end
		assert.equal("1", names["Bloodaxe Veteran"])
		assert.equal("1", names["Mob #999998"])
	end)

	it("lists the sources with a total that adds up", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 50, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Gathered(db, T + 60, "skin")
		Run.Loot(db, T + 60, { id = 7, name = "Thick Leather", quality = 1, count = 3, value = 50, kind = "skin" })
		Run.Corpses(db, T + 70, { { guid = "a", npc = 11783 }, { guid = "b", npc = 999999 } }, ns.Data.bosses)
		Run.Money(db, T + 70, 1000, false)
		local v = View.Overview(db, T + 100, View.DefaultSession(db, T + 100), {})
		local byKey = {}
		for _, row in ipairs(v.sources) do byKey[row.key] = row end
		assert.equal("Tinkerer Gizlock", byKey.boss.expand[1].name)
		assert.equal("1", byKey.boss.expand[1].kills)
		local names = {}
		for _, m in ipairs(byKey.mob.expand) do names[m.name] = m.count end
		assert.equal("1", names["Theradrim Shardling"])
		assert.equal("1", names["Mob #999999"])
		assert.equal("Thick Leather", byKey.skin.expand[1].name)
		assert.equal("3", byKey.skin.expand[1].n)
		assert.equal("per skin", byKey.skin.eachLabel)
		assert.is_nil(byKey.herb)
		assert.equal(ns.Gold(ns.Run.Market(db.open), { colour = true }), v.total.gold)
	end)

	it("splits vendor spending into repairs and purchases", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 3, name = "Rag", quality = 0, count = 2, value = 20 })
		Run.Leave(db, T + 5)
		Run.Repair(db, T + 10, 25000)
		Run.Money(db, T + 10, -25000, true)
		Run.Money(db, T + 11, -400, true)
		local v = View.Loot(db, T + 20, View.DefaultSession(db, T + 20))
		assert.equal(ns.Gold(25000, { colour = true }), v.cash.repairs)
		assert.equal(ns.Gold(400, { colour = true }), v.cash.purchases)
	end)

	it("says how each item was priced", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 1, name = "Ore", quality = 1, count = 1, value = 100, ah = 1000 })
		Run.Loot(db, T + 2, { id = 2, name = "Ring", quality = 3, count = 1, value = 5000, ah = 90000, bind = 1 })
		Run.Loot(db, T + 3, { id = 3, name = "Rag", quality = 0, count = 2, value = 20 })
		local v = View.Loot(db, T + 10, View.DefaultSession(db, T + 10))
		local by = {}
		for _, item in ipairs(v.items) do by[item.name] = item end
		assert.equal("auction", by.Ore.priced)
		assert.equal("vendor (soulbound)", by.Ring.priced)
		assert.equal("vendor", by.Rag.priced)
		assert.equal("Ring", v.items[1].name)
		assert.equal(3, v.items[1].q)
		local counts = {}
		for _, q in ipairs(v.quality) do counts[q.q] = q.count end
		assert.equal(2, counts[0])
	end)

	it("lists what older runs gathered, count only", function()
		Run.Enter(db, T, "Me", false)
		db.open.gather = { skin = { ["Thick Leather"] = 4 } }
		db.open.loot = nil
		local session = View.DefaultSession(db, T + 10)
		local v = View.Loot(db, T + 10, session)
		assert.equal("Thick Leather", v.items[1].name)
		assert.equal("4", v.items[1].n)
		assert.equal("-", v.items[1].total)
		assert.equal("-", v.items[1].each)
		local skin
		for _, row in ipairs(View.Overview(db, T + 10, session, { skin = true }).sources) do
			if row.key == "skin" then skin = row end
		end
		assert.equal("4", skin.expand[1].n)
		assert.equal("-", skin.expand[1].gold)
	end)

	it("lists the session's runs with a split per route boss", function()
		clear(T, 240, 5000)
		clear(T + 600, 200, 7000)
		local v = View.Runs(db, T + 900, View.DefaultSession(db, T + 900))
		assert.equal(3, #v.columns)
		assert.equal(2, v.count)
		assert.equal("0:50", v.rows[1].splits[1])
		assert.is_true(v.rows[2].best)
		assert.is_true(v.rows[2].open)
		assert.is_false(v.rows[1].open)
	end)

	it("formats a run's row only when it is read", function()
		clear(T, 240, 5000)
		clear(T + 600, 200, 7000)
		local v = View.Runs(db, T + 900, "all")
		assert.equal(2, v.count)
		assert.is_nil(rawget(v.rows, 1))
		assert.equal("#2", v.rows[2].number)
		assert.equal(v.rows[2], v.rows[2])
		assert.is_nil(rawget(v.rows, 1))
		assert.is_nil(v.rows[3])
		assert.is_nil(v.rows[0])
	end)

	it("caps the gold-per-run chart at the latest runs", function()
		for i = 1, View.CHART_MAX + 5 do
			clear(T + i * 600, 200, i == 3 and 900000 or 1000 + i)
		end
		local v = View.Runs(db, T + (View.CHART_MAX + 6) * 600, "all")
		assert.equal(View.CHART_MAX + 5, v.count)
		assert.equal(View.CHART_MAX, #v.chart.runs)
		assert.equal("#6", v.chart.runs[1].label)
		assert.equal("#" .. (View.CHART_MAX + 5), v.chart.runs[View.CHART_MAX].label)
		-- Run #3 is richest overall but not shown: the richest shown is the latest.
		assert.is_true(v.chart.runs[View.CHART_MAX].best)
		assert.equal(1, v.chart.runs[View.CHART_MAX].height)
	end)

	it("formats only the top loot rows asked for, counting them all", function()
		Run.Enter(db, T, "Me", false)
		for i = 1, 20 do
			Run.Loot(db, T + i, { id = i, name = "Gem" .. i, quality = 2, count = 1, value = 100 * i })
		end
		local session = View.DefaultSession(db, T + 30)
		local v = View.Loot(db, T + 30, session, 15)
		assert.equal(20, v.count)
		assert.equal(15, #v.items)
		assert.equal("Gem20", v.items[1].name)
		assert.equal("Gem6", v.items[15].name)
		assert.equal(ns.Gold(2000, { colour = true }), v.items[1].total)
		local all = View.Loot(db, T + 30, session)
		assert.equal(20, #all.items)
		assert.equal("Gem1", all.items[20].name)
	end)

	it("leads the overview with the sources, as the Stats rows have them", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 50, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Money(db, T + 70, 1000, false)
		local session = View.DefaultSession(db, T + 100)
		local v = View.Overview(db, T + 100, session)
		local s = ns.Stats.Compute(db, T + 100, session)
		local want = {}
		for _, row in ipairs(ns.Stats.Rows(s.buckets, s.market, nil)) do want[#want + 1] = row.key end
		local got = {}
		for _, row in ipairs(v.sources) do got[#got + 1] = row.key end
		assert.same(want, got)
		for _, key in ipairs(got) do assert.is_not.equal("skin", key) end
		assert.is_string(v.header.perHour)
		assert.equal("1 run", v.header.runs)
		assert.is_string(v.header.length)
		assert.is_nil(v.vsBest)
		assert.is_nil(v.chart)
		assert.is_nil(v.tiles)
		assert.equal(v.total.gold, v.header.gold)
	end)

	it("lists at most the top priced items on the overview, leaving out count-only ones", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 1, name = "Ore", quality = 1, count = 1, value = 100 })
		Run.Loot(db, T + 2, { id = 2, name = "Ring", quality = 3, count = 1, value = 5000 })
		db.open.gather = { skin = { ["Thick Leather"] = 4 } }
		local v = View.Overview(db, T + 10, View.DefaultSession(db, T + 10))
		assert.equal(2, #v.topItems)
		assert.equal("Ring", v.topItems[1].name)
		assert.equal(3, v.topItems[1].q)
		assert.equal("1", v.topItems[1].n)
		for i = 3, 6 do
			Run.Loot(db, T + 10 + i, { id = 10 + i, name = "Gem" .. i, quality = 2, count = 1, value = 200 * i })
		end
		v = View.Overview(db, T + 30, View.DefaultSession(db, T + 30))
		assert.equal(3, #v.topItems)
		assert.equal("Ring", v.topItems[1].name)
	end)

	it("builds the overview for all time", function()
		clear(T, 240, 5000)
		clear(T + 600, 200, 70000)
		local v = View.Overview(db, T + 900, "all")
		assert.is_nil(v.empty)
		assert.is_true(#v.sources > 0)
		assert.is_nil(v.header.delta)
	end)

	it("puts the kill times and the gold-per-run chart on Runs", function()
		clear(T, 240, 5000)
		clear(T + 600, 200, 70000)
		local v = View.Runs(db, T + 900, View.DefaultSession(db, T + 900))
		assert.is_table(v.killTimes.rows)
		assert.equal("Fastest clear", v.killTimes.bestLabel)
		assert.equal("This run", v.killTimes.thisLabel)
		assert.equal(2, #v.chart.runs)
		assert.is_true(v.chart.runs[2].best)
		assert.is_true(v.chart.runs[2].open)
		assert.equal(1, v.chart.runs[2].height)
	end)

	it("gives the split timeline each kill's time in seconds", function()
		clear(T, 240, 5000)
		clear(T + 600, 200, 7000)
		local rows = View.Runs(db, T + 900, View.DefaultSession(db, T + 900)).killTimes.rows
		assert.equal(3, #rows)
		assert.equal(50, rows[1].thisValue)
		assert.equal(50, rows[1].bestValue)
		assert.equal(200, rows[3].thisValue)
		assert.equal(240, rows[3].bestValue)
		assert.equal("-0:40", rows[3].delta)
	end)

	it("has no best times on the timeline before a first clear", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 50, GIZLOCK, "Tinkerer Gizlock", route)
		local rows = View.Runs(db, T + 60, View.DefaultSession(db, T + 60)).killTimes.rows
		assert.equal(50, rows[1].thisValue)
		assert.is_nil(rows[1].bestValue)
		assert.is_nil(rows[2].thisValue)
	end)

	it("shows records, with a placeholder until a session qualifies", function()
		clear(T, 240, 5000)
		local v = View.Records(db, T + 300)
		assert.is_nil(v.empty)
		assert.equal("-", v.rows[1].value)
		assert.equal("4:00", v.rows[2].value)
	end)

	it("shows the luckiest run on Records in place of lifetime", function()
		clear(T, 240, 5000)
		local rows = View.Records(db, T + 300).rows
		assert.equal("luckiest", rows[6].key)
		assert.equal("1 blue", rows[6].value)
		assert.equal("Me", rows[6].sub)
	end)

	describe("Career", function()
		it("is the empty state with no runs", function()
			assert.is_true(View.Career(db, T).empty)
		end)

		it("totals boss kills, time and loot, with the hunt still on", function()
			clear(T, 240, 5000)
			clear(T + 600, 300, 0)
			local v = View.Career(db, T + 1000)
			assert.is_nil(v.empty)
			assert.equal("Career", v.title)
			assert.equal("2 runs - 1 session - 1 character", v.sub)
			assert.equal("Boss kills", v.tiles[1].label)
			assert.equal("6", v.tiles[1].value)
			assert.equal("3 bosses", v.tiles[1].sub)
			assert.equal("16m", v.tiles[2].value)
			assert.equal("never died", v.tiles[4].sub)
			assert.equal(3, #v.bosses)
			assert.equal("Tinkerer Gizlock", v.bosses[1].name)
			assert.equal("2", v.bosses[3].value)
			assert.equal("8 to 10", v.bosses[3].sub)
			assert.equal(0.2, v.bosses[3].share)
			assert.equal("2 extra mob corpses looted", v.extras[1])
			local total = 0
			for _, seg in ipairs(v.time.segments) do
				total = total + seg.share
			end
			assert.near(1, total, 1e-9)
			assert.equal("9m", v.time.segments[1].value)
			assert.equal("Epic", v.quality[#v.quality].label)
			assert.equal("0", v.quality[#v.quality].n)
			assert.equal("Blade of Eternal Darkness", v.hunt.name)
			assert.is_nil(v.hunt.found)
			assert.equal("Not yet. 2 Theradras kills and counting.", v.hunt.sub)
			assert.equal("10 runs", v.milestones[1].label)
			assert.equal("1 hour", v.milestones[2].label)
			assert.equal("100g", v.milestones[3].label)
			assert.equal("25 blues", v.milestones[4].label)
		end)

		-- A Zul'Farrak run: Ukorz, then Gahz'rilla (earlier on the route), then a
		-- boss the data does not list.
		local UKORZ, GAHZ = 7267, 7273
		local function zf(startAt, key)
			local r = { [UKORZ] = true, [GAHZ] = true }
			Run.Enter(db, startAt, "Me", false, key or "zf")
			Run.BossKill(db, startAt + 60, UKORZ, "Chief Ukorz Sandscalp", r)
			Run.BossKill(db, startAt + 70, GAHZ, "Gahz'rilla", r)
			Run.BossKill(db, startAt + 80, "e9999", "Mystery", r)
			Run.Leave(db, startAt + 90)
		end

		local function names(v)
			local list = {}
			for i, b in ipairs(v.bosses) do
				list[i] = b.name
			end
			return table.concat(list, ", ")
		end

		it("opens on the five most killed, most first, then the earlier first kill", function()
			clear(T, 240, 0)
			clear(T + 600, 240, 0)
			zf(T + 1200)
			local v = View.Career(db, T + 2000)
			assert.equal("top", v.pick)
			assert.equal("Tinkerer Gizlock, Rotgrip, Princess Theradras, Chief Ukorz Sandscalp, Gahz'rilla", names(v))
			assert.equal(1, v.bosses[1].rank)
			assert.equal("Maraudon", v.bosses[1].place)
			assert.equal("Zul'Farrak", v.bosses[4].place)
			assert.equal("2", v.bosses[1].value)
			-- The tile still counts every boss.
			assert.equal("6 bosses", v.tiles[1].sub)
		end)

		it("offers Top 5 and a chip for each dungeon with a kill", function()
			clear(T, 240, 0)
			zf(T + 600)
			local v = View.Career(db, T + 2000)
			assert.equal(3, #v.chips)
			assert.same({ key = "top", label = "Top 5", on = true }, v.chips[1])
			assert.same({ key = "zf", label = "Zul'Farrak" }, v.chips[2])
			assert.same({ key = "maraudon", label = "Maraudon" }, v.chips[3])
		end)

		it("shows one dungeon's bosses in route order, unknown ones last", function()
			clear(T, 240, 0)
			zf(T + 600)
			local v = View.Career(db, T + 2000, "zf")
			assert.equal("zf", v.pick)
			assert.is_true(v.chips[2].on)
			assert.is_nil(v.chips[1].on)
			assert.equal("Gahz'rilla, Chief Ukorz Sandscalp, Mystery", names(v))
			assert.is_nil(v.bosses[1].place)
			assert.equal("9 to 10", v.bosses[1].sub)
		end)

		it("falls back to Top 5 for a dungeon with no kills", function()
			clear(T, 240, 0)
			local v = View.Career(db, T + 2000, "brs")
			assert.equal("top", v.pick)
			assert.equal(3, #v.bosses)
			assert.is_true(v.chips[1].on)
		end)

		it("gives a dungeon outside the list its own chip", function()
			clear(T, 240, 0)
			zf(T + 600, "sm")
			local v = View.Career(db, T + 2000, "sm")
			assert.equal("sm", v.chips[#v.chips].key)
			assert.equal("Scarlet Monastery", v.chips[#v.chips].label)
			assert.equal(3, #v.bosses)
		end)

		it("celebrates the Blade once it drops", function()
			clear(T, 240, 0, { id = 17780, name = "Blade of Eternal Darkness", quality = 4, count = 1, value = 50000 })
			local v = View.Career(db, T + 300)
			assert.is_true(v.hunt.found)
			assert.truthy(v.hunt.sub:find("on run 1, after 1 Theradras kill", 1, true))
			assert.equal("1", v.quality[#v.quality].n)
		end)
	end)

	it("keeps the share line to one chat message", function()
		clear(T, 240, 5000)
		local line = View.ShareLine(db, T + 300, View.DefaultSession(db, T + 300))
		assert.is_true(#line <= 255)
		assert.is_nil(line:find("|c", 1, true))
		assert.truthy(line:find("best clear 4:00", 1, true))
	end)

	describe("Graph", function()
		local D = os.date

		-- `n` runs of 240s a day apart... one hour apart within a session.
		local function runs(n, start, step, coin)
			for i = 0, n - 1 do
				clear(start + i * step, 240, coin or 10000)
			end
		end

		-- `n` sessions `step` apart, two runs each.
		local function sessions(n, step)
			for i = 0, n - 1 do
				clear(T + i * step, 240, 10000)
				clear(T + i * step + 600, 240, 10000)
			end
		end

		it("titles the graph by its unit", function()
			runs(3, T, 600)
			assert.equal("GOLD PER RUN", View.Graph(db, T + 5000, "all").title)
			db = { runs = {} }
			runs(25, T, 1900)
			assert.equal("GOLD PER RUN, HOURLY", View.Graph(db, T + 50000, View.DefaultSession(db)).title)
			db = { runs = {} }
			sessions(12, 3 * 3600)
			local g = View.Graph(db, T + 90 * 3600, "all")
			assert.equal("GOLD PER RUN, BY SESSION", g.title)
		end)

		it("titles the day, week and month rungs", function()
			local DAY = 86400
			for i = 0, 24 do clear(T + i * DAY / 2, 240, 10000) end
			assert.equal("GOLD PER RUN, DAILY", View.Graph(db, T + 60 * DAY, "all").title)
			db = { runs = {} }
			for i = 0, 40 do clear(T + i * DAY * 2, 240, 10000) end
			assert.equal("GOLD PER RUN, WEEKLY", View.Graph(db, T + 100 * DAY, "all").title)
			db = { runs = {} }
			for i = 0, 40 do clear(T + i * DAY * 8, 240, 10000) end
			assert.equal("GOLD PER RUN, MONTHLY", View.Graph(db, T + 400 * DAY, "all").title)
		end)

		it("labels points by unit", function()
			runs(3, T, 600)
			local g = View.Graph(db, T + 5000, "all")
			assert.equal("#3", g.points[3].label)
			assert.equal("#3", g.points[3].axis)
			db = { runs = {} }
			runs(25, T, 1900)
			g = View.Graph(db, T + 50000, View.DefaultSession(db))
			assert.equal("hour", g.unit)
			local want = D("%I%p", g.points[1].at):lower():gsub("^0", "")
			assert.equal(want, g.points[1].label)
			db = { runs = {} }
			sessions(12, 3 * 3600)
			g = View.Graph(db, T + 90 * 3600, "all")
			assert.equal("session", g.unit)
			assert.equal(D("%b %d", g.points[1].at), g.points[1].label)
			db = { runs = {} }
			for i = 0, 24 do clear(T + i * 86400 / 2, 240, 10000) end
			g = View.Graph(db, T + 60 * 86400, "all")
			assert.equal("day", g.unit)
			assert.equal(D("%b %d", g.points[2].at), g.points[2].label)
			db = { runs = {} }
			for i = 0, 40 do clear(T + i * 86400 * 2, 240, 10000) end
			g = View.Graph(db, T + 100 * 86400, "all")
			assert.equal("Week of " .. D("%b %d", ns.Graph.Monday(g.points[1].at)), g.points[1].label)
			-- The axis under a week is short; "Week of" stays for the tooltip.
			assert.equal(D("%b %d", ns.Graph.Monday(g.points[1].at)), g.points[1].axis)
			assert.equal(g.points[1].label, g.Tip(g, g.points[1]).title)
			db = { runs = {} }
			for i = 0, 40 do clear(T + i * 86400 * 8, 240, 10000) end
			g = View.Graph(db, T + 400 * 86400, "all")
			assert.equal(D("%b", g.points[1].at), g.points[1].label)
		end)

		it("tells a run tooltip", function()
			clear(T, 240, 10000)
			clear(T + 1000, 240, 10000)
			clear(T + 2000, 240, 40000)
			clear(T + 3000, 240, 10000)
			local g = View.Graph(db, T + 4000, "all")
			assert.is_nil(g.points[3].tip) -- built on hover only
			local tip = g.Tip(g, g.points[3])
			assert.equal("Run #3", tip.title)
			assert.equal("Gold", tip.pairs[1][1])
			assert.equal(g.points[3].money, tip.pairs[1][2])
			assert.same({ "Run time", "4:00" }, { tip.pairs[2][1], tip.pairs[2][2] })
			local avg = g.avg
			local want = ns.Pct(g.points[3].value / avg - 1)
			assert.same({ "vs your average", want, true }, tip.pairs[3])
			assert.is_true(g.points[3].above)
			assert.is_false(g.points[1].above)
			assert.same({ "Blue Sword", 3, 1 }, { tip.drops[1].name, tip.drops[1].q, tip.drops[1].n })
		end)

		it("marks an open run and has no vs pair without an average", function()
			Run.Enter(db, T, "Me", false)
			local g = View.Graph(db, T + 60, "all")
			local p = g.points[1]
			p.tip = g.Tip(g, p)
			assert.equal("Run #1 (open)", p.tip.title)
			assert.equal("-", p.tip.pairs[2][2])
			assert.equal(2, #p.tip.pairs)
			assert.is_nil(g.avgText)
			assert.is_nil(p.above)
		end)

		it("tells a group tooltip", function()
			sessions(12, 3 * 3600)
			local g = View.Graph(db, T + 90 * 3600, "all")
			local p = g.points[2]
			p.tip = View.GraphTip(g, p)
			assert.equal(p.label, p.tip.title)
			assert.equal("Gold per run", p.tip.pairs[1][1])
			assert.same({ "Runs", "2" }, { p.tip.pairs[2][1], p.tip.pairs[2][2] })
			assert.equal("vs your average", p.tip.pairs[3][1])
			assert.equal("Blue Sword", p.tip.drops[1].name)
		end)

		it("follows the default session for the panel and knows when it can switch", function()
			runs(12, T, 600)
			local g = View.Graph(db, T + 9000, nil, true, false)
			assert.is_false(g.switchable)
			assert.equal(12, #g.points)
			db = { runs = {} }
			runs(13, T, 600)
			g = View.Graph(db, T + 9000, nil, true, false)
			assert.is_true(g.switchable)
			assert.equal(12, #g.points)
			assert.equal(13, #View.Graph(db, T + 9000, nil, true, true).points)
		end)

		it("tells the panel about the live run", function()
			clear(T, 240, 10000)
			Run.Finish(db, T + 300)
			assert.is_nil(View.Graph(db, T + 400, nil, true).live)
			Run.Enter(db, T + 600, "Me", false)
			local live = View.Graph(db, T + 610, nil, true).live
			assert.is_false(live.started)
			assert.equal(0, live.value)
			assert.equal(db.open.id, live.runID)
			Run.Loot(db, T + 620, { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 10000 })
			live = View.Graph(db, T + 630, nil, true).live
			assert.is_true(live.started)
			assert.equal(Run.Market(db.open), live.value)
			-- The window's graph has no live layer.
			assert.is_nil(View.Graph(db, T + 630, "all").live)
		end)

		it("stars the session's richest run on the panel from its second run on", function()
			clear(T, 240, 10000)
			Run.Finish(db, T + 300)
			local g = View.Graph(db, T + 400, nil, true)
			assert.is_nil(g.points[1].best)
			db = { runs = {} }
			clear(T, 240, 10000)
			clear(T + 600, 240, 30000)
			clear(T + 1200, 240, 20000)
			Run.Finish(db, T + 1500)
			g = View.Graph(db, T + 1600, nil, true)
			assert.equal(3, #g.points)
			assert.is_nil(g.points[1].best)
			assert.is_true(g.points[2].best)
			assert.is_nil(g.points[3].best)
		end)

		it("stars the open run only once it has landed", function()
			clear(T, 240, 10000)
			clear(T + 600, 240, 30000)
			assert.is_not_nil(db.open)
			local g = View.Graph(db, T + 1000, nil, true)
			-- One closed run and an open one not landed yet: no second run to beat.
			assert.is_nil(g.points[1].best)
			assert.is_nil(g.points[2].best)
			db.open.landed = 2
			g = View.Graph(db, T + 1000, nil, true)
			assert.is_nil(g.points[1].best)
			assert.is_true(g.points[2].best)
		end)

		it("is empty with no runs", function()
			assert.is_true(View.Graph(db, T, "all").empty)
			assert.is_true(View.Graph(db, T, nil, true).empty)
		end)
	end)

	describe("lockout and pace", function()
		local L = os.time({ year = 2026, month = 1, day = 5, hour = 20 })
		local TONIGHT = { 0, 907, 1728, 2554, 3330 }

		local function quick(startAt, char)
			Run.Enter(db, startAt, char or "Me", false)
			Run.Money(db, startAt + 60, 1000, false)
			Run.Leave(db, startAt + 90)
			Run.Finish(db)
		end

		local function tonight()
			for _, offset in ipairs(TONIGHT) do
				quick(L + offset)
			end
		end

		it("panel lockout shows the cap, the draining pip and the next time", function()
			tonight()
			local p = View.Panel(db, L + 3400)
			assert.equal(5, p.lockout.used)
			assert.is_true(p.lockout.capped)
			assert.equal(5, #p.lockout.pips)
			assert.equal("drain", p.lockout.pips[1].state)
			assert.is_near(290 / 3600, p.lockout.pips[1].fill, 1e-9) -- out at L + 90, frees an hour later
			for i = 2, 5 do
				assert.equal("used", p.lockout.pips[i].state)
			end
			assert.equal("Instances this hour: 5 of 5", p.lockout.tip.title)
			assert.equal(5, #p.lockout.tip.lines)
			local first, second = p.lockout.tip.lines[1], p.lockout.tip.lines[2]
			assert.equal("Maraudon  " .. os.date("%H:%M", L) .. "-" .. os.date("%H:%M", L + 90), first.left)
			assert.equal("frees in 4:50", first.wait)
			assert.equal(os.date("%H:%M", L + 3690), first.clock)
			assert.is_true(first.next)
			assert.equal("in 20 min", second.wait) -- 1197 s, rounded up
			assert.equal(os.date("%H:%M", L + 4597), second.clock)
			assert.is_nil(second.next)
			assert.equal("Full \194\183 next run in 4:50 (at " .. os.date("%H:%M", L + 3690) .. ")",
				p.lockout.tip.summary)
			assert.equal("full", p.lockout.tip.tone)
			assert.is_nil(p.lockout.tip.foot)
			assert.is_true(p.countdown)
		end)

		it("panel lockout says how many are free and when the next frees", function()
			quick(L)
			local tip = View.Panel(db, L + 200).lockout.tip
			assert.equal("4 free now \194\183 another frees in 59 min", tip.summary)
			assert.equal("free", tip.tone)
		end)

		it("lockout is rebuilt on its own for the live tooltip", function()
			quick(L)
			local lockout = View.Lockout(db, L + 3000, "Me")
			assert.equal("frees in 12 min", lockout.tip.lines[1].wait)
			assert.equal("Me", lockout.char)
		end)

		it("lockout row of the instance the player is in runs to now", function()
			Run.Enter(db, L, "Me", false)
			local line = View.Lockout(db, L + 300, "Me").tip.lines[1]
			assert.equal("Maraudon  " .. os.date("%H:%M", L) .. "-now", line.left)
			assert.equal("frees in 1h 00m", line.wait)
		end)

		it("waits read as hours, minutes, then minutes and seconds", function()
			assert.equal("1h 00m", View.Wait(3600))
			assert.equal("19 min", View.Wait(1107))
			assert.equal("10 min", View.Wait(600))
			assert.equal("9:59", View.Wait(599))
			assert.equal("3:20", View.Wait(200))
			assert.equal("0:01", View.Wait(0.2))
			assert.equal("now", View.Wait(0))
		end)

		it("panel lockout has free pips and no countdown below the cap", function()
			quick(L)
			local p = View.Panel(db, L + 200)
			assert.equal(1, p.lockout.used)
			assert.equal("drain", p.lockout.pips[1].state)
			assert.equal("free", p.lockout.pips[2].state)
			assert.is_nil(p.lockout.tip.foot)
			assert.is_nil(p.countdown)
		end)

		it("panel countdown waits for the open run to be cleared", function()
			for i = 1, 4 do
				quick(L + TONIGHT[i])
			end
			Run.Enter(db, L + TONIGHT[5], "Me", false)
			local p = View.Panel(db, L + 3400)
			assert.is_true(p.lockout.capped)
			assert.is_nil(p.countdown)
			Run.BossKill(db, L + 3350, GIZLOCK, "Tinkerer Gizlock", route)
			Run.BossKill(db, L + 3360, ROTGRIP, "Rotgrip", route)
			Run.BossKill(db, L + 3380, PRINCESS, "Princess Theradras", route)
			assert.is_true(View.Panel(db, L + 3400).countdown)
		end)

		it("panel rhythm is the open run's place in the 12 minutes", function()
			for i = 1, 4 do
				quick(L + TONIGHT[i])
			end
			Run.Enter(db, L + TONIGHT[5], "Me", false)
			local p = View.Panel(db, L + TONIGHT[5] + 360)
			assert.equal(0.5, p.rhythm)
			assert.equal("This run 6:00 of 12:00", p.lockout.tip.foot)
		end)

		it("panel speaks for the logged-in character outside a run", function()
			tonight()
			quick(L + 3400, "Alt")
			local p = View.Panel(db, L + 3500, "Me")
			assert.equal(5, p.lockout.used)
			assert.is_true(p.lockout.capped)
			assert.equal(1, View.Panel(db, L + 3500).lockout.used) -- latest run's: Alt
		end)

		it("panel speaks for the open run's character over the one asked for", function()
			tonight()
			Run.Enter(db, L + 3400, "Alt", false)
			assert.equal(1, View.Panel(db, L + 3500, "Me").lockout.used)
		end)

		it("panel has no rhythm outside a run", function()
			tonight()
			assert.is_nil(View.Panel(db, L + 4000).rhythm)
		end)

		it("overview pace gives runs an hour and the average cycle", function()
			tonight()
			local v = View.Overview(db, L + 4000, db.session.id, {})
			local pace = ns.Lockout.Pace(db, db.session.id, L + 4000)
			assert.equal(string.format("%.1f", pace.perHour), v.pace.perHour)
			assert.equal("13:52", v.pace.avgCycle)
			assert.is_nil(v.pace.capped)
			assert.is_nil(v.pace.waited)
		end)

		it("overview pace is absent under two runs", function()
			quick(L)
			assert.is_nil(View.Overview(db, L + 200, "all", {}).pace)
		end)

		it("runs show each cycle and the wait", function()
			tonight()
			ns.Lockout.Block(db, L + 3500, "Me")
			quick(L + 3800)
			local v = View.Runs(db, L + 4000, db.session.id)
			local pace = ns.Lockout.Pace(db, db.session.id, L + 4000)
			for i = 1, 5 do
				assert.equal(ns.Duration(pace.cycles[v.rows[i].id]), v.rows[i].cycle)
			end
			assert.equal("-", v.rows[6].cycle)
			assert.is_nil(v.rows[5].waited)
			assert.equal(pace.cycles[v.rows[1].id], v.rows[1].cycleValue)
			assert.is_truthy(v.rows[1].timeValue)
			assert.is_nil(v.rows[6].cycleValue)
			assert.equal("waited 5:00", v.rows[6].waited)
		end)

		it("session label carries the rate, and capped only with a block", function()
			tonight()
			local pace = ns.Lockout.Pace(db, db.session.id, L + 4000)
			local rate = ", " .. string.format("%.1f", pace.perHour) .. "/hr"
			local label = View.SessionInfo(db, L + 4000).list[1].label
			assert.is_truthy(label:find("5 runs" .. rate, 1, true))
			assert.is_nil(label:find("capped", 1, true))
			ns.Lockout.Block(db, L + 3500, "Me")
			label = View.SessionInfo(db, L + 4000).list[1].label
			assert.is_truthy(label:find("5 runs" .. rate .. ", capped", 1, true))
		end)

		it("session label has no rate for one run", function()
			quick(L)
			assert.is_nil(View.SessionInfo(db, L + 200).list[1].label:find("/hr", 1, true))
		end)

		it("records best session ends with runs an hour", function()
			for i = 0, 3 do
				clear(L + i * 700, 240, 5000)
			end
			local r = View.Records(db, L + 4000)
			assert.is_truthy(r.rows[1].sub:find(" runs/hr$"))
		end)

		it("records best session leaves the rate off when there is none", function()
			for i = 0, 3 do
				clear(L + i * 700, 240, 5000)
			end
			local real = ns.Lockout.Pace
			ns.Lockout.Pace = function(...)
				local p = real(...)
				p.perHour = nil
				return p
			end
			local r = View.Records(db, L + 4000)
			ns.Lockout.Pace = real
			assert.is_nil(r.rows[1].sub:find("runs/hr", 1, true))
			assert.is_nil(r.rows[1].sub:find("0.0", 1, true))
		end)
	end)
end)
