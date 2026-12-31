-- Slide 10's tile: the screen-edge glow as party lead lands (Sound.LeaderCheck calls
-- UI.EdgeFlash), the whole screen at the glow's first peak, the panel and the ring
-- saying RESET on it.
local Lead = dofile("scripts/standin/scenes/lead.lua")

-- The glow pulses twice over 1.5 s (src/UI.lua's FLASH_TIME): the first peak is a
-- quarter of the way in, after the ring's 0.35 s pop.
local PEAK = 1.5 / 4

return {
	name = "flash",
	setup = function(world)
		Lead.Stage(world)
		Lead.Pass(world)
		world:Advance(PEAK)
		world:ClearChat()
		return { crop = { 0, 0, 1366, 768 }, backdrop = true }
	end,
}
