-- What the lead scenes share (slide 9's ring, slide 10's flash): the wait for party
-- lead after a run, staged as the game would. Coinsworth is grouped with a bank alt
-- who leads; Coinsworth walks out of the instance, the alt logs off (the game marks
-- party1 offline), and the addon's lead countdown starts (src/LeadBar.lua). Not a
-- scene itself.

local Lead = {}

Lead.WAIT = 120 -- seconds: src/Lead.lua's wait from the leader going offline to lead passing
Lead.ALT = "Ledgerwick" -- the bank alt that leads the group (a made-up name)

local OUT = 3 -- seconds after the loading screen: the zone check's second look is done

-- Grouped, out of the instance and the leader offline: returns the ring.
function Lead.Stage(world)
	local state = world.state
	state.party = { { name = Lead.ALT, realm = state.player.realm, faction = state.player.faction, leader = true } }
	world:Fire("GROUP_ROSTER_UPDATE")
	state.instance = nil
	world:Fire("PLAYER_ENTERING_WORLD", false, false)
	world:Advance(OUT)
	state.party[1].connected = false
	world:Fire("UNIT_CONNECTION", "party1", false)
	world:Advance(0.5)
	return Lead.Ring(world)
end

-- The countdown ring: the shown button that holds the crown.
function Lead.Ring(world)
	local crown = world:Find(function(obj)
		return obj._kind == "Texture" and tostring(obj._texture):find("media\\crown$") ~= nil
	end)
	if not crown then
		error("the lead countdown never showed", 0)
	end
	return crown:GetParent():GetParent()
end

-- The game passes lead to Coinsworth once the wait has run out.
function Lead.Pass(world)
	local state = world.state
	world:Advance(Lead.WAIT + 2, 1)
	state.party[1].leader = false
	state.player.leader = true
	world:Fire("PARTY_LEADER_CHANGED")
end

-- The ring and the time on it, square, with some of the world round it.
function Lead.Crop(ring)
	local left, bottom, width, height = ring:Rect()
	local side = math.max(width, height) + 44
	return { left + width / 2 - side / 2, bottom + height / 2 - side / 2, side, side }
end

return Lead
