local _, ns = ...

-- The model behind the gold-per-run graph: which points to draw and the average
-- line. No game calls (spec/Graph_spec.lua).
--
-- A graph with a point per run is unreadable once there are dozens of runs, so
-- runs are grouped on a ladder of units until the group count fits MAX_POINTS:
-- a run each, then (for one session) an hour, or (for all time) a session, a day,
-- a week, a month. If even the last rung is too many it is used anyway. The mini
-- panel graph never groups: it shows single runs, the last PANEL_RUNS unless asked
-- for all of them.
--
-- Only dungeon runs are points: an open world zone entry is not a run.
--
-- The average leaves out the open run: it is unfinished, so its gold so far would
-- drag the line down and the line is what the open run is judged against.

local Graph = {}
ns.Graph = Graph

local Run, Stats = ns.Run, ns.Stats

Graph.MAX_POINTS = 20
Graph.PANEL_RUNS = 12

Graph.SPIKE = 1.5         -- a point this many times the average is a spike...
Graph.SPIKE_MIN_RUNS = 3  -- ...once the average holds this many closed runs
Graph.PAD = 0.12          -- breathing room above and below the data, of its range
Graph.CAP_PCT = 0.75      -- the top is capped from this percentile of the points...
Graph.CAP_MULT = 1.6      -- ...times this...
Graph.CAP_AVG = 1.3       -- ...or the average times this, whichever is more
Graph.MAX_DROPS = 4
Graph.EPIC = 4            -- item quality that flags a point

-- WoW has `date` and `time`; the tests run under plain Lua, which has os.*.
local D = date or os.date
local Time = time or os.time

-- 00:00 local on the Monday of `t`'s week (weeks start on Monday).
function Graph.Monday(t)
	local d = D("*t", t)
	local back = (d.wday + 5) % 7 -- wday 1 is Sunday
	return Time({ year = d.year, month = d.month, day = d.day - back, hour = 0 })
end

local KEYS = {
	run = function(run) return run.id end,
	session = function(run) return run.session end,
	hour = function(run) return D("%Y-%m-%d %H", run.startAt) end,
	day = function(run) return D("%Y-%m-%d", run.startAt) end,
	week = function(run) return Graph.Monday(run.startAt) end,
	month = function(run) return D("%Y-%m", run.startAt) end,
}

local LADDER_SESSION = { "run", "hour" }
local LADDER_ALL = { "run", "session", "day", "week", "month" }

-- `runs` (oldest first) as points of `unit`, in time order.
local function Group(runs, unit, open)
	local key = KEYS[unit]
	local points, byKey = {}, {}
	for i, run in ipairs(runs) do
		local k = key(run)
		local point = byKey[k]
		if not point then
			point = { key = k, at = run.startAt, value = 0, n = 0, open = false, runs = {} }
			byKey[k] = point
			points[#points + 1] = point
		end
		point.n = point.n + 1
		point.runs[point.n] = run
		point.value = point.value + Run.Market(run)
		if run == open then
			point.open = true
		end
		if unit == "run" then
			point.index = i
		end
	end
	for _, point in ipairs(points) do
		point.value = point.value / point.n
	end
	return points
end

-- The run's drops worth listing as { [id or name] = { id, name, q, n, worth } }. Runs
-- before per-item loot was saved only have `items`.
local function RunDrops(run, into)
	local function add(id, name, q, n, worth)
		local key = id or name
		local drop = into[key]
		if not drop then
			drop = { id = id, name = name, q = q, n = 0, worth = 0 }
			into[key] = drop
		end
		drop.n = drop.n + n
		drop.worth = drop.worth + worth
		drop.q = math.max(drop.q, q)
	end
	if run.loot then
		for id, e in pairs(run.loot) do
			local q, wt = e.q or 1, e.wt or 0
			if q >= Run.KEEP_QUALITY or wt >= Run.KEEP_WORTH then
				add(id, e.name, q, e.n or 1, wt)
			end
		end
	else
		for _, item in ipairs(run.items or {}) do
			local count = item.count or 1
			add(item.id, item.name, item.quality or 1, count,
				math.max(item.value or 0, item.ah or 0) * count)
		end
	end
end

local function ByWorth(a, b)
	if a.worth ~= b.worth then
		return a.worth > b.worth
	end
	return tostring(a.name) < tostring(b.name)
end

-- Sets `drops` and `epic` on every point.
local function Drops(points)
	for _, point in ipairs(points) do
		local merged = {}
		for _, run in ipairs(point.runs) do
			RunDrops(run, merged)
		end
		local list = {}
		point.epic = false
		for _, drop in pairs(merged) do
			list[#list + 1] = drop
			if drop.q >= Graph.EPIC then
				point.epic = true
			end
		end
		table.sort(list, ByWorth)
		for i = Graph.MAX_DROPS + 1, #list do
			list[i] = nil
		end
		point.drops = list
	end
end

-- Sets lo, hi, capped, best, and spike / over on the points.
local function Scale(model)
	local points = model.points
	if #points == 0 then
		return
	end
	local values, lo, hi, best = {}, nil, nil, 1
	for i, point in ipairs(points) do
		values[i] = point.value
		lo = lo and math.min(lo, point.value) or point.value
		hi = hi and math.max(hi, point.value) or point.value
		if point.value > points[best].value then
			best = i
		end
	end
	local avg = model.avg
	model.best = best
	model.capped = false
	if avg then
		table.sort(values)
		local pct = values[math.floor((#values - 1) * Graph.CAP_PCT) + 1]
		local cap = math.max(Graph.CAP_MULT * pct, Graph.CAP_AVG * avg)
		if hi > cap then
			model.capped = true
			hi = cap
		end
		lo, hi = math.min(lo, avg), math.max(hi, avg)
		for _, point in ipairs(points) do
			point.over = model.capped and point.value > cap
			point.spike = model.avgRuns >= Graph.SPIKE_MIN_RUNS and point.value >= Graph.SPIKE * avg
		end
	end
	local span = hi - lo
	if span <= 0 then
		span = math.max(hi, 10000) -- flat: give the line something to sit in
	end
	model.lo = math.max(0, lo - Graph.PAD * span)
	model.hi = hi + Graph.PAD * span
	for _, point in ipairs(points) do
		point.over = point.over or false
		point.spike = point.spike or false
	end
end

local function Finish(model)
	Drops(model.points)
	Scale(model)
	return model
end

-- opts: session (id, or nil for all time), panel (single runs, the last
-- PANEL_RUNS), all (the panel shows every run).
-- Returns { unit, avg (copper per closed run, or nil), avgRuns, points = { { key,
-- at, value, n, open, runs, index, spike, epic, over, drops } }, lo, hi (the scale,
-- copper), capped, best (index of the highest point) }; `index` is the run's place in the scope,
-- 1-based, and only set when the unit is "run".
function Graph.Points(db, _, opts)
	opts = opts or {}
	local runs = Stats.DungeonRuns(db, opts.session) -- read only
	local model = { unit = "run", avgRuns = 0, points = {} }

	-- The panel's average is its session's; Overview's is always all time, so a
	-- session picked there is measured against the whole farm.
	local sum = 0
	for _, run in ipairs(opts.panel and runs or Stats.DungeonRuns(db, nil)) do
		if run ~= db.open then
			sum = sum + Run.Market(run)
			model.avgRuns = model.avgRuns + 1
		end
	end
	if model.avgRuns > 0 then
		model.avg = sum / model.avgRuns
	end

	if opts.panel then
		model.points = Group(runs, "run", db.open)
		if not opts.all and #model.points > Graph.PANEL_RUNS then
			local from = #model.points - Graph.PANEL_RUNS
			local last = {}
			for i = 1, Graph.PANEL_RUNS do
				last[i] = model.points[from + i]
			end
			model.points = last
		end
		return Finish(model)
	end

	local ladder = opts.session and LADDER_SESSION or LADDER_ALL
	for i, unit in ipairs(ladder) do
		model.unit = unit
		model.points = Group(runs, unit, db.open)
		if #model.points <= Graph.MAX_POINTS or i == #ladder then
			break
		end
	end
	return Finish(model)
end

-- One coordinate of a uniform Catmull-Rom span from p1 to p2, at t in [0, 1].
local function Spline(p0, p1, p2, p3, t)
	local t2, t3 = t * t, t * t * t
	return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
		+ (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
end

-- A smooth curve { {x, y}, ... } through `pts` (screen points), `steps` samples per
-- span. A span at either end has no neighbour on one side, so a phantom point mirrors
-- the inner point through the end point; with two points the curve is a straight line.
function Graph.Smooth(pts, steps)
	local curve = {}
	local n = #pts
	if n == 0 then
		return curve
	end
	for i = 1, n - 1 do
		local p1, p2 = pts[i], pts[i + 1]
		local p0 = pts[i - 1] or { 2 * p1[1] - p2[1], 2 * p1[2] - p2[2] }
		local p3 = pts[i + 2] or { 2 * p2[1] - p1[1], 2 * p2[2] - p1[2] }
		for s = 0, steps - 1 do
			local t = s / steps
			curve[#curve + 1] = {
				Spline(p0[1], p1[1], p2[1], p3[1], t),
				Spline(p0[2], p1[2], p2[2], p3[2], t),
			}
		end
	end
	curve[#curve + 1] = { pts[n][1], pts[n][2] }
	return curve
end

-- Where to centre a label `width` px wide that wants to sit centred on x, so it
-- stays between `left` and `right`. The full chart's y-axis gold is right-aligned
-- just left of the plot, at the height of the top of the data, so a best first run's
-- gold, centred on the first point, would print over it. When the label is wider
-- than the room, its left edge wins.
function Graph.Fit(x, width, left, right)
	local half = width / 2
	if x + half > right then
		x = right - half
	end
	if x - half < left then
		x = left + half
	end
	return x
end

-- The y of `curve` at screen x: linear between the samples either side of x, clamped
-- to the first and last y. nil for an empty curve.
function Graph.YAt(curve, x)
	return (Graph.YAtFrom(curve, x, 1))
end

-- YAt for a sweep left to right (the chart's fill columns): also returns the sample
-- the search ended on, to pass back as `from` for the next, larger x, so a sweep
-- walks the curve once instead of once per column. Every sample before `from` lies
-- left of the x it was found for, so for an x no smaller the result is YAt's.
-- Returns y, index (index is nil where the clamps answer).
function Graph.YAtFrom(curve, x, from)
	local n = #curve
	if n == 0 then
		return nil
	end
	if x <= curve[1][1] then
		return curve[1][2]
	end
	if x >= curve[n][1] then
		return curve[n][2]
	end
	for i = math.max(1, math.min(from or 1, n - 1)), n - 1 do
		local a, b = curve[i], curve[i + 1]
		if x <= b[1] then
			if b[1] == a[1] then
				return a[2], i
			end
			return a[2] + (x - a[1]) / (b[1] - a[1]) * (b[2] - a[2]), i
		end
	end
	return curve[n][2]
end
