describe("Farmkit", function()
	local Farmkit

	before_each(function()
		Farmkit = LoadModel().Farmkit
	end)

	-- A bag or bank stack. Unless `extra` says otherwise it is an unbound material
	-- (class 7) worth 1 copper that stacks to 20, so it is banked when not in the kit.
	local function stack(bag, slot, id, count, extra)
		local s = { bag = bag, slot = slot, id = id, count = count, class = 7, bound = false, value = 1, stackMax = 20 }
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

	-- Was "banks exactly the excess": a kit count is now a minimum.
	it("keeps kit items above their count", function()
		local p = plan({ { id = 13446, role = "stock", count = 10 } }, {
			bags = { stack(0, 1, 13446, 5), stack(0, 2, 13446, 5), stack(0, 3, 13446, 4) },
		})
		assert.equals(0, #p.moves)
		assert.equals(0, #p.didntFit)
	end)

	it("banks what is not in the kit", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bags = { stack(0, 1, 13446, 1), stack(0, 2, 2589, 5) },
		})
		assert.same({ { kind = "deposit", bag = 0, slot = 2, id = 2589 } }, p.moves)
	end)

	it("a state with no bankFree has no limit", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bags = { stack(0, 1, 13446, 1), stack(0, 2, 2589, 5) },
		})
		assert.is_nil(p.didntFit[1])
		local bags = {}
		for i = 1, 30 do
			bags[i] = stack(0, i, 1000 + i, 1, { class = 2, bound = true })
		end
		p = plan({ { id = 13446, role = "stock", count = 1 } }, { bags = bags })
		assert.equals(30, #p.moves)
		assert.equals(0, #p.didntFit)
	end)

	it("Stays: the kinds that stay", function()
		local function stays(t)
			return Farmkit.Stays(t)
		end
		assert.is_true(stays({ id = 1, bound = true }), "class nil")
		assert.is_true(stays({ id = 1, class = 0, bound = true }), "consumable, bound")
		assert.is_true(stays({ id = 1, class = 5, bound = false }), "reagent")
		assert.is_false(stays({ id = 1, class = 12, bound = true, questReady = false }), "quest, not ready")
		assert.is_true(stays({ id = 1, class = 12, bound = true, questReady = true }), "quest, ready")
		assert.is_true(stays({ id = 1, class = 4, bindType = 4, bound = true, questReady = true }), "bind type 4, ready")
		assert.is_false(stays({ id = 1, class = 7, bound = false }), "material, unbound")
		assert.is_true(stays({ id = 1, class = 7, bound = false, questReady = true }), "material for a ready quest")
		assert.is_false(stays({ id = 1, class = 7, bound = false, questReady = false }), "material, quest not ready")
		assert.equals(5, Farmkit.Group({ id = 1, class = 7, questReady = false }))
		assert.is_false(stays({ id = 1, class = 4, bindType = 4, bound = true, questReady = false }), "bind 4, not ready")
		assert.is_true(stays({ id = 1, class = 0, bindType = 4, bound = true }), "consumable with bind type 4")
		assert.is_false(stays({ id = 1, class = 2, bound = true }), "weapon, bound")
		assert.is_true(stays({ id = 1, class = 2, bound = false }), "weapon, unbound")
		assert.is_true(stays({ id = 1, class = 9, bound = false }), "recipe, unbound")
	end)

	it("Group orders taken-off gear, other bound, quest, materials", function()
		local swapped = { [100] = true }
		assert.equals(2, Farmkit.Group({ id = 100, class = 4, bound = true }, swapped))
		assert.equals(3, Farmkit.Group({ id = 101, class = 4, bound = true }, swapped))
		assert.equals(4, Farmkit.Group({ id = 102, class = 12, bound = true }, swapped))
		assert.equals(4, Farmkit.Group({ id = 103, class = 4, bindType = 4, bound = true }, swapped))
		assert.equals(5, Farmkit.Group({ id = 104, class = 7 }, swapped))
	end)

	it("leaves unbound gear, consumables and ready quest items in the bags", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bags = {
				stack(0, 1, 13446, 1),
				stack(0, 2, 300, 1, { class = 4, bound = false }),
				stack(0, 3, 301, 5, { class = 0 }),
				stack(0, 4, 302, 15, { class = 12, bound = true, questReady = true }),
				stack(0, 5, 303, 4, { class = 12, bound = true, questReady = false }),
				stack(0, 6, 304, 1, { class = 4, bound = true }),
			},
		})
		assert.same({
			{ kind = "deposit", bag = 0, slot = 6, id = 304 },
			{ kind = "deposit", bag = 0, slot = 5, id = 303 },
		}, p.moves)
	end)

	it("merges first even with no free slot", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bankFree = 0,
			bank = { stack(-1, 1, 2589, 10) },
			bags = { stack(0, 1, 13446, 1), stack(0, 2, 2589, 8), stack(0, 3, 500, 1, { class = 2, bound = true }) },
		})
		assert.same({ { kind = "deposit", bag = 0, slot = 2, id = 2589 } }, p.moves)
		assert.same({ { id = 500, count = 1 } }, p.didntFit)
	end)

	it("two bag stacks of one id compete for the bank's room", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bankFree = 0,
			bank = { stack(-1, 1, 2589, 10) },
			bags = { stack(0, 1, 13446, 1), stack(0, 2, 2589, 8), stack(0, 3, 2589, 8) },
		})
		assert.same({ { kind = "deposit", bag = 0, slot = 2, id = 2589 } }, p.moves)
		assert.same({ { id = 2589, count = 8 } }, p.didntFit)
	end)

	it("a stack that only partly fits the room goes to didntFit whole", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bankFree = 0,
			bank = { stack(-1, 1, 2589, 15) },
			bags = { stack(0, 1, 13446, 1), stack(0, 2, 2589, 8) },
		})
		assert.same({}, p.moves)
		assert.same({ { id = 2589, count = 8 } }, p.didntFit)
	end)

	it("priority when space is short", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bankFree = 2,
			bags = {
				stack(0, 1, 13446, 1),
				stack(0, 2, 600, 1, { value = 1000 }),
				stack(0, 3, 601, 4, { class = 12, bound = true, questReady = false }),
				stack(0, 4, 602, 1, { class = 4, bound = true, value = 50 }),
				stack(0, 5, 603, 1, { class = 2, bound = true, value = 500 }),
			},
		})
		assert.same({
			{ kind = "deposit", bag = 0, slot = 5, id = 603 },
			{ kind = "deposit", bag = 0, slot = 4, id = 602 },
		}, p.moves)
		assert.same({ { id = 601, count = 4 }, { id = 600, count = 1 } }, p.didntFit)
	end)

	it("keeps a slot for gear coming off", function()
		local p = plan({ { id = 200, role = "wear", slot = 1 } }, {
			bankFree = 1,
			worn = { [1] = 100 },
			bags = { stack(0, 1, 200, 1, { class = 4, bound = true }), stack(0, 2, 2589, 5) },
		})
		assert.same({ { kind = "equip", bag = 0, slot = 1, id = 200, invSlot = 1 } }, p.moves)
		assert.same({ { id = 2589, count = 5 } }, p.didntFit)
	end)

	it("a wear item found nowhere reserves no slot", function()
		local p = plan({ { id = 200, role = "wear", slot = 1 } }, {
			bankFree = 1,
			worn = { [1] = 100 },
			bags = { stack(0, 2, 2589, 5) },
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

	it("uses only the first wear entry of a slot", function()
		local items = { { id = 100, role = "wear", slot = 1 }, { id = 200, role = "wear", slot = 1 } }
		local p = plan(items, { worn = { [1] = 100 }, bags = { stack(0, 1, 200, 1) } })
		assert.same({ { kind = "deposit", bag = 0, slot = 1, id = 200 } }, p.moves)
		p = plan(items, { worn = { [1] = 200 }, bags = { stack(0, 1, 100, 1) } })
		assert.same({ { kind = "equip", bag = 0, slot = 1, id = 100, invSlot = 1 } }, p.moves)
	end)

	it("sums carry and stock entries of one id into one target", function()
		local items = { { id = 5, role = "stock", count = 10 }, { id = 5, role = "carry", count = 1 } }
		local p = plan(items, { bags = { stack(0, 1, 5, 11) } })
		assert.equals(0, #p.moves)
		p = plan(items, { bags = { stack(0, 1, 5, 10) }, bank = { stack(-1, 1, 5, 20) } })
		assert.same({ { kind = "take", bag = -1, slot = 1, id = 5, count = 1 } }, p.moves)
	end)

	it("does not plan a deposit from a skipped slot", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bags = { stack(0, 1, 13446, 3), stack(0, 2, 2589, 5), stack(1, 4, 2590, 1) },
			skip = { ["0:2"] = true, ["0:1"] = true },
		})
		assert.same({ { kind = "deposit", bag = 1, slot = 4, id = 2590 } }, p.moves)
	end)

	it("ALWAYS holds the warlock stones as a backstop", function()
		for _, id in ipairs({ 5232, 16896, 5509, 9421, 19004, 19013, 5522, 13603, 1254, 13701 }) do
			assert.is_true(Farmkit.ALWAYS[id], tostring(id))
		end
	end)

	it("Summary lists what did not fit", function()
		local text = Farmkit.Summary({ equipped = 0, taken = 0, banked = 1 }, {}, function(id)
			return "Item" .. id
		end, { 7, 8 })
		assert.equals("Kit ready: 0 equipped, 0 taken, 1 banked. Didn't fit: Item7, Item8.", text)
	end)

	describe("converges", function()
		-- A small world: bags and bank are lists of stacks, worn maps slot to id.
		-- Equipping a two-hander (id in twoHand) also takes the off-hand off.
		local function at(list, bag, slot)
			for i, s in ipairs(list) do
				if s.bag == bag and s.slot == slot then
					return i, s
				end
			end
		end
		-- Gear the kit takes off is soulbound armour and goes in `swapped`.
		local function offGear(w, bag, slot, id)
			w.swapped = w.swapped or {}
			w.swapped[id] = true
			return { bag = bag, slot = slot, id = id, count = 1, class = 4, bound = true, value = 1, stackMax = 1 }
		end
		local function put(list, bag, from, n)
			local slot = 1
			while at(list, bag, slot) do
				slot = slot + 1
			end
			local s = {}
			for k, v in pairs(from) do
				s[k] = v
			end
			s.bag, s.slot, s.count = bag, slot, n
			list[#list + 1] = s
		end
		local function apply(w, m)
			if m.kind == "equip" then
				local i, s = at(w.bags, m.bag, m.slot)
				table.remove(w.bags, i)
				local old = w.worn[m.invSlot]
				w.worn[m.invSlot] = s.id
				if old then
					w.bags[#w.bags + 1] = offGear(w, m.bag, m.slot, old)
				end
				if w.twoHand and w.twoHand[s.id] and w.worn[17] then
					put(w.bags, 0, offGear(w, 0, 0, w.worn[17]), 1)
					w.worn[17] = nil
				end
			else
				local from, to, bag = w.bags, w.bank, -1
				if m.kind == "take" then
					from, to, bag = w.bank, w.bags, 0
				end
				local i, s = at(from, m.bag, m.slot)
				local n = m.count or s.count
				s.count = s.count - n
				if s.count == 0 then
					table.remove(from, i)
				end
				if w.bankFree then
					w.bankFree = w.bankFree + (m.kind == "take" and s.count == 0 and 1 or 0)
					w.bankFree = w.bankFree - (m.kind == "deposit" and 1 or 0)
				end
				put(to, bag, s, n)
			end
		end
		local function settle(kit, w)
			w.bags, w.bank, w.worn = w.bags or {}, w.bank or {}, w.worn or {}
			for n = 0, 50 do
				local m = Farmkit.Plan(kit, w).moves[1]
				if not m then
					return n
				end
				apply(w, m)
			end
			error("did not converge")
		end

		it("an upgraded helm added again", function()
			local kit = { items = {}, keep = {} }
			Farmkit.AddWorn(kit, { [1] = 100 })
			Farmkit.AddWorn(kit, { [1] = 200 })
			Farmkit.Add(kit, 100, "wear", { slot = 1 })
			Farmkit.Add(kit, 200, "wear", { slot = 1 })
			local w = { worn = { [1] = 200 }, bags = { stack(0, 1, 100, 1) } }
			assert.equals(1, settle(kit, w))
			assert.same({ [1] = 200 }, w.worn)
			-- Old saved data with both entries settles too.
			kit = { items = { { id = 100, role = "wear", slot = 1 }, { id = 200, role = "wear", slot = 1 } } }
			w = { worn = { [1] = 200 }, bags = { stack(0, 1, 100, 1) } }
			assert.is_true(settle(kit, w) <= 2)
		end)

		it("a two-hander replacing main and off-hand", function()
			local kit = { items = {}, keep = {} }
			Farmkit.AddWorn(kit, { [16] = 30, [17] = 31 })
			Farmkit.AddWorn(kit, { [16] = 40 })
			local w = { worn = { [16] = 30, [17] = 31 }, bags = { stack(0, 1, 40, 1) }, twoHand = { [40] = true } }
			assert.equals(3, settle(kit, w))
			assert.same({ [16] = 40 }, w.worn)
			assert.equals(0, #w.bags)
		end)

		it("stock and carry of one id", function()
			local kit = { items = { { id = 5, role = "stock", count = 10 }, { id = 5, role = "carry", count = 1 } } }
			local w = { bags = { stack(0, 1, 5, 10) }, bank = { stack(-1, 1, 5, 20) } }
			assert.equals(1, settle(kit, w))
		end)

		it("a kit item in both bags and bank", function()
			local kit = { items = { { id = 5, role = "stock", count = 5 }, { id = 9, role = "wear", slot = 13 } } }
			local w = {
				bags = { stack(0, 1, 5, 3), stack(0, 2, 9, 1), stack(0, 3, 5, 1) },
				bank = { stack(-1, 1, 5, 10), stack(-1, 2, 9, 1) },
			}
			assert.equals(2, settle(kit, w))
			assert.same({ [13] = 9 }, w.worn)
		end)

		it("keeps a slot for gear coming off, then banks it", function()
			local kit = { items = { { id = 200, role = "wear", slot = 1 } } }
			local w = {
				bankFree = 1,
				worn = { [1] = 100 },
				bags = { stack(0, 1, 200, 1, { class = 4, bound = true }), stack(0, 2, 2589, 5) },
			}
			assert.equals(2, settle(kit, w))
			assert.same({ [1] = 200 }, w.worn)
			assert.equals(1, #w.bank)
			assert.equals(100, w.bank[1].id)
			assert.equals(2589, w.bags[1].id)
			assert.same({ { id = 2589, count = 5 } }, Farmkit.Plan(kit, w).didntFit)
		end)
	end)

	describe("editing", function()
		local function nameOf(id)
			return "Item" .. id
		end

		it("Get creates the defaults once", function()
			local db = { kits = {} }
			local kit = Farmkit.Get(db, "Mara")
			assert.same({}, kit.items)
			assert.is_true(kit.keep[7005])
			assert.is_false(kit.confirmed)
			assert.equals(kit, Farmkit.Get(db, "Mara"))
		end)

		it("Add dedupes wear by slot and carry/stock by id", function()
			local kit = { items = {}, keep = {}, confirmed = true }
			assert.is_true(Farmkit.Add(kit, 100, "wear", { slot = 13 }))
			assert.is_false(kit.confirmed)
			Farmkit.Add(kit, 100, "wear", { slot = 13 })
			assert.equals(1, #kit.items)
			Farmkit.Add(kit, 100, "wear", { slot = 14 })
			assert.equals(2, #kit.items)
			Farmkit.Add(kit, 200, "stock", { count = 5 })
			Farmkit.Add(kit, 200, "stock", { count = 8 })
			assert.equals(3, #kit.items)
			assert.equals(8, kit.items[3].count)
			Farmkit.Add(kit, 300, "carry")
			assert.equals(1, kit.items[4].count)
		end)

		it("Add replaces the wear entry already in a slot", function()
			local kit = { items = { { id = 7, role = "stock", count = 3 } }, keep = {} }
			Farmkit.Add(kit, 100, "wear", { slot = 1 })
			Farmkit.Add(kit, 200, "wear", { slot = 1 })
			assert.same({ { id = 7, role = "stock", count = 3 }, { id = 200, role = "wear", slot = 1 } }, kit.items)
		end)

		it("Add updates the one carry/stock entry of an id", function()
			local kit = { items = {}, keep = {} }
			Farmkit.Add(kit, 5, "stock", { count = 10 })
			Farmkit.Add(kit, 5, "carry", { count = 1 })
			assert.same({ { id = 5, role = "carry", count = 1 } }, kit.items)
		end)

		it("Add keeps the count of an id already in the kit", function()
			local kit = { items = {}, keep = {} }
			Farmkit.Add(kit, 5, "stock", { count = 10 })
			Farmkit.Add(kit, 5, "stock")
			assert.equals(10, kit.items[1].count)
			assert.is_true(Farmkit.Has(kit, 5))
			assert.is_false(Farmkit.Has(kit, 6))
		end)

		it("SetRole to wear replaces the wear entry in that slot", function()
			local kit = { items = { { id = 100, role = "wear", slot = 1 }, { id = 200, role = "carry", count = 1 } } }
			assert.is_true(Farmkit.SetRole(kit, 2, "wear", 1))
			assert.same({ { id = 200, role = "wear", slot = 1 } }, kit.items)
		end)

		it("SetRole to wear a ring or trinket takes the free twin slot", function()
			local kit = { items = { { id = 100, role = "wear", slot = 13 }, { id = 200, role = "stock", count = 1 } } }
			assert.is_true(Farmkit.SetRole(kit, 2, "wear", 13))
			assert.same({ { id = 100, role = "wear", slot = 13 }, { id = 200, role = "wear", slot = 14 } }, kit.items)
			kit.items[3] = { id = 300, role = "carry", count = 1 }
			assert.is_true(Farmkit.SetRole(kit, 3, "wear", 13))
			assert.same({ { id = 200, role = "wear", slot = 14 }, { id = 300, role = "wear", slot = 13 } }, kit.items)
		end)

		it("SetRole merges into the id's other carry/stock entry", function()
			local kit = { items = { { id = 5, role = "stock", count = 10 }, { id = 5, role = "wear", slot = 13 } } }
			assert.is_true(Farmkit.SetRole(kit, 2, "carry"))
			assert.same({ { id = 5, role = "carry", count = 10 } }, kit.items)
			kit.items[2] = { id = 5, role = "stock", count = 3 }
			assert.is_true(Farmkit.SetRole(kit, 2, "carry"))
			assert.same({ { id = 5, role = "carry", count = 10 } }, kit.items)
		end)

		it("AddWorn replaces the whole wear set in slot order", function()
			local kit = { items = {
				{ id = 1, role = "wear", slot = 1 },
				{ id = 2, role = "wear", slot = 17 },
				{ id = 3, role = "stock", count = 4 },
			} }
			Farmkit.AddWorn(kit, { [16] = 40, [1] = 10, [13] = 20 })
			assert.same({
				{ id = 3, role = "stock", count = 4 },
				{ id = 10, role = "wear", slot = 1 },
				{ id = 20, role = "wear", slot = 13 },
				{ id = 40, role = "wear", slot = 16 },
			}, kit.items)
		end)

		it("Add refuses a wear entry without a slot", function()
			local kit = { items = {}, keep = {} }
			assert.is_false(Farmkit.Add(kit, 100, "wear"))
			assert.equals(0, #kit.items)
		end)

		it("Remove, SetCount and Keep clear confirmed", function()
			local kit = { items = { { id = 1, role = "stock", count = 2 } }, keep = {}, confirmed = true }
			Farmkit.SetCount(kit, 1, 4.7)
			assert.equals(4, kit.items[1].count)
			assert.is_false(kit.confirmed)
			Farmkit.SetCount(kit, 1, 0)
			assert.equals(1, kit.items[1].count)
			kit.confirmed = true
			Farmkit.Keep(kit, 55, true)
			assert.is_true(kit.keep[55])
			assert.is_false(kit.confirmed)
			Farmkit.Keep(kit, 55, false)
			assert.is_nil(kit.keep[55])
			kit.confirmed = true
			Farmkit.Remove(kit, 1)
			assert.equals(0, #kit.items)
			assert.is_false(kit.confirmed)
		end)

		it("SetRole needs a slot for wear and clears it when leaving wear", function()
			local kit = { items = { { id = 1, role = "carry", count = 1 } }, keep = {}, confirmed = true }
			assert.is_false(Farmkit.SetRole(kit, 1, "wear"))
			assert.equals("carry", kit.items[1].role)
			assert.is_true(kit.confirmed)
			assert.is_true(Farmkit.SetRole(kit, 1, "wear", 13))
			assert.equals(13, kit.items[1].slot)
			assert.is_false(kit.confirmed)
			assert.is_true(Farmkit.SetRole(kit, 1, "stock"))
			assert.is_nil(kit.items[1].slot)
			assert.equals(1, kit.items[1].count)
			assert.equals("stock", kit.items[1].role)
		end)

		it("AddWorn maps slots", function()
			local kit = { items = {}, keep = {} }
			Farmkit.AddWorn(kit, { [1] = 10, [13] = 20, [0] = 99, [20] = 98 })
			assert.equals(2, #kit.items)
			local by = {}
			for _, e in ipairs(kit.items) do
				assert.equals("wear", e.role)
				by[e.slot] = e.id
			end
			assert.same({ [1] = 10, [13] = 20 }, by)
		end)

		it("AddBags sums stacks, skips always-kept and conjured, gear carries x1", function()
			local kit = { items = { { id = 7, role = "carry", count = 1 } }, keep = {} }
			Farmkit.AddBags(kit, {
				{ id = 200, count = 10 },
				{ id = 200, count = 5 },
				{ id = 300, count = 1 },
				{ id = 6948, count = 1 },
				{ id = 5, count = 20, conjured = true },
				{ id = 7, count = 3 },
			}, function(id)
				return id == 300
			end)
			assert.equals(3, #kit.items)
			assert.same({ id = 200, role = "stock", count = 15 }, kit.items[2])
			assert.same({ id = 300, role = "carry", count = 1 }, kit.items[3])
		end)

		it("NeedsPreview follows confirmed", function()
			assert.is_true(Farmkit.NeedsPreview({ confirmed = false }))
			assert.is_false(Farmkit.NeedsPreview({ confirmed = true }))
		end)

		it("Describe words the plan", function()
			local p = {
				moves = {
					{ kind = "deposit", id = 1 },
					{ kind = "deposit", id = 2 },
					{ kind = "equip", id = 3 },
					{ kind = "take", id = 4, count = 2 },
					{ kind = "take", id = 5, bag = -1, slot = 3 },
				},
				missing = { { id = 6, short = 3 } },
			}
			local state = { bank = { { bag = -1, slot = 3, id = 5, count = 20 } } }
			assert.same({
				"Bank: Item1, Item2",
				"Equip: Item3",
				"Take: Item4 \195\1512, Item5 \195\15120",
				"Missing: Item6 \195\1513",
			}, Farmkit.Describe(p, nameOf, state))
			assert.same({ "Take: Item5 \195\1511" }, Farmkit.Describe({
				moves = { { kind = "take", id = 5, bag = -1, slot = 3 } },
				missing = {},
			}, nameOf))
			assert.same({ "Kit ready, nothing to move." }, Farmkit.Describe({ moves = {}, missing = {} }, nameOf))
		end)

		it("Describe lists what won't fit", function()
			local lines = Farmkit.Describe({ moves = {}, missing = {}, didntFit = { { id = 7, count = 3 } } }, nameOf)
			assert.same({ "Won't fit: Item7 \195\1513" }, lines)
		end)

		it("Describe sums two stacks of one id that won't fit", function()
			local lines = Farmkit.Describe({ moves = {}, missing = {},
				didntFit = { { id = 7, count = 3 }, { id = 7, count = 4 } } }, nameOf)
			assert.same({ "Won't fit: Item7 \195\1517" }, lines)
		end)

		it("SLOT_OF maps equip locations to inventory slots", function()
			assert.equals(13, Farmkit.SLOT_OF.INVTYPE_TRINKET)
			assert.equals(16, Farmkit.SLOT_OF.INVTYPE_2HWEAPON)
			assert.equals(5, Farmkit.SLOT_OF.INVTYPE_ROBE)
			assert.is_nil(Farmkit.SLOT_OF.INVTYPE_BAG)
		end)

		it("Summary words the result", function()
			assert.equals(
				"Kit ready: 2 equipped, 5 taken, 14 banked.",
				Farmkit.Summary({ equipped = 2, taken = 5, banked = 14 }, {}, nameOf)
			)
			assert.equals(
				"Kit ready: 2 equipped, 5 taken, 14 banked. Missing: Item9 \195\1513.",
				Farmkit.Summary({ equipped = 2, taken = 5, banked = 14 }, { { id = 9, short = 3 } }, nameOf)
			)
		end)
	end)
end)
