describe("Flavor", function()
	local ns, Run, Flavor, db
	local T = 1000000

	before_each(function()
		ns = LoadModel()
		Run, Flavor = ns.Run, ns.Flavor
		db = { runs = {} }
	end)

	-- Coin, a grey (two looted, one destroyed), cloth that sells better at auction,
	-- a blue sword, a green with no class saved and a ring worth the same as it.
	local function farm()
		Run.Enter(db, T, "Me", false)
		Run.Money(db, T + 1, 5000, false)
		Run.Loot(db, T + 2, { id = 1, name = "Junk", quality = 0, count = 2, value = 50, class = 15, subclass = 0,
			source = "mob" })
		Run.Loot(db, T + 3, { id = 10, name = "Cloth", quality = 1, count = 4, value = 100, ah = 1000, class = 7,
			subclass = 5, source = "mob" })
		Run.Loot(db, T + 4, { id = 20, name = "Blue Sword", quality = 3, count = 1, value = 15000, class = 2,
			subclass = 7, slot = "INVTYPE_WEAPON", source = "boss" })
		Run.Loot(db, T + 5, { id = 40, name = "Ring", quality = 2, count = 1, value = 700, class = 4, subclass = 0,
			slot = "INVTYPE_FINGER", source = "mob" })
		Run.Loot(db, T + 6, { id = 30, name = "Odd", quality = 2, count = 1, value = 700, source = "mob" })
		Run.Destroyed(db, T + 7, 1, 50, 50, 1)
		return db.open
	end

	local function values(bar)
		local by, order, sum = {}, {}, 0
		for i, seg in ipairs(bar) do
			by[seg.key], order[i] = seg.value, seg.key
			sum = sum + seg.value
			assert.is_string(seg.label)
			assert.is_string(seg.colourKey)
			assert.is_true(seg.value > 0)
		end
		return by, order, sum
	end

	it("adds up to the run's worth in every flavor", function()
		local run = farm()
		assert.equal(25250, Run.Market(run))
		for key in pairs(Flavor.SEGMENTED) do
			local _, _, sum = values(Flavor.Bar(run, key))
			assert.equal(25250, sum, key)
			assert.is_string(Flavor.TITLES[key])
		end
	end)

	it("keeps the source flavor as the bar was", function()
		local by, order = values(Flavor.Bar(farm(), "source"))
		assert.same({ "boss", "mob", "coin" }, order)
		assert.same({ boss = 15000, mob = 5250, coin = 5000 }, by)
	end)

	it("splits by rarity, best first, with coin last", function()
		local by, order = values(Flavor.Bar(farm(), "rarity"))
		assert.same({ "q3", "q2", "q1", "q0", "coin" }, order)
		assert.same({ q3 = 15000, q2 = 1400, q1 = 3800, q0 = 50, coin = 5000 }, by)
	end)

	it("counts a legendary with the epics", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 5, name = "Orange", quality = 5, count = 1, value = 100 })
		Run.Loot(db, T + 2, { id = 6, name = "Purple", quality = 4, count = 1, value = 200 })
		local bar = Flavor.Bar(db.open, "rarity")
		assert.equal(1, #bar)
		assert.equal("q4", bar[1].key)
		assert.equal(300, bar[1].value)
	end)

	it("splits by type, an item with no class going to other", function()
		local by, order = values(Flavor.Bar(farm(), "type"))
		assert.same({ "weapon", "jewel", "cloth", "junk", "coin", "other" }, order)
		assert.same({ weapon = 15000, jewel = 700, cloth = 3800, junk = 50, coin = 5000, other = 700 }, by)
	end)

	it("splits by where it sells", function()
		local by, order = values(Flavor.Bar(farm(), "sells"))
		assert.same({ "ah", "vendor", "coin" }, order)
		assert.same({ ah = 3800, vendor = 16450, coin = 5000 }, by)
	end)

	it("names the three biggest items, a tie going to the lower id", function()
		local bar = Flavor.Bar(farm(), "hitters")
		local by, order = values(bar)
		assert.same({ "i20", "i10", "i30", "rest", "coin" }, order)
		assert.same({ i20 = 15000, i10 = 3800, i30 = 700, rest = 750, coin = 5000 }, by)
		assert.equal("Blue Sword", bar[1].label)
		assert.equal("q3", bar[1].colourKey)
		assert.equal("q1", bar[2].colourKey)
		assert.equal("rest", bar[4].colourKey)
	end)

	it("has no empty segment with fewer than three items", function()
		Run.Enter(db, T, "Me", false)
		Run.Loot(db, T + 1, { id = 5, name = "Only", quality = 2, count = 1, value = 100 })
		local _, order = values(Flavor.Bar(db.open, "hitters"))
		assert.same({ "i5" }, order)
	end)

	it("shows a run saved without its items as coin and other", function()
		local run = farm()
		run.loot = nil
		for _, key in ipairs({ "rarity", "type", "sells", "hitters" }) do
			local by, order, sum = values(Flavor.Bar(run, key))
			assert.same({ "coin", "other" }, order, key)
			assert.equal(20250, by.other)
			assert.equal(25250, sum)
		end
	end)

	it("never draws more than the run when the saved items disagree with it", function()
		local run = farm()
		run.loot[20].wt = 999999
		for key in pairs(Flavor.SEGMENTED) do
			local _, _, sum = values(Flavor.Bar(run, key))
			assert.equal(25250, sum, key)
		end
	end)

	it("draws an empty run as an empty bar", function()
		Run.Enter(db, T, "Me", false)
		for key in pairs(Flavor.SEGMENTED) do
			assert.same({}, Flavor.Bar(db.open, key))
		end
	end)

	it("steps through the flavors and wraps", function()
		assert.same({ "source", "rarity", "type", "sells", "hitters", "heat", "zones" }, Flavor.ORDER)
		assert.equal("rarity", Flavor.Next("source"))
		assert.equal("source", Flavor.Next("zones"))
		assert.equal("rarity", Flavor.Next(nil))
		assert.equal("source", Flavor.Valid("nope"))
		assert.equal("source", Flavor.Valid(nil))
		assert.equal("type", Flavor.Valid("type"))
		assert.same(Flavor.Bar(farm(), "source"), Flavor.Bar(db.open, "nope"))
	end)

	it("gives a pickup the colour of the segment it lands in", function()
		local cloth = { quality = 1, value = 100, ah = 1000, class = 7, subclass = 5 }
		local sword = { quality = 3, value = 15000, class = 2, bind = 1, ah = 90000 }
		assert.equal("mob", Flavor.Token("source", "mob", cloth))
		assert.equal("q1", Flavor.Token("rarity", "mob", cloth))
		assert.equal("q4", Flavor.Token("rarity", "boss", { quality = 5 }))
		assert.equal("cloth", Flavor.Token("type", "mob", cloth))
		assert.equal("ah", Flavor.Token("sells", "mob", cloth))
		assert.equal("vendor", Flavor.Token("sells", "boss", sword))
		assert.equal("q3", Flavor.Token("hitters", "boss", sword))
		assert.equal("coin", Flavor.Token("source", "coin", nil))
		for _, key in ipairs({ "rarity", "type", "sells", "hitters" }) do
			assert.equal("coin", Flavor.Token(key, "pick", nil))
		end
		assert.equal("mob", Flavor.Token("nope", "mob", cloth))
	end)
end)
