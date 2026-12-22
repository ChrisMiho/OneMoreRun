describe("Junk", function()
	local Junk
	local known = { [100] = true }
	local KEEP = 3000

	before_each(function()
		local ns = LoadModel()
		Junk = LoadAddonFile("src/Junk.lua", ns).Junk
	end)

	it("allows a grey that was looted in the instance", function()
		assert.is_true(Junk.Allowed({ itemID = 100, quality = 0, stackCount = 3 }, nil, known, KEEP))
	end)

	it("never allows anything that is not grey", function()
		for quality = 1, 5 do
			assert.is_false(Junk.Allowed({ itemID = 100, quality = quality, stackCount = 1 }, nil, known, KEEP))
		end
		assert.is_false(Junk.Allowed({ itemID = 100, stackCount = 1 }, nil, known, KEEP))
	end)

	it("never allows a grey it did not see looted", function()
		assert.is_false(Junk.Allowed({ itemID = 200, quality = 0, stackCount = 1 }, nil, known, KEEP))
	end)

	it("keeps a grey the auction house values", function()
		assert.is_false(Junk.Allowed({ itemID = 100, quality = 0, stackCount = 2 }, 1500, known, KEEP))
		assert.is_true(Junk.Allowed({ itemID = 100, quality = 0, stackCount = 1 }, 1500, known, KEEP))
	end)

	it("leaves a locked or empty slot alone", function()
		assert.is_false(Junk.Allowed({ itemID = 100, quality = 0, stackCount = 1, isLocked = true }, nil, known, KEEP))
		assert.is_false(Junk.Allowed(nil, nil, known, KEEP))
		assert.is_false(Junk.Allowed({ quality = 0 }, nil, known, KEEP))
	end)

	describe("Split", function()
		local prices = { [100] = 500, [101] = 14000, [102] = 1000 }
		local function ahOf(info)
			return prices[info.itemID]
		end
		local seen = { [100] = true, [101] = true, [102] = true, [103] = true }

		it("counts the greys that can go and the ones the limit keeps", function()
			local slots = {
				{ itemID = 100, quality = 0, stackCount = 2, name = "Broken Fang" },
				{ itemID = 101, quality = 0, stackCount = 1, name = "Mangy Claw" },
				{ itemID = 103, quality = 0, stackCount = 1, name = "Unpriced Rag" },
				{ itemID = 200, quality = 0, stackCount = 1, name = "Carried Grey" },
				{ itemID = 100, quality = 1, stackCount = 1, name = "Not Grey" },
				{ itemID = 100, quality = 0, stackCount = 1, isLocked = true, name = "Locked" },
			}
			local split = Junk.Split(slots, ahOf, seen, 10000)
			assert.equal(2, split.can)
			assert.equal(2, #split.allowed)
			assert.same({ { name = "Mangy Claw", ah = 14000 } }, split.kept)
		end)

		it("agrees with Allowed for every slot it lets go", function()
			local slots = {
				{ itemID = 100, quality = 0, stackCount = 1 },
				{ itemID = 102, quality = 0, stackCount = 3 },
				{ itemID = 101, quality = 0, stackCount = 1 },
			}
			local split = Junk.Split(slots, ahOf, seen, 10000)
			for _, item in ipairs(split.allowed) do
				assert.is_true(Junk.Allowed(item.info, item.ah, seen, 10000))
			end
			assert.equal(2, split.can)
		end)

		it("keeps a stack worth exactly the limit, as Allowed does", function()
			local slots = { { itemID = 102, quality = 0, stackCount = 10, name = "Tin Ring" } }
			local split = Junk.Split(slots, ahOf, seen, 10000)
			assert.is_false(Junk.Allowed(slots[1], 1000, seen, 10000))
			assert.equal(0, split.can)
			assert.same({ { name = "Tin Ring", ah = 10000 } }, split.kept)
		end)

		it("keeps nothing with a limit of 0 only when nothing is priced", function()
			local slots = { { itemID = 103, quality = 0, stackCount = 1, name = "Unpriced Rag" } }
			local split = Junk.Split(slots, ahOf, seen, 0)
			assert.equal(1, split.can)
			assert.same({}, split.kept)
		end)

		it("names a kept item from its link when it has no name", function()
			local slots = { { itemID = 101, quality = 0, stackCount = 1,
				link = "|cff9d9d9d|Hitem:101::::::::60:::::|h[Mangy Claw]|h|r" } }
			local split = Junk.Split(slots, ahOf, seen, 10000)
			assert.equal("Mangy Claw", split.kept[1].name)
		end)

		it("copes with empty bags", function()
			local split = Junk.Split({}, ahOf, seen, 10000)
			assert.equal(0, split.can)
			assert.same({}, split.kept)
		end)
	end)

	-- After a destroy the bags can catch up late: "refused" only at the last look.
	describe("Verdict", function()
		local item = { bag = 0, slot = 3, itemID = 100, count = 2 }

		it("counts it gone once the slot is empty", function()
			assert.equal("gone", Junk.Verdict(item, nil, false))
		end)

		it("counts it gone once the slot holds something else", function()
			assert.equal("gone", Junk.Verdict(item, { itemID = 200, stackCount = 1 }, false))
		end)

		it("waits while the item still shows and looks remain", function()
			assert.equal("wait", Junk.Verdict(item, { itemID = 100, stackCount = 2 }, false))
			assert.equal("wait", Junk.Verdict(item, { itemID = 100, stackCount = 2, isLocked = true }, false))
		end)

		it("says refused only when the last look still finds it", function()
			assert.equal("refused", Junk.Verdict(item, { itemID = 100, stackCount = 2 }, true))
			assert.equal("gone", Junk.Verdict(item, nil, true))
		end)
	end)
end)
