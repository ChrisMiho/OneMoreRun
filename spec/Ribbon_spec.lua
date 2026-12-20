describe("Ribbon", function()
	local Ribbon, state

	before_each(function()
		Ribbon = LoadModel().Ribbon
		state = {}
	end)

	it("shows a push at once when idle", function()
		Ribbon.Push(state, { text = "A", hold = 4 })
		local r = Ribbon.Next(state, 10)
		assert.equal("A", r.text)
	end)

	it("returns nil for an empty queue", function()
		assert.is_nil(Ribbon.Next(state, 10))
	end)

	it("shows one of two pushed together, the second after hold and fade", function()
		Ribbon.Push(state, { text = "A", hold = 4 })
		Ribbon.Push(state, { text = "B", hold = 2 })
		assert.equal("A", Ribbon.Next(state, 10).text)
		assert.is_nil(Ribbon.Next(state, 10))
		assert.is_nil(Ribbon.Next(state, 10 + 4 + Ribbon.FADE - 0.01))
		assert.equal("B", Ribbon.Next(state, 10 + 4 + Ribbon.FADE).text)
		assert.is_nil(Ribbon.Next(state, 14.5))
	end)

	it("is idle again once the last one has faded", function()
		Ribbon.Push(state, { text = "A", hold = 1 })
		Ribbon.Next(state, 0)
		assert.is_nil(Ribbon.Next(state, 5))
		Ribbon.Push(state, { text = "B", hold = 1 })
		assert.equal("B", Ribbon.Next(state, 5).text)
	end)
end)
