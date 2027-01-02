local _, ns = ...

-- The panel's loot bar comes in flavors: views of the same run's worth.
-- A click on the bar moves to the next (src/UI.lua); the choice is db.hud.flavor.
--
--   source   where it came from (the bar as it always was: Stats.RunBuckets)
--   rarity   by item quality
--   type     by what the thing is (Data.TypeOf)
--   sells    what goes to the auction house and what to a vendor
--   hitters  the three items worth the most, each on its own, against the rest
--   heat     not a split: how many pickups landed at each value (Flavor.Heat)
--   zones    not this run: the session split by place (Flavor.Zones)
--
-- The views in Flavor.SEGMENTED add up to Run.Market(run), so the bar's length
-- always means the same thing there; there is a test for it. Source reads the run's
-- source tallies. The others read the run's saved items (run.loot), where all coin is
-- one segment and whatever the items do not explain (a run saved before items were
-- kept, or open across an upgrade) is "other". The zones view's segments add up to
-- the session's worth instead.
--
-- A segment is { key, label, colourKey, value }. colourKey is a token the drawing
-- code resolves: "q0" .. "q5" is an item quality colour, anything else a Theme.bar
-- key. No game calls.

local Flavor = {}
ns.Flavor = Flavor

local Run, Stats, Data = ns.Run, ns.Stats, ns.Data

Flavor.ORDER = { "source", "rarity", "type", "sells", "hitters", "heat", "zones" }
Flavor.TITLES = {
	source = "This run by source",
	rarity = "This run by rarity",
	type = "This run by type",
	sells = "Where this run sells",
	hitters = "This run's big hitters",
	heat = "This run's pickups by value",
	zones = "This session by place",
}
-- The views drawn as segments that add up to the run's worth. The rest have no
-- segments: Flavor.Bar gives {} for them and they are drawn from their own figures.
Flavor.SEGMENTED = { source = true, rarity = true, type = true, sells = true, hitters = true }
-- The heat view's value scale, copper each, fixed so a cell means the same value
-- in every run: logarithmic from `min` to `max`, cut into `cells`.
Flavor.HEAT = { min = 100, max = 100000, cells = 24 }
Flavor.HITTERS = 3 -- items that get a segment of their own
Flavor.EPIC = 4    -- this quality and better is one segment
Flavor.ZONES = 4   -- places that get a segment of their own

local INDEX = {}
for i, key in ipairs(Flavor.ORDER) do
	INDEX[key] = i
end

-- The flavor for a saved value: an unknown or missing one is the source flavor.
function Flavor.Valid(key)
	return INDEX[key] and key or "source"
end

function Flavor.Next(key)
	return Flavor.ORDER[INDEX[Flavor.Valid(key)] % #Flavor.ORDER + 1]
end

local RARITY = { "q4", "q3", "q2", "q1", "q0" }
local RARITY_LABELS = { q4 = "Epic", q3 = "Rare", q2 = "Uncommon", q1 = "Common", q0 = "Poor" }
local SELLS = { "ah", "vendor" }
local SELLS_LABELS = { ah = "Auction (est)", vendor = "Vendor" }

local function Quality(q)
	q = type(q) == "number" and q or 1
	return "q" .. math.max(0, math.min(Flavor.EPIC, q))
end

-- Which segment a saved item (a run.loot entry) is in.
local KEY = {
	rarity = function(entry)
		return Quality(entry.q)
	end,
	type = function(entry)
		return Data.TypeOf(entry.c, entry.sc, entry.e, entry.q, entry.k)
	end,
	sells = function(entry)
		return (entry.w or 0) > (entry.v or 0) and "ah" or "vendor"
	end,
}
local KEYS = { rarity = RARITY, type = Data.TYPES, sells = SELLS }
local LABELS = { rarity = RARITY_LABELS, type = Data.TYPE_LABELS, sells = SELLS_LABELS }

local function Add(bar, key, label, colourKey, value)
	if value > 0 then
		bar[#bar + 1] = { key = key, label = label, colourKey = colourKey, value = value }
	end
end

local function Source(run)
	local buckets, bar = Stats.RunBuckets(run), {}
	for _, key in ipairs(Stats.BUCKETS) do
		Add(bar, key, Stats.LABELS[key], key, buckets[key].market)
	end
	return bar
end

-- Coin, then whatever of the run's worth `placed` (the items' share) leaves over.
local function Finish(bar, run, placed, other)
	local coin = run.coin or 0
	Add(bar, "coin", "Coin", "coin", coin)
	Add(bar, "other", "Other", "other", (other or 0) + math.max(0, Run.Market(run) - coin - placed))
	return bar
end

-- The run's items never count for more than the run's own item worth: a saved
-- file that disagrees with itself must not make the bar longer than the run.
local function Room(run)
	return math.max(0, Run.Market(run) - (run.coin or 0))
end

local function Grouped(run, flavor)
	local sums, room, placed = {}, Room(run), 0
	for _, entry in pairs(run.loot or {}) do
		local worth = math.min(math.max(0, entry.wt or 0), room - placed)
		local key = KEY[flavor](entry)
		sums[key] = (sums[key] or 0) + worth
		placed = placed + worth
	end
	local bar = {}
	for _, key in ipairs(KEYS[flavor]) do
		Add(bar, key, LABELS[flavor][key], key, sums[key] or 0)
	end
	-- A type nobody listed ("other" from Data.TypeOf) joins what is unexplained.
	return Finish(bar, run, placed, sums.other)
end

local function Hitters(run)
	local list = {}
	for id, entry in pairs(run.loot or {}) do
		list[#list + 1] = { id = id, entry = entry, worth = math.max(0, entry.wt or 0) }
	end
	table.sort(list, function(a, b)
		if a.worth ~= b.worth then
			return a.worth > b.worth
		end
		if type(a.id) == "number" and type(b.id) == "number" then
			return a.id < b.id
		end
		return tostring(a.id) < tostring(b.id)
	end)
	local bar, room, placed, rest = {}, Room(run), 0, 0
	for i, item in ipairs(list) do
		local worth = math.min(item.worth, room - placed)
		placed = placed + worth
		if i <= Flavor.HITTERS then
			Add(bar, "i" .. tostring(item.id), item.entry.name or "?", Quality(item.entry.q), worth)
		else
			rest = rest + worth
		end
	end
	Add(bar, "rest", "Everything else", "rest", rest)
	return Finish(bar, run, placed)
end

-- The run's worth as segments, largest group first only where the flavor says
-- so: the order is fixed, so a colour keeps its place from run to run.
function Flavor.Bar(run, key)
	key = Flavor.Valid(key)
	if not Flavor.SEGMENTED[key] then
		return {}
	elseif key == "source" then
		return Source(run)
	elseif key == "hitters" then
		return Hitters(run)
	end
	return Grouped(run, key)
end

-- Where `copper` sits on the heat scale, 0 .. 1; off either end is that end.
function Flavor.HeatAt(copper)
	local min, max = Flavor.HEAT.min, Flavor.HEAT.max
	if copper <= min then
		return 0
	end
	return math.min(1, math.log10(copper / min) / math.log10(max / min))
end

-- The run's items by what each was worth (auction or vendor, coin left out):
-- { cells = { [1 .. HEAT.cells] = 0 .. 1, its pickups over the fullest cell's },
-- average = copper a pickup (nil with no items), at = where that sits (0 .. 1),
-- count = items }.
function Flavor.Heat(run)
	local cells, n = {}, Flavor.HEAT.cells
	for i = 1, n do
		cells[i] = 0
	end
	local count, total, fullest = 0, 0, 0
	for _, entry in pairs(run.loot or {}) do
		local each, many = entry.w or entry.v or 0, entry.n or 0
		local i = math.min(n, math.floor(Flavor.HeatAt(each) * n) + 1)
		cells[i] = cells[i] + many
		fullest = math.max(fullest, cells[i])
		count = count + many
		total = total + (entry.wt or 0)
	end
	if fullest > 0 then
		for i = 1, n do
			cells[i] = cells[i] / fullest
		end
	end
	local average = count > 0 and total / count or nil
	return { cells = cells, average = average, at = average and Flavor.HeatAt(average), count = count }
end

-- The session's worth by place (a zone or a dungeon, by Run.Dungeon), as segments,
-- largest first: the first Flavor.ZONES on their own ("place1" ..), the rest as
-- "other". They add up to the worth of the session's runs and zone entries.
function Flavor.Zones(db, sessionID)
	local places, byKey = {}, {}
	for _, run in ipairs(Stats.Runs(db, sessionID)) do
		local key = Run.Dungeon(run)
		local place = byKey[key]
		if not place then
			place = { key = key, value = 0 }
			byKey[key] = place
			places[#places + 1] = place
		end
		place.value = place.value + Run.Market(run)
	end
	table.sort(places, function(a, b)
		if a.value ~= b.value then
			return a.value > b.value
		end
		return a.key < b.key
	end)
	local bar, rest = {}, 0
	for i, place in ipairs(places) do
		if i <= Flavor.ZONES then
			Add(bar, place.key, Data.Name(place.key, db), "place" .. i, place.value)
		else
			rest = rest + place.value
		end
	end
	Add(bar, "other", "Other", "other", rest)
	return bar
end

-- The colourKey for a pickup's "+gold" chip: the segment it lands in under the
-- flavor. `source` is its Stats.BUCKETS key; `item` what Run.Loot was given
-- ({ quality, value, ah, bind, kind, class, subclass, slot }), nil for coin.
function Flavor.Token(key, source, item)
	key = Flavor.Valid(key)
	if key == "source" then
		return source
	elseif not item then
		return "coin"
	elseif key == "type" then
		return Data.TypeOf(item.class, item.subclass, item.slot, item.quality, item.kind)
	elseif key == "sells" then
		return Run.Worth(item) > (item.value or 0) and "ah" or "vendor"
	end
	return Quality(item.quality)
end
