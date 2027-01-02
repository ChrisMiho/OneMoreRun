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

describe("Farm", function()
	local ns, Run, Farm, db
	local T = 1000000
	local HERB = { id = 8846, name = "Gromsblood", quality = 1, count = 2, value = 250, source = "herb" }

	before_each(function()
		ns = LoadModel()
		Run = ns.Run
		Farm = ns.Farm
		db = { runs = {} }
	end)

	local function pick(at)
		return Farm.Do(db, at, Run.Loot, HERB)
	end

	it("is off until started, and starting twice does nothing", function()
		assert.is_false(Farm.On(db))
		assert.is_true(Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater"))
		assert.is_nil(Farm.Start(db, T + 1, "Me", "zone:1449", "Un'Goro Crater"))
		assert.equal(1, db.session.id)
		assert.equal("Un'Goro Crater", ns.Data.Name("zone:1449", db))
	end)

	it("makes an entry on the first pickup, timed from the arrival", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		assert.is_nil(db.farm.run)
		pick(T + 300)
		local run = db.farm.run
		assert.is_true(run.world)
		assert.equal("zone:1449", run.dungeon)
		assert.equal(T, run.startAt)
		assert.equal(500, Run.Gold(run))
		assert.equal(300, Run.Duration(run, T + 300))
		assert.is_nil(db.open)
		assert.equal(0, #db.runs)
	end)

	it("makes nothing for a zone only passed through", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		Farm.Arrive(db, T + 60, "zone:1446", "Tanaris")
		Farm.Arrive(db, T + 120, "zone:1449", "Un'Goro Crater")
		assert.is_nil(db.farm.run)
		assert.equal(0, #(db.worldRuns or {}))
	end)

	it("keeps one entry per zone per session across a trip away", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		Farm.Arrive(db, T + 600, "zone:1446", "Tanaris")
		pick(T + 700)
		Farm.Arrive(db, T + 900, "zone:1449", "Un'Goro Crater")
		pick(T + 1000)
		local run = db.farm.run
		assert.equal("zone:1449", run.dungeon)
		assert.equal(1000, Run.Gold(run))
		assert.equal(600 + 100, Run.Duration(run, T + 1000)) -- two stays, not the gap
		assert.equal(1, #db.worldRuns)
		assert.equal("zone:1446", db.worldRuns[1].dungeon)
	end)

	it("leaves the dungeon run alone: a herb at the entrance, then back in", function()
		Run.Enter(db, T, "Me", false, "brd")
		Run.Copy(db, T + 5, "A")
		Run.BossKill(db, T + 60, 9019, "Emperor Dagran Thaurissan", {})
		Run.Leave(db, T + 300)
		Farm.Start(db, T + 310, "Me", "zone:1428", "Burning Steppes")
		pick(T + 320)
		assert.equal(1, db.open.id)
		assert.equal(0, #db.runs)
		Farm.Away(db, T + 400)
		local again = Run.Enter(db, T + 400, "Me", false, "brd")
		assert.equal(1, again.maybe)
		local joined, _, didJoin = Run.Copy(db, T + 410, "A")
		assert.is_true(didJoin)
		assert.equal(1, joined.id)
		assert.equal(0, Run.Gold(joined)) -- the herb is the zone's
		assert.equal(500, Run.Gold(db.farm.run))
	end)

	it("counts a stay once across a reload", function() -- Review Focus 1
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		Farm.Arrive(db, T + 400, "zone:1449", "Un'Goro Crater") -- the zone check after /reload
		pick(T + 500)
		assert.equal(500, Run.Duration(db.farm.run, T + 500))
	end)

	it("files pickups under an unknown zone rather than losing them", function() -- Review Focus 4
		Farm.Start(db, T, "Me", nil, nil)
		pick(T + 10)
		assert.equal(Farm.UNKNOWN, db.farm.run.dungeon)
		assert.equal("Unknown zone", ns.Data.Name(Farm.UNKNOWN, db))
	end)

	it("stops, parks the entry and reports what the farm made", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		local entries = Farm.Stop(db, T + 400)
		assert.is_false(Farm.On(db))
		assert.equal(1, #entries)
		assert.equal(400, Run.Duration(entries[1], T + 9999))
		assert.equal(1, #db.worldRuns)
		assert.is_nil(db.instances)
	end)

	it("puts the dungeon run back when the credited function throws", function()
		local open = Run.Enter(db, T, "Me", false, "brd")
		Run.Leave(db, T + 10)
		Farm.Start(db, T + 20, "Me", "zone:1428", "Burning Steppes")
		assert.has_error(function() Farm.Do(db, T + 30, function() error("boom") end) end)
		assert.equal(open, db.open)
	end)

	it("drops an entry with nothing in it, and keeps the fight under way when leaving", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		Farm.Do(db, T + 10, Run.CombatStart)
		Farm.Arrive(db, T + 40, "zone:1446", "Tanaris")
		assert.equal(30, db.farm.run.combat)
		assert.is_nil(db.farm.run.combatSince)
		pick(T + 50)
		assert.equal("zone:1446", db.farm.run.dungeon)
		assert.equal(0, #(db.worldRuns or {}))
		assert.is_nil(db.instances)
	end)

	it("carries on the zone's entry when started again in the session", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 100)
		Farm.Stop(db, T + 200)
		assert.is_nil(Farm.Stop(db, T + 201))
		Farm.Start(db, T + 500, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 600)
		assert.equal(0, #db.worldRuns)
		assert.is_nil(db.farm.run.endAt)
		assert.equal(1000, Run.Gold(db.farm.run))
		assert.equal(300, Run.Duration(db.farm.run, T + 600))
	end)

	it("reports only what this farm touched, largest first", function()
		Farm.Start(db, T, "Me", "zone:1446", "Tanaris")
		pick(T + 10)
		Farm.Stop(db, T + 20)
		Farm.Start(db, T + 100, "Me", "zone:1428", "Burning Steppes")
		pick(T + 110)
		Farm.Arrive(db, T + 120, "zone:1449", "Un'Goro Crater")
		pick(T + 130)
		pick(T + 140)
		local entries = Farm.Stop(db, T + 200)
		assert.equal(2, #entries)
		assert.equal("zone:1449", entries[1].dungeon)
		assert.equal("zone:1428", entries[2].dungeon)
	end)

	it("credits nothing with the farm off or inside an instance", function()
		assert.is_nil(pick(T))
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		Farm.Away(db, T + 10)
		assert.is_nil(pick(T + 20))
		assert.is_nil(db.farm.run)
	end)

	it("never gives a split dungeon run the number of a zone entry", function()
		Run.Enter(db, T, "Me", false, "brd")
		Run.Copy(db, T + 5, "A") -- a corpse with nothing on it
		Run.Leave(db, T + 10)
		Farm.Start(db, T + 20, "Me", "zone:1428", "Burning Steppes")
		pick(T + 30)
		Farm.Away(db, T + 40)
		Run.Enter(db, T + 40, "Me", false, "brd")
		local run = Run.Copy(db, T + 50, "B") -- the empty run is dropped
		assert.are_not.equal(db.farm.run.id, run.id)
		assert.is_true(db.runSeq >= db.farm.run.id)
	end)
end)
