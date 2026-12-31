-- Slide 10's tile: the farm kit at the bank. Coinsworth is back in town with a kit
-- of three consumables (set in Settings > Kit), bags short of them and full of the
-- farm's materials, and the bank holding the rest. The bank opened puts the Refill
-- kit button on its window; /stackin kit preview prints the plan in chat, and the
-- button hovered shows the same plan. The crop is the button, its tooltip and the
-- top of the bank: the chat lines sit at the bottom of the screen, a bank window's
-- height (420) below the button, too far for one tile.
local Panel = dofile("scripts/standin/scenes/panel.lua")

-- The kit: { id, count }, consumables kept stocked (Settings > Kit's "stock" rows).
local KIT = { { 3928, 10 }, { 14530, 20 }, { 8766, 20 } }

-- The game's facts for the consumables the demo never loots.
local ITEMS = {
	[14530] = { name = "Heavy Runecloth Bandage", quality = 1, class = 0, subclass = 7, stack = 20, price = 1000 },
	[8766] = { name = "Morning Glory Dew", quality = 1, class = 0, subclass = 5, stack = 20, price = 200 },
}

local BANK_TAB = 6 -- the character bank's first tab
local SETTLE = 0.5 -- seconds: the button placed (the addon looks again at 0.3 s)
local BANK_SHOWN = 40 -- units of the bank window under the button

local function Bags()
	return {
		[0] = {
			size = 16,
			{ id = 6948, count = 1, bound = true }, -- Hearthstone
			{ id = 3928, count = 4 },
			{ id = 8766, count = 8 },
			{ id = 4338, count = 17 },
			{ id = 8150, count = 6 },
			{ id = 8838, count = 7 },
		},
	}
end

local function Bank()
	return {
		[BANK_TAB] = {
			size = 28,
			{ id = 3928, count = 10 },
			{ id = 14530, count = 20 },
			{ id = 14530, count = 20 },
			{ id = 8766, count = 20 },
			{ id = 8766, count = 20 },
		},
	}
end

-- The rect round the frames given.
local function Union(objs)
	local left, bottom, right, top = math.huge, math.huge, -math.huge, -math.huge
	for _, obj in ipairs(objs) do
		local l, b, w, h = obj:Rect()
		left, bottom = math.min(left, l), math.min(bottom, b)
		right, top = math.max(right, l + w), math.max(top, b + h)
	end
	return { left, bottom, right - left, top - bottom }
end

return {
	name = "kit",
	setup = function(world)
		local ns, state = world.ns, world.state
		state.items[6948] = state.items[6948] or { name = "Hearthstone", quality = 1, class = 15, subclass = 0, stack = 1 }
		for id, item in pairs(ITEMS) do
			state.items[id] = item
		end
		-- What Settings > Kit's rows store.
		local kit = ns.Farmkit.Get(ns.db, state.player.name)
		for _, entry in ipairs(KIT) do
			ns.Farmkit.Add(kit, entry[1], "stock", { count = entry[2] })
		end
		-- Out of the instance and into town.
		state.instance = nil
		world:Fire("PLAYER_ENTERING_WORLD", false, false)
		Panel.Stage(world)
		state.bags, state.bank = Bags(), Bank()
		state.bankOpen = true
		world:Fire("BANKFRAME_OPENED")
		world:Advance(SETTLE)
		world:ClearChat()
		world:Slash("kit preview")
		local button = world:FindText("^Refill kit$"):GetParent()
		world:Hover(button)
		world:Advance(0.5)
		local crop = Union({ button, world.env.GameTooltip })
		-- Down into the bank window by BANK_SHOWN.
		crop[2], crop[4] = crop[2] - BANK_SHOWN, crop[4] + BANK_SHOWN
		return { crop = crop, pad = 8, backdrop = true }
	end,
}
