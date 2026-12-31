-- The one instant the panel and the window scenes show, so every slide that shows
-- tonight's gold an hour (and the run's timer) shows the same figure. Not a scene
-- itself.
--
-- The panel works its figures out at login and then every 15 s (src/UI.lua's
-- FULL_REFRESH; the timer alone ticks each second), while the window works them out
-- when it opens. Both are in step at the panel's first full rebuild: in the stand-in
-- its once-a-second tick lands at about x.45 s (GetTime from the world's start), so
-- the rebuild comes at about 15.45 s with ns.Now() at World.NOW + 15, and the
-- window opened anywhere in 15.0 to 15.99 s works out the same second.

local Moment = {}

Moment.WINDOW = 15 -- s: the window opens here, ns.Now() the panel's rebuild second
-- s: the panel shot here: rebuilt, its count-up (0.45 s) done, and the next second's
-- tick (about 16.45 s, which moves the timer on) not yet come.
Moment.PANEL = 16.2

-- Advances the world to `at` seconds of GetTime. Raises if that is already past: a
-- scene that did too much first would show another moment.
function Moment.To(world, at)
	local left = at - world.env.GetTime()
	if left < -1e-6 then
		error(string.format("the scene is at %.2f s, past the shared moment at %.2f s", world.env.GetTime(), at), 0)
	end
	if left > 0 then
		world:Advance(left)
	end
end

return Moment
