describe("Farmkit", function()
	local Farmkit

	before_each(function()
		Farmkit = LoadModel().Farmkit
	end)

	-- A bag or bank stack; `extra` adds fields (locked, conjured).
	local function stack(bag, slot, id, count, extra)
		local s = { bag = bag, slot = slot, id = id, count = count }
		for k, v in pairs(extra or {}) do
			s[k] = v
		end
		return s
	end

	local function plan(items, state)
		state.bags = state.bags or {}
		state.bank = state.bank or {}
		state.worn = state.worn or {}
		return Farmkit.Plan({ items = items }, state)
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

	it("keeps kit items above their count", function()
		local p = plan({ { id = 13446, role = "stock", count = 10 } }, {
			bags = { stack(0, 1, 13446, 5), stack(0, 2, 13446, 5), stack(0, 3, 13446, 4) },
		})
		assert.equals(0, #p.moves)
	end)












	it("never plans a deposit, whatever the bags hold", function()
		local p = plan({ { id = 13446, role = "stock", count = 1 } }, {
			bags = { stack(0, 1, 13446, 1), stack(0, 2, 2589, 5), stack(0, 3, 500, 1, { class = 2, bound = true }) },
		})
		assert.same({}, p.moves)
	end)

	it("grabs a banked riding set and leaves it in the bags", function()
		local items = {
			{ id = 11122, role = "ride", count = 1 }, -- Carrot on a Stick
			{ id = 25653, role = "ride", count = 1 }, -- a riding crop
			{ id = 7187, role = "ride", count = 1 }, -- boots
			{ id = 7188, role = "ride", count = 1 }, -- gloves
		}
		local p = plan(items, {
			bags = { stack(0, 1, 7187, 1) },
			worn = { [10] = 7188 }, -- worn in a slot no wear entry claims: present
			bank = { stack(-1, 1, 11122, 1), stack(-1, 2, 25653, 1) },
		})
		assert.same({
			{ kind = "take", bag = -1, slot = 1, id = 11122 },
			{ kind = "take", bag = -1, slot = 2, id = 25653 },
		}, p.moves)
		assert.equals(0, #p.missing)
	end)

	it("grabs a riding item the farm gear took the slot of", function()
		-- Farm trinket worn in 13 by the kit; the riding trinket is in the bank.
		local p = plan({ { id = 900, role = "wear", slot = 13 }, { id = 11122, role = "ride", count = 1 } }, {
			worn = { [13] = 900 },
			bank = { stack(-1, 1, 11122, 1) },
		})
		assert.same({ { kind = "take", bag = -1, slot = 1, id = 11122 } }, p.moves)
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

	it("orders equips before takes", function()
		local p = plan({
			{ id = 11815, role = "wear", slot = 14 },
			{ id = 13446, role = "stock", count = 2 },
		}, {
			bags = { stack(0, 1, 2589, 5), stack(0, 2, 11815, 1) },
			bank = { stack(-1, 1, 13446, 2) },
		})
		assert.same({ "equip", "take" }, { p.moves[1].kind, p.moves[2].kind })
	end)

	it("defaults a carry count to 1 and leaves a worn replaced item alone", function()
		local p = plan({ { id = 11815, role = "wear", slot = 14 }, { id = 5, role = "carry" } }, {
			bags = { stack(0, 1, 11815, 1), stack(0, 2, 5, 1) },
			worn = { [14] = 999 },
		})
		assert.equals("equip", p.moves[1].kind)
		assert.equals(1, #p.moves)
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
		assert.same({}, p.moves)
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
		-- Gear an equip takes off lands in the bags.
		local function offGear(_, bag, slot, id)
			return { bag = bag, slot = slot, id = id, count = 1 }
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
				assert.equals("take", m.kind)
				local i, s = at(w.bank, m.bag, m.slot)
				local n = m.count or s.count
				s.count = s.count - n
				if s.count == 0 then
					table.remove(w.bank, i)
				end
				put(w.bags, 0, s, n)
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
			local kit = { items = {} }
			Farmkit.AddWorn(kit, { [1] = 100 })
			Farmkit.AddWorn(kit, { [1] = 200 })
			Farmkit.Add(kit, 100, "wear", { slot = 1 })
			Farmkit.Add(kit, 200, "wear", { slot = 1 })
			local w = { worn = { [1] = 200 }, bags = { stack(0, 1, 100, 1) } }
			assert.equals(0, settle(kit, w)) -- the old helm stays in the bags
			assert.same({ [1] = 200 }, w.worn)
			-- Old saved data with both entries settles too.
			kit = { items = { { id = 100, role = "wear", slot = 1 }, { id = 200, role = "wear", slot = 1 } } }
			w = { worn = { [1] = 200 }, bags = { stack(0, 1, 100, 1) } }
			assert.is_true(settle(kit, w) <= 2)
		end)

		it("a two-hander replacing main and off-hand", function()
			local kit = { items = {} }
			Farmkit.AddWorn(kit, { [16] = 30, [17] = 31 })
			Farmkit.AddWorn(kit, { [16] = 40 })
			local w = { worn = { [16] = 30, [17] = 31 }, bags = { stack(0, 1, 40, 1) }, twoHand = { [40] = true } }
			assert.equals(1, settle(kit, w))
			assert.same({ [16] = 40 }, w.worn)
			-- What came off stays in the bags: putting it away is the player's.
			assert.equals(2, #w.bags)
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

	end)

	describe("editing", function()
		local function nameOf(id)
			return "Item" .. id
		end

		it("Get creates the defaults once and drops old banking fields", function()
			local db = { kits = { Old = { items = {}, keep = { [7005] = true }, confirmed = true } } }
			local kit = Farmkit.Get(db, "Mara")
			assert.same({ items = {} }, kit)
			assert.equals(kit, Farmkit.Get(db, "Mara"))
			assert.same({ items = {} }, Farmkit.Get(db, "Old"))
		end)

		it("Add dedupes wear by slot and carry/stock by id", function()
			local kit = { items = {} }
			assert.is_true(Farmkit.Add(kit, 100, "wear", { slot = 13 }))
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
			local kit = { items = { { id = 7, role = "stock", count = 3 } } }
			Farmkit.Add(kit, 100, "wear", { slot = 1 })
			Farmkit.Add(kit, 200, "wear", { slot = 1 })
			assert.same({ { id = 7, role = "stock", count = 3 }, { id = 200, role = "wear", slot = 1 } }, kit.items)
		end)

		it("Add updates the one carry/stock entry of an id", function()
			local kit = { items = {} }
			Farmkit.Add(kit, 5, "stock", { count = 10 })
			Farmkit.Add(kit, 5, "carry", { count = 1 })
			assert.same({ { id = 5, role = "carry", count = 1 } }, kit.items)
		end)

		it("Add keeps the count of an id already in the kit", function()
			local kit = { items = {} }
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
			local kit = { items = {} }
			assert.is_false(Farmkit.Add(kit, 100, "wear"))
			assert.equals(0, #kit.items)
		end)

		it("Remove and SetCount", function()
			local kit = { items = { { id = 1, role = "stock", count = 2 } } }
			Farmkit.SetCount(kit, 1, 4.7)
			assert.equals(4, kit.items[1].count)
			Farmkit.SetCount(kit, 1, 0)
			assert.equals(1, kit.items[1].count)
			Farmkit.Remove(kit, 1)
			assert.equals(0, #kit.items)
		end)

		it("SetRiding makes worn trinkets, boots and gloves the riding set", function()
			local kit = { items = {
				{ id = 7187, role = "carry", count = 1 },
				{ id = 50, role = "wear", slot = 1 },
				{ id = 999, role = "ride", count = 1 }, -- the old riding set goes
			} }
			Farmkit.SetRiding(kit, { [1] = 50, [8] = 7187, [10] = 7188, [13] = 11122, [14] = 11122, [16] = 60 })
			assert.same({
				{ id = 7187, role = "ride", count = 1 },
				{ id = 50, role = "wear", slot = 1 },
				{ id = 7188, role = "ride", count = 1 },
				{ id = 11122, role = "ride", count = 2 },
			}, kit.items)
		end)

		it("SetRole needs a slot for wear and clears it when leaving wear", function()
			local kit = { items = { { id = 1, role = "carry", count = 1 } } }
			assert.is_false(Farmkit.SetRole(kit, 1, "wear"))
			assert.equals("carry", kit.items[1].role)
			assert.is_true(Farmkit.SetRole(kit, 1, "wear", 13))
			assert.equals(13, kit.items[1].slot)
			assert.is_true(Farmkit.SetRole(kit, 1, "ride"))
			assert.is_nil(kit.items[1].slot)
			assert.equals(1, kit.items[1].count)
			assert.equals("ride", kit.items[1].role)
		end)

		it("AddWorn maps slots", function()
			local kit = { items = {} }
			Farmkit.AddWorn(kit, { [1] = 10, [13] = 20, [0] = 99, [20] = 98 })
			assert.equals(2, #kit.items)
			local by = {}
			for _, e in ipairs(kit.items) do
				assert.equals("wear", e.role)
				by[e.slot] = e.id
			end
			assert.same({ [1] = 10, [13] = 20 }, by)
		end)

		it("AddBags sums stacks, skips conjured, gear carries x1", function()
			local kit = { items = { { id = 7, role = "carry", count = 1 } } }
			Farmkit.AddBags(kit, {
				{ id = 200, count = 10 },
				{ id = 200, count = 5 },
				{ id = 300, count = 1 },
				{ id = 5, count = 20, conjured = true },
				{ id = 7, count = 3 },
			}, function(id)
				return id == 300
			end)
			assert.equals(3, #kit.items)
			assert.same({ id = 200, role = "stock", count = 15 }, kit.items[2])
			assert.same({ id = 300, role = "carry", count = 1 }, kit.items[3])
		end)


		it("Describe words the plan", function()
			local p = {
				moves = {
					{ kind = "equip", id = 3 },
					{ kind = "take", id = 4, count = 2 },
					{ kind = "take", id = 5, bag = -1, slot = 3 },
				},
				missing = { { id = 6, short = 3 } },
			}
			local state = { bank = { { bag = -1, slot = 3, id = 5, count = 20 } } }
			assert.same({
				"Equip: Item3",
				"Take: Item4 \195\1512, Item5 \195\15120",
				"Missing: Item6 \195\1513",
			}, Farmkit.Describe(p, nameOf, state))
			assert.same({ "Take: Item5 \195\1511" }, Farmkit.Describe({
				moves = { { kind = "take", id = 5, bag = -1, slot = 3 } },
				missing = {},
			}, nameOf))
			assert.same({ "Kit ready, nothing to grab." }, Farmkit.Describe({ moves = {}, missing = {} }, nameOf))
		end)



		it("SLOT_OF maps equip locations to inventory slots", function()
			assert.equals(13, Farmkit.SLOT_OF.INVTYPE_TRINKET)
			assert.equals(16, Farmkit.SLOT_OF.INVTYPE_2HWEAPON)
			assert.equals(5, Farmkit.SLOT_OF.INVTYPE_ROBE)
			assert.is_nil(Farmkit.SLOT_OF.INVTYPE_BAG)
		end)

		it("Summary words the result", function()
			assert.equals("Kit ready: 2 equipped, 5 taken.", Farmkit.Summary({ equipped = 2, taken = 5 }, {}, nameOf))
			assert.equals(
				"Kit ready: 2 equipped, 5 taken. Missing: Item9 \195\1513.",
				Farmkit.Summary({ equipped = 2, taken = 5 }, { { id = 9, short = 3 } }, nameOf)
			)
		end)
	end)
end)
