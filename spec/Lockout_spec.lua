describe("Lockout", function()
	local ns, Run, Lockout, db
	local T = os.time({ year = 2026, month = 1, day = 5, hour = 20 })
	local TONIGHT = { 0, 907, 1728, 2554, 3330 }

	before_each(function()
		ns = LoadModel()
		Run, Lockout = ns.Run, ns.Lockout
		db = { runs = {}, instances = {}, blocks = {}, lastInstance = {} }
	end)

	local function run(startAt, char)
		Run.Enter(db, startAt, char or "Me", false)
		Run.Money(db, startAt + 60, 1000, false) -- a run with no loot is not saved
		Run.Leave(db, startAt + 90)
		Run.Finish(db)
	end

	local function tonight(char)
		for _, offset in ipairs(TONIGHT) do
			run(T + offset, char)
		end
	end

	it("tonight caps", function()
		tonight()
		local state = Lockout.State(db, T + 3400, "Me")
		assert.equal(5, state.used)
		assert.is_true(state.capped)
		assert.equal(T + 90 + 3600, state.nextAt) -- an hour after the first run was left
		assert.equal(5, #state.slots)
		assert.equal("Maraudon", state.slots[1].name)
	end)

	it("frees an hour after the instance was left", function()
		tonight()
		assert.equal(5, Lockout.State(db, T + 3601, "Me").used)
		local state = Lockout.State(db, T + 3691, "Me")
		assert.equal(4, state.used)
		assert.is_false(state.capped)
		assert.is_nil(state.nextAt)
		assert.equal(0, Lockout.State(db, T + 20000, "Me").used)
	end)

	it("counts per character", function()
		run(T, "Me")
		run(T + 100, "Alt")
		run(T + 200, "Me")
		run(T + 300, "Alt")
		run(T + 400, "Alt")
		assert.equal(2, Lockout.State(db, T + 500, "Me").used)
		assert.equal(3, Lockout.State(db, T + 500, "Alt").used)
	end)

	it("does not count a re-entry", function()
		Run.Enter(db, T, "Me", false)
		Run.Leave(db, T + 60)
		Run.Enter(db, T + 120, "Me", true)
		assert.equal(1, Lockout.State(db, T + 200, "Me").used)
	end)

	it("counts raids once", function()
		assert.is_true(Lockout.Note(db, T, "Me", "Molten Core"))
		assert.is_false(Lockout.Note(db, T + 60, "Me", "Molten Core"))
		Lockout.Reset(db, "Molten Core")
		assert.is_true(Lockout.Note(db, T + 120, "Me", "Molten Core"))
		assert.is_true(Lockout.Note(db, T + 180, "Me", "Onyxia's Lair"))
		local state = Lockout.State(db, T + 200, "Me")
		assert.equal(3, state.used)
		assert.equal("Molten Core", state.slots[1].name)
		assert.equal("Onyxia's Lair", state.slots[3].name)
	end)

	it("keeps only the last hour's entries, oldest first, from runs, raids and the open run", function()
		run(T - 9000, "Me")
		run(T - 5000, "Alt")
		run(T - 3700, "Me") -- freed before now
		Lockout.Note(db, T - 3000, "Me", "Molten Core")
		run(T - 2000, "Alt")
		run(T - 1500, "Me")
		Lockout.Note(db, T - 1000, "Me", "Onyxia's Lair")
		run(T - 400, "Me")
		Run.Enter(db, T - 100, "Me", false)
		local state = Lockout.State(db, T, "Me")
		assert.equal(5, state.used)
		assert.is_true(state.capped)
		assert.equal(T - 3000 + 3600, state.nextAt)
		-- A raid has no exit time: it counts from its entry. A run counts from its exit
		-- (90 s in), and the open run, still inside, from now.
		local want = {
			{ T - 3000, T - 3000, "Molten Core" }, { T - 1500, T - 1410, "Maraudon" },
			{ T - 1000, T - 1000, "Onyxia's Lair" }, { T - 400, T - 310, "Maraudon" },
			{ T - 100, T, "Maraudon", true },
		}
		for i, w in ipairs(want) do
			assert.same({ at = w[1], leftAt = w[2], freesAt = w[2] + 3600, name = w[3], inside = w[4] }, state.slots[i])
		end
		assert.equal(1, Lockout.State(db, T, "Alt").used)
		-- An entry after `now` is not counted yet.
		assert.equal(3, Lockout.State(db, T - 1200, "Me").used)
		assert.same({ T - 9000, T - 3700, T - 3000, T - 1500, T - 1000, T - 400, T - 100 }, Lockout.Entries(db, "Me"))
	end)

	it("merges blocks close together", function()
		assert.is_true(Lockout.Block(db, T, "Me"))
		assert.is_false(Lockout.Block(db, T + 30, "Me"))
		assert.equal(1, #db.blocks)
		assert.is_true(Lockout.Block(db, T + 150, "Me"))
		assert.equal(2, #db.blocks)
	end)

	it("prunes old instance entries and keeps blocks", function()
		Lockout.Note(db, T, "Me", "Molten Core")
		Lockout.Block(db, T, "Me")
		Lockout.Prune(db, T + 7201)
		assert.equal(0, #db.instances)
		assert.equal(1, #db.blocks)
	end)

	it("ignores an entry with no character or name", function()
		assert.is_false(Lockout.Note(db, T, nil, "Onyxia's Lair"))
		assert.is_false(Lockout.Note(db, T, "Me", nil))
		assert.is_false(Lockout.Block(db, T, nil))
		assert.equal(0, #db.instances)
		assert.equal(0, #db.blocks)
		assert.is_nil(next(db.lastInstance))
	end)

	it("does not note a dungeon, which its runs already count", function()
		assert.is_false(Lockout.Note(db, T, "Me", "Maraudon"))
		assert.is_false(Lockout.Note(db, T, "Me", "Blackrock Depths"))
		assert.equal(0, #db.instances)
		run(T, "Me")
		assert.equal(1, Lockout.State(db, T + 100, "Me").used)
	end)

	it("copes with a save that has no lists", function()
		db.instances, db.blocks, db.lastInstance = nil, nil, nil
		assert.equal(0, Lockout.State(db, T, "Me").used)
		assert.is_true(Lockout.Note(db, T, "Me", "Onyxia's Lair"))
	end)

	describe("Pace", function()
		it("works out tonight's cycles", function()
			tonight()
			local pace = Lockout.Pace(db, db.session.id, T + 4000)
			local runs = ns.Stats.Runs(db, db.session.id)
			assert.equal(5, pace.runs)
			assert.equal(907, pace.cycles[runs[1].id])
			assert.equal(821, pace.cycles[runs[2].id])
			assert.equal(826, pace.cycles[runs[3].id])
			assert.equal(776, pace.cycles[runs[4].id])
			assert.is_nil(pace.cycles[runs[5].id])
			assert.equal(832.5, pace.avgCycle)
		end)

		it("gives runs per hour from the session's elapsed time", function()
			tonight()
			local now = T + 4000
			local pace = Lockout.Pace(db, db.session.id, now)
			local stats = ns.Stats.Compute(db, now, db.session.id, { noLoot = true })
			assert.is_true(stats.elapsed > 0)
			assert.equal(stats.runs / (stats.elapsed / 3600), pace.perHour)
		end)

		it("measures the wait after a block", function()
			tonight()
			Lockout.Block(db, T + 3500, "Me")
			Lockout.Block(db, T + 3600, "Alt")
			run(T + 3800, "Me")
			local pace = Lockout.Pace(db, db.session.id, T + 4000)
			local runs = ns.Stats.Runs(db, db.session.id)
			assert.equal(300, pace.waits[runs[6].id])
			assert.is_nil(pace.waits[runs[5].id])
			assert.is_true(pace.capped)
			assert.equal(1, pace.blocks)
			assert.equal(300, pace.waited)
		end)

		it("stays capped when the block has no next run", function()
			tonight()
			Lockout.Block(db, T + 3500, "Me")
			local pace = Lockout.Pace(db, db.session.id, T + 5000)
			assert.is_true(pace.capped)
			assert.equal(1, pace.blocks)
			assert.equal(0, pace.waited)
		end)

		it("stays capped after the next session starts", function()
			tonight()
			local id = db.session.id
			Lockout.Block(db, T + 3500, "Me")
			run(T + 9000, "Me")
			assert.are_not.equal(id, db.session.id)
			local pace = Lockout.Pace(db, id, T + 9500)
			assert.is_true(pace.capped)
			assert.equal(1, pace.blocks)
		end)

		it("ignores another character's block after the last run", function()
			tonight()
			Lockout.Block(db, T + 3500, "Alt")
			local pace = Lockout.Pace(db, db.session.id, T + 4000)
			assert.is_false(pace.capped)
			assert.equal(0, pace.blocks)
		end)

		it("does not count a block an hour after the last start", function()
			tonight()
			Lockout.Block(db, T + 3330 + Lockout.WINDOW + 60, "Me")
			local pace = Lockout.Pace(db, db.session.id, T + 9000)
			assert.is_false(pace.capped)
			assert.equal(0, pace.blocks)
		end)

		it("keeps cycles inside their session", function()
			run(T, "Me")
			run(T + 900, "Me")
			run(T + 20000, "Me")
			local pace = Lockout.Pace(db, nil, T + 21000)
			local runs = ns.Stats.Runs(db)
			assert.equal(3, pace.runs)
			assert.equal(900, pace.cycles[runs[1].id])
			assert.is_nil(pace.cycles[runs[2].id])
			assert.is_nil(pace.cycles[runs[3].id])
			assert.equal(900, pace.avgCycle)
		end)

		-- Three sessions, two characters, blocks for both, an open run last.
		local function farm()
			run(T, "Me"); Lockout.Block(db, T + 300, "Alt"); Lockout.Block(db, T + 500, "Me")
			run(T + 800, "Me"); Lockout.Block(db, T + 1000, "Alt")
			run(T + 1600, "Alt"); Lockout.Block(db, T + 2000, "Me")
			run(T + 2400, "Me"); Lockout.Block(db, T + 2500, "Me")
			run(T + 4500, "Alt"); Lockout.Block(db, T + 4800, "Me")
			run(T + 5000, "Me"); Lockout.Block(db, T + 5200, "Me")
			run(T + 5600, "Alt"); Lockout.Block(db, T + 5700, "Alt")
			run(T + 20000, "Me")
			Run.Enter(db, T + 21000, "Me", false)
			return ns.Stats.Runs(db)
		end

		local function check(pace, runs, want)
			for i, r in ipairs(runs) do
				assert.equal(want.cycles[i], pace.cycles[r.id], "cycle " .. i)
				assert.equal(want.waits[i], pace.waits[r.id], "wait " .. i)
			end
			assert.equal(want.blocks, pace.blocks)
			assert.equal(want.waited, pace.waited)
			assert.equal(want.blocks > 0, pace.capped)
			assert.equal(want.avgCycle, pace.avgCycle)
			assert.equal(want.runs, pace.runs)
		end

		it("adds up every session, ending a trailing block at the next start", function()
			local runs = farm()
			assert.equal(9, #runs)
			assert.equal(3, runs[9].session)
			-- Me's block at +5200 falls after Me's next start (+5000): no session counts it.
			check(Lockout.Pace(db, nil, T + 21100), runs, {
				cycles = { 800, 800, 800, nil, 500, 600, nil, 1000, nil },
				waits = { nil, 300, 600, 400, nil, 200, nil, nil, nil },
				blocks = 6, waited = 1500, avgCycle = 750, runs = 9,
			})
		end)

		it("keeps one session's figures to that session", function()
			local runs = farm()
			check(Lockout.Pace(db, runs[1].session, T + 21100), runs, {
				cycles = { 800, 800, 800 },
				waits = { nil, 300, 600, 400 },
				blocks = 5, waited = 1300, avgCycle = 800, runs = 4,
			})
			check(Lockout.Pace(db, runs[5].session, T + 21100), runs, {
				cycles = { nil, nil, nil, nil, 500, 600 },
				waits = { nil, nil, nil, nil, nil, 200 },
				blocks = 2, waited = 200, avgCycle = 550, runs = 3,
			})
		end)

		it("copes with a save that has no blocks or instances", function()
			tonight()
			db.blocks, db.instances = nil, nil
			local pace = Lockout.Pace(db, db.session.id, T + 4000)
			assert.is_false(pace.capped)
			assert.equal(0, pace.blocks)
			assert.equal(0, pace.waited)
			assert.is_nil(next(pace.waits))
		end)
	end)
	describe("a run the model discards", function()
		it("still used an instance slot", function()
			Run.Enter(db, T, "Me", false)
			Run.Leave(db, T + 30)
			assert.is_nil(Run.Finish(db)) -- nothing happened: not filed
			local state = Lockout.State(db, T + 100, "Me")
			assert.equal(1, state.used)
			assert.equal("Maraudon", state.slots[1].name)
			assert.equal(T, state.slots[1].at)
		end)

		it("does not double count a run that is kept", function()
			run(T, "Me")
			assert.equal(1, Lockout.State(db, T + 100, "Me").used)
			assert.equal(0, #db.instances)
		end)
	end)
	-- The hour runs from when the player last left an instance, not from walking in:
	-- an instance stays theirs while they are in it. Nova Instance Tracker counts the
	-- same way, and a player's logged timeline shows the hour starting at the exit.
	describe("the hour from leaving", function()
		it("holds a slot until an hour after the player left", function()
			run(T) -- in at T, out at T + 90
			local state = Lockout.State(db, T + 3650, "Me")
			assert.equal(1, state.used)
			assert.equal(T + 90 + 3600, state.slots[1].freesAt)
			assert.equal(T + 90, state.slots[1].leftAt)
			assert.equal(0, Lockout.State(db, T + 3691, "Me").used)
		end)

		it("holds the slot of the instance the player is in", function()
			Run.Enter(db, T, "Me", false)
			local state = Lockout.State(db, T + 4000, "Me")
			assert.equal(1, state.used)
			assert.is_true(state.slots[1].inside)
			assert.equal(T + 4000 + 3600, state.slots[1].freesAt)
		end)

		it("holds the open run's slot from its exit while the player is out", function()
			Run.Enter(db, T, "Me", false)
			Run.Money(db, T + 60, 1000, false)
			Run.Leave(db, T + 600)
			local state = Lockout.State(db, T + 700, "Me")
			assert.equal(T + 600 + 3600, state.slots[1].freesAt)
			assert.is_nil(state.slots[1].inside)
		end)

		it("frees the slot left longest ago first", function()
			tonight() -- each run out 90 s after it went in
			local state = Lockout.State(db, T + 3400, "Me")
			assert.equal(T + 90 + 3600, state.nextAt)
		end)
	end)

	-- Ending the session inside closes the run there and starts the new session's
	-- first run in the same instance (Tracker.NewSession): one instance, one slot.
	describe("a session ended inside", function()
		local function split(loot)
			Run.Enter(db, T, "Me", false)
			if loot then
				Run.Money(db, T + 60, 1000, false)
			end
			Run.EndSession(db, T + 600)
			Run.Enter(db, T + 600, "Me", false) -- the zone check right after
			Run.Money(db, T + 700, 1000, false)
			Run.Leave(db, T + 900)
			Run.Finish(db)
		end

		it("counts the instance once when the first part had loot", function()
			split(true)
			local state = Lockout.State(db, T + 1000, "Me")
			assert.equal(1, state.used)
			assert.equal(T, state.slots[1].at)
			assert.equal(T + 900 + 3600, state.slots[1].freesAt)
		end)

		it("counts the instance once when the first part was dropped", function()
			split(false)
			assert.equal(1, #db.instances) -- the empty first part is still kept as an entry
			local state = Lockout.State(db, T + 1000, "Me")
			assert.equal(1, state.used)
			assert.equal(T + 900 + 3600, state.slots[1].freesAt)
		end)

		it("lists the instance once", function()
			split(true)
			assert.same({ T }, Lockout.Entries(db, "Me"))
		end)

		it("does not carry the entry to a later instance", function()
			Run.Enter(db, T, "Me", false)
			Run.Money(db, T + 60, 1000, false)
			Run.EndSession(db, T + 600)
			run(T + 1200) -- a new instance, well after
			assert.equal(2, Lockout.State(db, T + 1400, "Me").used)
		end)

		it("does not carry it when the session ended outside", function()
			Run.Enter(db, T, "Me", false)
			Run.Money(db, T + 60, 1000, false)
			Run.Leave(db, T + 300)
			Run.EndSession(db, T + 400)
			run(T + 402)
			assert.equal(2, Lockout.State(db, T + 600, "Me").used)
		end)
	end)
end)
