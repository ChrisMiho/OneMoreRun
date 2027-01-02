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

	-- Farms a zone and then a dungeon in session 1, idles inside it, and comes back to
	-- the same copy in session 2, which rejoins the dungeon run.
	local function rejoin(stop)
		Run.Enter(db, T, "Me", false, "wc")
		Run.BossKill(db, T + 10, 3654, "Mutanus the Devourer", {})
		Run.Leave(db, T + 20)
		Farm.Start(db, T + 30, "Me", "zone:1428", "Burning Steppes")
		pick(T + 100)
		if stop then
			Farm.Stop(db, T + 200)
		else
			Farm.Away(db, T + 200)
		end
		Run.Enter(db, T + 200, "Me", false, "brd")
		Run.Copy(db, T + 210, "A")
		Run.BossKill(db, T + 220, 9019, "Emperor Dagran Thaurissan", {})
		assert.is_true(Run.CloseStale(db, T + 5000).stale)
		Run.Enter(db, T + 5000, "Me", false, "brd")
		local joined, _, didJoin = Run.Copy(db, T + 5010, "A")
		assert.is_true(didJoin)
		assert.equal(2, joined.session)
	end

	it("keeps a session's end at its zone entry when its dungeon run is rejoined later", function()
		rejoin(true)
		assert.equal(1, db.worldRuns[1].session)
		assert.equal(T + 200, db.sessions[1].endAt) -- not T + 20, the other dungeon run's end
	end)

	it("counts the open zone entry too when a dungeon run leaves its session", function()
		rejoin(false)
		assert.equal(1, db.farm.run.session)
		assert.equal(T + 100, db.sessions[1].endAt) -- the last thing it recorded
	end)

	it("keeps a session that holds only a zone entry when its dungeon run is rejoined later", function()
		Farm.Start(db, T, "Me", "zone:1428", "Burning Steppes")
		pick(T + 100)
		Farm.Stop(db, T + 200)
		Run.Enter(db, T + 210, "Me", false, "brd")
		Run.Copy(db, T + 220, "A")
		Run.BossKill(db, T + 230, 9019, "Emperor Dagran Thaurissan", {})
		Run.CloseStale(db, T + 5000)
		Run.Enter(db, T + 5000, "Me", false, "brd")
		local _, _, didJoin = Run.Copy(db, T + 5010, "A")
		assert.is_true(didJoin)
		assert.equal(T + 200, db.sessions[1].endAt)
	end)

	it("does not join back across an ended session once the new one has a zone entry", function()
		for _, stop in ipairs({ false, true }) do
			db = { runs = {} }
			Run.Enter(db, T, "Me", false, "brd")
			Run.Copy(db, T + 5, "A")
			Run.BossKill(db, T + 60, 9019, "Emperor Dagran Thaurissan", {})
			Run.Leave(db, T + 300)
			Run.EndSession(db, T + 310)
			local run = Run.Enter(db, T + 400, "Me", false, "brd")
			assert.equal(1, run.maybe)
			Run.Leave(db, T + 420)
			Farm.Start(db, T + 430, "Me", "zone:1428", "Burning Steppes")
			pick(T + 440)
			if stop then
				Farm.Stop(db, T + 500)
			else
				Farm.Away(db, T + 500)
			end
			Run.Enter(db, T + 500, "Me", false, "brd")
			assert.is_nil(Run.Join(db, T + 505))
			local same, _, didJoin = Run.Copy(db, T + 510, "A")
			assert.is_nil(didJoin)
			assert.equal(run, same)
			assert.equal(1, #db.runs)
			assert.equal(2, db.session.id)
			assert.equal(2, db.sessionSeq)
			assert.is_table(db.sessions[2])
			assert.equal(T + 310, db.sessions[1].endAt)
		end
	end)

	it("starts a new entry when the session is no longer the open entry's", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 100)
		Run.EndSession(db, T + 200)
		Run.Session(db, T + 300)
		pick(T + 400)
		local old, run = db.worldRuns[1], db.farm.run
		assert.equal(1, old.session)
		assert.equal(2, run.session)
		assert.equal(500, Run.Gold(run))
		assert.equal(100, Run.Duration(old, T + 400)) -- to its last pickup
		assert.equal(100, Run.Duration(run, T + 400)) -- from the new session, no second counted twice
	end)

	it("starts the new session's entry now when the pickup starts the session", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 100)
		Run.EndSession(db, T + 200)
		pick(T + 400)
		assert.equal(2, db.farm.run.session)
		assert.equal(T + 400, db.sessions[2].startAt)
		assert.equal(0, Run.Duration(db.farm.run, T + 400))
	end)

	it("gives another character its own entry for the same zone", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 100)
		Farm.Stop(db, T + 200)
		Farm.Start(db, T + 300, "Alt", "zone:1449", "Un'Goro Crater")
		pick(T + 400)
		assert.equal("Alt", db.farm.run.char)
		assert.equal(500, Run.Gold(db.farm.run))
		assert.equal(1, #db.worldRuns)
		assert.equal("Me", db.worldRuns[1].char)
		Farm.Stop(db, T + 500)
		Farm.Start(db, T + 600, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 700)
		assert.equal("Me", db.farm.run.char)
		assert.equal(1000, Run.Gold(db.farm.run))
	end)

	it("learns a zone's name that becomes readable after the arrival", function()
		Farm.Start(db, T, "Me", "zone:1449", nil)
		Farm.Arrive(db, T + 60, "zone:1449", "Un'Goro Crater")
		assert.equal("Un'Goro Crater", ns.Data.Name("zone:1449", db))
		assert.equal(T, db.farm.zoneAt)
	end)

	it("stops a forgotten farm at the last thing recorded", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		assert.is_nil(Farm.Idle(db, T + 300 + Run.STALE))
		local entries = Farm.Idle(db, T + 301 + Run.STALE)
		assert.equal(300, Run.Duration(entries[1], T + 99999))
		assert.is_false(Farm.On(db))
		assert.is_nil(db.session)
		assert.equal(T + 300, db.sessions[1].endAt)
	end)

	it("stops a farm another character left on", function() -- Review Focus 5
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		local entries = Farm.Login(db, T + 400, "Alt")
		assert.equal(1, #entries)
		assert.equal(300, Run.Duration(entries[1], T + 99999)) -- to the last pickup
		assert.is_false(Farm.On(db))
		assert.is_nil(Farm.Do(db, T + 410, Run.Loot, HERB))
		assert.equal(500, Run.Gold(db.worldRuns[1]))
	end)

	it("keeps the farm on at the same character's login, unless it sat idle", function()
		assert.is_nil(Farm.Login(db, T, "Me"))
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		assert.is_nil(Farm.Login(db, T + 400, "Me"))
		assert.is_true(Farm.On(db))
		assert.equal(1, #Farm.Login(db, T + 301 + Run.STALE, "Me"))
		assert.is_false(Farm.On(db))
		assert.is_nil(db.session)
	end)

	it("ends the farm with the session", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		local id, entries = Farm.EndSession(db, T + 400)
		assert.equal(1, id)
		assert.equal(1, #entries)
		assert.is_false(Farm.On(db))
		assert.equal(400, Run.Duration(entries[1], T + 99999))
		assert.equal(T + 400, db.sessions[1].endAt)
		assert.is_nil(Farm.EndSession(db, T + 500))
	end)

	it("never runs a stay past the end of a session that had gone quiet", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 300)
		local _, entries = Farm.EndSession(db, T + 86400)
		assert.equal(300, Run.Duration(entries[1], T + 99999))
		assert.equal(T + 300, db.sessions[1].endAt)
	end)

	it("says what the flag does", function()
		assert.equal("start", Farm.Flag(db, T, true))
		assert.equal("none", Farm.Flag(db, T, false))
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		assert.equal("end", Farm.Flag(db, T, true))
		assert.equal("end", Farm.Flag(db, T + 86400, false)) -- a farm still on
		Farm.Stop(db, T + 10) -- the session is still live
		assert.equal("end", Farm.Flag(db, T + 10, true))
		assert.equal("end", Farm.Flag(db, T + Run.SESSION_GAP, true))
	end)

	it("treats a session gone quiet as not running", function()
		Run.Enter(db, T, "Me", false, "brd")
		Run.Leave(db, T + 10)
		local later = T + 11 + Run.SESSION_GAP
		assert.is_not_nil(db.session)
		assert.equal("start", Farm.Flag(db, later, true))
		assert.equal("none", Farm.Flag(db, later, false))
	end)

	it("marks a dungeon run stale when the farm idles with the player inside it", function()
		Farm.Start(db, T, "Me", "zone:1428", "Burning Steppes")
		pick(T + 100)
		Farm.Away(db, T + 200)
		local run = Run.Enter(db, T + 200, "Me", false, "brd")
		Run.Copy(db, T + 210, "A")
		Run.BossKill(db, T + 220, 9019, "Emperor Dagran Thaurissan", {})
		assert.is_not_nil(Farm.Idle(db, T + 5000))
		assert.is_nil(db.open)
		assert.is_true(run.stale)
		assert.is_nil(db.carryEntry)
		assert.equal(T + 220, db.sessions[1].endAt)
	end)

	it("counts only coin a loot window claimed", function()
		assert.equal(0, Farm.Coin(nil))
		assert.equal(0, Farm.Coin({}))
		assert.equal(350, Farm.Coin({ mob = 300, box = 50 }))
	end)

	it("knows whether the zone already has its open entry", function()
		assert.is_false(Farm.Has(db))
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		assert.is_false(Farm.Has(db)) -- nothing picked up yet
		pick(T + 10)
		assert.is_true(Farm.Has(db))
		local run, seq = db.farm.run, db.runSeq
		Farm.Arrive(db, T + 20, "zone:1446", "Tanaris")
		assert.is_false(Farm.Has(db)) -- the open entry is the last zone's
		assert.equal(run, db.farm.run)
		assert.equal(seq, db.runSeq)
		Farm.Arrive(db, T + 30, "zone:1449", "Un'Goro Crater")
		assert.is_true(Farm.Has(db))
		Farm.Away(db, T + 40)
		assert.is_false(Farm.Has(db))
	end)

	it("has no entry for another session or character", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		pick(T + 10)
		db.session = { id = 99, startAt = T + 20 }
		assert.is_false(Farm.Has(db))
		db.session = { id = db.farm.run.session, startAt = T }
		assert.is_true(Farm.Has(db))
		db.farm.char = "Alt"
		assert.is_false(Farm.Has(db))
	end)

	it("keys a zone by its map id, or by a name it has learned", function()
		assert.is_nil(Farm.KeyFor(db, nil, nil))
		assert.equal("zone:1446", Farm.KeyFor(db, 1446, "Tanaris"))
		assert.equal("zone:Tanaris", Farm.KeyFor(db, nil, "Tanaris"))
		ns.Data.LearnName(db, "zone:Tanaris", "Tanaris")
		ns.Data.LearnName(db, "zone:1446", "Tanaris")
		ns.Data.LearnName(db, "i999", "Silithus") -- a learned dungeon is no zone
		assert.equal("zone:1446", Farm.KeyFor(db, nil, "Tanaris"))
		assert.equal("zone:Silithus", Farm.KeyFor(db, nil, "Silithus"))
	end)

	it("keeps the zone the farm is in when only its name is readable", function()
		ns.Data.LearnName(db, "zone:1", "Dalaran")
		Farm.Start(db, T, "Me", "zone:2", "Dalaran") -- two maps with one name
		assert.equal("zone:2", Farm.KeyFor(db, nil, "Dalaran"))
		Farm.Arrive(db, T + 10, "zone:3", "Tanaris")
		assert.equal("zone:1", Farm.KeyFor(db, nil, "Dalaran"))
	end)
end)
