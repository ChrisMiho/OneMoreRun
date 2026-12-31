-- Slide 10's tile: the window's session picker open. The header's dropdown clicked:
-- the client's menu lists every session, newest first, each named by its dungeon
-- (or "2 dungeons"), then All time.
local Window = dofile("scripts/standin/scenes/window.lua")

local function Union(a, b)
	local al, ab, aw, ah = a:Rect()
	local bl, bb, bw, bh = b:Rect()
	local left, bottom = math.min(al, bl), math.min(ab, bb)
	return { left, bottom, math.max(al + aw, bl + bw) - left, math.max(ab + ah, bb + bh) - bottom }
end

return {
	name = "picker",
	setup = function(world)
		local shot = Window(world, "overview")
		-- The dropdown: the header's 240 x 18 button.
		local drop = world:Find(function(obj)
			return obj._kind == "Button" and obj:GetWidth() == 240 and obj:GetHeight() == 18
		end, shot.crop)
		world:Click(drop)
		if not world.menu or not world.menu:IsShown() then
			error("clicking the session dropdown opened no menu", 0)
		end
		world:Advance(0.5)
		world:ClearChat()
		return { crop = Union(drop, world.menu), pad = 8 }
	end,
}
