-- The Records tab (not on a slide now). The demo's open run is in Maraudon, so the records
-- follow it and Fastest clear has a time. The crop is the window's top down to the
-- last record, without the empty space and footer below.
local Window = dofile("scripts/standin/scenes/window.lua")

local MARGIN = 10 -- under the last record

return {
	name = "records",
	setup = function(world)
		return Window.Trim(world, Window(world, "records"), MARGIN)
	end,
}
