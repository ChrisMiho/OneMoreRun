-- Slide 10 (and the hero): the panel between sessions, its ledger hovered. The
-- player has walked out and the session has ended.
local Crop = dofile("scripts/standin/scenes/crop.lua")

return {
	name = "idle",
	setup = function(world)
		local ns = world.ns
		world.state.instance = nil
		world:Slash("end")
		ns.Run.EndSession(ns.db, ns.Now())
		ns.UI.Refresh()
		world:Advance(2)
		-- The ledger line's button: a hover lists each character.
		local line = world:FindText("Today")
		local hit = world:Find(function(obj)
			return obj._kind == "Button"
		end, line:GetParent())
		world:Hover(hit)
		world:Advance(1)
		world:ClearChat()
		return { crop = Crop.Union(world.env.StackinHUD, world.env.GameTooltip), pad = 8 }
	end,
}
