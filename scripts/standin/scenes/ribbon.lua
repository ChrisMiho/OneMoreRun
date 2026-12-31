-- Slide 10's tile: the session kickoff. A new session started from inside, as a
-- player would: the panel's gold flag clicked twice (end the session; the rest of
-- this instance is the new one's first run), then the ribbon given time to open.
local Panel = dofile("scripts/standin/scenes/panel.lua")

local OPEN = 1.5 -- seconds: opened and its glint gone, well inside its hold

return {
	name = "ribbon",
	setup = function(world)
		local panel = Panel.Stage(world)
		local flag = world:Find(function(obj)
			return obj._kind == "Button" and world:Find(function(region)
				return region._kind == "Texture" and tostring(region._texture):find("media\\flag$") ~= nil
			end, obj) ~= nil and obj:GetWidth() == 14
		end, panel)
		world:Click(flag)
		world:Click(flag)
		world:Advance(OPEN)
		world:ClearChat()
		return { crop = panel, pad = 4 }
	end,
}
