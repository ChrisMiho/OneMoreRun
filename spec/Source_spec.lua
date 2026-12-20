describe("Source", function()
	local Source, pool
	local bosses = { [13596] = "Rotgrip" }
	local T = 1000

	before_each(function()
		local ns = LoadModel()
		Source = LoadAddonFile("src/Source.lua", ns).Source
		pool = Source.New()
	end)

	local function window(now)
		-- Rotgrip and one hydra looted in one window.
		Source.Add(pool, now, {
			{ item = 17732, sources = { { guid = "boss1", npc = 13596, quantity = 1 } } },
			{ item = 4306, sources = {
				{ guid = "boss1", npc = 13596, quantity = 1 },
				{ guid = "mob1", npc = 13323, quantity = 2 },
			} },
			{ sources = {
				{ guid = "boss1", npc = 13596, quantity = 300 },
				{ guid = "mob1", npc = 13323, quantity = 100 },
			} },
		}, bosses)
	end

	local twoBosses = { [13596] = "Rotgrip", [13601] = "Gizlock" }
	local function twoBossWindow(now)
		-- Item 17732 on Rotgrip, item 9999 on Gizlock; coin 300 Rotgrip, 100 Gizlock.
		Source.Add(pool, now, {
			{ item = 17732, sources = { { guid = "boss1", npc = 13596, quantity = 1 } } },
			{ item = 9999, sources = { { guid = "boss2", npc = 13601, quantity = 1 } } },
			{ sources = {
				{ guid = "boss1", npc = 13596, quantity = 300 },
				{ guid = "boss2", npc = 13601, quantity = 100 },
			} },
		}, twoBosses)
	end

	describe("group loot rolls", function()
		it("forgets an item's source after the window time", function()
			window(T)
			assert.equal("other", Source.ClaimItem(pool, T + Source.WINDOW + 30, 17732, 1))
		end)

		it("keeps a rolled item's source until the roll ends", function()
			window(T)
			Source.Hold(pool, T + 1, 17732, 60)
			local kind, npc = Source.ClaimItem(pool, T + 55, 17732, 1)
			assert.equal("boss", kind)
			assert.equal(13596, npc)
		end)

		it("keeps it when the roll starts before the window is read", function()
			Source.Hold(pool, T, 17732, 60)
			window(T + 1)
			assert.equal("boss", (Source.ClaimItem(pool, T + 50, 17732, 1)))
		end)

		it("lets it go once the roll's time is over", function()
			window(T)
			Source.Hold(pool, T, 17732, 60)
			assert.equal("other", Source.ClaimItem(pool, T + 60 + Source.WINDOW + 1, 17732, 1))
		end)
	end)

	it("names the boss an item came from", function()
		twoBossWindow(T)
		local kind, npc = Source.ClaimItem(pool, T + 1, 9999, 1)
		assert.equal("boss", kind)
		assert.equal(13601, npc)
	end)

	it("splits boss coin by boss", function()
		twoBossWindow(T)
		local split, parts = Source.ClaimCoin(pool, T + 1, 400)
		assert.is_nil(split.bosses)
		assert.equal(300, parts[13596])
		assert.equal(100, parts[13601])
	end)

	it("makes the boss parts of the coin add up exactly to split.boss", function()
		local three = { [1] = "A", [2] = "B", [3] = "C" }
		Source.Add(pool, T, { { sources = {
			{ guid = "a", npc = 1, quantity = 1 },
			{ guid = "b", npc = 2, quantity = 1 },
			{ guid = "c", npc = 3, quantity = 1 },
		} } }, three)
		local split, parts = Source.ClaimCoin(pool, T, 100)
		assert.equal(100, split.boss)
		assert.equal(100, parts[1] + parts[2] + parts[3])
	end)

	it("gives no per-boss parts when no boss showed money", function()
		Source.Add(pool, T, { { sources = { { guid = "mob1", npc = 13323, quantity = 50 } } } }, bosses)
		local split, parts = Source.ClaimCoin(pool, T, 50)
		assert.equal(50, split.mob)
		assert.is_nil(parts)
	end)

	it("names a boss for a shared stack, and forgets boss bookkeeping with the window", function()
		window(T)
		local kind, npc = Source.ClaimItem(pool, T + 1, 4306, 2)
		assert.equal("boss", kind)
		assert.equal(13596, npc)
		local _, none = Source.ClaimItem(pool, T + 1, 4306, 2)
		assert.is_nil(none)
		twoBossWindow(T)
		local _, parts = Source.ClaimCoin(pool, T + Source.WINDOW + 1, 400)
		assert.is_nil(parts)
	end)

	it("gives an item to the corpse the window showed it on", function()
		window(T)
		assert.equal("boss", Source.ClaimItem(pool, T + 1, 17732, 1))
	end)

	it("splits a stack that came from a boss and a mob", function()
		window(T)
		assert.equal("boss", Source.ClaimItem(pool, T + 1, 4306, 1))
		assert.equal("mob", Source.ClaimItem(pool, T + 1, 4306, 2))
		assert.equal("other", Source.ClaimItem(pool, T + 1, 4306, 1))
	end)

	it("splits coin in the proportions the window showed", function()
		window(T)
		assert.same({ boss = 600, mob = 200, pick = 0, box = 0, other = 0 }, Source.ClaimCoin(pool, T + 1, 800))
		-- Claimed: the next coin has nothing to go on.
		assert.same({ boss = 0, mob = 0, pick = 0, box = 0, other = 50 }, Source.ClaimCoin(pool, T + 2, 50))
	end)

	it("always hands back exactly the amount it was given", function()
		Source.Add(pool, T, { { sources = {
			{ guid = "a", npc = 13596, quantity = 1 },
			{ guid = "b", npc = 1, quantity = 1 },
			{ guid = "c", quantity = 1 },
		} } }, bosses)
		local split = Source.ClaimCoin(pool, T, 100)
		assert.equal(100, split.boss + split.mob + split.other)
	end)

	it("counts a window once however often it is reported", function()
		window(T)
		window(T + 1)
		assert.equal("boss", Source.ClaimItem(pool, T + 2, 17732, 1))
		assert.equal("other", Source.ClaimItem(pool, T + 2, 17732, 1))
	end)

	it("calls loot it never saw in a window other", function()
		assert.equal("other", Source.ClaimItem(pool, T, 999, 1))
		assert.equal("other", Source.ClaimItem(pool, T, nil, 1))
	end)

	it("forgets a window nobody claimed from", function()
		window(T)
		local late = T + Source.WINDOW + 1
		assert.equal("other", Source.ClaimItem(pool, late, 17732, 1))
		assert.same({ boss = 0, mob = 0, pick = 0, box = 0, other = 70 }, Source.ClaimCoin(pool, late, 70))
	end)

	it("treats a source that is not a creature as other", function()
		Source.Add(pool, T, { { item = 8153, sources = { { guid = "node1", quantity = 1 } } } }, bosses)
		assert.equal("other", Source.ClaimItem(pool, T, 8153, 1))
	end)

	it("treats a box opened from the bags as a box, and a chest as other", function()
		Source.Add(pool, T, {
			{ item = 7909, sources = { { guid = "Item-0-0-0-0-12345", quantity = 1 } } },
			{ sources = { { guid = "Item-0-0-0-0-12345", quantity = 900 } } },
		}, bosses)
		Source.Add(pool, T, { { item = 3858, sources = { { guid = "GameObject-0-1-2-3-4-5", quantity = 2 } } } }, bosses)
		assert.equal("box", Source.ClaimItem(pool, T, 7909, 1))
		assert.equal("other", Source.ClaimItem(pool, T, 3858, 2))
		assert.equal(900, Source.Pending(pool, T, "box"))
		assert.equal(900, Source.ClaimCoin(pool, T + 1, 900).box)
		assert.equal(0, Source.Pending(pool, T + 1, "box"))
	end)

	it("takes a second box from the same stack as a new window", function()
		local slots = { { sources = { { guid = "Item-0-0-0-0-77", quantity = 50 } } } }
		Source.Add(pool, T, slots, bosses, nil, 1)
		Source.Add(pool, T, slots, bosses, nil, 1) -- the same window reported again
		assert.equal(50, Source.Pending(pool, T, "box"))
		Source.Add(pool, T + 1, slots, bosses, nil, 2)
		assert.equal(100, Source.Pending(pool, T + 1, "box"))
	end)

	it("files a whole pickpocket window as pickpocket, even from a boss", function()
		Source.Add(pool, T, {
			{ item = 16885, sources = { { guid = "boss1", npc = 13596, quantity = 1 } } },
			{ sources = { { guid = "boss1", npc = 13596, quantity = 80 } } },
		}, bosses, "pick")
		assert.equal("pick", Source.ClaimItem(pool, T, 16885, 1))
		assert.equal(80, Source.ClaimCoin(pool, T, 80).pick)
	end)
end)
