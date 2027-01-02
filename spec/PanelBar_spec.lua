-- What View.Panel hands the loot bar for the two views that are not a split of the run
-- (src/Flavor.lua): the value heat and the session by place; and what a zone keeps of
-- the panel's rate and timer.
describe("Panel bar", function()
	local ns, Run, Farm, View, Flavor, db
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Run, Farm, View, Flavor = ns.Run, ns.Farm, ns.View, ns.Flavor
		db = { runs = {}, hud = {} }
	end)

	local function item(id, count, value, ah)
		return { id = id, name = "Thing " .. id, quality = 1, count = count, value = value, ah = ah, source = "mob" }
	end

	local function plain(text)
		return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
	end

	-- A dungeon run worth `value`, left after 20 s.
	local function dungeon(at, value)
		Run.Enter(db, at, "Me", false, "maraudon")
		Run.Loot(db, at + 10, item(1, 1, value))
		Run.Leave(db, at + 20)
	end

	local function zone(at, key, name, value)
		if db.farm then
			Farm.Arrive(db, at, key, name)
		else
			Farm.Start(db, at, "Me", key, name)
		end
		Farm.Do(db, at + 10, Run.Loot, item(2, 1, value))
	end

	describe("by value", function()
		before_each(function()
			db.hud.flavor = "heat"
		end)

		it("carries the heats, the mark and its words for a dungeon run", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Loot(db, T + 10, item(1, 40, 1200))
			Run.Loot(db, T + 20, item(2, 1, 200000))
			local p = View.Panel(db, T + 30)
			local model = Flavor.Heat(db.open)
			assert.equal("heat", p.flavor)
			assert.equal("This run's pickups by value", p.barTitle)
			assert.same({}, p.bar)
			assert.equal(Flavor.HEAT.cells, #p.heat.cells)
			assert.same(model.cells, p.heat.cells)
			assert.equal(model.at, p.heat.at)
			assert.equal(ns.Gold(model.average), plain(p.heat.average))
			assert.equal("41 items", p.heat.count)
			assert.equal("1s", p.heat.low)
			assert.equal("10g", p.heat.high)
		end)

		it("does the same for a zone", function()
			zone(T, "zone:1449", "Un'Goro Crater", 1200)
			local p = View.Panel(db, T + 30, "Me", true)
			assert.equal("This zone's pickups by value", p.barTitle)
			assert.equal("1 item", p.heat.count)
			assert.equal("12s 00c", plain(p.heat.average))
			assert.equal(1, p.heat.cells[9])
		end)

		it("has no mark and no heat in a run with no items", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Money(db, T + 10, 500, false)
			local p = View.Panel(db, T + 30)
			assert.is_nil(p.heat.at)
			assert.is_nil(p.heat.average)
			assert.equal("0 items", p.heat.count)
			for _, heat in ipairs(p.heat.cells) do
				assert.equal(0, heat)
			end
		end)

		it("is only there when it is the view chosen", function()
			dungeon(T, 500)
			db.hud.flavor = "source"
			assert.is_nil(View.Panel(db, T + 30).heat)
			db.hud.flavor = "zones"
			assert.is_nil(View.Panel(db, T + 30).heat)
		end)
	end)

	describe("by place", function()
		before_each(function()
			db.hud.flavor = "zones"
		end)

		it("shares out the session, not the run", function()
			dungeon(T, 3000)
			zone(T + 100, "zone:1449", "Un'Goro Crater", 1000)
			local p = View.Panel(db, T + 200, "Me", true)
			assert.equal("This session by place", p.barTitle)
			assert.equal(1000, p.runValue)
			assert.equal(2, #p.bar)
			assert.equal("Maraudon", p.bar[1].label)
			assert.equal(0.75, p.bar[1].share)
			assert.equal("75%", p.bar[1].pct)
			assert.equal("30s 00c", plain(p.bar[1].gold))
			assert.equal("25%", p.bar[2].pct)
			-- The same bar while the panel draws the dungeon run.
			local inside = View.Panel(db, T + 200, "Me", false)
			assert.equal(3000, inside.runValue)
			assert.same(p.bar, inside.bar)
		end)

		it("leaves other sessions out", function()
			dungeon(T, 3000)
			Run.EndSession(db, T + 50)
			zone(T + 100, "zone:1449", "Un'Goro Crater", 1000)
			local p = View.Panel(db, T + 200, "Me", true)
			assert.equal(1, #p.bar)
			assert.equal("100%", p.bar[1].pct)
		end)

		it("totals the session's vendor gold for the tooltip", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			Run.Loot(db, T + 10, item(1, 1, 100, 10000))
			Run.Leave(db, T + 20)
			zone(T + 100, "zone:1449", "Un'Goro Crater", 1000)
			local p = View.Panel(db, T + 200, "Me", true)
			assert.is_false(p.est) -- the zone's own gold has no auction price in it
			assert.equal("11s 00c", plain(p.barVendor))
			assert.is_true(p.barEst)
			db.hud.flavor = "source"
			p = View.Panel(db, T + 200, "Me", true)
			assert.equal(p.vendorOnly, p.barVendor)
			assert.is_false(p.barEst)
		end)

		it("is empty for a session with no gold in it", function()
			Run.Enter(db, T, "Me", false, "maraudon")
			assert.same({}, View.Panel(db, T + 30).bar)
		end)
	end)

	it("keeps the session's rate in a zone with nothing picked up yet", function()
		zone(T, "zone:1449", "Un'Goro Crater", 1000)
		Farm.Arrive(db, T + 100, "zone:1446", "Tanaris")
		local p = View.Panel(db, T + 200, "Me", true)
		assert.is_nil(p.runID)
		assert.equal("TANARIS", p.title)
		assert.equal(1000 / 200 * 3600, p.perHourValue)
		assert.equal(ns.Gold(1000 / 200 * 3600) .. " / hr", plain(p.perHour))
	end)

	it("has no rate to keep in a session with no gold", function()
		Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
		local p = View.Panel(db, T + 5, "Me", true)
		assert.is_nil(p.perHourValue)
		assert.equal("- / hr", p.perHour)
	end)

	it("never puts the cap's countdown over a zone's time", function()
		zone(T, "zone:1449", "Un'Goro Crater", 1000)
		Farm.Away(db, T + 100)
		for i = 1, 5 do
			dungeon(T + 100 + i * 60, 500)
			Run.Reset(db)
		end
		Run.Finish(db)
		-- Back in the zone, nothing picked up since: its entry is shown, not `inside`.
		Farm.Arrive(db, T + 500, "zone:1449", "Un'Goro Crater")
		local p = View.Panel(db, T + 510, "Me", true)
		assert.is_false(db.farm.run.inside)
		assert.equal(db.farm.run.id, p.runID)
		assert.is_true(p.lockout.capped)
		assert.is_nil(p.countdown)
		assert.equal("1:40", p.timer) -- its first stay; the next starts with a pickup
		-- In no zone the countdown still stands in for the timer.
		assert.is_true(View.Panel(db, T + 510, "Me", false).countdown)
	end)
end)
