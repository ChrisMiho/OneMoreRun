-- What the window scenes share: the window opened on one tab, its latest session
-- selected (as each opening does), cropped whole. Not a scene itself.

-- The height is left to the window: its default, which grows to fit a tab, so
-- nothing is cut off or half scrolled. The width is dragged out from the minimum
-- so that the whole window still fits its slide (docs/marketing/src/slides.html:
-- 982 px wide, under 990 px tall).
local WIDTH = 640
local FADE_IN = 2 -- seconds: the tab's fade and the chart's draw-in are done

return function(world, tab, width)
	-- Only winW: a player's drag would save winH too and so turn the window's
	-- auto-grow off; the picture is the same.
	world.ns.db.hud.winW = width or WIDTH
	world.ns.UI.Hide() -- the panel would show behind the window and past its edge
	world:Slash("full")
	world.ns.Window.Select(tab)
	world:Advance(FADE_IN)
	world:ClearChat()
	return { crop = world.env.StackinWindow, pad = 8 }
end
