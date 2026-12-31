-- Not on a slide now: the window's session picker open. The header's dropdown clicked:
-- the client's menu lists every session, newest first, each named by its dungeon
-- (or "2 dungeons"), then All time. The crop is the window's whole width (so no
-- header word is cut at its sides), from its top down to the menu's foot, taking
-- in whole any line of the tab that foot would cut through.
local Crop = dofile("scripts/standin/scenes/crop.lua")
local Window = dofile("scripts/standin/scenes/window.lua")

local PAD = 8

return {
	name = "picker",
	setup = function(world)
		local shot = Window(world, "overview")
		local window = shot.crop
		-- The dropdown: the header's 240 x 18 button.
		local drop = world:Find(function(obj)
			return obj._kind == "Button" and obj:GetWidth() == 240 and obj:GetHeight() == 18
		end, window)
		world:Click(drop)
		if not world.menu or not world.menu:IsShown() then
			error("clicking the session dropdown opened no menu", 0)
		end
		world:Advance(0.5)
		world:ClearChat()
		local left, bottom, width, height = window:Rect()
		local _, under = world.menu:Rect()
		local crop = Crop.Foot(world, { left, under, width, bottom + height - under }, window, PAD)
		return { crop = crop, pad = PAD }
	end,
}
