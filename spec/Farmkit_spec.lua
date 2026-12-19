describe("Farmkit", function()
	local Farmkit

	before_each(function()
		Farmkit = LoadModel().Farmkit
	end)

	local function stack(bag, slot, id, count, extra)
		local s = { bag = bag, slot = slot, id = id, count = count }
		for k, v in pairs(extra or {}) do
			s[k] = v
		end
		return s
	end

	local function plan(items, state, keep)
		state.bags = state.bags or {}
		state.bank = state.bank or {}
		state.worn = state.worn or {}
		return Farmkit.Plan({ items = items, keep = keep or {} }, state)
	end

	it("plans nothing for an empty kit", function()
		local p = plan({}, { bags = { stack(0, 1, 2589, 5) } })
		assert.equals(0, #p.moves)
		assert.equals(0, #p.missing)
	end)

	it("tops a stock item up to exactly its count", function()
		local p = plan({ { id = 13446, role = "stock", count = 10 } }, {
			bags = { stack(0, 1, 13446, 4) },
			bank = { stack(-1, 1, 13446, 5), stack(-1, 2, 13446, 5) },
		})
		assert.same({
			{ kind = "take", bag = -1, slot = 1, id = 13446 },
			{ kind = "take", bag = -1, slot = 2, id = 13446, count = 1 },
		}, p.moves)
		assert.equals(0, #p.missing)
	end)

	it("banks exactly the excess over several stacks", function()
		local p = plan({ { id = 13446, role = "stock", count = 10 } }, {
			bags = { stack(0, 1, 13446, 5), stack(0, 2, 13446, 5), stack(0, 3, 13446, 4) },
		})
		assert.same({ { kind = "deposit", bag = 0, slot = 3, id = 13446 } }, p.moves)
		local total = 14
		for _, m in ipairs(p.moves) do
			total = total - (m.count or 4)
		end
		assert.equals(10, total)
	end)

	it("banks what is not in the kit", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bags = { stack(0, 1, 13446, 1), stack(0, 2, 2589, 5) },
		})
		assert.same({ { kind = "deposit", bag = 0, slot = 2, id = 2589 } }, p.moves)
	end)

	it("never banks conjured, Hearthstone, Soul Shard, keep list, special bags", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bags = {
				stack(0, 1, 13446, 1),
				stack(0, 2, 5349, 20, { conjured = true }),
				stack(0, 3, 6948, 1),
				stack(0, 4, 6265, 5),
				stack(0, 5, 777, 1),
				stack(0, 6, 888, 1, { special = true }),
			},
		}, { [777] = true })
		assert.equals(0, #p.moves)
	end)

	it("does nothing for a worn wear item", function()
		local p = plan({ { id = 11815, role = "wear", slot = 13 } }, { worn = { [13] = 11815 } })
		assert.equals(0, #p.moves)
		assert.equals(0, #p.missing)
	end)

	it("equips a wear item from the bags", function()
		local p = plan({ { id = 11815, role = "wear", slot = 14 } }, { bags = { stack(1, 3, 11815, 1) } })
		assert.same({ { kind = "equip", bag = 1, slot = 3, id = 11815, invSlot = 14 } }, p.moves)
	end)

	it("takes a wear item from the bank first", function()
		local p = plan({ { id = 11815, role = "wear", slot = 14 } }, { bank = { stack(-1, 4, 11815, 1) } })
		assert.same({ { kind = "take", bag = -1, slot = 4, id = 11815 } }, p.moves)
		assert.is_nil(p.moves[1].count)
	end)

	it("reports a wear item found nowhere as missing", function()
		local p = plan({ { id = 11815, role = "wear", slot = 14 } }, {})
		assert.same({ { id = 11815, short = 1 } }, p.missing)
	end)

	it("two copies of one trinket in 13 and 14 need nothing", function()
		local items = { { id = 11815, role = "wear", slot = 13 }, { id = 11815, role = "wear", slot = 14 } }
		local p = plan(items, { worn = { [13] = 11815, [14] = 11815 } })
		assert.equals(0, #p.moves)
		p = plan(items, { worn = { [13] = 11815 }, bags = { stack(0, 1, 11815, 1) } })
		assert.same({ { kind = "equip", bag = 0, slot = 1, id = 11815, invSlot = 14 } }, p.moves)
	end)

	it("one bag copy cannot fill two wear slots", function()
		local items = { { id = 11815, role = "wear", slot = 13 }, { id = 11815, role = "wear", slot = 14 } }
		local p = plan(items, { bags = { stack(0, 1, 11815, 1) } })
		assert.equals(1, #p.moves)
		assert.same({ { id = 11815, short = 1 } }, p.missing)
	end)

	it("a carry item worn in an unclaimed slot is present", function()
		local p = plan({ { id = 25653, role = "carry" } }, { worn = { [13] = 25653 } })
		assert.equals(0, #p.moves)
		assert.equals(0, #p.missing)
	end)

	it("reports what is missing", function()
		local p = plan({ { id = 13446, role = "stock", count = 10 } }, {
			bags = { stack(0, 1, 13446, 3) },
			bank = { stack(-1, 1, 13446, 2) },
		})
		assert.same({ { id = 13446, short = 5 } }, p.missing)
	end)

	it("skips locked slots", function()
		local p = plan({}, { bags = { stack(0, 1, 2589, 5, { locked = true }) } })
		assert.equals(0, #p.moves)
		p = plan({ { id = 1, role = "carry" } }, { bags = { stack(0, 1, 2589, 5, { locked = true }) } })
		assert.equals(0, #p.moves)
	end)

	it("orders deposits before equips before takes", function()
		local p = plan({
			{ id = 11815, role = "wear", slot = 14 },
			{ id = 13446, role = "stock", count = 2 },
		}, {
			bags = { stack(0, 1, 2589, 5), stack(0, 2, 11815, 1) },
			bank = { stack(-1, 1, 13446, 2) },
		})
		assert.same({ "deposit", "equip", "take" }, { p.moves[1].kind, p.moves[2].kind, p.moves[3].kind })
	end)

	it("defaults a carry count to 1 and leaves a worn replaced item alone", function()
		local p = plan({ { id = 11815, role = "wear", slot = 14 }, { id = 5, role = "carry" } }, {
			bags = { stack(0, 1, 11815, 1), stack(0, 2, 5, 1) },
			worn = { [14] = 999 },
		})
		assert.equals("equip", p.moves[1].kind)
		assert.equals(1, #p.moves)
	end)

	it("never banks an always-kept item even when it is in the kit above its count", function()
		local p = plan({ { id = 6948, role = "stock", count = 1 }, { id = 5350, role = "stock", count = 1 } }, {
			bags = {
				stack(0, 1, 6948, 1),
				stack(0, 2, 6948, 1),
				stack(0, 3, 5350, 20, { conjured = true }),
				stack(0, 4, 777, 3),
			},
		}, { [777] = true })
		assert.equals(0, #p.moves)
		assert.equals(0, #p.missing)
	end)

	it("Stalled is true only for the same move", function()
		local m = { kind = "take", bag = -1, slot = 2, id = 5 }
		assert.is_true(Farmkit.Stalled({ kind = "take", bag = -1, slot = 2, id = 5, count = 3 }, m))
		assert.is_false(Farmkit.Stalled({ kind = "take", bag = -1, slot = 3, id = 5 }, m))
		assert.is_false(Farmkit.Stalled(nil, m))
	end)
end)
