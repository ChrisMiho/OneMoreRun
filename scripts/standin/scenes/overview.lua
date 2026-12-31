-- Slide 4 (and the hero): the window's Overview tab, gold an hour and its sources.
local Window = dofile("scripts/standin/scenes/window.lua")

return {
	name = "overview",
	setup = function(world)
		return Window(world, "overview")
	end,
}
