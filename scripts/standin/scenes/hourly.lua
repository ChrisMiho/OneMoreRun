-- Slide 9: the instances-this-hour tooltip, capped. The demo leaves Coinsworth in the
-- evening's third run; the scene plays on as the game would report it: the run
-- finished and walked out of, the reset, a fourth run, the reset, and in again for a
-- fifth, so five instances hold a slot and the amber "Full" line shows. Then the
-- panel's pips are hovered.

local MARAUDON = { name = "Maraudon", type = "party", mapID = 349, difficulty = 1 }
local LOAD = 3 -- seconds: past the loading screen and the zone check's second look

local function Zone(world, instance)
	world.state.instance = instance
	world:Fire("PLAYER_ENTERING_WORLD", false, false)
	world:Advance(LOAD)
end

-- Out, the game's reset message, a walk back, in: one new instance.
local function Again(world, stay)
	world:Advance(stay, 1)
	Zone(world, nil)
	world:Fire("CHAT_MSG_SYSTEM", world.env.INSTANCE_RESET_SUCCESS:format(MARAUDON.name))
	world:Advance(50, 1)
	Zone(world, MARAUDON)
end

local function Union(a, b)
	local al, ab, aw, ah = a:Rect()
	local bl, bb, bw, bh = b:Rect()
	local left, bottom = math.min(al, bl), math.min(ab, bb)
	return { left, bottom, math.max(al + aw, bl + bw) - left, math.max(ab + ah, bb + bh) - bottom }
end

return {
	name = "hourly",
	setup = function(world)
		local ns = world.ns
		Again(world, 170) -- the rest of run 3: Gizlock and the Princess
		Again(world, 640) -- run 4
		world:Advance(30, 1)
		ns.UI.Refresh()
		local hud = world.env.StackinHUD
		-- The pips: the header's frame of five 6 px discs.
		local pips = world:Find(function(obj)
			return obj._kind == "Frame" and obj:GetParent() == hud and #obj._children == ns.Lockout.LIMIT
				and obj:GetHeight() == 6
		end, hud)
		world:Hover(pips)
		world:Advance(1)
		world:ClearChat()
		return { crop = Union(pips, world.env.GameTooltip), pad = 6 }
	end,
}
