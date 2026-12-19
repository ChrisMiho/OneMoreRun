local _, ns = ...

-- The farm kit planner: given what the character should have (the kit) and where
-- everything is now, it says what to move so that one press at the bank leaves the
-- right gear worn, the right spares and consumables in the bags at exact counts,
-- and everything else in the bank. It makes no game calls, so it is tested.
--   * Always kept, never banked: conjured items, the Hearthstone (6948), Soul
--     Shards (6265), anything on the kit's keep list, and special bags (profession
--     bags, the keyring). Things the player made or must carry are not "excess".
--   * An empty kit plans nothing at all, so a press never empties the bags by
--     accident. A locked slot (mid-move) is never touched.
--   * Moves come back as deposits, then equips, then takes: space is freed first.
--   * The caller does one move, waits for the bag update, then plans again. Each
--     plan is made from fresh state; Stalled tells it a move did not take effect,
--     so it stops instead of repeating forever.

local Farmkit = {}
ns.Farmkit = Farmkit

Farmkit.ALWAYS = { [6948] = true, [6265] = true }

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

function Farmkit.Plan(kit, state)
	local plan = { moves = {}, missing = {} }
	if not kit or not kit.items or #kit.items == 0 then
		return plan
	end
	local keep = kit.keep or {}
	local bags, bank, worn = state.bags or {}, state.bank or {}, state.worn or {}
	local deposits, equips, takes = {}, {}, {}
	local inKit, claimed = {}, {}
	local usedBag, usedBank = {}, {}
	for _, e in ipairs(kit.items) do
		inKit[e.id] = true
		if e.role == "wear" and e.slot then
			claimed[e.slot] = true
		end
	end

	local function find(list, id, used, allowSpecial)
		for _, s in ipairs(list) do
			if s.id == id and not used[s] and not s.locked and (allowSpecial or not s.special) then
				return s
			end
		end
	end

	for _, e in ipairs(kit.items) do
		if e.role == "wear" then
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
		else
			local want = e.count or 1
			local have, mine = 0, {}
			for _, s in ipairs(bags) do
				if s.id == e.id then
					have = have + s.count
					if not (s.locked or s.special or s.conjured or Farmkit.ALWAYS[s.id] or keep[s.id]) then
						mine[#mine + 1] = s
					end
				end
			end
			if e.role == "carry" then
				for slot, id in pairs(worn) do
					if id == e.id and not claimed[slot] then
						have = have + 1
					end
				end
			end
			if have < want then
				local from = {}
				for _, s in ipairs(bank) do
					if s.id == e.id and not s.locked then
						from[#from + 1] = s
					end
				end
				local short = draw("take", from, want - have, takes)
				if short > 0 then
					plan.missing[#plan.missing + 1] = { id = e.id, short = short }
				end
			elseif have > want then
				table.sort(mine, function(a, b)
					return a.count < b.count
				end)
				draw("deposit", mine, have - want, deposits)
			end
		end
	end

	for _, s in ipairs(bags) do
		if not (s.locked or s.special or s.conjured or usedBag[s] or inKit[s.id] or Farmkit.ALWAYS[s.id] or keep[s.id]) then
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

-- `extra` is { slot = n?, count = n? }. Returns false (adding nothing) for a wear
-- entry with no slot.
function Farmkit.Add(kit, id, role, extra)
	extra = extra or {}
	if role == "wear" and not extra.slot then
		return false
	end
	local entry
	for _, e in ipairs(kit.items) do
		if e.id == id and e.role == role and (role ~= "wear" or e.slot == extra.slot) then
			entry = e
			break
		end
	end
	if not entry then
		entry = { id = id, role = role }
		kit.items[#kit.items + 1] = entry
	end
	if role == "wear" then
		entry.slot = extra.slot
		entry.count = nil
	else
		entry.count = extra.count or entry.count or 1
	end
	kit.confirmed = false
	return true
end

function Farmkit.Remove(kit, index)
	table.remove(kit.items, index)
	kit.confirmed = false
end

-- Switching to "wear" needs a slot (given, or already on the entry); without one the
-- role stays and this returns false.
function Farmkit.SetRole(kit, index, role, slot)
	local e = kit.items[index]
	if not e then
		return false
	end
	if role == "wear" then
		slot = slot or e.slot
		if not slot then
			return false
		end
		e.slot = slot
		e.count = nil
	else
		e.slot = nil
		e.count = e.count or 1
	end
	e.role = role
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

-- worn[invSlot] = id, slots 1-19.
function Farmkit.AddWorn(kit, worn)
	for slot, id in pairs(worn) do
		if type(slot) == "number" and slot >= 1 and slot <= 19 and id then
			Farmkit.Add(kit, id, "wear", { slot = slot })
		end
	end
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

-- done = { equipped, taken, banked }; missing as in a plan.
function Farmkit.Summary(done, missing, nameOf)
	local text = string.format("Kit ready: %d equipped, %d taken, %d banked.", done.equipped, done.taken, done.banked)
	if missing and #missing > 0 then
		local parts = {}
		for _, x in ipairs(missing) do
			parts[#parts + 1] = nameOf(x.id) .. " " .. TIMES .. x.short
		end
		text = text .. " Missing: " .. table.concat(parts, ", ") .. "."
	end
	return text
end
