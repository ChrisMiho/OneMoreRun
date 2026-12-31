-- Slide 3: the glance panel mid-run in the Alliance theme (`glance` is Horde).
local Panel = dofile("scripts/standin/scenes/panel.lua")

return {
	name = "glance-alliance",
	theme = "alliance",
	setup = function(world)
		return { crop = Panel.Stage(world), pad = 4 }
	end,
}
