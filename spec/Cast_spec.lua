-- Telling the instance copy from the player's own spells, and coming back to the
-- same instance after a long break (src/Run.lua, Run.Copy and Run.Join). A spell
-- cast's GUID carries the copy where a creature's does, so the first spell cast
-- inside settles a new or "maybe" run without waiting for loot. Cast copies are
-- only compared with cast copies, creature copies with creature copies.
describe("Copies from casts", function()
	local ns, Run, db, route
	local T = 1000000
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201

	before_each(function()
		ns = LoadModel()
		Run = ns.Run
		db = { runs = {} }
		route = ns.Data.Route(db, "maraudon")
	end)

	local function Clear(at, copy, cast)
		Run.Enter(db, at, "Me", false, "maraudon")
		if cast then
			Run.Copy(db, at + 2, cast, "cast")
		end
		Run.Copy(db, at + 5, copy)
		Run.BossKill(db, at + 200, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, at + 400, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, at + 600, PRINCESS, "Princess Theradras", route)
		return db.open
	end

	it("reads the copy from a cast GUID as from a creature's", function()
		assert.equal("1234", ns.CopyID("Cast-3-4372-349-1234-8936-0A2B3C4D5E"))
		assert.equal("1234", ns.CopyID("Creature-0-4372-349-1234-13596-00004A2B3C"))
		assert.is_nil(ns.CopyID("Cast-3-4372-0-0-8936-0A2B3C4D5E"))
	end)

	it("keeps the first cast copy on the run beside the creature copy", function()
		local run = Clear(T, "A", "X")
		assert.equal("X", run.castCopy)
		assert.equal("A", run.copy)
	end)

	it("splits at the login when a cast comes from a new copy", function()
		local before = Clear(T, "A", "X")
		Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
		local run, closed = Run.Copy(db, T + 1302, "Y", "cast")
		assert.equal(before, closed)
		assert.equal(T + 1300, run.startAt)
		assert.equal("Y", run.castCopy)
		assert.is_nil(run.copy) -- the creature copy is still to come
	end)

	it("carries on after a login when the cast copy is the same", function()
		local before = Clear(T, "A", "X")
		Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
		local run, closed = Run.Copy(db, T + 1302, "X", "cast")
		assert.equal(before, run)
		assert.is_nil(closed)
	end)

	it("never compares a cast copy with a creature copy", function()
		local before = Clear(T, "A", "X")
		Run.Leave(db, T + 700)
		Run.Enter(db, T + 900, "Me", true, "maraudon") -- corpse run: resumes
		local run, closed = Run.Copy(db, T + 905, "A")
		assert.equal(before, run)
		assert.is_nil(closed)
		run, closed = Run.Copy(db, T + 906, "X", "cast")
		assert.equal(before, run)
		assert.is_nil(closed)
	end)

	it("joins a walked-back-in run on its first cast from the same copy", function()
		local before = Clear(T, "A", "X")
		Run.Leave(db, T + 700)
		local run = Run.Enter(db, T + 900, "Me", false, "maraudon") -- alive: a maybe
		assert.equal(before.id, run.maybe)
		local joined, closed, didJoin = Run.Copy(db, T + 902, "X", "cast")
		assert.is_true(didJoin)
		assert.is_nil(closed)
		assert.equal(before, joined)
		assert.equal(0, #db.runs)
	end)

	it("settles a walked-back-in run as new on a cast from another copy", function()
		Clear(T, "A", "X")
		Run.Leave(db, T + 700)
		local run = Run.Enter(db, T + 900, "Me", false, "maraudon")
		Run.Copy(db, T + 902, "Y", "cast")
		assert.is_nil(run.maybe)
		assert.equal(1, #db.runs)
	end)

	describe("after a long break", function()
		local HOUR = 3600

		it("marks a run closed while idle inside, not one closed outside", function()
			local inside = Clear(T, "A", "X")
			Run.CloseStale(db, T + 600 + HOUR)
			assert.is_true(inside.stale)
			local outside = Clear(T + 3 * HOUR, "B", "Z")
			Run.Leave(db, T + 3 * HOUR + 700)
			Run.CloseStale(db, T + 5 * HOUR)
			assert.is_nil(outside.stale)
		end)

		it("rejoins the run when the first cast is from the same copy", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Copy(db, T + 2, "X", "cast")
			Run.Copy(db, T + 5, "A")
			Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
			local before = db.open -- logged out at T + 200, pinged at work
			local away = 2 * HOUR
			Run.CloseStale(db, T + 200 + away) -- the load after the break
			local run = Run.Enter(db, T + 200 + away, "Me", false, "maraudon", true)
			assert.equal(before.id, run.maybe)
			local joined, _, didJoin = Run.Copy(db, T + 205 + away, "X", "cast")
			assert.is_true(didJoin)
			assert.equal(before, joined)
			assert.equal(db.open, before)
			-- The break is not run time: the clear runs on from where it stopped.
			Run.BossKill(db, T + 400 + away, ROTGRIP, "Rotgrip", route)
			Run.BossKill(db, T + 600 + away, PRINCESS, "Princess Theradras", route)
			assert.equal(600, before.clearAt)
			-- It still entered the instance at T (the hourly slot), and belongs to the
			-- session it carries on in, so the break is not in either session's runs.
			assert.equal(T, before.entryAt)
			assert.equal(db.session.id, before.session)
			assert.is_nil(before.stale)
		end)

		it("rejoins on the first loot from the same copy when no spell was cast", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Copy(db, T + 5, "A")
			Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
			local before = db.open
			Run.CloseStale(db, T + 200 + HOUR)
			Run.Enter(db, T + 200 + HOUR, "Me", false, "maraudon", true)
			local joined, _, didJoin = Run.Copy(db, T + 260 + HOUR, "A")
			assert.is_true(didJoin)
			assert.equal(before, joined)
		end)

		it("starts a new run when the first cast is from another copy", function()
			local before = Clear(T, "A", "X")
			Run.CloseStale(db, T + 600 + HOUR)
			local run = Run.Enter(db, T + 600 + HOUR, "Me", false, "maraudon", true)
			Run.Copy(db, T + 602 + HOUR, "Y", "cast")
			assert.is_nil(run.maybe)
			assert.equal(before, db.runs[#db.runs])
			assert.equal(T + 600 + HOUR, run.startAt)
		end)

		it("never offers a rejoin into another dungeon", function()
			Clear(T, "A", "X")
			Run.CloseStale(db, T + 600 + HOUR)
			local run = Run.Enter(db, T + 600 + HOUR, "Me", false, "brd")
			assert.is_nil(run.maybe)
		end)
	end)

	describe("review fixes", function()
		local HOUR = 3600

		it("reads the map id with the copy", function()
			local copy, map = ns.CopyID("Cast-3-4372-349-1234-8936-0A2B3C4D5E")
			assert.equal("1234", copy)
			assert.equal(349, map)
		end)

		it("ignores a cast from another map, as just after zoning out", function()
			local before = Clear(T, "A", "X")
			Run.Leave(db, T + 700)
			Run.Enter(db, T + 900, "Me", true, "maraudon") -- corpse run: resumes
			local run, closed = Run.Copy(db, T + 950, "OUTSIDE", "cast", 1)
			assert.equal(before, run)
			assert.is_nil(closed)
			assert.equal("X", run.castCopy)
			-- From Maraudon's own map (349) it still splits.
			local _, split = Run.Copy(db, T + 960, "Y", "cast", 349)
			assert.equal(before, split)
		end)

		it("ends the session it leaves at its last other run, or drops it", function()
			-- Session 1: run 1, then run 2 goes idle inside and is closed stale.
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Copy(db, T + 5, "A")
			Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
			Run.Leave(db, T + 300)
			Run.Enter(db, T + 400, "Me", false, "maraudon")
			Run.Copy(db, T + 405, "B") -- settles run 2 as new
			Run.BossKill(db, T + 600, GIZLOCK, "Tinkerer Gizlock", route)
			local first, second = db.runs[1], db.open
			local old = second.session
			Run.CloseStale(db, T + 600 + 2 * HOUR)
			Run.Enter(db, T + 600 + 2 * HOUR, "Me", false, "maraudon", true)
			Run.Copy(db, T + 605 + 2 * HOUR, "B")
			assert.equal(second, db.open)
			assert.are_not.equal(old, second.session)
			assert.equal(first.endAt, db.sessions[old].endAt)
		end)

		it("drops the session it leaves when that session had no other run", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Copy(db, T + 5, "A")
			Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
			local before = db.open
			local old = before.session
			Run.CloseStale(db, T + 200 + 2 * HOUR)
			Run.Enter(db, T + 200 + 2 * HOUR, "Me", false, "maraudon", true)
			Run.Copy(db, T + 205 + 2 * HOUR, "A")
			assert.equal(before, db.open)
			assert.is_nil(db.sessions[old])
		end)

		it("settles the run as new when the join is refused, and never errors", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Copy(db, T + 5, "A")
			Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
			Run.Leave(db, T + 300)
			local run = Run.Enter(db, T + 400, "Me", false, "maraudon")
			run.session = 99 -- a session the join cannot restore
			local same, closed, joined = Run.Copy(db, T + 405, "A")
			assert.equal(run, same)
			assert.is_nil(closed)
			assert.is_nil(joined)
			assert.is_nil(run.maybe)
		end)

		it("never offers a stale run again once settled as new", function()
			local stale = Clear(T, "A", "X")
			Run.CloseStale(db, T + 600 + HOUR)
			Run.Enter(db, T + 600 + HOUR, "Me", false, "maraudon", true)
			Run.Copy(db, T + 602 + HOUR, "Y", "cast")
			assert.is_nil(stale.stale)
		end)

		it("never offers a rejoin after more than a day", function()
			Clear(T, "A", "X")
			Run.CloseStale(db, T + 600 + HOUR)
			local run = Run.Enter(db, T + 600 + 26 * HOUR, "Me", false, "maraudon", true)
			assert.is_nil(run.maybe)
		end)
	end)
end)
