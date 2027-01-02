-- Where the fifth field of a creature's GUID is not the instance copy: in Dire Maul
-- on Jan 1 2027 it was different for every creature of one instance (28 values in
-- one run), so a corpse run and the next corpse looted split one instance into runs
-- 99 and 100 (src/Run.lua, Run.Copy and Run.Loose).
describe("A dungeon whose creatures do not share a copy id", function()
	local ns, Run, db
	local T = 1000000
	local HYDROSPAWN = 13280

	before_each(function()
		ns = LoadModel()
		Run = ns.Run
		db = { runs = {} }
	end)

	-- Two corpses looted in one stay, each with its own "copy".
	local function twoCorpses(at)
		Run.Copy(db, at, "1947608", nil, 429)
		Run.Copy(db, at + 1, "3750429", nil, 429)
	end

	it("learns it from two creatures looted in one stay", function()
		Run.Enter(db, T, "Me", false, "dire")
		assert.is_false(Run.Loose(db, "dire"))
		Run.Copy(db, T + 5, "1947608", nil, 429)
		assert.is_false(Run.Loose(db, "dire"))
		Run.Copy(db, T + 6, "3750429", nil, 429)
		assert.is_true(Run.Loose(db, "dire"))
		assert.is_false(Run.Loose(db, "brd"))
	end)

	it("keeps a corpse run in the same run", function()
		local first = Run.Enter(db, T, "Me", false, "dire")
		twoCorpses(T + 5)
		Run.Leave(db, T + 600) -- died, released
		local run, what = Run.Enter(db, T + 750, "Me", true, "dire")
		assert.equal("resume", what)
		local same, closed = Run.Copy(db, T + 1025, "14553081", nil, 429)
		assert.is_nil(closed)
		assert.equal(first, same)
		assert.equal(run, db.open)
		assert.equal(0, #db.runs)
	end)

	it("keeps a reload inside in the same run", function()
		local first = Run.Enter(db, T, "Me", false, "dire")
		twoCorpses(T + 5)
		Run.Enter(db, T + 300, "Me", false, "dire", true)
		local same, closed = Run.Copy(db, T + 310, "14553081", nil, 429)
		assert.is_nil(closed)
		assert.equal(first, same)
	end)

	it("remembers it for later runs there", function()
		Run.Enter(db, T, "Me", false, "dire")
		twoCorpses(T + 5)
		Run.Leave(db, T + 600)
		Run.Reset(db)
		local second = Run.Enter(db, T + 700, "Me", false, "dire")
		assert.equal(2, second.id)
		Run.Copy(db, T + 705, "1421990", nil, 429) -- one corpse, then a death
		Run.Leave(db, T + 800)
		Run.Enter(db, T + 900, "Me", true, "dire")
		local run, closed = Run.Copy(db, T + 910, "12960209", nil, 429)
		assert.is_nil(closed)
		assert.equal(second, run)
	end)

	it("learns it on load from the corpses an open run saved before it was known", function()
		local run = Run.Enter(db, T, "Me", false, "dire")
		run.copy = "1421990"
		run.seen = {
			["Creature-0-16688-429-1421990-11456-B7944A8BD9"] = true,
			["Creature-0-15527-429-3750429-13276-27F3D3F12A"] = true,
		}
		Run.Migrate(db)
		assert.is_true(Run.Loose(db, "dire"))
		-- The reload that brought the fix is an entry: the next corpse must not split.
		Run.Money(db, T + 10, 500, false)
		Run.Enter(db, T + 300, "Me", false, "dire", true)
		local same, closed = Run.Copy(db, T + 310, "12960209", nil, 429)
		assert.is_nil(closed)
		assert.equal(run, same)
	end)

	it("learns nothing on load from corpses that share a copy", function()
		local run = Run.Enter(db, T, "Me", false, "brd")
		run.seen = {
			["Creature-0-16688-230-1421990-11456-B7944A8BD9"] = true,
			["Creature-0-15527-230-1421990-13276-27F3D3F12A"] = true,
		}
		Run.Migrate(db)
		assert.is_false(Run.Loose(db, "brd"))
	end)

	it("leaves a maybe run for a boss or the player to settle", function()
		Run.Enter(db, T, "Me", false, "dire")
		twoCorpses(T + 5)
		Run.BossKill(db, T + 60, HYDROSPAWN, "Hydrospawn", {})
		Run.Leave(db, T + 300)
		local run = Run.Enter(db, T + 400, "Me", false, "dire") -- back in alive
		assert.equal(1, run.maybe)
		local same, closed, joined = Run.Copy(db, T + 410, "14553081", nil, 429)
		assert.is_nil(closed)
		assert.is_nil(joined)
		assert.equal(1, same.maybe)
		assert.equal(1, Run.Join(db, T + 420, {}).id) -- by hand still works
	end)

	it("still splits on a new copy where creatures do share one", function()
		Run.Enter(db, T, "Me", false, "dire")
		twoCorpses(T + 5)
		Run.Leave(db, T + 100)
		Run.Enter(db, T + 200, "Me", false, "brd")
		Run.Copy(db, T + 205, "1234")
		Run.Copy(db, T + 206, "1234")
		Run.Money(db, T + 210, 500, false)
		Run.Leave(db, T + 300)
		Run.Enter(db, T + 400, "Me", false, "brd")
		local _, closed = Run.Copy(db, T + 410, "5678")
		assert.is_truthy(closed)
	end)
end)
