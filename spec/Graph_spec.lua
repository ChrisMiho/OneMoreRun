describe("Graph", function()
	local ns, Run, Graph, db
	local DAY = 86400
	-- A Monday at noon, local time, so the tests do not depend on the time zone.
	local MONDAY = os.time({ year = 2026, month = 1, day = 5, hour = 12 })

	before_each(function()
		ns = LoadModel()
		Run, Graph = ns.Run, ns.Graph
		db = { runs = {} }
	end)

	-- One closed run starting at `startAt`, worth `coin` copper.
	local function run(startAt, coin)
		Run.Enter(db, startAt, "Me", false)
		Run.Money(db, startAt + 60, coin, false)
		Run.Leave(db, startAt + 90)
		Run.Finish(db)
		return db.runs[#db.runs]
	end

	local function mean(list)
		local sum = 0
		for _, r in ipairs(list) do
			sum = sum + Run.Market(r)
		end
		return sum / #list
	end

	it("gives one point per run up to 20", function()
		for i = 1, 6 do
			run(MONDAY + i * 300, i * 1000)
		end
		local model = Graph.Points(db, MONDAY + 7200, { session = 1 })
		assert.equal("run", model.unit)
		assert.equal(6, #model.points)
		assert.equal(Run.Market(db.runs[3]), model.points[3].value)
		assert.equal(3, model.points[3].index)
		assert.equal(db.runs[3].id, model.points[3].key)
		assert.equal(db.runs[3].startAt, model.points[3].at)
		assert.equal(1, model.points[3].n)
		assert.is_false(model.points[3].open)
	end)

	it("groups a long session by hour", function()
		for i = 0, 24 do
			run(MONDAY + i * 600, (i + 1) * 100)
		end
		local model = Graph.Points(db, MONDAY + DAY, { session = 1 })
		assert.equal("hour", model.unit)
		local total = 0
		for _, point in ipairs(model.points) do
			total = total + point.n
			assert.equal(point.n, #point.runs)
			assert.equal(mean(point.runs), point.value)
			assert.equal(point.runs[1].startAt, point.at)
			assert.equal(os.date("%Y-%m-%d %H", point.runs[1].startAt), point.key)
		end
		assert.equal(25, total)
		assert.is_true(#model.points < 25)
	end)

	it("climbs the ladder for all time", function()
		-- 25 runs over 3 sessions, two hours apart.
		for i = 0, 24 do
			run(MONDAY + math.floor(i / 9) * 7200 + (i % 9) * 300, 500)
		end
		local model = Graph.Points(db, MONDAY + DAY, {})
		assert.equal("session", model.unit)
		assert.equal(3, #model.points)

		-- 25 sessions on 10 days, some sharing a day.
		db = { runs = {} }
		local n = 0
		for d = 0, 9 do
			for k = 0, (d < 5 and 2 or 1) do
				run(MONDAY + d * DAY + k * 3600, 500)
				n = n + 1
			end
		end
		assert.equal(25, n)
		model = Graph.Points(db, MONDAY + 20 * DAY, {})
		assert.equal("day", model.unit)
		assert.equal(10, #model.points)

		-- 25 sessions on 25 consecutive days.
		db = { runs = {} }
		for d = 0, 24 do
			run(MONDAY + d * DAY, 500)
		end
		model = Graph.Points(db, MONDAY + 30 * DAY, {})
		assert.equal("week", model.unit)
		assert.equal(4, #model.points)
		assert.equal(Graph.Monday(MONDAY), model.points[1].key)
	end)

	it("keeps months even past 20 points", function()
		for m = 1, 25 do
			run(os.time({ year = 2024, month = m, day = 15, hour = 12 }), 500)
		end
		local model = Graph.Points(db, os.time({ year = 2027, month = 1, day = 1 }), {})
		assert.equal("month", model.unit)
		assert.equal(25, #model.points)
	end)

	it("leaves the open run out of the average", function()
		for i = 1, 3 do
			run(MONDAY + i * 300, i * 1000)
		end
		Run.Enter(db, MONDAY + 2000, "Me", false)
		Run.Money(db, MONDAY + 2010, 99999, false)
		local model = Graph.Points(db, MONDAY + 2020, { session = 1 })
		assert.equal(mean(db.runs), model.avg)
		assert.equal(3, model.avgRuns)
		assert.equal(4, #model.points)
		assert.is_true(model.points[4].open)
		assert.is_false(model.points[3].open)
	end)

	it("averages the panel over its session only", function()
		run(MONDAY, 100000)
		run(MONDAY + 7200, 2000)
		run(MONDAY + 7200 + 600, 4000)
		local model = Graph.Points(db, MONDAY + DAY, { panel = true, session = 2 })
		assert.equal(3000, model.avg)
		assert.equal(2, model.avgRuns)
		assert.equal(2, #model.points)
	end)

	it("averages Overview over all time, even for one session", function()
		run(MONDAY, 100000)
		run(MONDAY + 7200, 2000)
		run(MONDAY + 7200 + 600, 4000)
		local model = Graph.Points(db, MONDAY + DAY, { session = 2 })
		assert.equal(mean(db.runs), model.avg)
		assert.equal(3, model.avgRuns)
		assert.equal(2, #model.points)

		model = Graph.Points(db, MONDAY + DAY, { panel = true, session = 2 })
		assert.equal(3000, model.avg)
		assert.equal(2, model.avgRuns)
	end)

	it("shows the last 12 runs in the panel, or all", function()
		for i = 1, 20 do
			run(MONDAY + i * 600, i * 100)
		end
		local model = Graph.Points(db, MONDAY + DAY, { panel = true, session = 1 })
		assert.equal("run", model.unit)
		assert.equal(12, #model.points)
		assert.equal(db.runs[20].id, model.points[12].key)
		assert.equal(9, model.points[1].index)
		assert.equal(20, model.points[12].index)

		model = Graph.Points(db, MONDAY + DAY, { panel = true, all = true, session = 1 })
		assert.equal("run", model.unit)
		assert.equal(20, #model.points)
	end)

	it("handles one open run and no closed runs", function()
		Run.Enter(db, MONDAY, "Me", false)
		local model = Graph.Points(db, MONDAY + 10, {})
		assert.is_nil(model.avg)
		assert.equal(0, model.avgRuns)
		assert.equal(1, #model.points)
		assert.is_true(model.points[1].open)
	end)

	it("handles no runs", function()
		local model = Graph.Points(db, MONDAY, {})
		assert.equal(0, #model.points)
		assert.is_nil(model.avg)
	end)

	describe("scale and highlights", function()
		local G = 10000 -- one gold in copper

		local function session(coins)
			for i, coin in ipairs(coins) do
				run(MONDAY + i * 300, coin)
			end
			return Graph.Points(db, MONDAY + DAY, { session = 1 })
		end

		it("pads the scale and never goes below 0", function()
			local model = session({ 5 * G, 10 * G, 8 * G })
			assert.is_false(model.capped)
			assert.is_near(math.max(0, 5 * G - 0.12 * 5 * G), model.lo, 0.001)
			assert.is_near(10 * G + 0.12 * 5 * G, model.hi, 0.001)
			assert.equal(2, model.best)

			model = session({ 100, 300, 200 })
			assert.equal(0, model.lo)
		end)

		it("does not break on flat values", function()
			local model = session({ 8 * G, 8 * G, 8 * G })
			assert.is_true(model.hi > model.lo)
			assert.is_true(model.lo == model.lo and model.hi == model.hi)
			db = { runs = {} }
			model = session({ 1, 1 })
			assert.is_true(model.hi > model.lo)
			assert.equal(0, model.lo)
		end)

		it("handles no avg: scale from the points, no cap, no spikes", function()
			Run.Enter(db, MONDAY, "Me", false)
			Run.Money(db, MONDAY + 10, 5 * G, false)
			local model = Graph.Points(db, MONDAY + 20, {})
			assert.is_nil(model.avg)
			assert.is_false(model.capped)
			assert.is_true(model.hi > model.lo)
			assert.is_false(model.points[1].spike)
			assert.is_false(model.points[1].over)
		end)

		it("gives no scale for no points", function()
			local model = Graph.Points(db, MONDAY, {})
			assert.is_nil(model.lo)
			assert.is_nil(model.hi)
		end)

		it("caps an outlier", function()
			local coins = {}
			for i = 1, 11 do
				coins[i] = (5 + i) * G
			end
			local model = session(coins)
			assert.is_false(model.capped)

			db = { runs = {} }
			coins[12] = 31 * G
			model = session(coins)
			assert.is_true(model.capped)
			local sorted = {}
			for i, c in ipairs(coins) do
				sorted[i] = c
			end
			table.sort(sorted)
			local cap = math.max(1.6 * sorted[math.floor(11 * 0.75) + 1], 1.3 * model.avg)
			local lo = 6 * G
			assert.is_near(cap + 0.12 * (cap - lo), model.hi, 0.001)
			assert.is_true(model.points[12].over)
			assert.is_false(model.points[11].over)
			assert.equal(31 * G, model.points[12].value)
			assert.equal(12, model.best)
		end)

		it("makes spikes wait for three closed runs", function()
			local model = session({ 5 * G, 20 * G })
			assert.is_false(model.points[1].spike)
			assert.is_false(model.points[2].spike)

			db = { runs = {} }
			model = session({ 5 * G, 5 * G, 5 * G, 20 * G })
			assert.is_true(model.points[4].spike)
			assert.is_false(model.points[1].spike)
		end)

		it("flags an epic", function()
			run(MONDAY, 5 * G)
			Run.Enter(db, MONDAY + 600, "Me", false)
			Run.Loot(db, MONDAY + 610, { id = 7, name = "Shiny", quality = 4, count = 1, value = 100 })
			Run.Leave(db, MONDAY + 700)
			Run.Finish(db)
			local model = Graph.Points(db, MONDAY + DAY, { session = 1 })
			assert.is_false(model.points[1].epic)
			assert.is_true(model.points[2].epic)
		end)

		it("lists the best drops by worth", function()
			local r = run(MONDAY, 5 * G)
			r.loot = {}
			local worths = { 4 * G, 3 * G, 2 * G, 15000, 1 * G }
			for i, w in ipairs(worths) do
				r.loot[i] = { name = "Item" .. i, q = 3, n = 1, v = w, w = w, wt = w }
			end
			r.loot[99] = { name = "Grey", q = 0, n = 5, v = 10, w = 10, wt = 50 }
			local model = Graph.Points(db, MONDAY + DAY, { session = 1 })
			local drops = model.points[1].drops
			assert.equal(4, #drops)
			assert.equal(4 * G, drops[1].worth)
			assert.equal("Item2", drops[2].name)
			assert.equal(15000, drops[4].worth)
			assert.equal(3, drops[1].q)
			assert.is_false(model.points[1].epic)
		end)

		it("merges a drop across the runs of a group", function()
			for i = 0, 24 do
				run(MONDAY + i * 600, 100)
			end
			for i = 1, 2 do
				db.runs[i].loot = { [20] = { name = "Blue", q = 3, n = 1, v = 100, w = 100, wt = 100 } }
			end
			local model = Graph.Points(db, MONDAY + DAY, { session = 1 })
			assert.equal("hour", model.unit)
			local drops = model.points[1].drops
			assert.equal(1, #drops)
			assert.equal(20, drops[1].id)
			assert.equal(2, drops[1].n)
			assert.equal(200, drops[1].worth)
		end)

		it("falls back to items on old runs without loot", function()
			local r = run(MONDAY, 5 * G)
			r.loot = nil
			r.items = { { id = 5, name = "Old", quality = 4, count = 2, value = 100, ah = 300 } }
			local model = Graph.Points(db, MONDAY + DAY, { session = 1 })
			local drops = model.points[1].drops
			assert.equal(1, #drops)
			assert.equal(600, drops[1].worth)
			assert.equal(2, drops[1].n)
			assert.is_true(model.points[1].epic)

			r.items = nil
			model = Graph.Points(db, MONDAY + DAY, { session = 1 })
			assert.equal(0, #model.points[1].drops)
			assert.is_false(model.points[1].epic)
		end)
	end)

	describe("Monday", function()
		local function at(day, hour)
			return os.time({ year = 2026, month = 1, day = day, hour = hour, min = 30 })
		end

		it("maps a Wednesday to the Monday two days earlier", function()
			assert.equal(os.time({ year = 2026, month = 1, day = 5, hour = 0 }), Graph.Monday(at(7, 15)))
		end)

		it("maps a Monday to itself at midnight", function()
			assert.equal(os.time({ year = 2026, month = 1, day = 5, hour = 0 }), Graph.Monday(at(5, 9)))
		end)

		it("maps a Sunday to six days earlier", function()
			assert.equal(os.time({ year = 2026, month = 1, day = 5, hour = 0 }), Graph.Monday(at(11, 23)))
		end)
	end)

	describe("curve", function()
		local function near(a, b)
			return math.abs(a - b) < 1e-9
		end

		it("curve passes through every point", function()
			local pts = { { 0, 0 }, { 10, 50 }, { 20, 20 }, { 30, 80 } }
			local curve = Graph.Smooth(pts, 8)
			assert.equal(3 * 8 + 1, #curve)
			for k, i in ipairs({ 1, 9, 17, 25 }) do
				assert.is_true(near(pts[k][1], curve[i][1]))
				assert.is_true(near(pts[k][2], curve[i][2]))
			end
		end)

		it("one point returns that single point", function()
			local curve = Graph.Smooth({ { 5, 7 } }, 8)
			assert.equal(1, #curve)
			assert.equal(5, curve[1][1])
			assert.equal(7, curve[1][2])
		end)

		it("zero points returns an empty curve", function()
			assert.equal(0, #Graph.Smooth({}, 8))
			assert.is_nil(Graph.YAt(Graph.Smooth({}, 8), 3))
		end)

		it("two points give a straight line", function()
			local curve = Graph.Smooth({ { 0, 10 }, { 100, 30 } }, 8)
			assert.equal(9, #curve)
			for _, p in ipairs(curve) do
				assert.is_true(p[2] >= 10 - 1e-9 and p[2] <= 30 + 1e-9)
				-- on the line y = 10 + 0.2 x
				assert.is_true(near(p[2], 10 + 0.2 * p[1]))
			end
		end)

		it("YAt returns the input y at an input x", function()
			local pts = { { 0, 0 }, { 10, 50 }, { 20, 20 }, { 30, 80 } }
			local curve = Graph.Smooth(pts, 8)
			assert.is_true(near(50, Graph.YAt(curve, 10)))
			assert.is_true(near(20, Graph.YAt(curve, 20)))
		end)

		it("YAt clamps left of the first x to the first y", function()
			local curve = Graph.Smooth({ { 0, 10 }, { 100, 30 } }, 8)
			assert.is_true(near(10, Graph.YAt(curve, -50)))
		end)

		-- YAt as it was before YAtFrom: a scan from the first sample every call.
		local function oldYAt(curve, x)
			local n = #curve
			if n == 0 then return nil end
			if x <= curve[1][1] then return curve[1][2] end
			if x >= curve[n][1] then return curve[n][2] end
			for i = 1, n - 1 do
				local a, b = curve[i], curve[i + 1]
				if x <= b[1] then
					if b[1] == a[1] then return a[2] end
					return a[2] + (x - a[1]) / (b[1] - a[1]) * (b[2] - a[2])
				end
			end
			return curve[n][2]
		end

		-- Sweeps x left to right in 2 px columns as Chart:Areas does, resuming each time.
		local function sweep(curve, from, to)
			local at = 1
			local x = from
			while x < to do
				local w = math.min(2, to - x)
				local y, i = Graph.YAtFrom(curve, x + w / 2, at)
				at = i or at
				assert.equal(oldYAt(curve, x + w / 2), y)
				assert.equal(oldYAt(curve, x + w / 2), Graph.YAt(curve, x + w / 2))
				x = x + 2
			end
		end

		it("YAtFrom matches the full scan along a column sweep", function()
			local pts = { { 9, 30 }, { 40, 5 }, { 71, 44 }, { 102, 12 }, { 133, 40 }, { 164, 8 } }
			sweep(Graph.Smooth(pts, 8), 9, 164)
			sweep(Graph.Smooth(pts, 8), -10, 200) -- past both ends: the clamps
			sweep(Graph.Smooth({ { 0, 10 }, { 100, 30 } }, 8), 0, 100)
			-- Repeated x (a zero-width step) and an uneven spacing.
			sweep({ { 0, 1 }, { 5, 4 }, { 5, 9 }, { 6, 2 }, { 30, 7 } }, -1, 31)
		end)

		it("YAtFrom with no start, or one below 1, scans from the first sample", function()
			local curve = Graph.Smooth({ { 0, 0 }, { 10, 50 }, { 20, 20 } }, 8)
			assert.equal(oldYAt(curve, 12), (Graph.YAtFrom(curve, 12, nil)))
			assert.equal(oldYAt(curve, 12), (Graph.YAtFrom(curve, 12, -3)))
		end)
	end)

	describe("Fit", function()
		it("moves a label off the y axis labels and back inside the right edge", function()
			-- A 40 px label centred on the first point (x = 30) would reach x = 10,
			-- over the axis's top gold label, which ends at x = 25.
			assert.equal(52, Graph.Fit(30, 40, 32, 300))
			assert.equal(100, Graph.Fit(100, 40, 32, 300))
			assert.equal(280, Graph.Fit(295, 40, 32, 300))
		end)

		it("keeps the left edge when the label is wider than the room", function()
			assert.equal(82, Graph.Fit(60, 100, 32, 100))
		end)
	end)
end)
