-- Slide 3: the glance panel mid-run in the Maraudon Crystal theme (`glance` is Horde).
local Panel = dofile("scripts/standin/scenes/panel.lua")

return {
	name = "glance-neutral",
	theme = "neutral",
	setup = function(world)
		return { crop = Panel.Stage(world), pad = 4 }
	end,
}
