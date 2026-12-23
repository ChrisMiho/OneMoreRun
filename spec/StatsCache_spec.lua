-- The Stats caches (src/Stats.lua): a cached figure must always equal one
-- worked out from scratch (Stats.Fresh), and every change must empty the cache.
describe("Stats cache", function()
	local ns, Run, Stats, db
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201
	local route = { [GIZLOCK] = true, [ROTGRIP] = true, [PRINCESS] = true }
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Run, Stats = ns.Run, ns.Stats
		db = { runs = {} }
	end)

	local function loot(now, id, source)
		Run.Loot(db, now, { id = id, name = "Item " .. id, quality = 2, count = 1, value = 100 * id, ah = 300 * id,
			source = source or "mob" })
	end

	local function clear(startAt, coin)
		Run.Enter(db, startAt, "Me", false)
		Run.BossStart(db, startAt + 20, GIZLOCK)
		Run.BossKill(db, startAt + 50, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, startAt + 100, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, startAt + 200, PRINCESS, "Princess Theradras", route)
		Run.Money(db, startAt + 200, coin, false)
		loot(startAt + 200, 20, "boss")
		Run.Corpses(db, startAt + 200, { { guid = "g" .. startAt, npc = 13323 } }, ns.Data.bosses)
		Run.Leave(db, startAt + 230)
	end

	-- Every scope and both loot settings, at `now`, cached against fresh.
	local function same(now)
		local scopes = { false }
		for _, session in ipairs(Stats.Sessions(db, now)) do
			scopes[#scopes + 1] = session.id
		end
		scopes[#scopes + 1] = 999 -- a session with no runs
		for _, scope in ipairs(scopes) do
			local id = scope or nil
			for _, opts in ipairs({ {}, { noLoot = true } }) do
				-- Twice: the second is a cache hit.
				assert.same(Stats.Fresh(db, now, id, opts), Stats.Compute(db, now, id, opts))
				assert.same(Stats.Fresh(db, now, id, opts), Stats.Compute(db, now, id, opts))
			end
		end
	end

	it("equals a fresh sum through a session of changes", function()
		same(T)
		clear(T, 5000)
		same(T + 240)
		clear(T + 600, 7000)
		same(T + 900)
		Run.Enter(db, T + 1200, "Me", false)
		same(T + 1210)
		loot(T + 1220, 21)
		same(T + 1230)
		Run.Money(db, T + 1240, 300, false, { mob = 300 })
		same(T + 1250)
		Run.Leave(db, T + 1300)
		same(T + 1400)
		Run.Money(db, T + 1500, 2500, true)
		same(T + 1600)
		Run.EndSession(db, T + 1700)
		same(T + 1800)
		-- A new session, hours later, with the vendor money waiting for it.
		Run.Money(db, T + 20000, 999, true)
		clear(T + 30000, 4000)
		same(T + 30300)
		Run.Enter(db, T + 30600, "Alt", false)
		loot(T + 30610, 22, "pick")
		Run.Destroyed(db, T + 30620, 1, 2200, 6600, 22)
		same(T + 30630)
	end)

	it("follows the clock while a run is open", function()
		clear(T, 5000)
		Run.Enter(db, T + 600, "Me", false)
		local a = Stats.Compute(db, T + 700)
		local b = Stats.Compute(db, T + 800)
		assert.equal(a.inside + 100, b.inside)
		assert.equal(a.elapsed + 100, b.elapsed)
		assert.same(Stats.Fresh(db, T + 800), b)
		-- Past the session gap the live session stops counting.
		local late = T + 600 + Run.SESSION_GAP + 10
		assert.same(Stats.Fresh(db, late), Stats.Compute(db, late))
	end)

	it("is emptied by a change, and kept without one", function()
		clear(T, 5000)
		Run.Enter(db, T + 600, "Me", false)
		local a = Stats.Compute(db, T + 700)
		assert.equal(a.buckets, Stats.Compute(db, T + 701).buckets) -- a hit shares the sums
		loot(T + 710, 21)
		local b = Stats.Compute(db, T + 720)
		assert.are_not.equal(a.buckets, b.buckets)
		assert.equal(a.itemCount + 1, b.itemCount)
		-- An ended session's sums survive a change to the open run.
		Run.EndSession(db, T + 800)
		Run.Enter(db, T + 20000, "Me", false)
		local id = db.runs[1].session
		local closed = Stats.Compute(db, T + 20010, id)
		Run.Money(db, T + 20020, 10, false)
		assert.equal(closed.buckets, Stats.Compute(db, T + 20030, id).buckets)
		assert.same(Stats.Fresh(db, T + 20030, id), Stats.Compute(db, T + 20030, id))
	end)

	it("sees runs filed, deleted or replaced", function()
		clear(T, 5000)
		clear(T + 600, 7000)
		Run.Finish(db)
		assert.equal(2, Stats.Compute(db, T + 900).runs)
		local first = table.remove(db.runs, 1)
		ns.Changed(db, true)
		assert.equal(1, Stats.Compute(db, T + 900).runs)
		assert.same(Stats.Fresh(db, T + 900), Stats.Compute(db, T + 900))
		-- Even a writer that forgot ns.Changed is caught when the count moves.
		db.runs[#db.runs + 1] = first
		assert.equal(2, Stats.Compute(db, T + 900).runs)
		db.runs = {}
		assert.equal(0, Stats.Compute(db, T + 900).runs)
	end)

	it("counts every Run change, and none from a reader", function()
		clear(T, 5000)
		local rev = db.rev
		Run.Gold(db.open)
		Run.Duration(db.open, T)
		Run.Focus(db)
		assert.equal(rev, db.rev)
		Run.Reset(db)
		assert.is_true(db.rev > rev)
		local closedRev = db.closedRev
		loot(T + 300, 30) -- outside, no open run inside: nothing for closed runs
		assert.equal(closedRev, db.closedRev)
		Run.Enter(db, T + 600, "Me", false) -- files the run
		assert.is_true(db.closedRev > closedRev)
	end)

	it("groups sessions in one pass with their first character", function()
		clear(T, 5000)
		Run.EndSession(db, T + 300)
		Run.Enter(db, T + 20000, "Alt", false)
		local sessions = Stats.Sessions(db, T + 20100, { noLoot = true })
		assert.equal(2, #sessions)
		assert.equal("Alt", sessions[1].char)
		assert.is_true(sessions[1].live)
		assert.equal("Me", sessions[2].char)
		assert.same(Stats.Fresh(db, T + 20100, sessions[1].id, { noLoot = true }), sessions[1].stats)
	end)

	it("keeps Memo and List until a change", function()
		clear(T, 5000)
		local calls = 0
		local function build()
			calls = calls + 1
			return {}
		end
		local a = Stats.Memo(db, "x", build)
		assert.equal(a, Stats.Memo(db, "x", build))
		assert.equal(1, calls)
		local list = Stats.List(db)
		assert.equal(list, Stats.List(db))
		Run.Enter(db, T + 600, "Me", false)
		assert.are_not.equal(a, Stats.Memo(db, "x", build))
		assert.equal(2, #Stats.List(db))
	end)

	it("keeps Career's walk until a change", function()
		clear(T, 5000)
		local a = ns.Career.Compute(db, T + 300, { quick = true })
		assert.equal(3, a.kills)
		clear(T + 600, 7000)
		local b = ns.Career.Compute(db, T + 900, { quick = true })
		assert.equal(6, b.kills)
		assert.equal(1, b.sessions)
		assert.equal(2, b.runs)
	end)

	it("refreshes all time when a grey looted in a saved run is destroyed", function()
		-- Each clear loots item 20; the third run, open, has none of it.
		clear(T, 5000)
		clear(T + 600, 7000)
		Run.Enter(db, T + 1200, "Me", false)
		assert.is_true(#db.runs >= 1)
		assert.is_nil(db.open.loot and db.open.loot[20])
		same(T + 1210)
		local before = Stats.Compute(db, T + 1210).market
		Run.Destroyed(db, T + 1220, 1, 2000, 6000, 20)
		same(T + 1230)
		assert.is_true(Stats.Compute(db, T + 1230).market < before)
	end)

	it("keeps the cache while the panel's once-a-second stale check closes nothing", function()
		Run.Enter(db, T, "Me", false)
		loot(T + 10, 5)
		local rev = db.rev
		assert.is_nil(Run.CloseStale(db, T + 20))
		assert.equal(rev, db.rev)
		assert.is_truthy(Run.CloseStale(db, T + 10 + Run.STALE + 1))
		assert.is_true(db.rev > rev)
	end)
end)
