describe("Card", function()
	local Card, card

	local function item(id, quality, value)
		return { id = id, name = "i" .. id, quality = quality, value = value, link = "l" .. id }
	end

	before_each(function()
		Card = LoadAddonFile("src/Card.lua", LoadModel()).Card
		card = Card.New(13596, "Rotgrip")
	end)

	it("lists items, valuable stacks, one common line, then coin", function()
		Card.AddItem(card, item(1, 3, 500), 500, 1)
		Card.AddItem(card, item(2, 2, 100), 100, 1)
		Card.AddItem(card, item(3, 1, 200), 12000, 1) -- white, sold at auction
		Card.AddItem(card, item(4, 1, 300), 300, 1)
		Card.AddItem(card, item(5, 1, 900), 900, 1)
		Card.AddItem(card, item(6, 0, 50), 50, 1)
		Card.AddCoin(card, 9400)
		local rows, total = Card.Rows(card)
		local kinds = {}
		for i, r in ipairs(rows) do kinds[i] = r.kind end
		assert.same({ "item", "item", "valuable", "common", "coin" }, kinds)
		assert.is_true(rows[3].ah)
		assert.equal(12000, rows[3].value)
		assert.equal(3, rows[4].n)
		assert.equal(1250, rows[4].value)
		assert.equal(9400, rows[5].value)
		assert.equal(500 + 100 + 12000 + 1250 + 9400, total)
	end)

	it("honours a threshold and counts a stack by its count", function()
		Card.AddItem(card, item(7, 1, 3000), 4000, 2)
		local rows = Card.Rows(card, 7500)
		assert.equal("valuable", rows[1].kind)
		assert.equal(8000, rows[1].value)
		assert.is_true(rows[1].ah)
		assert.equal("common", Card.Rows(card)[1].kind)
	end)

	it("keeps one row per call and does not mutate the card", function()
		Card.AddItem(card, item(8, 2, 10), 10, 1)
		Card.AddItem(card, item(8, 2, 10), 10, 1)
		local a = Card.Rows(card)
		local b = Card.Rows(card)
		assert.equal(2, #a)
		assert.same(a, b)
	end)

	it("handles coin only and empty", function()
		local rows, total = Card.Rows(card)
		assert.equal(0, #rows)
		assert.equal(0, total)
		Card.AddCoin(card, 500)
		Card.AddCoin(card, 100)
		rows, total = Card.Rows(card)
		assert.equal(1, #rows)
		assert.equal("coin", rows[1].kind)
		assert.equal(600, total)
	end)
end)
