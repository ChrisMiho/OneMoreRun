describe("Flavor.Heat", function()
	local ns, Flavor

	before_each(function()
		ns = LoadModel()
		Flavor = ns.Flavor
	end)

	it("places values on a fixed log scale from 1s to 10g", function()
		assert.equal(0, Flavor.HeatAt(100))
		assert.equal(0, Flavor.HeatAt(5))
		assert.equal(1, Flavor.HeatAt(100000))
		assert.equal(1, Flavor.HeatAt(2000000))
		assert.near(1 / 3, Flavor.HeatAt(1000), 1e-9)
		assert.near(2 / 3, Flavor.HeatAt(10000), 1e-9)
		assert.equal(0, Flavor.HeatAt(0))
	end)

	it("heats the cells where pickups landed and marks the average", function()
		local run = { coin = 999, loot = {
			[1] = { n = 40, w = 1200, wt = 48000 },
			[2] = { n = 1, w = 200000, wt = 200000 },
		} }
		local h = Flavor.Heat(run)
		assert.equal(41, h.count)
		assert.equal(24, #h.cells)
		assert.equal(1, h.cells[9])            -- 12s: the fullest cell
		assert.equal(1 / 40, h.cells[24])      -- the epic, in the end cell
		assert.equal(0, h.cells[1])
		assert.near(248000 / 41, h.average, 1e-6)
		assert.near(Flavor.HeatAt(248000 / 41), h.at, 1e-9)
	end)

	it("takes the vendor value of an entry saved with no worth", function()
		local h = Flavor.Heat({ loot = { [1] = { n = 2, v = 1200, wt = 2400 } } })
		assert.equal(1, h.cells[9])
		assert.equal(1200, h.average)
	end)

	it("is empty, not an error, for a run with no items", function()
		local h = Flavor.Heat({ coin = 500 })
		assert.equal(0, h.count)
		assert.is_nil(h.average)
		assert.is_nil(h.at)
		assert.equal(0, h.cells[12])
	end)

	it("is a view of the loot bar with no segments of its own", function()
		assert.equal("heat", Flavor.Next("hitters"))
		assert.equal("This run's pickups by value", Flavor.TITLES.heat)
		assert.is_nil(Flavor.SEGMENTED.heat)
		assert.same({}, Flavor.Bar({ coin = 500 }, "heat"))
	end)

	it("has a cool and a red hot colour in every theme", function()
		for _, key in ipairs(ns.Theme.ORDER) do
			local t = ns.Theme.Get(key)
			assert.is_number(t.heatCool[1], key)
			local r, g, b = t.heatHot[1], t.heatHot[2], t.heatHot[3]
			assert.is_true(r > 0.8 and g < 0.4 and b < 0.4, key .. ": heatHot is not a red")
		end
	end)
end)
