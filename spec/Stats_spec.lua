describe("Stats", function()
	local ns, Run, Stats, db
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201
	local route = { [GIZLOCK] = true, [ROTGRIP] = true, [PRINCESS] = true }
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Run, Stats = ns.Run, ns.Stats
		db = { runs = {} }
	end)

	-- One full run: `clearAt` seconds to the last boss, out 30 seconds later.
	local function clear(startAt, clearAt, coin)
		Run.Enter(db, startAt, "Me", false)
		Run.BossStart(db, startAt + 20, GIZLOCK)
		Run.BossKill(db, startAt + 50, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, startAt + 100, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, startAt + clearAt, PRINCESS, "Princess Theradras", route)
		Run.Money(db, startAt + clearAt, coin, false)
		Run.Loot(db, startAt + clearAt, { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 10000 })
		Run.Corpses(db, startAt + clearAt, { { guid = "g" .. startAt, npc = 13323 } }, ns.Data.bosses)
		Run.Leave(db, startAt + clearAt + 30)
	end

	it("is empty with no runs", function()
		local s = Stats.Compute(db, T)
		assert.equal(0, s.runs)
		assert.is_nil(s.perHour)
		assert.is_nil(s.bestClear)
	end)

	it("shares and each are of the best-of figure", function()
		clear(T, 240, 5000)
		local s = Stats.Compute(db, T + 300)
		local byKey = {}
		for _, row in ipairs(Stats.Rows(s.buckets, s.market, {})) do byKey[row.key] = row end
		assert.equal(5000 / s.market, byKey.coin.share)
		assert.equal(s.buckets.boss.market / s.buckets.boss.count, byKey.boss.each)
	end)

	it("best split ignores the run being compared", function()
		clear(T, 240, 0)
		Run.Enter(db, T + 600, "Me", false)
		Run.BossKill(db, T + 640, GIZLOCK, "Tinkerer Gizlock", route)
		assert.equal(50, Stats.BestAt(db, GIZLOCK, db.open.id))
		assert.equal(40, Stats.BestAt(db, GIZLOCK))
	end)

	it("can skip the loot list and keep every gold figure", function()
		clear(T, 240, 5000)
		Run.Loot(db, T + 250, { id = 5, name = "Ore", quality = 1, count = 2, value = 100, ah = 1000, kind = "mine" })
		local full, lean = Stats.Compute(db, T + 300), Stats.Compute(db, T + 300, nil, { noLoot = true })
		assert.is_not_nil(next(full.loot))
		assert.is_nil(next(lean.loot))
		assert.equal(full.gold, lean.gold)
		assert.equal(full.market, lean.market)
		assert.equal(full.marketPerHour, lean.marketPerHour)
	end)

	it("records only count sessions of 30 minutes and 3 runs", function()
		clear(T, 240, 900000)
		local r = Stats.Records(db, T + 400)
		assert.is_nil(r.bestSession)
		assert.equal(1, r.lifetime.runs)
		assert.equal(1, r.richestRun.runID)
	end)

	it("picks a session that meets both record thresholds", function()
		clear(T, 240, 1000)
		clear(T + 900, 240, 1000)
		clear(T + 1800, 240, 1000)
		local r = Stats.Records(db, T + 2100)
		local elapsed = 2100 -- the live session runs on to `now`
		assert.is_not_nil(r.bestSession)
		assert.equal(3, r.lifetime.runs)
		assert.equal(3 * 11000 / elapsed * 3600, r.bestSession.perHour)
		assert.equal("Me", r.bestSession.char)
		assert.equal(20, r.bestDrop.id)
		assert.equal(3, r.bestDrop.times)
		assert.equal(240, r.fastestClear.time)
	end)

	it("totals loot, falling back to notable items for old runs", function()
		clear(T, 240, 0)
		db.open.loot = nil -- the one run is still open: Leave does not close it
		local s = Stats.Compute(db, T + 300)
		assert.equal(1, s.loot[20].n)
		assert.equal(10000, s.loot[20].w)
	end)

	it("sums loot over runs and groups it by profession", function()
		clear(T, 240, 0)
		clear(T + 600, 200, 0)
		db.runs[1].loot[20].k = "skin"
		local s = Stats.Compute(db, T + 900)
		assert.equal(2, s.loot[20].n)
		assert.equal(2 * s.loot[20].w, s.loot[20].wt)
		assert.is_true(s.lootByKind.skin[20])
		assert.is_nil(s.lootByKind.herb[20])
	end)

	it("counts what older runs gathered, without a value, merged by name", function()
		Run.Enter(db, T, "Me", false)
		db.open.gather = { skin = { ["Thick Leather"] = 4 } }
		Run.Money(db, T + 50, 100, false) -- an empty run is not kept
		Run.Finish(db, T + 100)
		Run.Enter(db, T + 600, "Me", false)
		Run.Loot(db, T + 610, { id = 4304, name = "Thick Leather", quality = 1, count = 3, value = 150, kind = "skin" })
		local new = db.open.loot[4304].wt
		db.runs[1].loot = nil -- saved before loot was kept
		local s = Stats.Compute(db, T + 700)
		local found
		for key, entry in pairs(s.loot) do
			if entry.name == "Thick Leather" then
				assert.is_nil(found, "one entry per name")
				found = key
			end
		end
		assert.equal(4304, found)
		assert.equal(7, s.loot[4304].n)
		assert.equal(new, s.loot[4304].wt)
		assert.is_true(s.lootByKind.skin[4304])
	end)

	it("keeps priced items of the same name apart by id", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 1, name = "Twin", quality = 2, count = 1, value = 100 })
		Run.Loot(db, T + 2, { id = 2, name = "Twin", quality = 3, count = 2, value = 900 })
		local s = Stats.Compute(db, T + 10)
		assert.equal(1, s.loot[1].n)
		assert.equal(100, s.loot[1].v)
		assert.equal(2, s.loot[1].q)
		assert.equal(2, s.loot[2].n)
		assert.equal(900, s.loot[2].w)
	end)

	it("has no best drop when the only loot is older runs' gathering", function()
		Run.Enter(db, T, "Me", false)
		Run.Money(db, T + 5, 100, false)
		db.open.gather = { herb = { Peacebloom = 5 } }
		db.open.loot = nil
		assert.is_nil(Stats.Records(db, T + 10).bestDrop)
	end)

	it("counts a drop's runs under its merged entry", function()
		Run.Enter(db, T, "Me", false)
		db.open.gather = { skin = { ["Thick Leather"] = 4 } }
		Run.Money(db, T + 50, 100, false)
		Run.Finish(db, T + 100)
		db.runs[1].loot = nil
		Run.Enter(db, T + 600, "Me", false)
		Run.Loot(db, T + 610, { id = 4304, name = "Thick Leather", quality = 1, count = 3, value = 150, ah = 9000 })
		local r = Stats.Records(db, T + 700)
		assert.equal(4304, r.bestDrop.id)
		assert.equal(2, r.bestDrop.times)
	end)

	it("is empty, not nil, with no runs", function()
		local r = Stats.Records(db, T)
		assert.equal(0, r.lifetime.runs)
		assert.is_nil(r.fastestClear)
	end)

	it("totals runs, the open one included", function()
		clear(T, 240, 5000)
		clear(T + 600, 200, 7000)
		local s = Stats.Compute(db, T + 830)
		assert.equal(2, s.runs)
		assert.equal(2, s.clears)
		assert.equal(32000, s.gold)
		assert.equal(12000, s.coin)
		assert.equal(20000, s.itemValue)
		assert.equal(200, s.bestClear)
		assert.equal(2, s.bestClearRun)
		assert.equal(220, s.avgClear)
		assert.equal(200, s.lastClear)
		assert.equal(600, s.avgCycle)
		assert.equal(2, s.trashTotal)
		assert.equal(2, s.items[20].count)
	end)

	it("works out gold per hour over the whole session, vendor trips included", function()
		clear(T, 240, 5000)
		clear(T + 600, 200, 7000)
		-- 900 seconds after the first entry, still inside the session.
		local s = Stats.Compute(db, T + 900)
		assert.equal(900, s.elapsed)
		assert.equal(32000 / 900 * 3600, s.perHour)
		assert.equal(270 + 230, s.inside)
		assert.equal(32000 / 500 * 3600, s.insidePerHour)
	end)

	it("stops the clock at the last run once the session has gone quiet", function()
		clear(T, 240, 5000)
		local s = Stats.Compute(db, T + 270 + Run.SESSION_GAP + 100)
		assert.equal(270, s.elapsed)
	end)

	it("keeps per-boss splits and fight times", function()
		clear(T, 240, 0)
		clear(T + 600, 200, 0)
		local s = Stats.Compute(db, T + 900)
		local princess = s.bosses[PRINCESS]
		assert.equal(2, princess.kills)
		assert.equal(200, princess.bestAt)
		assert.equal(440, princess.sumAt)
		assert.equal(0, princess.fights)
		local gizlock = s.bosses[GIZLOCK]
		assert.equal(2, gizlock.fights)
		assert.equal(30, gizlock.bestFight)
	end)

	it("can be limited to one session", function()
		clear(T, 240, 5000)
		clear(T + 270 + Run.SESSION_GAP + 100, 200, 7000)
		local now = T + 270 + Run.SESSION_GAP + 400
		assert.equal(2, Stats.Compute(db, now).runs)
		local s = Stats.Compute(db, now, db.session.id)
		assert.equal(1, s.runs)
		assert.equal(17000, s.gold)
	end)

	it("keeps the time after the last run when a session is ended", function()
		clear(T, 240, 5000)
		-- Out at T+270, eight more minutes on the bank alt, then the session is ended.
		assert.equal(1, Run.EndSession(db, T + 750))
		assert.is_nil(db.open)
		assert.is_nil(db.session)
		local s = Stats.Compute(db, T + 99999)
		assert.equal(750, s.elapsed)
		assert.equal(15000 / 750 * 3600, s.perHour)
	end)

	it("does not count a day idle when a quiet session is ended the next day", function()
		-- A real save: eight runs, then the flag pressed 23 hours later, just before
		-- the next session. The idle day made all time look slow and every session +200%.
		clear(T, 240, 5000)
		Run.EndSession(db, T + 270 + 23 * 3600)
		assert.equal(270, db.sessions[1].endAt - T)
		assert.equal(270, Stats.Compute(db, T + 99999).elapsed)
	end)

	it("caps an ended session's extra time at the session gap for older saves", function()
		clear(T, 240, 5000)
		Run.EndSession(db, T + 300)
		db.sessions[1].endAt = T + 270 + 23 * 3600 -- as saved by an earlier build
		assert.equal(270, Stats.Compute(db, T + 99999).elapsed)
	end)

	it("starts a new session with the next run after one was ended", function()
		clear(T, 240, 5000)
		Run.EndSession(db, T + 300)
		clear(T + 400, 200, 7000)
		assert.equal(2, db.open.session)
		local sessions = Stats.Sessions(db, T + 700)
		assert.equal(2, #sessions)
		assert.equal(2, sessions[1].id)
		assert.is_true(sessions[1].live)
		assert.equal(1, sessions[2].id)
		assert.is_false(sessions[2].live)
		assert.equal(1, sessions[2].stats.runs)
		assert.equal(300, sessions[2].stats.elapsed)
	end)

	it("times a run to its last route boss, not to when the player left", function()
		clear(T, 240, 5000)
		assert.equal(240, Run.Time(db.open, T + 900))
		assert.equal(270, Run.Duration(db.open, T + 900))
		local s = Stats.Compute(db, T + 900)
		assert.equal(240, s.killTime)
		assert.equal(240, s.avgTime)
		assert.equal(15000 / 240 * 3600, s.killPerHour)
	end)

	it("times a run that never cleared to when the player left", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 50, GIZLOCK, "Tinkerer Gizlock", route)
		assert.equal(80, Run.Time(db.open, T + 80))
		Run.Leave(db, T + 100)
		assert.equal(100, Run.Time(db.open, T + 900))
	end)

	describe("buckets", function()
		local function sourced()
			Run.Enter(db, T, "Me", false)
			Run.BossKill(db, T + 50, GIZLOCK, "Tinkerer Gizlock", route)
			Run.Loot(db, T + 51, { id = 1, name = "Blue", quality = 3, count = 1, value = 20000, source = "boss" })
			Run.Loot(db, T + 52, { id = 2, name = "Green", quality = 2, count = 1, value = 3000, ah = 50000,
				source = "mob" })
			Run.Loot(db, T + 53, { id = 3, name = "Leather", quality = 1, count = 2, value = 500,
				kind = "skin", source = "boss" })
			Run.Gathered(db, T + 53, "skin")
			Run.Loot(db, T + 54, { id = 4, name = "Chest Thing", quality = 1, count = 1, value = 1000 })
			Run.Corpses(db, T + 55, { { guid = "a", npc = 1 }, { guid = "b", npc = 1 } }, ns.Data.bosses)
			Run.Money(db, T + 56, 5000, false, { boss = 4000, mob = 1000, other = 0 })
		end

		it("splits a run into bosses, mobs, professions and raw gold", function()
			sourced()
			local b = Stats.RunBuckets(db.open)
			assert.same({ vendor = 20000, market = 20000, count = 1 }, b.boss)
			assert.same({ vendor = 3000, market = 47500, count = 2 }, b.mob)
			assert.same({ vendor = 1000, market = 1000, count = 1 }, b.skin)
			assert.same({ vendor = 5000, market = 5000, count = 0 }, b.coin)
			assert.same({ vendor = 1000, market = 1000, count = 0 }, b.other)
			assert.same({ vendor = 0, market = 0, count = 0 }, b.herb)
		end)

		it("adds up to the run's gold at both prices", function()
			sourced()
			local vendor, market = 0, 0
			for _, bucket in pairs(Stats.RunBuckets(db.open)) do
				vendor, market = vendor + bucket.vendor, market + bucket.market
			end
			assert.equal(Run.Gold(db.open), vendor)
			assert.equal(Run.Market(db.open), market)
		end)

		it("lists only the professions in use", function()
			sourced()
			local keys = {}
			for _, row in ipairs(Stats.Rows(Stats.RunBuckets(db.open), Run.Gold(db.open), nil)) do
				keys[#keys + 1] = row.key
			end
			assert.same({ "boss", "mob", "skin", "coin", "other" }, keys)
		end)

		it("shows a mine row only when it is used or known", function()
			Run.Enter(db, T, "Me", false)
			local function keys(known)
				local out = {}
				for _, row in ipairs(Stats.Rows(Stats.RunBuckets(db.open), 0, known)) do
					out[#out + 1] = row.key
				end
				return out
			end
			assert.same({ "boss", "mob", "coin" }, keys(nil))
			assert.same({ "boss", "mob", "mine", "coin" }, keys({ mine = true }))
			Run.Gathered(db, T + 1, "mine")
			assert.same({ "boss", "mob", "mine", "coin" }, keys(nil))
		end)

		it("loads a run saved before mining existed", function()
			local old = { id = 1, session = 1, startAt = T, endAt = T + 60, kills = {}, coin = 0, itemValue = 50,
				vendored = 0, spent = 0, itemCount = 1, quality = {}, items = {}, trash = {}, trashTotal = 0,
				pulls = 0, combat = 0, deaths = 0, casts = { skin = 1, herb = 0 }, gather = { herb = {}, skin = {} },
				by = { skin = { coin = 0, items = 50, market = 50, count = 1 } } }
			db.runs = { old }
			local s = Stats.Compute(db, T + 100)
			assert.equal(0, s.casts.mine)
			assert.equal(0, s.buckets.mine.vendor)
			assert.equal(50, s.buckets.skin.vendor)
		end)

		it("shows a known profession before anything is gathered, and hides an empty Other", function()
			Run.Enter(db, T, "Me", false)
			local keys = {}
			for _, row in ipairs(Stats.Rows(Stats.RunBuckets(db.open), 0, { skin = true })) do
				keys[#keys + 1] = row.key
			end
			assert.same({ "boss", "mob", "skin", "coin" }, keys)
		end)

		it("gives each row its share of the vendor gold", function()
			sourced()
			local rows = Stats.Rows(Stats.RunBuckets(db.open), Run.Market(db.open), nil)
			assert.equal(rows[1].market / Run.Market(db.open), rows[1].share)
		end)

		it("puts a run saved before sources existed under raw gold and other", function()
			clear(T, 240, 5000)
			db.open.by = nil
			local b = Stats.RunBuckets(db.open)
			assert.equal(5000, b.coin.vendor)
			assert.equal(10000, b.other.vendor)
			assert.equal(0, b.boss.vendor)
		end)

		it("totals buckets over a session", function()
			sourced()
			local s = Stats.Compute(db, T + 100)
			assert.equal(20000, s.buckets.boss.vendor)
			assert.equal(47500, s.buckets.mob.market)
			assert.equal(1, s.splitRuns)
		end)

		it("totals over many runs the same as adding up each run's buckets", function()
			sourced()
			Run.Leave(db, T + 200)
			clear(T + 600, 240, 3000)
			clear(T + 1200, 300, 7000)
			db.runs[#db.runs].by = nil -- a run saved before sources existed
			Run.Enter(db, T + 1800, "Me", false)
			Run.Loot(db, T + 1801, { id = 6, name = "Herb", quality = 1, count = 3, value = 40, ah = 300,
				kind = "herb", source = "gather" })
			Run.Gathered(db, T + 1801, "herb")
			Run.Money(db, T + 1802, 900, false, { mob = 900 })
			local want = Stats.NewBuckets()
			for _, run in ipairs(Stats.Runs(db)) do
				local mine = Stats.RunBuckets(run)
				for _, key in ipairs(Stats.BUCKETS) do
					want[key].vendor = want[key].vendor + mine[key].vendor
					want[key].market = want[key].market + mine[key].market
					want[key].count = want[key].count + mine[key].count
				end
			end
			assert.same(want, Stats.Compute(db, T + 1900).buckets)
			assert.same(want, Stats.Compute(db, T + 1900, nil, { noLoot = true }).buckets)
		end)

		it("gives each run its own buckets, adding into the totals given", function()
			sourced()
			local first, again = Stats.RunBuckets(db.open), Stats.RunBuckets(db.open)
			assert.are_not.equal(first, again)
			assert.same(first, again)
			local into = Stats.AddRunBuckets(Stats.RunBuckets(db.open), db.open)
			assert.equal(2 * first.boss.vendor, into.boss.vendor)
			assert.equal(2 * first.mob.market, into.mob.market)
			assert.equal(2 * first.mob.count, into.mob.count)
			assert.same(first, again)
		end)
	end)
end)
