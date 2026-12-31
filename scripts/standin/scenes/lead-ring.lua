-- Slide 9: the lead countdown about half drained, a minute after the bank alt that
-- led the group logged off.
local Lead = dofile("scripts/standin/scenes/lead.lua")

return {
	name = "lead-ring",
	setup = function(world)
		local ring = Lead.Stage(world)
		world:Advance(Lead.WAIT / 2) -- the ring reads 1:00 on its next quarter-second tick
		world:ClearChat()
		return { crop = Lead.Crop(ring), backdrop = true }
	end,
}
