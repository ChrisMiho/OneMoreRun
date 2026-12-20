local _, ns = ...

-- The boss card: what one boss's loot card shows once the boss is looted. No game
-- calls (spec/Card_spec.lua); src/UI.lua draws the rows.
--
-- A card is a plain list of what dropped. Rows() sorts it into what is worth a line
-- of its own (any item of quality 2 or better, and a white or grey stack worth the
-- threshold or more), one folded "common" line for the rest, and the coin. Folding
-- keeps a card of vendor trash from burying the one drop that matters.
--
-- Each AddItem call is kept as its own row, even for the same item id: two calls
-- are two stacks as the loot arrived, and merging them would hide that. Rows keep
-- arrival order within each kind. Rows never changes the card.

local Card = {}
ns.Card = Card

Card.THRESHOLD = 10000 -- copper: a white or grey stack this good gets its own row

function Card.New(npc, name)
	return { npc = npc, name = name, items = {}, coin = 0 }
end

-- item is the table Run.Loot gets; worth is Run.Worth(item): the best price of one.
function Card.AddItem(card, item, worth, count)
	card.items[#card.items + 1] = { item = item, worth = worth, count = count or 1 }
end

function Card.AddCoin(card, copper)
	card.coin = card.coin + (copper or 0)
end

function Card.Rows(card, threshold)
	threshold = threshold or Card.THRESHOLD
	local rows, valuable, common = {}, {}, { n = 0, value = 0 }
	local total = 0
	for _, e in ipairs(card.items) do
		local value = e.worth * e.count
		local item = e.item
		if (item.quality or 0) >= 2 then
			rows[#rows + 1] = {
				kind = "item", item = item, count = e.count, value = value, ah = e.worth > item.value,
			}
		elseif value >= threshold then
			valuable[#valuable + 1] = {
				kind = "valuable", item = item, count = e.count, value = value, ah = e.worth > item.value,
			}
		else
			common.n = common.n + 1
			common.value = common.value + value
		end
		total = total + value
	end
	for _, r in ipairs(valuable) do
		rows[#rows + 1] = r
	end
	if common.n > 0 then
		rows[#rows + 1] = { kind = "common", n = common.n, value = common.value }
	end
	if card.coin > 0 then
		rows[#rows + 1] = { kind = "coin", value = card.coin }
		total = total + card.coin
	end
	return rows, total
end
