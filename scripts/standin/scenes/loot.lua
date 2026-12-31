-- Slide 4: the window's Loot tab, the loot breakdown.
local Window = dofile("scripts/standin/scenes/window.lua")

return {
	name = "loot",
	setup = function(world)
		return Window(world, "loot")
	end,
}
