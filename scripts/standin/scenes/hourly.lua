-- Not on a slide now: the instances-this-hour tooltip, capped. The demo leaves Coinsworth in the
-- evening's third run, just after Rotgrip; the scene plays on as the game reports
-- it: Gizlock and the Princess fought (encounter events) and their corpses looted
-- (loot window, loot and coin messages), the walk out and the reset, a fourth run
-- cleared the same way, the reset, and in again for a fifth. Five instances then
-- hold a slot and the amber "Full" line shows. Then the panel's pips are hovered.
local Crop = dofile("scripts/standin/scenes/crop.lua")

local MARAUDON = { name = "Maraudon", type = "party", mapID = 349, difficulty = 1 }
local LOAD = 3 -- seconds: past the loading screen and the zone check's second look
local RUN4_COPY = 7311 -- the fresh instance after the reset

-- Bosses: { npc, encounter id, name } as src/Data.lua lists them.
local GIZLOCK = { 13601, 427, "Tinkerer Gizlock" }
local ROTGRIP = { 13596, 428, "Rotgrip" }
local PRINCESS = { 12201, 429, "Princess Theradras" }

local function Zone(world, instance)
	world.state.instance = instance
	world:Fire("PLAYER_ENTERING_WORLD", false, false)
	world:Advance(LOAD)
end

-- Out, the game's reset message, the walk back in: a new instance.
local function Again(world)
	Zone(world, nil)
	world:Fire("CHAT_MSG_SYSTEM", world.env.INSTANCE_RESET_SUCCESS:format(MARAUDON.name))
	world:Advance(50, 1)
	Zone(world, MARAUDON)
end

-- A fight: the bosses' encounters (they overlap when more than one), in combat
-- for `seconds`.
local function Fight(world, seconds, ...)
	local bosses = { ... }
	world:Fire("PLAYER_REGEN_DISABLED")
	for _, boss in ipairs(bosses) do
		world:Fire("ENCOUNTER_START", boss[2], boss[3], 1, 5)
		world:Advance(2)
	end
	world:Advance(seconds, 1)
	for _, boss in ipairs(bosses) do
		world:Fire("ENCOUNTER_END", boss[2], boss[3], 1, 5, 1)
	end
	world:Fire("PLAYER_REGEN_ENABLED")
	world:Advance(1)
end

-- A corpse looted: the loot window (an item and/or coin from that GUID), then the
-- item's chat line and the money, as they arrive after it.
local function Corpse(world, copy, npc, spawn, item, copper)
	local state, env = world.state, world.env
	local guid = string.format("Creature-0-4372-%d-%s-%d-%010X", MARAUDON.mapID, copy, npc, spawn)
	state.loot = {}
	if item then
		if not state.items[item] then
			error("the demo never noted item " .. item, 0)
		end
		state.loot[#state.loot + 1] = { id = item, sources = { guid, 1 } }
	end
	if copper then
		state.loot[#state.loot + 1] = { sources = { guid, copper } }
	end
	world:Fire("LOOT_READY", false)
	world:Fire("LOOT_OPENED", false)
	world:Advance(0.2)
	if item then
		world:Fire("CHAT_MSG_LOOT", env.LOOT_ITEM_SELF:format(env.GetLootSlotLink(1)))
	end
	if copper then
		state.money = state.money + copper
		world:Fire("PLAYER_MONEY")
	end
	state.loot = {}
	world:Fire("LOOT_CLOSED")
	world:Advance(3)
end

-- The rest of the demo's run 3: Gizlock, then the Princess, then out.
local function FinishRun3(world)
	local copy = world.ns.db.open.copy
	world:Advance(20, 1)
	Fight(world, 38, GIZLOCK)
	Corpse(world, copy, GIZLOCK[1], 0x9A3F21, 17717, 2240)
	world:Advance(80, 1)
	Fight(world, 82, PRINCESS)
	Corpse(world, copy, PRINCESS[1], 0x9A40C7, 17714, 3870)
	world:Advance(60, 1)
end

-- Run 4: three packs of trash looted, Rotgrip dragged to Gizlock, the Princess.
local function Run4(world)
	local copy = tostring(RUN4_COPY)
	local packs = {
		{ 12207, 0x51E0A2, 770, 640 }, { 11784, 0x51E0B9, nil, 455 }, { 13323, 0x51E115, 4552, nil },
		{ 12206, 0x51E1C0, nil, 720 }, { 11783, 0x51E1D4, 7912, 310 }, { 12207, 0x51E23B, 5569, 585 },
	}
	for i = 1, #packs, 2 do
		world:Advance(70, 1)
		Fight(world, 26)
		for j = i, i + 1 do
			local mob = packs[j]
			Corpse(world, copy, mob[1], mob[2], mob[3], mob[4])
		end
	end
	world:Advance(100, 1)
	Fight(world, 52, ROTGRIP, GIZLOCK)
	Corpse(world, copy, ROTGRIP[1], 0x51E2F0, 17728, nil)
	Corpse(world, copy, GIZLOCK[1], 0x51E30A, 17718, 1960)
	world:Advance(85, 1)
	Fight(world, 78, PRINCESS)
	Corpse(world, copy, PRINCESS[1], 0x51E3A1, 17713, 4120)
	world:Advance(60, 1)
end

return {
	name = "hourly",
	setup = function(world)
		local ns = world.ns
		FinishRun3(world)
		Again(world)
		Run4(world)
		Again(world) -- run 5
		world:Advance(30, 1)
		local hud = world.env.StackinHUD
		-- The pips: the header's frame of five 6 px discs.
		local pips = world:Find(function(obj)
			return obj._kind == "Frame" and obj:GetParent() == hud and #obj._children == ns.Lockout.LIMIT
				and obj:GetHeight() == 6
		end, hud)
		world:Hover(pips)
		world:Advance(1)
		world:ClearChat()
		return { crop = Crop.Union(pips, world.env.GameTooltip), pad = 6 }
	end,
}
