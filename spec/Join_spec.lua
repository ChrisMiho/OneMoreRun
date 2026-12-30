-- Walking back in alive after a boss kill starts a new run, but the player may only
-- have stepped out: that run is a "maybe" until the instance copy, a repeat boss or
-- the player says (src/Run.lua, Run.Copy and Run.Join).
describe("Run.Join", function()
	local ns, Run, Stats, db
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201
	local route = { [GIZLOCK] = true, [ROTGRIP] = true, [PRINCESS] = true }
	local T = 1000000
	local GREY = { id = 9, name = "Torn Hide", quality = 0, count = 2, value = 100, source = "mob" }
	local BLUE = { id = 7, name = "Blue Ring", quality = 3, count = 1, value = 5000, ah = 20000, source = "boss" }

	before_each(function()
		ns = LoadModel()
		Run, Stats = ns.Run, ns.Stats
		db = { runs = {} }
	end)

	-- Two bosses down in copy "A", some loot, then out alive for a vendor trip and
	-- back in at T + 400.
	local function steppedOut()
		Run.Enter(db, T, "Me", false)
		Run.Copy(db, T + 5, "A")
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, T + 150, ROTGRIP, "Rotgrip", route)
		Run.Loot(db, T + 155, BLUE)
		Run.Loot(db, T + 160, GREY)
		Run.Money(db, T + 160, 300, false, { boss = 200, mob = 100 })
		Run.Corpses(db, T + 160, { { guid = "c1", npc = 111 } }, route)
		Run.Leave(db, T + 300)
		return Run.Enter(db, T + 400, "Me", false)
	end

	local function bucketsAddUp(run)
		local buckets, gold, market = Stats.RunBuckets(run), 0, 0
		for _, key in ipairs(Stats.BUCKETS) do
			gold, market = gold + buckets[key].vendor, market + buckets[key].market
		end
		assert.equal(Run.Gold(run), gold)
		assert.equal(Run.Market(run), market)
	end

	it("marks a run started by walking back in alive as a maybe", function()
		local run, what = steppedOut()
		assert.equal("new", what)
		assert.equal(1, run.maybe)
		assert.equal(1, #db.runs)
		assert.equal(1, ns.View.Panel(db, T + 410).maybe)
		Run.Copy(db, T + 410, "A")
		assert.is_nil(ns.View.Panel(db, T + 420).maybe)
	end)

	it("joins the two when the first creature looted is from the same copy", function()
		steppedOut()
		local run, closed, joined = Run.Copy(db, T + 410, "A")
		assert.is_true(joined)
		assert.is_nil(closed)
		assert.equal(1, run.id)
		assert.equal(run, db.open)
		assert.equal(0, #db.runs)
		assert.is_true(run.inside)
		assert.equal(2, run.entries)
		assert.is_nil(run.endAt)
		-- The last boss after the join times the clear from the first entry.
		Run.BossKill(db, T + 500, PRINCESS, "Princess Theradras", route)
		assert.equal(500, run.clearAt)
		assert.equal(3, #run.kills)
		-- The next new run takes the number the joined one had.
		Run.Leave(db, T + 600)
		Run.Reset(db)
		assert.equal(2, Run.Enter(db, T + 700, "Me", false).id)
	end)

	it("keeps the new run when the first creature is from another copy", function()
		steppedOut()
		local run, _, joined = Run.Copy(db, T + 410, "B")
		assert.is_nil(joined)
		assert.is_nil(run.maybe)
		assert.equal("B", run.copy)
		assert.equal(1, #db.runs)
		assert.is_nil(Run.Join(db, T + 420, route))
	end)

	it("keeps the new run when a boss the run before killed dies again", function()
		steppedOut()
		Run.BossKill(db, T + 460, GIZLOCK, "Tinkerer Gizlock", route)
		assert.is_nil(db.open.maybe)
		assert.equal(1, #db.runs)
	end)

	it("stays a maybe when the run before's boss corpse is looted again", function()
		local run = steppedOut()
		Run.BossKill(db, T + 420, ROTGRIP, "Rotgrip", route, true) -- soft: from the corpse
		assert.equal(1, run.maybe)
	end)

	it("never marks a corpse run, a reset or a different dungeon", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Leave(db, T + 100)
		local _, what = Run.Enter(db, T + 200, "Me", true)
		assert.equal("resume", what)
		Run.Leave(db, T + 300)
		Run.Reset(db)
		local run = Run.Enter(db, T + 400, "Me", false)
		assert.is_nil(run.maybe)
		Run.BossKill(db, T + 460, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Leave(db, T + 500)
		assert.is_nil(Run.Enter(db, T + 600, "Me", false, "brd").maybe)
	end)

	it("joins by hand, adding up the loot, money, kills and corpses", function()
		steppedOut()
		Run.Copy(db, T + 405, nil)
		Run.Loot(db, T + 410, GREY)
		Run.Loot(db, T + 415, BLUE)
		Run.Money(db, T + 420, 50, false, { mob = 50 })
		Run.Corpses(db, T + 420, { { guid = "c2", npc = 111 }, { guid = "c3", npc = 222 } }, route)
		Run.BossKill(db, T + 480, PRINCESS, "Princess Theradras", route)
		local run = Run.Join(db, T + 490, route)
		assert.equal(1, run.id)
		assert.equal(0, #db.runs)
		assert.equal(350, run.coin)
		assert.equal(2 * (2 * 100) + 2 * 5000, run.itemValue)
		assert.equal(4, run.loot[9].n)
		assert.equal(2, run.loot[7].n)
		assert.equal(2, #run.items)
		assert.equal(4, run.quality[0])
		assert.equal(2, run.trash[111])
		assert.equal(3, run.trashTotal)
		assert.equal(480, run.kills[3].at)
		assert.equal(480, run.clearAt)
		bucketsAddUp(run)
	end)

	it("refuses with no maybe run, and once the maybe run is saved", function()
		Run.Enter(db, T, "Me", false)
		assert.is_nil(Run.Join(db, T + 10))
		steppedOut()
		Run.Leave(db, T + 450)
		Run.Finish(db)
		assert.is_nil(db.open)
	end)

	-- A run in copy "A" with a kill, then out, and the session ended at T + 350.
	local function endedOutside()
		Run.Enter(db, T, "Me", false)
		Run.Copy(db, T + 5, "A")
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Loot(db, T + 70, GREY)
		Run.Leave(db, T + 300)
		return Run.EndSession(db, T + 350)
	end

	it("carries on in the same copy after the session was ended outside", function()
		local ended = endedOutside()
		local run = Run.Enter(db, T + 600, "Me", false)
		assert.equal(1, run.maybe)
		assert.equal(ended + 1, db.session.id)
		local joined, _, didJoin = Run.Copy(db, T + 610, "A")
		assert.is_true(didJoin)
		assert.equal(1, joined.id)
		assert.equal(ended, db.session.id)
		assert.is_true(db.session.kicked)
		assert.is_nil(db.sessions[ended].endAt)
		assert.is_nil(db.sessions[ended + 1])
		-- The next session gets the number the dropped one had.
		Run.EndSession(db, T + 700)
		Run.Enter(db, T + 9000, "Me", false)
		assert.equal(ended + 1, db.session.id)
	end)

	it("keeps the new session when the copy after ending it is another", function()
		local ended = endedOutside()
		Run.Enter(db, T + 600, "Me", false)
		Run.Copy(db, T + 610, "B")
		assert.is_nil(db.open.maybe)
		assert.equal(ended + 1, db.session.id)
		assert.is_not_nil(db.sessions[ended].endAt)
	end)

	it("never carries on after a session ended inside, a hand close or a long break", function()
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.EndSession(db, T + 100) -- still inside: the rest is the new session's
		assert.is_nil(Run.Enter(db, T + 100, "Me", false).maybe)

		db = { runs = {} }
		endedOutside()
		assert.is_nil(Run.Enter(db, T + 350 + Run.STALE + 60, "Me", false).maybe)

		db = { runs = {} }
		Run.Enter(db, T, "Me", false)
		Run.BossKill(db, T + 60, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Leave(db, T + 100)
		Run.Finish(db) -- /stackin end: the session stays live
		assert.is_nil(Run.Enter(db, T + 200, "Me", false).maybe)
	end)

	it("leaves no stale figures in the stats cache", function()
		steppedOut()
		Run.Loot(db, T + 410, GREY)
		Stats.Compute(db, T + 420)
		Run.Join(db, T + 430, route)
		assert.same(Stats.Fresh(db, T + 440), Stats.Compute(db, T + 440))
	end)
end)
