-- Slide 7: the Records tab. The demo's open run is in Maraudon, so the records
-- follow it and Fastest clear has a time. The slide is wide and low (1200 px
-- wide, from 500 px down), so the window is dragged wider and the crop is its top
-- down to the last record, without the empty space and footer below.
local Window = dofile("scripts/standin/scenes/window.lua")

local WIDTH = 760
local MARGIN = 10 -- under the last record

return {
	name = "records",
	setup = function(world)
		local shot = Window(world, "records", WIDTH)
		local window = shot.crop
		local scroll = world:Find(function(obj)
			return obj._kind == "ScrollFrame"
		end, window)
		local left, bottom, width, height = window:Rect()
		local _, under = scroll:GetScrollChild():Rect()
		under = math.max(bottom, under - MARGIN)
		shot.crop = { left, under, width, bottom + height - under }
		return shot
	end,
}
