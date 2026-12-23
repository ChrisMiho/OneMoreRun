describe("Data", function()
	local ns, Data

	before_each(function()
		ns = LoadModel()
		Data = ns.Data
	end)

	it("finds a dungeon by instance id", function()
		assert.equal("maraudon", Data.Resolve(349))
		assert.equal("brd", Data.Resolve(230))
		assert.equal("dire", Data.Resolve(429))
	end)

	it("tells the Scarlet Monastery wings apart by map, and falls back to the whole monastery", function()
		assert.equal("sm_gy", Data.Resolve(189, 302))
		assert.equal("sm_cath", Data.Resolve(189, 305))
		assert.equal("sm", Data.Resolve(189, nil))
		assert.equal("sm", Data.Resolve(189, 1))
	end)

	it("keys an instance it has no entry for by its id", function()
		assert.equal("i9999", Data.Resolve(9999))
		assert.is_nil(Data.Resolve(nil))
		assert.equal("Dungeon", Data.Name("i9999"))
		local db = {}
		Data.LearnName(db, "i9999", "Secret Vault")
		assert.equal("Secret Vault", Data.Name("i9999", db))
	end)

	it("has unique keys, and every boss of a dungeon in its order", function()
		local seen = {}
		for _, d in ipairs(Data.dungeons) do
			assert.is_nil(seen[d.key], d.key)
			seen[d.key] = true
			local count = 0
			for _ in pairs(d.bosses) do
				count = count + 1
			end
			assert.equal(count, #d.order, d.key)
			for _, npc in pairs(d.encounters) do
				assert.is_string(d.bosses[npc], d.key .. " encounter " .. tostring(npc))
			end
		end
	end)

	it("does not offer the monastery stand-in on the Route tab", function()
		for _, d in ipairs(Data.List({})) do
			assert.not_equal("sm", d.key)
		end
	end)

	it("finds bosses by encounter, in the dungeon first", function()
		assert.equal(13596, Data.Boss(428))
		assert.equal(12237, Data.Boss(nil, "Meshlok the Harvester"))
		assert.is_nil(Data.Boss(9999, "Nobody"))
		assert.equal(11501, Data.Boss(368, nil, "dire"))
		assert.equal(12203, Data.Find("land"))
		assert.equal(11501, Data.Find("gordok", "dire"))
	end)

	it("learns a boss the data does not know, and lists it after the known ones", function()
		local db = {}
		assert.equal("e3315", Data.Learn(db, "blackmaw", 3315, "Warden Kragg"))
		assert.equal("e3315", Data.Learn(db, "blackmaw", 3315, "Warden Kragg"))
		assert.equal("e3315", Data.Boss(3315, nil, "blackmaw", db))
		local d = Data.Get("blackmaw", db)
		assert.same({ "e3315" }, d.order)
		assert.equal("Warden Kragg", d.bosses.e3315)
		assert.equal("Warden Kragg", Data.BossName("e3315", "blackmaw", db))
		-- The static table is untouched.
		assert.same({}, Data.byKey.blackmaw.order)
		local mara = Data.Get("maraudon", { learned = { maraudon = { bosses = { { id = "e1", name = "X" } } } } })
		assert.equal("e1", mara.order[#mara.order])
		assert.equal(10, #mara.order)
	end)

	it("reuses the merged dungeon until what was learned changes", function()
		local db = {}
		Data.Learn(db, "maraudon", 1, "X")
		local d = Data.Get("maraudon", db)
		assert.equal(d, Data.Get("maraudon", db))
		assert.same(Data.Get("maraudon", { learned = { maraudon = { bosses = { { id = "e1", name = "X" } } } } }), d)
		assert.equal(10, #d.order)
		assert.equal("X", d.bosses.e1)
		-- A boss learned later shows up.
		Data.Learn(db, "maraudon", 2, "Y")
		local after = Data.Get("maraudon", db)
		assert.are_not.equal(d, after)
		assert.equal(11, #after.order)
		assert.equal("Y", Data.BossName("e2", "maraudon", db))
		-- A boss renamed in place shows up.
		Data.Learn(db, "maraudon", 1, "Z")
		assert.equal("Z", Data.BossName("e1", "maraudon", db))
		-- Written straight into the saved table, as an older version saved it.
		db.learned.maraudon.bosses[#db.learned.maraudon.bosses + 1] = { id = "e3", name = "W" }
		assert.equal("W", Data.Get("maraudon", db).bosses.e3)
		db.learned.maraudon.bosses = { { id = "e4", name = "V" } }
		assert.equal(10, #Data.Get("maraudon", db).order)
		assert.is_nil(Data.Get("maraudon", db).bosses.e1)
		-- The static entry is untouched.
		assert.equal(9, #Data.byKey.maraudon.order)
	end)

	it("refreshes a learned instance's name, and names every kind of key", function()
		local db = {}
		Data.Learn(db, "i9998", 7, "Guard")
		assert.equal("Dungeon", Data.Get("i9998", db).name)
		assert.equal("Dungeon", Data.Name("i9998", db))
		Data.LearnName(db, "i9998", "Old Vault")
		assert.equal("Old Vault", Data.Get("i9998", db).name)
		assert.equal("Old Vault", Data.Name("i9998", db))
		Data.LearnName(db, "i9998", "New Vault")
		assert.equal("New Vault", Data.Get("i9998", db).name)
		assert.equal("New Vault", Data.Name("i9998", db))
		assert.equal("Guard", Data.Get("i9998", db).bosses.e7)
		-- A listed dungeon keeps its own name, learned or not.
		Data.Learn(db, "maraudon", 1, "X")
		assert.equal("Maraudon", Data.Name("maraudon", db))
		assert.equal("Maraudon", Data.Name("maraudon"))
		assert.equal(Data.Get("maraudon", db).name, Data.Name("maraudon", db))
		assert.equal(Data.Name(Data.DEFAULT), Data.Name(nil, db))
		-- An unknown key, with or without a db.
		assert.equal("Dungeon", Data.Name("i1", db))
		assert.equal("Dungeon", Data.Name("i1"))
		assert.equal("Dungeon", Data.Get("i1").name)
		assert.equal("i1", Data.Get("i1").key)
	end)

	it("lists a learned instance with no entry after the known dungeons", function()
		local db = {}
		Data.LearnName(db, "i9999", "Secret Vault")
		local list = Data.List(db)
		assert.equal("i9999", list[#list].key)
		assert.equal("i9999", Data.FindDungeon("vault", db))
		assert.equal("maraudon", Data.FindDungeon("mara", db))
	end)

	it("gives Maraudon its farm route and every other dungeon none, once", function()
		local db = {}
		assert.same({ [13601] = true, [13596] = true, [12201] = true }, Data.Route(db, "maraudon"))
		assert.same({}, Data.Route(db, "brd"))
		db.routes.brd[9019] = true
		assert.same({ [9019] = true }, Data.Route(db, "brd"))
		db.routes.maraudon = {}
		assert.same({}, Data.Route(db, "maraudon"))
	end)

	it("groups an item by its class, subclass and slot", function()
		assert.equal("junk", Data.TypeOf(2, 7, "INVTYPE_WEAPON", 0))
		assert.equal("weapon", Data.TypeOf(2, 7, "INVTYPE_WEAPON", 3))
		assert.equal("armor", Data.TypeOf(4, 1, "INVTYPE_CHEST", 2))
		assert.equal("jewel", Data.TypeOf(4, 0, "INVTYPE_TRINKET", 3))
		assert.equal("jewel", Data.TypeOf(4, 0, "INVTYPE_FINGER", 2))
		assert.equal("jewel", Data.TypeOf(4, 0, "INVTYPE_NECK", 2))
		assert.equal("cloth", Data.TypeOf(7, 5, nil, 1))
		assert.equal("leather", Data.TypeOf(7, 6, nil, 1))
		assert.equal("ore", Data.TypeOf(7, 7, nil, 1))
		assert.equal("cook", Data.TypeOf(7, 8, nil, 1))
		assert.equal("herbs", Data.TypeOf(7, 9, nil, 1))
		assert.equal("potion", Data.TypeOf(0, 1, nil, 1))
		assert.equal("recipe", Data.TypeOf(9, 1, nil, 2))
		assert.equal("other", Data.TypeOf(7, 10, nil, 1))
		assert.equal("other", Data.TypeOf(12, 0, nil, 1))
	end)

	it("falls back on how an item was gathered when its class was not saved", function()
		assert.equal("herbs", Data.TypeOf(nil, nil, nil, 1, "herb"))
		assert.equal("ore", Data.TypeOf(nil, nil, nil, 1, "mine"))
		assert.equal("leather", Data.TypeOf(nil, nil, nil, 1, "skin"))
		assert.equal("other", Data.TypeOf(nil, nil, nil, 1))
		assert.equal("other", Data.TypeOf("x", {}, 5, nil))
	end)

	it("labels every type", function()
		for _, key in ipairs(Data.TYPES) do
			assert.is_string(Data.TYPE_LABELS[key])
		end
	end)
end)
