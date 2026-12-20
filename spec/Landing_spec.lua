describe("Landing", function()
	local ns, Landing, db
	local A, B = 101, 102
	local route = { [A] = true, [B] = true }
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Landing = ns.Landing
		db = { runs = {} }
	end)

	-- A closed run worth `gold` copper.
	local function closed(id, session, gold, dungeon)
		return { id = id, session = session, dungeon = dungeon, coin = gold, kills = {} }
	end

	-- The open run with both route bosses killed and looted, worth `gold`.
	local function ready(session, gold)
		db.open = {
			id = 99, session = session, coin = gold, inside = true, char = "Me",
			kills = { { id = A, at = 10 }, { id = B, at = 20 } },
			bossLoot = { [A] = T - 30, [B] = T - 10 },
		}
		return db.open
	end

	describe("Ready", function()
		local run

		before_each(function()
			run = { inside = true, kills = {} }
		end)

		it("is false until every route boss is killed", function()
			run.bossLoot = { [A] = true }
			run.kills = { { id = A, at = 10 } }
			assert.is_false(Landing.Ready(run, route, T))
		end)

		it("is false with a boss killed but not looted while inside", function()
			run.kills = { { id = A, at = 10 }, { id = B, at = 20 } }
			run.bossLoot = { [A] = true }
			assert.is_false(Landing.Ready(run, route, T))
		end)

		it("is true once every route boss is looted, in any order", function()
			run.kills = { { id = A, at = 10 }, { id = B, at = 20 } }
			run.bossLoot = { [B] = true, [A] = true }
			assert.is_true(Landing.Ready(run, route, T))
		end)

		it("is true with a boss unlooted after walking out", function()
			run.kills = { { id = A, at = 10 }, { id = B, at = 20 } }
			run.bossLoot = { [A] = true }
			run.inside = false
			assert.is_true(Landing.Ready(run, route, T))
		end)

		it("waits for the last boss's loot to arrive", function()
			run.kills = { { id = A, at = 10 }, { id = B, at = 20 } }
			run.bossLoot = { [A] = T - 60, [B] = T }
			assert.is_false(Landing.Ready(run, route, T))
			assert.is_false(Landing.Ready(run, route, T + Landing.SETTLE - 0.5))
			assert.is_true(Landing.Ready(run, route, T + Landing.SETTLE))
		end)

		it("needs no wait after walking out", function()
			run.kills = { { id = A, at = 10 }, { id = B, at = 20 } }
			run.bossLoot = { [A] = T }
			run.inside = false
			assert.is_true(Landing.Ready(run, route, T))
		end)

		it("reads an old looted mark as looted long ago", function()
			run.kills = { { id = A, at = 10 }, { id = B, at = 20 } }
			run.bossLoot = { [A] = true, [B] = true }
			assert.is_true(Landing.Ready(run, route, T))
		end)

		it("is false for an empty route", function()
			run.inside = false
			assert.is_false(Landing.Ready(run, {}, T))
			assert.is_false(Landing.Ready(run, nil, T))
		end)
	end)

	describe("Tier", function()
		it("judges a value against the average, the session best and the richest run", function()
			assert.equal(3, Landing.Tier(80, 50, 70, 75))
			assert.equal(2, Landing.Tier(72, 50, 70, 75))
			assert.equal(1, Landing.Tier(55, 50, nil, 90))
			assert.equal(0, Landing.Tier(40, 50, nil, nil))
		end)

		it("is quiet for the first run ever", function()
			assert.equal(0, Landing.Tier(55, nil, nil, nil))
		end)
	end)

	describe("Check", function()
		it("plays once when the run is ready and keeps the tier on the run", function()
			db.runs = { closed(1, 1, 50), closed(2, 1, 70) }
			local run = ready(1, 65)
			local moment = Landing.Check(db, T, route, "Me")
			assert.equal(1, moment.tier)
			assert.equal(65, moment.value)
			assert.equal(60, moment.avg)
			assert.is_nil(moment.was)
			assert.equal(1, run.landed)
			assert.is_nil(Landing.Check(db, T + 1, route, "Me"))
		end)

		it("plays a higher tier once when more loot lifts the run", function()
			db.runs = { closed(1, 1, 50), closed(2, 1, 70), closed(3, 2, 200) }
			local run = ready(1, 65)
			assert.equal(1, Landing.Check(db, T, route, "Me").tier)
			run.coin = 75
			local moment = Landing.Check(db, T + 5, route, "Me")
			assert.equal(2, moment.tier)
			assert.equal(2, run.landed)
			assert.is_nil(Landing.Check(db, T + 6, route, "Me"))
		end)

		it("never plays a lower tier", function()
			db.runs = { closed(1, 1, 50), closed(2, 1, 70) }
			local run = ready(1, 90)
			assert.equal(3, Landing.Check(db, T, route, "Me").tier)
			run.coin = 55 -- a vendor trip took nothing away, but a fix could
			assert.is_nil(Landing.Check(db, T + 1, route, "Me"))
			assert.equal(3, run.landed)
		end)

		it("lands a below-average run quietly, once", function()
			db.runs = { closed(1, 1, 50), closed(2, 1, 70) }
			ready(1, 20)
			local moment = Landing.Check(db, T, route, "Me")
			assert.equal(0, moment.tier)
			assert.equal(20, moment.value)
			assert.is_nil(Landing.Check(db, T + 1, route, "Me"))
		end)

		it("does not replay after a reload", function()
			db.runs = { closed(1, 1, 50), closed(2, 1, 70), closed(3, 2, 100) }
			local run = ready(1, 72)
			run.landed = 2
			assert.is_nil(Landing.Check(db, T, route, "Me"))
		end)

		it("names the richest run beaten", function()
			db.runs = { closed(1, 1, 50), closed(2, 2, 70) }
			local moment = Landing.Check(db, T, route, "Me") -- nothing open yet
			assert.is_nil(moment)
			ready(2, 90)
			moment = Landing.Check(db, T, route, "Me")
			assert.equal(3, moment.tier)
			assert.equal(70, moment.was)
		end)

		it("judges a session's first run against the dungeon's other runs", function()
			db.runs = { closed(1, 1, 40), closed(2, 1, 60), closed(3, 1, 500, "sm") }
			ready(2, 55)
			local moment = Landing.Check(db, T, route, "Me")
			assert.equal(50, moment.avg)
			assert.equal(1, moment.tier)
		end)

		it("does not land a run that is not ready", function()
			local run = ready(1, 55)
			run.bossLoot = { [A] = true }
			assert.is_nil(Landing.Check(db, T, route, "Me"))
			assert.is_nil(run.landed)
		end)

		it("never lands on another character", function()
			db.runs = { closed(1, 1, 50), closed(2, 1, 70) }
			local run = ready(1, 90)
			run.inside = false -- logged over to the alt: out of the instance
			assert.is_nil(Landing.Check(db, T, route, "Alt"))
			assert.is_nil(run.landed)
			assert.equal(3, Landing.Check(db, T, route, "Me").tier)
		end)

		it("judges the run only once the last boss's loot has arrived", function()
			db.runs = { closed(1, 1, 50), closed(2, 1, 70), closed(3, 2, 200) }
			local run = ready(1, 65)
			run.bossLoot[B] = T
			assert.is_nil(Landing.Check(db, T + 1, route, "Me"))
			assert.is_nil(run.landed)
			run.coin = 75 -- the boss's coin lands
			assert.equal(2, Landing.Check(db, T + Landing.SETTLE, route, "Me").tier)
		end)

		it("returns nil for a dungeon with no route", function()
			local run = ready(1, 55)
			assert.has_no.errors(function()
				assert.is_nil(Landing.Check(db, T, {}, "Me"))
				assert.is_nil(Landing.Check(db, T, nil, "Me"))
			end)
			assert.is_nil(run.landed)
		end)
	end)
end)
