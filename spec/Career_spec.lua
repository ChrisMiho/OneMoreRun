describe("Career", function()
	local ns, Run, Career, db
	local GIZLOCK, ROTGRIP, PRINCESS = 13601, 13596, 12201
	local route = { [GIZLOCK] = true, [ROTGRIP] = true, [PRINCESS] = true }
	local T = 1000000
	local BLADE = 17780

	before_each(function()
		ns = LoadModel()
		Run, Career = ns.Run, ns.Career
		db = { runs = {} }
	end)

	-- One full run: `clearAt` seconds to the last boss, out 30 seconds later.
	local function clear(startAt, clearAt, coin, drop)
		Run.Enter(db, startAt, "Me", false)
		Run.BossStart(db, startAt + 20, GIZLOCK)
		Run.BossKill(db, startAt + 50, GIZLOCK, "Tinkerer Gizlock", route)
		Run.BossKill(db, startAt + 100, ROTGRIP, "Rotgrip", route)
		Run.BossStart(db, startAt + clearAt - 60, PRINCESS)
		Run.BossKill(db, startAt + clearAt, PRINCESS, "Princess Theradras", route)
		Run.Money(db, startAt + clearAt, coin or 0, false)
		Run.Loot(db, startAt + clearAt, drop or { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 10000 })
		Run.Corpses(db, startAt + clearAt, { { guid = "g" .. startAt, npc = 13323 } }, ns.Data.bosses)
		Run.Leave(db, startAt + clearAt + 30)
	end

	describe("round numbers", function()
		it("steps 1, 2.5, 5 times a power of ten from the start", function()
			assert.equal(25, Career.Next(19, 10))
			assert.equal(50, Career.Next(25, 10))
			assert.equal(10, Career.Next(0, 10))
			assert.equal(10, Career.Next(5.18, 1))
			assert.equal(2500000, Career.Next(1857995, 1000000))
			assert.equal(100, Career.Next(84, 25))
			assert.equal(250, Career.Next(100, 25))
		end)

		it("gives the level reached, or nil below the start", function()
			assert.is_nil(Career.Level(9, 10))
			assert.equal(10, Career.Level(10, 10))
			assert.equal(25, Career.Level(49, 10))
			assert.equal(100, Career.Level(100, 25))
		end)
	end)

	it("is empty with no runs", function()
		local c = Career.Compute(db, T)
		assert.equal(0, c.runs)
		assert.equal(0, c.hunt.kills)
		assert.is_nil(c.firstAt)
		assert.has_no.errors(function()
			Career.Milestones(c)
			Career.Passed({}, c)
		end)
	end)

	it("notes the dungeon of each boss", function()
		clear(T, 240, 0)
		Run.Enter(db, T + 600, "Me", false, "zf")
		Run.BossKill(db, T + 660, 7267, "Chief Ukorz Sandscalp", { [7267] = true })
		Run.Leave(db, T + 700)
		local c = Career.Compute(db, T + 1000)
		assert.equal("maraudon", c.bosses[PRINCESS].dungeon)
		assert.equal("zf", c.bosses[7267].dungeon)
	end)

	it("totals kills, time and loot over every run", function()
		clear(T, 240, 5000)
		clear(T + 600, 300, 0)
		local c = Career.Compute(db, T + 1000)
		assert.equal(2, c.runs)
		assert.equal(1, c.sessions)
		assert.equal(1, c.chars)
		assert.equal(T, c.firstAt)
		assert.equal(2, c.bosses[PRINCESS].kills)
		assert.equal(T + 240, c.bosses[PRINCESS].firstAt)
		assert.equal(2, c.bosses[PRINCESS].fights)
		assert.equal(120, c.bosses[PRINCESS].sumFight)
		assert.equal(6, c.kills)
		assert.equal(2, c.blues)
		assert.equal(2, c.trash)
		-- The three parts of the time bar add up to the farming time.
		assert.equal(540, c.clearing)
		assert.equal(60, c.after)
		assert.equal(c.elapsed, c.clearing + c.after + c.outside)
		assert.equal(c.elapsed, c.longest)
		assert.equal(2, c.hunt.kills)
		assert.is_nil(c.hunt.found)
	end)

	it("copes with an open run that killed nothing and an old run without casts", function()
		Run.Enter(db, T, "Me", false)
		db.open.casts = nil
		local c = Career.Compute(db, T + 60)
		assert.equal(1, c.runs)
		assert.equal(0, c.kills)
		assert.equal(60, c.clearing)
		assert.equal(0, c.after)
		assert.equal(0, c.outside)
	end)

	it("finds the Blade in the run that dropped it, with the kills it took", function()
		clear(T, 240, 0)
		clear(T + 600, 240, 0, { id = BLADE, name = "Blade of Eternal Darkness", quality = 4, count = 1, value = 50000 })
		clear(T + 1200, 240, 0)
		local c = Career.Compute(db, T + 2000)
		assert.equal(3, c.hunt.kills)
		assert.equal(2, c.hunt.found.run)
		assert.equal(2, c.hunt.found.kills)
		assert.equal(T + 600 + 240, c.hunt.found.at)
		assert.equal(1, c.epics)
	end)

	it("lists the next milestone of each kind with its progress", function()
		clear(T, 240, 0)
		local list = Career.Milestones(Career.Compute(db, T + 300))
		local byKey = {}
		for _, m in ipairs(list) do byKey[m.key] = m end
		assert.equal(10, byKey.runs.next)
		assert.equal(0.1, byKey.runs.share)
		assert.equal(1, byKey.hours.next)
		assert.equal(1000000, byKey.gold.next)
		assert.equal(25, byKey.blues.next)
	end)

	describe("the cheer", function()
		local function runs(n)
			for i = 1, n do
				clear(T + (i - 1) * 600, 240, 0)
			end
			return Career.Compute(db, T + n * 600, { quick = true })
		end

		it("stays quiet the first time and stores what was reached", function()
			local seen = {}
			assert.same({}, Career.Passed(seen, runs(12)))
			assert.equal(10, seen.runs)
		end)

		it("cheers once on passing a round number", function()
			local seen = { runs = 10 }
			local passed = Career.Passed(seen, runs(26))
			assert.same({ { key = "runs", level = 25 } }, passed)
			assert.equal(25, seen.runs)
			assert.same({}, Career.Passed(seen, Career.Compute(db, T + 26 * 600, { quick = true })))
		end)

		it("treats 0 as nothing reached yet, so the first round number cheers", function()
			local seen = { runs = 0 }
			assert.same({ { key = "runs", level = 10 } }, Career.Passed(seen, runs(10)))
		end)
	end)
end)
