-- Not on a slide now: the window's Career tab, with its Kills list.
local Window = dofile("scripts/standin/scenes/window.lua")

return {
	name = "career",
	setup = function(world)
		return Window(world, "career")
	end,
}
