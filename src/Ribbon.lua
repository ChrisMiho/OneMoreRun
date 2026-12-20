local _, ns = ...

-- The ribbon queue (src/UI.lua draws the band). A ribbon is a band across the panel
-- for a rare moment: { text, detail, hold, big }. Only one shows at a time; the rest
-- wait for it to hold and fade. Pure, so `now` is a plain number and it runs in tests.
-- `state` is a table the caller keeps.

local Ribbon = {}
ns.Ribbon = Ribbon

Ribbon.FADE = 0.5 -- seconds a ribbon takes to fade out, counted after its hold

function Ribbon.Push(state, r)
	state.queue = state.queue or {}
	state.queue[#state.queue + 1] = r
end

-- The next ribbon to show at `now`, or nil: one is still showing, or none waits.
function Ribbon.Next(state, now)
	local cur = state.showing
	if cur and now < cur.shownAt + (cur.r.hold or 3) + Ribbon.FADE then
		return nil
	end
	state.showing = nil
	local r = state.queue and table.remove(state.queue, 1)
	if r then
		state.showing = { r = r, shownAt = now }
	end
	return r
end
