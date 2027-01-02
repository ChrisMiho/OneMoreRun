describe("Flavor.Zones", function()
	local ns, Run, Farm, Stats, Flavor, db
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Run, Farm, Stats, Flavor = ns.Run, ns.Farm, ns.Stats, ns.Flavor
		db = { runs = {} }
	end)

	local function item(value)
		return { id = 1, name = "Thing", quality = 1, count = 1, value = value, source = "mob" }
	end

	-- A dungeon run worth `value`, in Maraudon, from `at`.
	local function dungeon(at, value)
		Run.Enter(db, at, "Me", false, "maraudon")
		Run.Loot(db, at + 10, item(value))
		Run.Leave(db, at + 20)
	end

	-- A farm through `zones` ({ key, name, value } each) from `at`.
	local function farm(at, zones)
		Farm.Start(db, at, "Me", zones[1][1], zones[1][2])
		for i, zone in ipairs(zones) do
			Farm.Arrive(db, at + i * 100, zone[1], zone[2])
			Farm.Do(db, at + i * 100 + 10, Run.Loot, item(zone[3]))
		end
	end

	local function keys(bar)
		local list = {}
		for i, seg in ipairs(bar) do
			list[i] = seg.key
		end
		return list
	end

	local function sum(bar)
		local total = 0
		for _, seg in ipairs(bar) do
			total = total + seg.value
		end
		return total
	end

	it("splits the session by where it was made, largest first", function()
		dungeon(T, 3000)
		farm(T + 100, { { "zone:1449", "Un'Goro Crater", 1000 }, { "zone:1446", "Tanaris", 500 } })
		local bar = Flavor.Zones(db, 1)
		assert.same({ "maraudon", "zone:1449", "zone:1446" }, keys(bar))
		assert.equal("Maraudon", bar[1].label)
		assert.equal("place1", bar[1].colourKey)
		assert.equal("Un'Goro Crater", bar[2].label)
		assert.equal("place3", bar[3].colourKey)
		assert.equal(3000, bar[1].value)
		assert.equal(Stats.Compute(db, T + 9000, 1).market, sum(bar))
	end)

	it("adds the runs of one place together, a zone left open included", function()
		dungeon(T, 300)
		dungeon(T + 500, 400)
		farm(T + 1000, { { "zone:1449", "Un'Goro Crater", 1000 } })
		Farm.Stop(db, T + 1500)
		farm(T + 2000, { { "zone:1449", "Un'Goro Crater", 50 } })
		local bar = Flavor.Zones(db, 1)
		assert.same({ "zone:1449", "maraudon" }, keys(bar))
		assert.equal(1050, bar[1].value)
		assert.equal(700, bar[2].value)
	end)

	it("keeps to the session asked for", function()
		dungeon(T, 3000)
		Run.EndSession(db, T + 100)
		farm(T + 200, { { "zone:1449", "Un'Goro Crater", 1000 } })
		assert.same({ "maraudon" }, keys(Flavor.Zones(db, 1)))
		assert.same({ "zone:1449" }, keys(Flavor.Zones(db, 2)))
	end)

	it("folds the sixth place and beyond into other", function()
		local zones = {}
		for i = 1, 6 do
			zones[i] = { "zone:" .. i, "Place " .. i, 700 - i * 100 }
		end
		farm(T, zones)
		local bar = Flavor.Zones(db, 1)
		assert.equal(5, #bar)
		assert.same({ key = "other", label = "Other", colourKey = "other", value = 300 }, bar[5])
		assert.equal("place4", bar[4].colourKey)
		assert.equal(2100, sum(bar))
	end)

	it("is empty for a session with nothing in it", function()
		assert.same({}, Flavor.Zones({ runs = {} }, 1))
	end)

	it("is the last view of the loot bar, with no segments of its own", function()
		assert.equal("zones", Flavor.ORDER[#Flavor.ORDER])
		assert.equal("source", Flavor.Next("zones"))
		assert.equal("This session by place", Flavor.TITLES.zones)
		assert.equal(4, Flavor.ZONES)
		assert.is_nil(Flavor.SEGMENTED.zones)
		assert.same({}, Flavor.Bar({ coin = 500 }, "zones"))
	end)

	it("has a colour of its own for each place in every theme", function()
		for _, key in ipairs(ns.Theme.ORDER) do
			local bar, seen = ns.Theme.Get(key).bar, {}
			seen[table.concat(bar.other, ",")] = "other"
			for i = 1, Flavor.ZONES do
				local colour = bar["place" .. i]
				assert.is_table(colour, key .. ": place" .. i)
				local hex = table.concat(colour, ",")
				assert.is_nil(seen[hex], key .. ": place" .. i .. " matches " .. tostring(seen[hex]))
				seen[hex] = "place" .. i
			end
		end
	end)
end)
