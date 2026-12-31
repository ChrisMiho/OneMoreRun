-- Slide 6: the window's Runs tab, every boss timed.
local Window = dofile("scripts/standin/scenes/window.lua")

return {
	name = "runs",
	setup = function(world)
		return Window(world, "runs")
	end,
}
