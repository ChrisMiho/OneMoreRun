local _, ns = ...

-- Sounds: a soft ping when party lead lands on this character (time to reset),
-- and a sound for a valuable drop, bigger for a better one. All are the game's
-- own sounds, played by id. `Pick` makes no game calls (spec/Sound_spec.lua).

local Sound = {}
ns.Sound = Sound

-- The drop sounds are the addon's own files (made by scripts/make_sounds.py):
-- the game's coin clink is the sound looting money already makes, and went
-- unnoticed in a real run. An epic has its own sound (a choir): in the first test the
-- player found some of the sounds too alike (epic was the cha-ching again).
local MEDIA = "Interface\\AddOns\\" .. ns.name .. "\\media\\"
Sound.files = {
	coin = MEDIA .. "coin.mp3",
	chaching = MEDIA .. "chaching.mp3",
	epic = MEDIA .. "epic.mp3",
}

-- Sound kit ids, from the client's SoundKitConstants. Where a kind has a file
-- too, the kit is what plays only if the file will not.
Sound.kits = {
	leader = 3175,  -- MAP_PING: a soft ping
	coin = 120,     -- LOOT_WINDOW_COIN_SOUND
	chaching = 878, -- IG_QUEST_LIST_COMPLETE
	epic = 31578,   -- UI_EPICLOOT_TOAST
	milestone = 888, -- LEVEL_UP: a Career milestone passed
}

Sound.EPIC = 4 -- item quality

local RANK = { coin = 1, chaching = 2, epic = 3 }
local BURST = 1.5 -- one sound for a loot window's worth of drops

-- Which sound a drop earns: "epic" for an epic or better, else by what the
-- stack is worth (copper): "chaching" from cfg.great, "coin" from cfg.good.
function Sound.Pick(quality, value, cfg)
	if type(quality) == "number" and quality >= Sound.EPIC then
		return "epic"
	end
	if type(value) ~= "number" then
		return nil
	end
	if value >= cfg.great then
		return "chaching"
	elseif value >= cfg.good then
		return "coin"
	end
	return nil
end

-- Whether a drop gets a sound at all: only loot from a boss corpse. Mob loot,
-- chests and gathered materials (`kind` set) stay silent; the player asked
-- for this, as farming mobs and nodes made the sounds constant.
function Sound.Heard(source, kind)
	return source == "boss" and kind == nil
end

-- Plays a kind of sound whatever the setting says; returns nothing. Notes in
-- the saved log whether the client accepted it.
local function Emit(kind)
	local file, kit = Sound.files[kind], Sound.kits[kind]
	local played = false
	if file then
		local ok, willPlay = pcall(PlaySoundFile, file, "Master")
		played = ok and ns.Plain(willPlay) and true or false
		ns.Debug("sound", kind, "file accepted", tostring(played))
	end
	if kit and not played then
		local ok, willPlay = pcall(PlaySound, kit, "Master")
		ns.Debug("sound", kind, "kit", kit, "accepted", tostring(ok and ns.Plain(willPlay)))
	end
end

-- One sound, played even when sounds are off: the settings' play buttons.
function Sound.Hear(kind)
	if Sound.kits[kind] or Sound.files[kind] then
		Emit(kind)
	end
end

function Sound.Play(kind)
	if (Sound.kits[kind] or Sound.files[kind]) and ns.db.sounds.on then
		Emit(kind)
	end
end

-- Several drops from one corpse arrive together, in no useful order: in a real
-- run a 40s pattern played its coin and the 2g rifle after it started its
-- cha-ching on top, so the player heard the coin. So the first drop waits
-- Sound.WAIT for the rest of its loot window, and only the best sound plays;
-- after that, a sound no better than it is skipped for BURST seconds.
Sound.WAIT = 0.3

-- Adds a drop's sound to `state` (the caller keeps it). True when this is the
-- first of a window, so the caller should Take after Sound.WAIT.
function Sound.Queue(state, now, kind)
	if state.playedAt and now - state.playedAt < BURST and RANK[kind] <= state.playedRank then
		ns.Debug("sound", kind, "skipped: no better than the one just played")
		return false
	end
	if not state.pending or RANK[kind] > RANK[state.pending] then
		state.pending = kind
	end
	ns.Debug("sound", kind, "queued, best so far", state.pending)
	if state.waiting then
		return false
	end
	state.waiting = true
	return true
end

-- The best sound waiting, or nil; it counts as played at `now`.
function Sound.Take(state, now)
	local kind = state.pending
	state.pending, state.waiting = nil, nil
	if kind then
		state.playedAt, state.playedRank = now, RANK[kind]
	end
	return kind
end

local queue = {}

-- A drop worth `value` copper. A cha-ching or an epic also gets a chat line
-- (`note` says where the price came from).
function Sound.Drop(quality, value, link, note)
	local kind = Sound.Pick(quality, value, ns.db.sounds)
	if not kind then
		return
	end
	if ns.db.sounds.on and kind ~= "coin" then
		ns.Print((kind == "epic" and "Epic drop: " or "Drop: ") .. tostring(link) .. " " .. ns.Money(value)
			.. (note or ""))
	end
	if Sound.Queue(queue, GetTime(), kind) then
		ns.After(Sound.WAIT, function()
			local best = Sound.Take(queue, GetTime())
			if best then
				Sound.Play(best)
			end
		end)
	end
end

local wasLeader

-- Whether a lead ping is wanted: outside the instance, with a session running or
-- one ended within Run.SESSION_GAP. Starting a new session leaves db.session nil
-- until the next run, and passing lead to reset is the very next step.
function Sound.LeaderWanted(db, now)
	if db.open and db.open.inside then
		return false
	end
	if db.session then
		return true
	end
	return db.lastAt ~= nil and now - db.lastAt <= ns.Run.SESSION_GAP
end

-- Party lead changed hands. Tells the player, once, when it lands on them
-- outside the instance while farming (Sound.LeaderWanted).
function Sound.LeaderCheck(quiet)
	local leader = ns.Call(UnitIsGroupLeader, "player") == true
	local grouped = ns.Call(IsInGroup) == true
	local gained = leader and grouped and wasLeader == false
	wasLeader = leader and grouped
	if not gained or quiet then
		return
	end
	if not Sound.LeaderWanted(ns.db, ns.Now()) then
		ns.Debug("sound", "leader skipped: not farming")
		return
	end
	Sound.Play("leader")
	ns.UI.EdgeFlash()
	ns.Print("You are party leader now: the instance can be reset.")
end

-- Plays each sound a second apart so they can be told apart.
function Sound.Test()
	local order = { "leader", "coin", "chaching", "epic" }
	local label = {
		leader = "party lead is yours",
		coin = "coin - a drop worth " .. ns.Coins(ns.db.sounds.good) .. " or more",
		chaching = "cha-ching - a drop worth " .. ns.Coins(ns.db.sounds.great) .. " or more",
		epic = "epic drop",
	}
	for i, kind in ipairs(order) do
		ns.After((i - 1) * 2, function()
			ns.Print("Sound: " .. label[kind])
			Emit(kind)
			if kind == "leader" then
				ns.UI.EdgeFlash()
			end
		end)
	end
end
