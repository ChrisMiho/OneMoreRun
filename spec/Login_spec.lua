-- Logging in (or /reload) while inside a dungeon. Someone else in the party can
-- reset the instance while the player is logged out inside; the game then puts
-- them straight into the party's new copy, with no exit and no reset message.
-- The first zone check after a login counts as walking in again, so the usual
-- evidence (a new copy, a boss killed again) splits the run at the login.
describe("Logging in inside a dungeon", function()
	local ns, Run, db, route
	local T = 1000000
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201

	before_each(function()
		ns = LoadModel()
		Run = ns.Run
		db = { runs = {} }
		route = ns.Data.Route(db, "maraudon")
	end)

	-- A full Maraudon clear in copy "A", the player still inside at the end.
	local function Clear()
		Run.Enter(db, T, "Me", false, "maraudon")
		Run.Copy(db, T + 5, "A")
		Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, T + 400, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, T + 600, PRINCESS, "Princess Theradras", route)
		return db.open
	end

	it("never starts a run by itself", function()
		local before = Clear()
		local run, what, closed = Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
		assert.equal("login", what)
		assert.equal(before, run)
		assert.is_nil(closed)
		assert.equal(0, #db.runs)
		assert.equal(T + 1300, run.lastEntryAt)
	end)

	it("splits at the login when a creature from a new copy is looted", function()
		local before = Clear()
		Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
		local run, closed = Run.Copy(db, T + 1400, "B")
		assert.equal(before, closed)
		assert.equal(3, #closed.kills)
		assert.equal(T + 1300, run.startAt)
		assert.equal("B", run.copy)
		assert.equal(0, #run.kills)
	end)

	it("splits at the login when a boss the run killed is pulled again", function()
		local before = Clear()
		Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
		local run, closed = Run.BossStart(db, T + 1500, GIZLOCK)
		assert.equal(before, closed)
		assert.equal(T + 1300, run.startAt)
		local _, kill = Run.BossKill(db, T + 1550, GIZLOCK, "Tinkerer Gizlock", route)
		assert.is_not_nil(kill)
		assert.equal(1, #db.open.kills)
	end)

	it("carries on after a /reload in the same copy", function()
		local before = Clear()
		Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
		local run, closed = Run.Copy(db, T + 1310, "A")
		assert.equal(before, run)
		assert.is_nil(closed)
		assert.equal(0, #db.runs)
	end)

	it("still treats a kill reported again just after a /reload as the same kill", function()
		Run.Enter(db, T, "Me", false, "maraudon")
		Run.Copy(db, T + 5, "A")
		Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Enter(db, T + 205, "Me", false, "maraudon", true)
		local run, kill, closed = Run.BossKill(db, T + 210, GIZLOCK, "Tinkerer Gizlock", route)
		assert.is_nil(kill)
		assert.is_nil(closed)
		assert.equal(1, #run.kills)
	end)

	it("changes nothing on an ordinary zone check inside", function()
		local before = Clear()
		local run, what = Run.Enter(db, T + 1300, "Me", false, "maraudon")
		assert.equal("same", what)
		assert.equal(before, run)
		assert.equal(T, run.lastEntryAt)
		local _, closed = Run.Copy(db, T + 1400, "B")
		assert.is_nil(closed)
	end)

	it("ends the split run when it was last seen, not across the time logged out", function()
		local before = Clear() -- last touched at T + 600
		Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
		local _, closed = Run.Copy(db, T + 1400, "B")
		assert.equal(before, closed)
		assert.equal(T + 600, closed.endAt)
		assert.equal(600, Run.Duration(closed))
	end)

	it("ends the split run after a corpse run, not at the earlier death's exit", function()
		Run.Enter(db, T, "Me", false, "maraudon")
		Run.Copy(db, T + 5, "A")
		Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route)
		Run.Leave(db, T + 300) -- died and released
		Run.Enter(db, T + 400, "Me", true, "maraudon") -- ran back as a ghost
		Run.BossKill(db, T + 600, ROTGRIP, "Rotgrip", route)
		Run.BossKill(db, T + 800, PRINCESS, "Princess Theradras", route)
		Run.Enter(db, T + 1500, "Me", false, "maraudon", true)
		local _, closed = Run.Copy(db, T + 1600, "B")
		assert.equal(T + 800, closed.endAt)
	end)

	it("never splits on a kill reported late after a /reload, only on a pull", function()
		Run.Enter(db, T, "Me", false, "maraudon")
		Run.Copy(db, T + 5, "A")
		Run.BossKill(db, T + 200, GIZLOCK, "Tinkerer Gizlock", route, true) -- corpse seen
		Run.Enter(db, T + 230, "Me", false, "maraudon", true) -- /reload
		local run, kill, closed = Run.BossKill(db, T + 290, GIZLOCK, "Tinkerer Gizlock", route)
		assert.is_nil(kill)
		assert.is_nil(closed)
		assert.equal(0, #db.runs)
		assert.equal(1, #run.kills)
	end)

	it("keeps the run number when the split run had nothing in it", function()
		Run.Enter(db, T, "Me", false, "brd")
		local id = db.open.id
		Run.Enter(db, T + 100, "Me", false, "brd", true)
		local run, closed = Run.SplitHere(db, T + 110)
		assert.is_nil(closed) -- nothing happened in it: dropped
		assert.equal(id, run.id)
		assert.equal(0, #db.runs)
	end)

	describe("/stackin split", function()
		it("splits at the login when the player says this instance is new", function()
			local before = Clear()
			Run.Enter(db, T + 1300, "Me", false, "maraudon", true)
			local run, closed = Run.SplitHere(db, T + 1320)
			assert.equal(before, closed)
			assert.equal(T + 600, closed.endAt) -- last seen before logging out
			assert.equal(3, #closed.kills)
			assert.equal(T + 1300, run.startAt)
			assert.equal(0, #run.kills)
			assert.equal(before.id + 1, run.id)
		end)

		it("splits at walking back in when the reset message was missed", function()
			local before = Clear()
			Run.Leave(db, T + 700)
			-- Walked back in as a ghost: a corpse run resumes the same run.
			Run.Enter(db, T + 900, "Me", true, "maraudon")
			local run, closed = Run.SplitHere(db, T + 910)
			assert.equal(before, closed)
			assert.equal(T + 700, closed.endAt)
			assert.equal(T + 900, run.startAt)
		end)

		it("refuses outside the dungeon", function()
			Clear()
			Run.Leave(db, T + 700)
			local run, why = Run.SplitHere(db, T + 710)
			assert.is_nil(run)
			assert.equal("outside", why)
			assert.equal(0, #db.runs)
		end)

		it("refuses when the run already started at this entry", function()
			Clear()
			local run, why = Run.SplitHere(db, T + 700)
			assert.is_nil(run)
			assert.equal("start", why)
			assert.equal(0, #db.runs)
		end)

		it("refuses with no open run", function()
			local run, why = Run.SplitHere(db, T)
			assert.is_nil(run)
			assert.equal("outside", why)
		end)
	end)
end)
