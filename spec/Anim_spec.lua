describe("Anim", function()
	local Anim

	before_each(function()
		local ns = {}
		LoadAddonFile("src/Anim.lua", ns)
		Anim = ns.Anim
	end)

	it("eases out", function()
		assert.equal(0, Anim.EaseOut(0)); assert.equal(1, Anim.EaseOut(1))
		assert.is_true(Anim.EaseOut(0.5) > 0.5)
	end)

	it("merges a fast-loot burst into one chip", function()
		local st, shown = {}, 0
		for i = 0, 9 do
			if Anim.Merge(st, 100 + i * 0.04, 1000, "mob") then shown = shown + 1 end
		end
		assert.equal(1, shown)                         -- the first shows at once
		local rest = Anim.Flush(st, 100.9)
		assert.same({ amount = 9000, key = "mob" }, rest)
		assert.is_nil(Anim.Flush(st, 101.5))
	end)

	it("holds amounts until the gap has passed", function()
		local st = {}
		assert.same({ amount = 5, key = "a" }, Anim.Merge(st, 10, 5, "a"))
		assert.is_nil(Anim.Merge(st, 10.2, 7, "b"))
		assert.is_nil(Anim.Flush(st, 10.3))
		assert.same({ amount = 7, key = "b" }, Anim.Flush(st, 10.5))
	end)

	it("shows an amount after the gap together with anything held", function()
		local st = {}
		Anim.Merge(st, 10, 5, "a")
		Anim.Merge(st, 10.1, 2, "a")
		assert.same({ amount = 5, key = "b" }, Anim.Merge(st, 10.6, 3, "b"))
	end)

	it("keys the chip by the source with the largest total", function()
		local st = {}
		Anim.Merge(st, 10, 1, "x")
		Anim.Merge(st, 10.1, 4, "a")
		Anim.Merge(st, 10.2, 3, "b")
		Anim.Merge(st, 10.3, 2, "b")
		assert.same({ amount = 9, key = "b" }, Anim.Flush(st, 10.6))
	end)

	it("accepts a nil key", function()
		local st = {}
		assert.has_no.errors(function()
			Anim.Merge(st, 10, 5)
			Anim.Merge(st, 10.1, 5)
		end)
		assert.same({ amount = 5, key = "other" }, Anim.Flush(st, 10.6))
	end)

	it("treats a missing setting as motion on", function()
		assert.is_false(Anim.Reduced())
	end)

	it("springs past the target once and settles on it", function()
		local pos, vel, done, over = 0, 0, false, false
		for _ = 1, 200 do
			pos, vel, done = Anim.Spring(pos, vel, 100, 1 / 60)
			if pos > 100 then over = true end
			if done then break end
		end
		assert.is_true(over)
		assert.is_true(done)
		assert.equal(100, pos)
	end)

	it("approaches a target and lands on it", function()
		local v = 10
		for _ = 1, 120 do v = Anim.Approach(v, 50, 1 / 60, 7) end
		assert.equal(50, v)
	end)

	it("approaches zero and lands on exactly zero", function()
		local v = 5000
		for _ = 1, 120 do v = Anim.Approach(v, 0, 1 / 60, 7) end
		assert.equal(0, v)
	end)

	it("springs to a large target and settles on it exactly", function()
		local pos, vel, done = 0, 0, false
		for _ = 1, 300 do
			pos, vel, done = Anim.Spring(pos, vel, 2000000, 1 / 60)
			if done then break end
		end
		assert.is_true(done)
		assert.equal(2000000, pos)
	end)

	it("does not diverge on a long frame", function()
		local pos, vel, done = 0, 0, false
		for _ = 1, 200 do
			pos, vel, done = Anim.Spring(pos, vel, 100, 0.5)
			assert.is_true(math.abs(pos) < 1000)
			if done then break end
		end
		assert.is_true(done)
		assert.equal(100, pos)
	end)
end)
