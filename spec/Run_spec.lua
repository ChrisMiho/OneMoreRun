describe("Run", function()
	local ns, Run, Stats, db
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201
	local route = { [GIZLOCK] = true, [ROTGRIP] = true, [PRINCESS] = true }
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Run = ns.Run
		Stats = ns.Stats
		db = { runs = {} }
	end)

	local function clear(startAt)
		Run.Enter(db, startAt, "Me", false)
		Run.BossKill(db, startAt + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, startAt + 150, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, startAt + 240, PRINCESS, "Princess Theradras", route)
		Run.Leave(db, startAt + 270)
	end

	it("starts a run on entering and keeps it open after leaving", function()
		local run, what = Run.Enter(db, T, "Me", false)
		assert.equal("new", what)
		assert.equal(1, run.id)
		Run.Leave(db, T + 100)
		assert.equal(run, db.open)
		assert.is_false(run.inside)
		assert.equal(100, Run.Duration(run, T + 500))
	end)

	it("treats a reload inside the instance as the same run", function()
		local run = Run.Enter(db, T, "Me", false)
		local again, what = Run.Enter(db, T + 30, "Me", false)
		assert.equal("same", what)
		assert.equal(run, again)
		assert.equal(1, run.entries)
	end)

	it("records the clear time when the last route boss dies", function()
		clear(T)
		assert.equal(240, db.open.clearAt)
		assert.equal(3, #db.open.kills)
	end)

	it("counts one kill when two events report the same boss", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		local _, kill = Run.BossKill(db, T + 61, GIZLOCK, "Tinkerer Gizlock", route)
		assert.is_nil(kill)
		assert.equal(1, #db.open.kills)
		assert.equal(0, #db.runs)
	end)

	it("measures the fight from the encounter start", function()
		Run.Enter(db, T, "Me", false)
		Run.BossStart(db, T + 40, ROTGRIP)
		local _, kill = Run.BossKill(db, T + 95, ROTGRIP, "Rotgrip", route)
		assert.equal(55, kill.fight)
		assert.equal(95, kill.at)
	end)

	it("times overlapping fights separately", function()
		-- Rotgrip is pulled first and dragged to Gizlock, who dies first.
		Run.Enter(db, T, "Me", false)
		Run.BossStart(db, T + 150, ROTGRIP)
		Run.BossStart(db, T + 190, GIZLOCK)
		local _, gizlock = Run.BossKill(db, T + 250, GIZLOCK, "Tinkerer Gizlock", route)
		local _, rotgrip = Run.BossKill(db, T + 420, ROTGRIP, "Rotgrip", route)
		assert.equal(60, gizlock.fight)
		assert.equal(270, rotgrip.fight)
	end)

	it("resumes the run after a corpse run", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Leave(db, T + 90)
		local run, what = Run.Enter(db, T + 120, "Me", true)
		assert.equal("resume", what)
		assert.equal(2, run.entries)
		assert.equal(0, #db.runs)
	end)

	it("starts a new run when walking back in alive after a kill", function()
		clear(T)
		local run, what, closed = Run.Enter(db, T + 400, "Me", false)
		assert.equal("new", what)
		assert.equal(2, run.id)
		assert.equal(1, closed.id)
		assert.equal(T + 270, closed.endAt)
		assert.equal(1, #db.runs)
	end)

	it("resumes when walking back in with nothing killed and no reset", function()
		Run.Enter(db, T, "Me", false)
		Run.Leave(db, T + 20)
		local _, what = Run.Enter(db, T + 40, "Me", false)
		assert.equal("resume", what)
	end)

	it("starts a new run after a reset even with nothing killed", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 5, { id = 1, name = "Junk", quality = 0, count = 1, value = 50 })
		Run.Leave(db, T + 20)
		Run.Reset(db)
		local run, what = Run.Enter(db, T + 40, "Me", false)
		assert.equal("new", what)
		assert.equal(2, run.id)
		assert.is_nil(db.resetSeen)
	end)

	it("drops a run in which nothing happened", function()
		Run.Enter(db, T, "Me", false)
		Run.Leave(db, T + 20)
		assert.is_nil(Run.Finish(db))
		assert.equal(0, #db.runs)
	end)

	-- An item with no vendor price but an auction one is still something gained.
	it("keeps a run whose only loot sells at auction, not to a vendor", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 5, { id = 3, name = "Recipe", quality = 2, count = 1, value = 0, ah = 5000 })
		Run.Leave(db, T + 20)
		assert.is_table(Run.Finish(db))
		assert.equal(1, #db.runs)
	end)

	it("splits the run when a boss it already killed dies again", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Leave(db, T + 90)
		-- Back in as a ghost, so the entry alone does not start a new run.
		Run.Enter(db, T + 200, "Me", true)
		local run, kill, closed = Run.BossKill(db, T + 260, GIZLOCK, "Tinkerer Gizlock", route)
		assert.equal(2, run.id)
		assert.equal(T + 200, run.startAt)
		assert.equal(60, kill.at)
		assert.equal(1, closed.id)
		assert.equal(T + 90, closed.endAt)
	end)

	it("takes a late encounter event after the boss was seen dead as the same kill", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, ROTGRIP, "Rotgrip", route, true)
		local run, kill, closed = Run.BossKill(db, T + 400, ROTGRIP, "Rotgrip", route)
		assert.is_nil(kill)
		assert.is_nil(closed)
		assert.equal(1, run.id)
		assert.equal(60, run.kills[1].at)
		assert.equal(0, #db.runs)
	end)

	it("never treats looting a boss's corpse late as a second kill", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, ROTGRIP, "Rotgrip", route)
		local _, kill = Run.BossKill(db, T + 300, ROTGRIP, "Rotgrip", route, true)
		assert.is_nil(kill)
		assert.equal(1, db.open.id)
	end)

	it("adds up loot and lists blue drops", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 10, name = "Cloth", quality = 1, count = 3, value = 100 })
		Run.Loot(db, T + 2, { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 15000 })
		local run = db.open
		assert.equal(15300, run.itemValue)
		assert.equal(4, run.itemCount)
		assert.equal(3, run.quality[1])
		assert.equal(1, #run.items)
		assert.equal("Blue Sword", run.items[1].name)
	end)

	it("values a drop at its auction price when that beats the vendor", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 30, name = "Green Belt", quality = 2, count = 1, value = 3000, ah = 90000 })
		Run.Loot(db, T + 2, { id = 31, name = "Dud Recipe", quality = 2, count = 1, value = 4000, ah = 500 })
		local run = db.open
		assert.equal(7000, run.itemValue)
		assert.equal(89500, run.marketValue)
		assert.equal(7000, Run.Gold(run))
		assert.equal(89500, Run.Market(run))
		-- A green worth real money is listed like a blue.
		assert.equal(1, #run.items)
		assert.equal(90000, run.items[1].ah)
	end)

	it("tallies herbs and skins by name", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 40, name = "Thick Leather", quality = 1, count = 2, value = 300, kind = "skin" })
		Run.Loot(db, T + 2, { id = 40, name = "Thick Leather", quality = 1, count = 1, value = 300, kind = "skin" })
		Run.Loot(db, T + 3, { id = 41, name = "Blindweed", quality = 1, count = 3, value = 100, kind = "herb" })
		assert.same({ herb = { Blindweed = 3 }, skin = { ["Thick Leather"] = 3 } }, db.open.gather)
	end)

	it("files mined ore under mine and counts the node", function()
		Run.Enter(db, T, "Me", false)
		Run.Gathered(db, T + 5, "mine")
		Run.Loot(db, T + 6, { id = 2772, name = "Iron Ore", count = 2, value = 150, kind = "mine" })
		local run = db.open
		assert.equal(1, run.casts.mine)
		assert.equal(2, run.gather.mine["Iron Ore"])
		assert.equal(300, run.by.mine.items)
		local b = Stats.RunBuckets(run)
		assert.equal(300, b.mine.vendor)
		assert.equal(1, b.mine.count)
	end)

	it("counts corpses skinned and herbs picked", function()
		Run.Enter(db, T, "Me", false)
		Run.Gathered(db, T + 1, "skin")
		Run.Gathered(db, T + 2, "skin")
		Run.Gathered(db, T + 3, "herb")
		assert.same({ skin = 2, herb = 1, mine = 0 }, db.open.casts)
		Run.Leave(db, T + 10)
		assert.is_nil(Run.Gathered(db, T + 11, "herb"))
		assert.equal(1, db.open.casts.herb)
	end)

	it("takes destroyed junk back out of the run's gold", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 50, name = "Lifeless Stone", quality = 0, count = 3, value = 360 })
		Run.Loot(db, T + 2, { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 15000 })
		Run.Destroyed(db, T + 3, 3, 360, 360)
		local run = db.open
		assert.equal(15000, run.itemValue)
		assert.equal(15000, run.marketValue)
		assert.equal(3, run.destroyed)
		assert.equal(1080, run.destroyedValue)
	end)

	it("keeps loot in buckets by where it came from", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 15000, source = "boss" })
		Run.Loot(db, T + 2, { id = 50, name = "Stone", quality = 0, count = 2, value = 300, source = "mob" })
		-- Skinned off a boss: gathered, not boss loot.
		Run.Loot(db, T + 3, { id = 40, name = "Thick Leather", quality = 1, count = 2, value = 500,
			kind = "skin", source = "boss" })
		Run.Loot(db, T + 4, { id = 60, name = "Chest Thing", quality = 2, count = 1, value = 700 })
		Run.Money(db, T + 5, 800, false, { boss = 600, mob = 200, other = 0 })
		Run.Money(db, T + 6, 50, false)
		local by = db.open.by
		assert.same({ coin = 600, items = 15000, market = 15000, count = 1 }, by.boss)
		assert.same({ coin = 200, items = 600, market = 600, count = 2 }, by.mob)
		assert.same({ coin = 0, items = 1000, market = 1000, count = 2 }, by.skin)
		assert.same({ coin = 50, items = 700, market = 700, count = 1 }, by.other)
		-- The buckets add up to the run's totals.
		assert.equal(db.open.coin, by.boss.coin + by.mob.coin + by.other.coin)
		assert.equal(db.open.itemValue, by.boss.items + by.mob.items + by.skin.items + by.other.items)
	end)

	it("takes a real boss coin split from Source and keeps the buckets adding up", function()
		local Source = LoadAddonFile("src/Source.lua", ns).Source
		local pool = Source.New()
		Source.Add(pool, T, { { sources = {
			{ guid = "a", npc = ROTGRIP, quantity = 300 },
			{ guid = "b", npc = GIZLOCK, quantity = 100 },
			{ guid = "c", npc = 13323, quantity = 100 },
		} } }, { [ROTGRIP] = true, [GIZLOCK] = true })
		Run.Enter(db, T, "Me", false)
		local split = Source.ClaimCoin(pool, T + 1, 501)
		Run.Money(db, T + 1, 501, false, split)
		local run = db.open
		assert.equal(501, run.coin)
		local sum = 0
		for _, bucket in pairs(Stats.RunBuckets(run)) do
			sum = sum + bucket.vendor
		end
		assert.equal(Run.Gold(run), sum)
		assert.equal(run.coin, run.by.boss.coin + run.by.mob.coin)
	end)

	it("ignores loot picked up outside the instance", function()
		Run.Enter(db, T, "Me", false)
		Run.Leave(db, T + 10)
		assert.is_nil(Run.Loot(db, T + 20, { id = 10, name = "Cloth", quality = 1, count = 1, value = 100 }))
		assert.equal(0, db.open.itemValue)
	end)

	it("sorts money by where it changed", function()
		Run.Enter(db, T, "Me", false)
		Run.Money(db, T + 1, 500, false)
		Run.Money(db, T + 2, -200, false) -- e.g. a trade inside: not the farm's
		Run.Leave(db, T + 10)
		Run.Money(db, T + 20, 9000, true)
		Run.Money(db, T + 21, -1200, true)
		Run.Money(db, T + 30, 70000, false) -- mail outside
		local run = db.open
		assert.equal(500, run.coin)
		assert.equal(9000, run.vendored)
		assert.equal(1200, run.spent)
		assert.equal(500, Run.Gold(run))
	end)

	describe("vendor money and repairs", function()
		it("keeps a repair apart from other spending", function()
			clear(T)
			Run.Money(db, T + 300, 9000, true)
			Run.Repair(db, T + 310, 2500)
			Run.Money(db, T + 310, -2500, true)
			Run.Money(db, T + 320, -400, true) -- a purchase
			local run = db.open
			assert.equal(9000, run.vendored)
			assert.equal(2900, run.spent)
			assert.equal(2500, run.repairs)
			local s = Stats.Compute(db, T + 330)
			assert.equal(2500, s.repairs)
			assert.equal(2900, s.spent)
		end)

		it("keeps vendor money after the session was ended, for the session it followed", function()
			clear(T)
			Run.EndSession(db, T + 300)
			Run.Repair(db, T + 320, 1500)
			Run.Money(db, T + 320, -1500, true)
			Run.Money(db, T + 330, 6000, true)
			-- The next run, the next day: a new session. The money was the old one's.
			clear(T + 86400)
			assert.equal(1500, db.runs[1].repairs)
			assert.equal(1500, db.runs[1].spent)
			assert.equal(6000, db.runs[1].vendored)
			assert.equal(0, db.open.spent)
		end)

		it("gives a repair before the first run of a session to that session", function()
			clear(T)
			-- The next evening: repair in town, then walk in.
			local later = T + 86400
			Run.Repair(db, later, 3000)
			Run.Money(db, later, -3000, true)
			clear(later + 120)
			assert.equal(2, db.open.session)
			assert.equal(3000, db.open.repairs)
			assert.equal(3000, db.open.spent)
			assert.is_nil(db.runs[1].repairs)
			assert.equal(0, db.runs[1].spent)
		end)

		it("does not keep a lapsed session alive by selling", function()
			clear(T)
			local later = T + 86400
			Run.Money(db, later, 5000, true)
			clear(later + 600)
			assert.equal(2, db.open.session)
			assert.equal(5000, db.open.vendored)
		end)

		it("counts an older run with no repairs field as none", function()
			clear(T)
			db.open.repairs = nil
			assert.equal(0, Stats.Compute(db, T + 300).repairs)
		end)
	end)

	it("counts each trash corpse once and reports bosses among them", function()
		Run.Enter(db, T, "Me", false)
		local corpses = {
			{ guid = "a", npc = 13323 },
			{ guid = "b", npc = 13323 },
			{ guid = "c", npc = ROTGRIP },
		}
		local added, bossIDs = Run.Corpses(db, T + 5, corpses, ns.Data.bosses)
		assert.equal(2, added)
		assert.same({ ROTGRIP }, bossIDs)
		added = Run.Corpses(db, T + 6, corpses, ns.Data.bosses)
		assert.equal(0, added)
		assert.equal(2, db.open.trashTotal)
		assert.equal(2, db.open.trash[13323])
	end)

	it("times combat and counts pulls and deaths", function()
		Run.Enter(db, T, "Me", false)
		Run.CombatStart(db, T + 10)
		Run.CombatEnd(db, T + 40)
		Run.CombatStart(db, T + 50)
		Run.Death(db, T + 55)
		Run.Leave(db, T + 60)
		local run = db.open
		assert.equal(2, run.pulls)
		assert.equal(40, run.combat)
		assert.equal(1, run.deaths)
	end)

	it("says whether a fight's end or a death changed the run", function()
		-- No run: questing outside changes nothing.
		assert.is_false(Run.CombatEnd(db, T))
		assert.is_false(Run.Death(db, T))
		Run.Enter(db, T, "Me", false)
		assert.is_false(Run.CombatEnd(db, T + 5)) -- not in combat
		Run.CombatStart(db, T + 10)
		assert.is_true(Run.CombatEnd(db, T + 40))
		assert.is_false(Run.CombatEnd(db, T + 41))
		assert.is_true(Run.Death(db, T + 45))
		Run.Leave(db, T + 60)
		-- Outside with the run still open: a death or fight there is not the run's.
		assert.is_false(Run.Death(db, T + 70))
		Run.CombatStart(db, T + 80)
		assert.is_false(Run.CombatEnd(db, T + 90))
		assert.equal(1, db.open.deaths)
		assert.equal(30, db.open.combat)
	end)

	it("closes a run left open for too long", function()
		clear(T)
		assert.is_nil(Run.CloseStale(db, T + 600))
		local closed = Run.CloseStale(db, T + 270 + Run.STALE + 1)
		assert.equal(1, closed.id)
		assert.equal(T + 270, closed.endAt)
		assert.is_nil(db.open)
	end)

	it("starts a new session after a long pause", function()
		clear(T)
		Run.Enter(db, T + 400, "Me", false)
		assert.equal(1, db.open.session)
		Run.Leave(db, T + 500)
		Run.Enter(db, T + 500 + Run.SESSION_GAP + 1, "Me", false)
		assert.equal(2, db.session.id)
	end)

	it("keeps a count of every item, and the counts add up to the run", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 4304, name = "Thick Leather", quality = 1, count = 3, value = 100, ah = 1000,
			kind = "skin" })
		Run.Loot(db, T + 2, { id = 4304, name = "Thick Leather", quality = 1, count = 2, value = 100, ah = 1000,
			kind = "skin" })
		Run.Loot(db, T + 3, { id = 9, name = "Junk", quality = 0, count = 1, value = 7, source = "mob" })
		local run, vendor, worth = db.open, 0, 0
		assert.same({ name = "Thick Leather", q = 1, n = 5, v = 100, w = 950, wt = 4750, k = "skin", s = "skin" },
			run.loot[4304])
		for _, e in pairs(run.loot) do vendor, worth = vendor + e.n * e.v, worth + e.wt end
		assert.equal(run.itemValue, vendor)
		assert.equal(run.marketValue, worth)
	end)
	it("keeps worth totals exact when an item's price changes between pickups", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 4304, name = "Thick Leather", quality = 1, count = 3, value = 100, ah = 1000 })
		Run.Loot(db, T + 2, { id = 4304, name = "Thick Leather", quality = 1, count = 2, value = 100, ah = 2000 })
		local e = db.open.loot[4304]
		assert.equal(1900, e.w)
		assert.equal(3 * 950 + 2 * 1900, e.wt)
		assert.equal(db.open.marketValue, e.wt)
		Run.Destroyed(db, T + 3, 1, 100, 1900, 4304)
		assert.equal(db.open.marketValue, e.wt)
	end)
	it("records bind type, and a bound item is worth its vendor price", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 5, name = "Bound", quality = 3, count = 1, value = 100, ah = 5000, bind = 1 })
		assert.equal(1, db.open.loot[5].b)
		assert.equal(100, db.open.loot[5].w)
	end)
	it("takes destroyed junk off the item counts", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 9, name = "Junk", quality = 0, count = 3, value = 7, source = "mob" })
		Run.Destroyed(db, T + 2, 2, 7, 7, 9)
		assert.equal(1, db.open.loot[9].n)
		assert.equal(7, db.open.itemValue)
	end)
	local function worthSum(run)
		local sum = 0
		for _, e in pairs(run.loot) do sum = sum + e.wt end
		return sum
	end
	it("keeps worth totals exact when junk worth more than vendor is destroyed", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 9, name = "Junk", quality = 0, count = 3, value = 7, ah = 100, source = "mob" })
		Run.Loot(db, T + 1, { id = 20, name = "Sword", quality = 3, count = 1, value = 10000, source = "boss" })
		Run.Destroyed(db, T + 2, 2, 7, 95, 9)
		assert.equal(95, db.open.loot[9].wt)
		assert.equal(db.open.marketValue, worthSum(db.open))
	end)
	it("takes all of an item's worth off when the last of it is destroyed", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 9, name = "Junk", quality = 0, count = 1, value = 7, ah = 2000, source = "mob" })
		Run.Loot(db, T + 2, { id = 9, name = "Junk", quality = 0, count = 1, value = 7, ah = 1000, source = "mob" })
		Run.Loot(db, T + 2, { id = 20, name = "Sword", quality = 3, count = 1, value = 10000, source = "boss" })
		Run.Destroyed(db, T + 3, 2, 7, 950, 9)
		assert.is_nil(db.open.loot[9])
		assert.equal(10000, db.open.marketValue)
		assert.equal(db.open.marketValue, worthSum(db.open))
		assert.equal(0, db.open.by.mob.market)
	end)
	-- The trash can clears greys looted in any run, while a later run is open.
	local function twoRuns(firstGreys, secondGreys)
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 9, name = "Junk", quality = 0, count = firstGreys, value = 100, source = "mob" })
		Run.Loot(db, T + 2, { id = 20, name = "Sword", quality = 3, count = 1, value = 10000, source = "boss" })
		Run.Leave(db, T + 20)
		Run.Reset(db)
		Run.Enter(db, T + 40, "Me", false)
		if secondGreys > 0 then
			Run.Loot(db, T + 41, { id = 9, name = "Junk", quality = 0, count = secondGreys, value = 100, source = "mob" })
		end
		Run.Loot(db, T + 42, { id = 4304, name = "Leather", quality = 1, count = 1, value = 1000, source = "skin" })
		assert.equal(1, #db.runs) -- the open run joins the list when it closes
		assert.equal(2, db.open.id)
		return db.runs[1], db.open
	end
	local function bucketsAddUp(run)
		local buckets, gold, market = Stats.RunBuckets(run), 0, 0
		for _, key in ipairs(Stats.BUCKETS) do
			gold, market = gold + buckets[key].vendor, market + buckets[key].market
		end
		assert.equal(Run.Gold(run), gold)
		assert.equal(Run.Market(run), market)
	end
	it("takes a grey from an earlier run off that run, not the open one", function()
		local first, second = twoRuns(3, 0)
		Run.Destroyed(db, T + 50, 3, 100, 100, 9)
		assert.equal(10000, first.itemValue)
		assert.is_nil(first.loot[9])
		assert.equal(1000, second.itemValue)
		assert.equal(1000, second.marketValue)
		bucketsAddUp(first)
		bucketsAddUp(second)
	end)
	it("splits a merged stack between the runs that looted it", function()
		local first, second = twoRuns(3, 2)
		Run.Destroyed(db, T + 50, 5, 100, 100, 9)
		assert.equal(1000, second.itemValue)
		assert.equal(1000, second.marketValue)
		assert.equal(10000, first.itemValue)
		assert.equal(10000, first.marketValue)
		bucketsAddUp(first)
		bucketsAddUp(second)
		assert.equal(2, second.destroyed)
		assert.equal(3, first.destroyed)
	end)
	it("counts a grey no run looted as destroyed but takes no gold", function()
		local _, second = twoRuns(1, 0)
		Run.Destroyed(db, T + 50, 2, 100, 100, 77)
		assert.equal(1000, second.itemValue)
		assert.equal(2, second.destroyed)
		bucketsAddUp(second)
	end)
	it("destroys without an item id, as older callers do", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 9, name = "Junk", quality = 0, count = 1, value = 7, source = "mob" })
		assert.has_no.errors(function() Run.Destroyed(db, T + 2, 1, 7, 7) end)
	end)

	it("marks a route boss looted on the open run only", function()
		assert.has_no.errors(function()
			Run.BossLooted(db, T, GIZLOCK)
		end)
		assert.is_nil(db.open)
		Run.Enter(db, T, "Me", false)
		Run.BossLooted(db, T + 10, GIZLOCK)
		assert.equal(T + 10, db.open.bossLoot[GIZLOCK])
		assert.is_nil(db.open.bossLoot[ROTGRIP])
		assert.equal(T + 10, db.lastAt)
	end)

	it("reads a run saved without bossLoot as not looted", function()
		clear(T)
		db.open.bossLoot = nil
		db.open.inside = true
		assert.is_false(ns.Landing.Ready(db.open, route, T + 1000))
		db.open.inside = false
		assert.is_true(ns.Landing.Ready(db.open, route, T + 1000))
	end)

	it("keeps a looted item's class, and nothing when the game gave none", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 10, name = "Cloth", quality = 1, count = 3, value = 100, class = 7,
			subclass = 5, slot = "" })
		Run.Loot(db, T + 2, { id = 20, name = "Ring", quality = 2, count = 1, value = 900, class = 4, subclass = 0,
			slot = "INVTYPE_FINGER" })
		Run.Loot(db, T + 3, { id = 30, name = "Odd", quality = 1, count = 1, value = 5, class = "?", subclass = {} })
		local loot = db.open.loot
		assert.equal(7, loot[10].c)
		assert.equal(5, loot[10].sc)
		assert.is_nil(loot[10].e)
		assert.equal("INVTYPE_FINGER", loot[20].e)
		assert.is_nil(loot[30].c)
		assert.is_nil(loot[30].sc)
	end)
end)

describe("Run.Worth", function()
	local Run = LoadModel().Run
	it("takes the 5% auction cut before comparing", function()
		assert.equal(950, Run.Worth({ value = 100, ah = 1000 }))
		assert.equal(100, Run.Worth({ value = 100, ah = 105 }))   -- 99 after the cut
	end)
	it("is the vendor price with no auction price", function()
		assert.equal(100, Run.Worth({ value = 100 }))
		assert.equal(0, Run.Worth({}))
	end)
	it("ignores an auction price on a soulbound or quest item", function()
		assert.equal(100, Run.Worth({ value = 100, ah = 5000, bind = 1 }))
		assert.equal(0, Run.Worth({ value = 0, ah = 5000, bind = 4 }))
	end)

end)
