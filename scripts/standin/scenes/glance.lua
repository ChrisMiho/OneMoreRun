-- Slides 1, 2 and 6: the glance panel mid-run.
local Panel = dofile("scripts/standin/scenes/panel.lua")

return {
	name = "glance",
	setup = function(world)
		return { crop = Panel.Stage(world), pad = 4 }
	end,
}
