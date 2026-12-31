-- Slide 10 (and the hero): the panel between sessions, its ledger hovered. The
-- player walks out of the instance and ends the session with the panel's flag,
-- clicked twice as a player does (Tracker.NewSession closes the run at the exit).
local Crop = dofile("scripts/standin/scenes/crop.lua")
local Panel = dofile("scripts/standin/scenes/panel.lua")

local LOAD = 3 -- seconds: past the loading screen and the zone check's second look

return {
	name = "idle",
	setup = function(world)
		world.state.instance = nil
		world:Fire("PLAYER_ENTERING_WORLD", false, false)
		world:Advance(LOAD)
		local flag = Panel.Flag(world)
		if not flag then
			error("the panel shows no end-session flag", 0)
		end
		world:Click(flag)
		world:Click(flag)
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
