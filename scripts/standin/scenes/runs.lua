-- Slide 4: the window's Runs tab, every boss timed. The crop is the window's top
-- down to the last run of the session, without the empty space and footer below.
local Window = dofile("scripts/standin/scenes/window.lua")

local MARGIN = 10 -- under the last run

return {
	name = "runs",
	setup = function(world)
		return Window.Trim(world, Window(world, "runs"), MARGIN)
	end,
}
