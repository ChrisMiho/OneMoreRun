local _, ns = ...

-- The farm kit planner: given what the character should have (the kit) and where
-- everything is now, it says what to move so that one press at the bank leaves the
-- right gear worn, the right spares and consumables in the bags at exact counts,
-- and everything else in the bank. It makes no game calls, so it is tested.
--   * Always kept, never banked: conjured items, the Hearthstone (6948), Soul
--     Shards (6265), the warlock stones (see ALWAYS), anything on the kit's keep list,
--     and special bags (profession bags, the keyring). Things the player made or must
--     carry are not "excess".
--   * One rule per slot and per id: only the first wear entry of a slot counts, and
--     every carry/stock entry of one id adds up to a single target count. Two rules
--     for one thing would move it back and forth forever. Editing keeps the kit that
--     way; Plan copes with older saved data that is not.
--   * state.skip = { ["bag:slot"] = true } lists bag slots the caller gave up banking
--     (the bank was full); Plan plans no deposit from them.
--   * An empty kit plans nothing at all, so a press never empties the bags by
--     accident. A locked slot (mid-move) is never touched.
--   * Moves come back as deposits, then equips, then takes: space is freed first.
--   * The caller does one move, waits for the bag update, then plans again. Each
--     plan is made from fresh state; Stalled tells it a move did not take effect,
--     so it stops instead of repeating forever.

local Farmkit = {}
ns.Farmkit = Farmkit

-- Hearthstone and Soul Shard, plus the warlock stones as a backstop in case the
-- client does not mark them conjured: Soulstones 5232, 16892, 16893, 16895, 16896;
-- Healthstones 5509-5512, 9421, 19004-19013; Spellstones 5522, 13602, 13603;
-- Firestones 1254, 13699-13701.
Farmkit.ALWAYS = { [6948] = true, [6265] = true }
for _, id in ipairs({
	5232, 16892, 16893, 16895, 16896,
	5509, 5510, 5511, 5512, 9421,
	5522, 13602, 13603,
	1254, 13699, 13700, 13701,
}) do
	Farmkit.ALWAYS[id] = true
end
for id = 19004, 19013 do
	Farmkit.ALWAYS[id] = true
end

local function copyMove(kind, s, extra)
	local m = { kind = kind, bag = s.bag, slot = s.slot, id = s.id }
	if extra then
		for k, v in pairs(extra) do
			m[k] = v
		end
	end
	return m
end

-- Moves `need` items out of `stacks` (in order): a whole stack while it fits, else
-- a split of the remainder. Returns the number still not covered.
local function draw(kind, stacks, need, out)
	for _, s in ipairs(stacks) do
		if need <= 0 then
			break
		end
		if s.count <= need then
			out[#out + 1] = copyMove(kind, s)
			need = need - s.count
		else
			out[#out + 1] = copyMove(kind, s, { count = need })
			need = 0
		end
	end
	return need
end

local function slotKey(s)
	return s.bag .. ":" .. s.slot
end
Farmkit.SlotKey = slotKey

function Farmkit.Plan(kit, state)
	local plan = { moves = {}, missing = {} }
	if not kit or not kit.items or #kit.items == 0 then
		return plan
	end
	local keep, skip = kit.keep or {}, state.skip or {}
	local bags, bank, worn = state.bags or {}, state.bank or {}, state.worn or {}
	local deposits, equips, takes = {}, {}, {}
	local inKit, claimed = {}, {}
	local usedBag, usedBank = {}, {}
	-- The rules: the first wear entry of each slot, and one target per carry/stock id.
	local wear, targets, order = {}, {}, {}
	for _, e in ipairs(kit.items) do
		if e.role == "wear" then
			if e.slot and not claimed[e.slot] then
				claimed[e.slot] = true
				inKit[e.id] = true
				wear[#wear + 1] = e
			end
		else
			local t = targets[e.id]
			if not t then
				t = { id = e.id, want = 0, carry = false }
				targets[e.id] = t
				order[#order + 1] = t
			end
			t.want = t.want + (e.count or 1)
			t.carry = t.carry or e.role == "carry"
			inKit[e.id] = true
		end
	end

	local function bankable(s)
		return not (s.locked or s.special or s.conjured or Farmkit.ALWAYS[s.id] or keep[s.id] or skip[slotKey(s)])
	end

	local function find(list, id, used, allowSpecial)
		for _, s in ipairs(list) do
			if s.id == id and not used[s] and not s.locked and (allowSpecial or not s.special) then
				return s
			end
		end
	end

	for _, e in ipairs(wear) do
		if worn[e.slot] ~= e.id then
			local s = find(bags, e.id, usedBag)
			if s then
				usedBag[s] = true
				equips[#equips + 1] = copyMove("equip", s, { invSlot = e.slot })
			else
				s = find(bank, e.id, usedBank, true)
				if s then
					usedBank[s] = true
					takes[#takes + 1] = copyMove("take", s)
				else
					plan.missing[#plan.missing + 1] = { id = e.id, short = 1 }
				end
			end
		end
	end

	for _, t in ipairs(order) do
		local have, mine = 0, {}
		for _, s in ipairs(bags) do
			if s.id == t.id then
				have = have + s.count
				if bankable(s) then
					mine[#mine + 1] = s
				end
			end
		end
		if t.carry then
			for slot, id in pairs(worn) do
				if id == t.id and not claimed[slot] then
					have = have + 1
				end
			end
		end
		if have < t.want then
			local from = {}
			for _, s in ipairs(bank) do
				if s.id == t.id and not s.locked then
					from[#from + 1] = s
				end
			end
			local short = draw("take", from, t.want - have, takes)
			if short > 0 then
				plan.missing[#plan.missing + 1] = { id = t.id, short = short }
			end
		elseif have > t.want then
			table.sort(mine, function(a, b)
				return a.count < b.count
			end)
			draw("deposit", mine, have - t.want, deposits)
		end
	end

	for _, s in ipairs(bags) do
		if bankable(s) and not (usedBag[s] or inKit[s.id]) then
			deposits[#deposits + 1] = copyMove("deposit", s)
		end
	end

	for _, list in ipairs({ deposits, equips, takes }) do
		for _, m in ipairs(list) do
			plan.moves[#plan.moves + 1] = m
		end
	end
	return plan
end

-- True when `move` repeats `last` (same kind, bag, slot and id): the previous try
-- changed nothing, so the caller stops rather than loop.
function Farmkit.Stalled(last, move)
	return last ~= nil
		and last.kind == move.kind
		and last.bag == move.bag
		and last.slot == move.slot
		and last.id == move.id
end

-- Kit data and editing. Every edit clears `confirmed`, so the next press shows the
-- preview again. A wear entry always carries the inventory slot it goes in.

local TIMES = "\195\151" -- the multiplication sign, UTF-8

-- The inventory slot an item's equip location (GetItemInfo's ninth value) goes in.
-- A location not listed here cannot be worn.
Farmkit.SLOT_OF = {
	INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4,
	INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6, INVTYPE_LEGS = 7,
	INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11,
	INVTYPE_TRINKET = 13, INVTYPE_CLOAK = 15, INVTYPE_WEAPON = 16,
	INVTYPE_WEAPONMAINHAND = 16, INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONOFFHAND = 17,
	INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17, INVTYPE_RANGED = 18,
	INVTYPE_RANGEDRIGHT = 18, INVTYPE_THROWN = 18, INVTYPE_RELIC = 18, INVTYPE_TABARD = 19,
}

function Farmkit.Get(db, char)
	db.kits = db.kits or {}
	local kit = db.kits[char]
	if not kit then
		kit = { items = {}, keep = { [7005] = true }, confirmed = false }
		db.kits[char] = kit
	end
	return kit
end

function Farmkit.Has(kit, id)
	for _, e in ipairs(kit.items) do
		if e.id == id then
			return true
		end
	end
	return false
end

-- The index of the wear entry in `slot`, or of the carry/stock entry of `id`
-- (slot nil), skipping index `except`.
local function indexOf(kit, slot, id, except)
	for i, e in ipairs(kit.items) do
		if i ~= except then
			if slot and e.role == "wear" and e.slot == slot then
				return i
			elseif not slot and e.role ~= "wear" and e.id == id then
				return i
			end
		end
	end
end

-- `extra` is { slot = n?, count = n? }. A wear entry replaces whatever the kit wore
-- in that slot; a carry/stock entry updates the id's one carry/stock entry, keeping
-- its count unless one is given. Returns false (adding nothing) for a wear entry
-- with no slot.
function Farmkit.Add(kit, id, role, extra)
	extra = extra or {}
	if role == "wear" and not extra.slot then
		return false
	end
	local i = indexOf(kit, role == "wear" and extra.slot or nil, id)
	local entry = i and kit.items[i]
	if not entry then
		entry = { id = id, role = role }
		kit.items[#kit.items + 1] = entry
	end
	entry.id = id
	entry.role = role
	if role == "wear" then
		entry.slot = extra.slot
		entry.count = nil
	else
		entry.slot = nil
		entry.count = extra.count or entry.count or 1
	end
	kit.confirmed = false
	return true
end

function Farmkit.Remove(kit, index)
	table.remove(kit.items, index)
	kit.confirmed = false
end

-- Rings and trinkets have a twin slot (11/12, 13/14).
local TWIN = { [11] = 12, [13] = 14 }

-- Switching to "wear" needs a slot (given, or already on the entry); without one the
-- role stays and this returns false. A ring or trinket goes in its twin slot when the
-- given one is worn by another entry and the twin is free; otherwise the entry
-- already in the slot is replaced. Leaving "wear" merges into the id's other
-- carry/stock entry if there is one (that entry's count is kept).
function Farmkit.SetRole(kit, index, role, slot)
	local e = kit.items[index]
	if not e then
		return false
	end
	local other
	if role == "wear" then
		slot = slot or e.slot
		if not slot then
			return false
		end
		local twin = TWIN[slot]
		if twin and indexOf(kit, slot, nil, index) and not indexOf(kit, twin, nil, index) then
			slot = twin
		end
		e.slot = slot
		e.count = nil
		other = indexOf(kit, slot, nil, index)
	else
		other = indexOf(kit, nil, e.id, index)
		if other then
			kit.items[other].role = role
			table.remove(kit.items, index)
			kit.confirmed = false
			return true
		end
		e.slot = nil
		e.count = e.count or 1
	end
	e.role = role
	if other then
		table.remove(kit.items, other)
	end
	kit.confirmed = false
	return true
end

function Farmkit.SetCount(kit, index, n)
	local e = kit.items[index]
	if e then
		e.count = math.max(1, math.floor(n))
		kit.confirmed = false
	end
end

function Farmkit.Keep(kit, id, on)
	kit.keep = kit.keep or {}
	kit.keep[id] = on and true or nil
	kit.confirmed = false
end

-- worn[invSlot] = id, slots 1-19. What is worn now becomes the whole wear set: the
-- old wear entries go (a replaced helm, an off-hand next to a new two-hander).
function Farmkit.AddWorn(kit, worn)
	for i = #kit.items, 1, -1 do
		if kit.items[i].role == "wear" then
			table.remove(kit.items, i)
		end
	end
	for slot = 1, 19 do
		if worn[slot] then
			Farmkit.Add(kit, worn[slot], "wear", { slot = slot })
		end
	end
	kit.confirmed = false
end

-- bags is a list of stacks { id, count, conjured? }. An id not yet in the kit becomes
-- stock at the total carried, or carry x1 when isGear(id).
function Farmkit.AddBags(kit, bags, isGear)
	local present, totals, order = {}, {}, {}
	for _, e in ipairs(kit.items) do
		present[e.id] = true
	end
	for _, s in ipairs(bags) do
		if not (present[s.id] or s.conjured or Farmkit.ALWAYS[s.id]) then
			if not totals[s.id] then
				order[#order + 1] = s.id
				totals[s.id] = 0
			end
			totals[s.id] = totals[s.id] + (s.count or 1)
		end
	end
	for _, id in ipairs(order) do
		if isGear and isGear(id) then
			Farmkit.Add(kit, id, "carry", { count = 1 })
		else
			Farmkit.Add(kit, id, "stock", { count = totals[id] })
		end
	end
end

function Farmkit.NeedsPreview(kit)
	return not kit.confirmed
end

-- Preview lines for a plan. `state` is optional: it lets a whole-stack take show the
-- stack's size (looked up by bag and slot); without it the size reads x1.
function Farmkit.Describe(plan, nameOf, state)
	local banked, equipped, taken, missing = {}, {}, {}, {}
	local function stackCount(m)
		for _, s in ipairs(state and state.bank or {}) do
			if s.bag == m.bag and s.slot == m.slot then
				return s.count
			end
		end
		return 1
	end
	for _, m in ipairs(plan.moves) do
		if m.kind == "deposit" then
			banked[#banked + 1] = nameOf(m.id)
		elseif m.kind == "equip" then
			equipped[#equipped + 1] = nameOf(m.id)
		elseif m.kind == "take" then
			taken[#taken + 1] = nameOf(m.id) .. " " .. TIMES .. (m.count or stackCount(m))
		end
	end
	for _, x in ipairs(plan.missing) do
		missing[#missing + 1] = nameOf(x.id) .. " " .. TIMES .. x.short
	end
	local lines = {}
	for _, row in ipairs({ { "Bank", banked }, { "Equip", equipped }, { "Take", taken }, { "Missing", missing } }) do
		if #row[2] > 0 then
			lines[#lines + 1] = row[1] .. ": " .. table.concat(row[2], ", ")
		end
	end
	if #lines == 0 then
		return { "Kit ready, nothing to move." }
	end
	return lines
end

-- done = { equipped, taken, banked }; missing as in a plan; didntFit, optional, the
-- ids left in the bags because the bank had no room.
function Farmkit.Summary(done, missing, nameOf, didntFit)
	local text = string.format("Kit ready: %d equipped, %d taken, %d banked.", done.equipped, done.taken, done.banked)
	if missing and #missing > 0 then
		local parts = {}
		for _, x in ipairs(missing) do
			parts[#parts + 1] = nameOf(x.id) .. " " .. TIMES .. x.short
		end
		text = text .. " Missing: " .. table.concat(parts, ", ") .. "."
	end
	if didntFit and #didntFit > 0 then
		local parts = {}
		for _, id in ipairs(didntFit) do
			parts[#parts + 1] = nameOf(id)
		end
		text = text .. " Didn't fit: " .. table.concat(parts, ", ") .. "."
	end
	return text
end
