describe("Run groundwork", function()
	local ns, Run, db
	local T = 1000000
	before_each(function()
		ns = LoadModel()
		Run = ns.Run
		db = { runs = {} }
	end)

	it("makes a blank run without touching the open run or the reset flag", function()
		local open = Run.Enter(db, T, "Me", false, "brd")
		db.resetSeen = true
		local blank = Run.Blank(db, T + 10, "Me", "zone:1449")
		assert.equal(open, db.open)
		assert.is_true(db.resetSeen)
		assert.equal(open.id + 1, blank.id)
		assert.equal(open.session, blank.session)
		assert.equal("zone:1449", blank.dungeon)
	end)

	it("times a world run by its stays, not from start to end", function()
		local run = Run.Blank(db, T, "Me", "zone:1449")
		run.world, run.stays, run.inside, run.lastEntryAt = true, 600, true, T + 5000
		assert.equal(660, Run.Duration(run, T + 5060))
		assert.equal(660, Run.Time(run, T + 5060))
		run.inside = false
		assert.equal(600, Run.Duration(run, T + 9000))
	end)

	it("never splits or settles a world run by a copy id", function()
		local run = Run.Blank(db, T, "Me", "zone:1449")
		run.world, run.inside, run.lastEntryAt = true, true, T + 100
		db.open = run
		Run.Copy(db, T + 110, "A")
		local same, closed = Run.Copy(db, T + 120, "B")
		assert.equal(run, same)
		assert.is_nil(closed)
		assert.is_nil(run.copy)
		assert.is_nil(db.loose)
	end)
end)
