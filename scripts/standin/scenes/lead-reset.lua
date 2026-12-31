-- Slide 9: the same ring once lead has landed: full, gold, saying RESET. Shot after
-- its pop and the screen-edge glow are over.
local Lead = dofile("scripts/standin/scenes/lead.lua")

local SETTLE = 2 -- seconds: the pop (0.35 s) and the edge glow (1.5 s) are done

return {
	name = "lead-reset",
	setup = function(world)
		local ring = Lead.Stage(world)
		Lead.Pass(world)
		world:Advance(SETTLE)
		world:ClearChat()
		return { crop = Lead.Crop(ring), backdrop = true }
	end,
}
