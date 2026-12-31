-- What the window scenes share: the window opened on one tab, its latest session
-- selected (as each opening does), cropped whole. Not a scene itself.
-- Window(world, tab, width) -> shot; Window.Trim(world, shot, margin) ends the crop
-- under the tab's last line, without the empty space and footer below.

local Moment = dofile("scripts/standin/scenes/moment.lua")

-- The height is left to the window: its default, which grows to fit a tab, so
-- nothing is cut off or half scrolled. The width is the window's minimum: the
-- slides (docs/marketing/src/slides.html) show a part of the window blown up, and
-- the narrower the window, the larger its text comes out.
local WIDTH = 560
local FADE_IN = 2 -- seconds: the tab's fade and the chart's draw-in are done

local Window = {}

-- The tab's content ends where its scroll child does.
function Window.Trim(world, shot, margin)
	local window = shot.crop
	local scroll = world:Find(function(obj)
		return obj._kind == "ScrollFrame"
	end, window)
	local left, bottom, width, height = window:Rect()
	local _, under = scroll:GetScrollChild():Rect()
	under = math.max(bottom, under - margin)
	shot.crop = { left, under, width, bottom + height - under }
	return shot
end

return setmetatable(Window, {
	__call = function(_, world, tab, width)
		-- Only winW: a player's drag would save winH too and so turn the window's
		-- auto-grow off; the picture is the same.
		world.ns.db.hud.winW = width or WIDTH
		world.ns.UI.Hide() -- the panel would show behind the window and past its edge
		-- Opened at the shared moment (moment.lua): the window works its figures
		-- out as it opens, the same second the panel shots show.
		Moment.To(world, Moment.WINDOW)
		world:Slash("full")
		world.ns.Window.Select(tab)
		world:Advance(FADE_IN)
		world:ClearChat()
		return { crop = world.env.StackinWindow, pad = 8 }
	end,
})
