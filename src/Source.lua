local _, ns = ...

-- Where loot came from: a boss, a mob, a pickpocketed mob, a box opened from the
-- bags, or something else (a chest, a node). No game calls (spec/Source_spec.lua).
--
-- The loot window names the source behind every slot, and how much of the slot
-- each source gave (one window can cover a boss and the mobs that died with
-- it). But the window is not the loot: the items and the money arrive a moment
-- later as separate events that say nothing about sources. So what the window
-- showed is kept in a short-lived pool, and each item or coin that arrives
-- claims its share from it. Anything that arrives with nothing to claim is
-- "other".
--
-- A source's kind comes from its GUID: a creature is a boss or a mob, an item
-- (Item-...) is a box, anything else (GameObject-...: chests, nodes) is other.
-- A pickpocket window is a living creature, so the caller says so (`kind`).

local Source = {}
ns.Source = Source

Source.WINDOW = 10 -- seconds a loot window's contents wait to be claimed
Source.KINDS = { "boss", "mob", "pick", "box", "other" }

local function Zero()
	local t = {}
	for _, kind in ipairs(Source.KINDS) do
		t[kind] = 0
	end
	return t
end

local function Total(t)
	local sum = 0
	for _, kind in ipairs(Source.KINDS) do
		sum = sum + (t[kind] or 0)
	end
	return sum
end

function Source.New()
	return { items = {}, coin = Zero(), seen = {}, holds = {} }
end

local function Expire(pool, now)
	for key, at in pairs(pool.seen) do
		if now - at > Source.WINDOW then
			pool.seen[key] = nil
		end
	end
	pool.holds = pool.holds or {}
	for itemID, entry in pairs(pool.items) do
		local hold = pool.holds[itemID]
		if now - entry.at > Source.WINDOW and not (hold and now <= hold) then
			pool.items[itemID] = nil
		end
	end
	for itemID, hold in pairs(pool.holds) do
		if now > hold then
			pool.holds[itemID] = nil
		end
	end
	if pool.coin.at and now - pool.coin.at > Source.WINDOW then
		pool.coin = Zero()
	end
end

-- A group loot roll for item `itemID` started at `now` and lasts `seconds`: its
-- source is kept until then (and WINDOW after its last sighting, whichever is
-- later), since the item only arrives when the roll is won, long after WINDOW.
-- It can start before or after the window that showed the item is read.
function Source.Hold(pool, now, itemID, seconds)
	if not itemID then
		return
	end
	pool.holds = pool.holds or {}
	pool.holds[itemID] = math.max(pool.holds[itemID] or 0, now + seconds)
end

-- The kind of one source: `kind` when the caller knows it (a pickpocket window),
-- else from its GUID and creature id.
function Source.Kind(guid, npc, bosses, kind)
	if kind then
		return kind
	end
	if npc then
		return (bosses and bosses[npc]) and "boss" or "mob"
	end
	if type(guid) == "string" and guid:find("^Item%-") then
		return "box"
	end
	return "other"
end

-- Adds what a loot window shows. slots = { { item = itemID or nil for money,
-- sources = { { guid, npc, quantity } } } }; `bosses` is keyed by creature id;
-- `kind`, when given, is the kind of every source in the window.
-- The same window is reported more than once (LOOT_READY, then LOOT_OPENED),
-- so each source's share of each slot is only taken the first time. `window`
-- (optional) names the window: a stack of boxes shares one GUID, so the next box
-- opened from it is a new window, not the same one reported again.
function Source.Add(pool, now, slots, bosses, kind, window)
	Expire(pool, now)
	for _, slot in ipairs(slots) do
		for _, from in ipairs(slot.sources) do
			local key = tostring(window or "") .. ":" .. tostring(from.guid) .. ":" .. tostring(slot.item or "coin")
			if from.guid and not pool.seen[key] then
				pool.seen[key] = now
				local which = Source.Kind(from.guid, from.npc, bosses, kind)
				local quantity = (type(from.quantity) == "number" and from.quantity > 0) and from.quantity or 1
				local boss = (which == "boss" and type(from.npc) == "number") and from.npc or nil
				if slot.item then
					local entry = pool.items[slot.item] or Zero()
					entry[which] = entry[which] + quantity
					entry.at = now
					if boss then
						entry.byBoss = entry.byBoss or {}
						entry.byBoss[boss] = (entry.byBoss[boss] or 0) + quantity
					end
					pool.items[slot.item] = entry
				else
					pool.coin[which] = pool.coin[which] + quantity
					pool.coin.at = now
					if boss then
						pool.coin.byBoss = pool.coin.byBoss or {}
						pool.coin.byBoss[boss] = (pool.coin.byBoss[boss] or 0) + quantity
					end
				end
			end
		end
	end
end

-- Creature ids of a byBoss table in a fixed order (pairs order is not stable).
local function SortedBosses(byBoss)
	local npcs = {}
	for npc in pairs(byBoss or {}) do
		npcs[#npcs + 1] = npc
	end
	table.sort(npcs)
	return npcs
end

-- Takes `count` units from byBoss, first boss first; returns the first boss
-- that had any left.
local function TakeFromBoss(entry, count)
	local first
	for _, npc in ipairs(SortedBosses(entry.byBoss)) do
		local have = entry.byBoss[npc]
		if have > 0 and count > 0 then
			first = first or npc
			local take = math.min(have, count)
			entry.byBoss[npc] = have - take
			count = count - take
		end
	end
	return first
end

-- Which kind of source `count` of an item just looted came from, and for a boss
-- the creature id of that boss.
function Source.ClaimItem(pool, now, itemID, count)
	Expire(pool, now)
	local entry = itemID and pool.items[itemID]
	if not entry then
		return "other"
	end
	for _, kind in ipairs(Source.KINDS) do
		if entry[kind] > 0 then
			local npc
			if kind == "boss" and entry.byBoss then
				npc = TakeFromBoss(entry, count or 1)
			end
			entry[kind] = math.max(0, entry[kind] - (count or 1))
			if Total(entry) <= 0 then
				pool.items[itemID] = nil
			end
			return kind, npc
		end
	end
	return "other"
end

-- How much money loot windows of this kind showed that is waiting to be
-- claimed (0 when none).
function Source.Pending(pool, now, kind)
	Expire(pool, now)
	return pool.coin[kind] or 0
end

-- Splits `amount` copper just looted between the kinds, in the proportions the
-- loot windows showed. Returns a table keyed by every kind, adding up to `amount`
-- (all of it "other" when no window showed money). A second value shares
-- split.boss out by boss: { [npc] = copper } adding up exactly to split.boss, or
-- nil when no boss showed money. The split itself stays flat (Run.Money walks it).
function Source.ClaimCoin(pool, now, amount)
	Expire(pool, now)
	local coin = pool.coin
	local total = Total(coin)
	local split = Zero()
	if total <= 0 then
		split.other = amount
		return split
	end
	local left = amount
	for _, kind in ipairs(Source.KINDS) do
		if kind ~= "other" then
			local share = math.min(left, math.floor(amount * coin[kind] / total + 0.5))
			split[kind] = share
			left = left - share
		end
	end
	split.other = left
	-- The last boss takes the rounding so the parts add up exactly.
	local bosses
	if split.boss > 0 and coin.byBoss then
		local npcs = SortedBosses(coin.byBoss)
		local shown = coin.boss
		if #npcs > 0 and shown > 0 then
			local rest = split.boss
			bosses = {}
			for i, npc in ipairs(npcs) do
				local part = (i == #npcs) and rest or math.min(rest, math.floor(split.boss * coin.byBoss[npc] / shown + 0.5))
				bosses[npc] = part
				rest = rest - part
			end
		end
	end
	pool.coin = Zero()
	return split, bosses
end
