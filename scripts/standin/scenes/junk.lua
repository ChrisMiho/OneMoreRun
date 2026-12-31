-- Slide 10's tile: the panel's grey trash can hovered. The bags hold greys looted in
-- tonight's runs (the demo notes each grey looted inside, as the tracker does), and
-- a grey Auctionator prices over the worth limit, which the can leaves alone.
local Panel = dofile("scripts/standin/scenes/panel.lua")

-- Bag 0's greys: { id, count }. All are Maraudon greys the demo loots.
local GREYS = { { 770, 3 }, { 4552, 2 }, { 5569, 4 }, { 3944, 1 }, { 4021, 1 }, { 13821, 1 } }
local PRICEY = 13821 -- Bulky Maul: Auctionator's price keeps it
local PRICE = 21500 -- copper: over db.junkKeep's default 1g

local function Union(a, b)
	local al, ab, aw, ah = a:Rect()
	local bl, bb, bw, bh = b:Rect()
	local left, bottom = math.min(al, bl), math.min(ab, bb)
	return { left, bottom, math.max(al + aw, bl + bw) - left, math.max(ab + ah, bb + bh) - bottom }
end

return {
	name = "junk",
	setup = function(world)
		local state = world.state
		local bag = { size = 16 }
		for slot, grey in ipairs(GREYS) do
			bag[slot] = { id = grey[1], count = grey[2], quality = 0 }
		end
		state.bags = { [0] = bag }
		state.auction[PRICEY] = PRICE
		local panel = Panel.Stage(world)
		local can = world:Find(function(obj)
			return obj._kind == "Button" and world:Find(function(region)
				return region._kind == "Texture" and tostring(region._texture):find("media\\trash$") ~= nil
			end, obj) ~= nil
		end, panel)
		world:Hover(can)
		world:Advance(0.5)
		world:ClearChat()
		-- The whole panel under the tooltip, so the can is seen where it sits.
		return { crop = Union(panel, world.env.GameTooltip), pad = 6 }
	end,
}
