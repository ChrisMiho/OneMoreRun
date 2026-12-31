-- Slide 10's tile: the screen-edge glow as party lead lands (Sound.LeaderCheck calls
-- UI.EdgeFlash), at the glow's first peak. The crop is the screen's top-right
-- corner, the part that holds the panel, the ring saying RESET and the glowing top
-- and right edges, shaped like the tile it fills.
local Lead = dofile("scripts/standin/scenes/lead.lua")

-- The glow pulses twice over 1.5 s (src/UI.lua's FLASH_TIME): the first peak is a
-- quarter of the way in, after the ring's 0.35 s pop.
local PEAK = 1.5 / 4
local ASPECT = 540 / 260 -- slide 10's tile box (docs/marketing/src/slides.html)
local MARGIN = 40 -- units of screen left of the ring and under the panel

return {
	name = "flash",
	setup = function(world)
		local ring = Lead.Stage(world)
		Lead.Pass(world)
		world:Advance(PEAK)
		world:ClearChat()
		local screen = world.env.UIParent
		local right, top = screen:GetWidth(), screen:GetHeight()
		local _, panelBottom = world.env.StackinHUD:Rect()
		local width = right - (ring:Rect() - MARGIN)
		local height = top - panelBottom + MARGIN
		-- Grown to the tile's shape, leftward or downward.
		width, height = math.max(width, height * ASPECT), math.max(height, width / ASPECT)
		local left = right - width
		return { crop = { left, top - height, width, height }, backdrop = true }
	end,
}
