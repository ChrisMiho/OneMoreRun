-- Slide 5: the window's Loot tab, every drop priced.
local Window = dofile("scripts/standin/scenes/window.lua")

return {
	name = "loot",
	setup = function(world)
		return Window(world, "loot")
	end,
}
