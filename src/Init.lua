local addonName, ns = ...

-- Saved data and the /stackin command. Loaded last.

local Run, Stats, Data = ns.Run, ns.Stats, ns.Data

ns.defaults = {
	runs = {},
	npcNames = {},
	profs = {}, -- [character] = { skin = true, herb = true, mine = true }: professions seen in use
	sessions = {},
	log = {},
	-- rx / ry: where the panel's top-right corner sits from the screen's centre.
	-- It is pinned by that corner so it does not jump when it changes size.
	-- theme is left nil for "follow the faction" (a nil cannot sit in a defaults table).
	hud = {
		shown = true, auto = true, rx = 620, ry = 260,
		scale = 1, reduceMotion = false, locked = false, clickThrough = false,
		toasts = true, ribbons = true, flash = true, leadBar = true, ledgerAll = true, tab = "overview", settingsTab = "look",
		graph = true, graphAll = false, -- the panel graph: unfolded, and the last 12 runs
		trash = false, -- the panel's trash can (destroy next grey); off until turned on in settings
		cardTime = 10, cardRow = 10000, -- boss card: seconds shown; copper a white/grey stack needs for its own row
		-- winW / winH: the window's size, left nil until the player resizes it (src/Window.lua)
		-- leadX / leadY: where the lead countdown sits from the screen's centre, nil until dragged
		-- width: the panel's width, left nil (268 px) until the player drags its grip (src/UI.lua)
	},
	debug = false,
	-- copper a drop must be worth for the cha-ching (great)
	sounds = { on = true, great = 20000, version = 4 },
	useAuction = true, -- value drops at Auctionator's price when it beats the vendor
	instances = {},    -- { at, char, name }: other dungeons entered (see src/Lockout.lua)
	blocks = {},       -- { at, char }: times the game said the hourly cap was reached
	lastInstance = {}, -- [character] = name of the last other dungeon entered
	kits = {},         -- [character] = the farm kit (src/Farmkit.lua)
	junk = {},         -- grey item ids looted in the instance (see src/Junk.lua)
	junkKeep = 10000,  -- never destroy a grey stack worth this much copper at auction
	-- routes[dungeon key] is made from the dungeon's default when first asked for
	-- (Data.Route); an emptied route is kept. learned[dungeon key] holds bosses
	-- and names the dungeon data lacks (Data.Learn).
}

local function ApplyDefaults(db, defaults)
	for key, value in pairs(defaults) do
		if type(value) == "table" then
			if type(db[key]) ~= "table" then
				db[key] = {}
			end
			ApplyDefaults(db[key], value)
		elseif db[key] == nil then
			db[key] = value
		end
	end
end

-- Until ADDON_LOADED swaps in the saved table, run on a copy of the defaults.
ns.db = {}
ApplyDefaults(ns.db, ns.defaults)

local function LoadSaved()
	if type(StackinDB) ~= "table" then
		StackinDB = {}
	end
	local db = StackinDB
	-- Earlier builds saved other cut-offs (1g / 3g, then a 30s floor); version 3
	-- holds the cha-ching amount the player may have typed since. Version 4 drops
	-- the coin sound and its amount (good). Older saves move to the defaults once.
	if type(db.sounds) == "table" and db.sounds.version ~= 4 then
		if db.sounds.version ~= 3 then
			db.sounds.great = 20000
		end
		db.sounds.good, db.sounds.version = nil, 4
	end
	-- Panels saved before the compact view were placed by their centre (x / y).
	if type(db.hud) == "table" and db.hud.x and not db.hud.rx then
		db.hud.rx, db.hud.ry = db.hud.x + 170, db.hud.y + 150
	end
	ApplyDefaults(db, ns.defaults)
	if type(db.hud) == "table" then
		db.hud.x, db.hud.y = nil, nil
	end
	-- The saved table is used from here on even if a step below throws on an odd
	-- old save: otherwise this session's changes would go to a copy and be lost.
	ns.db = db
	ns.Protect(Run.Migrate, db)
	ns.Protect(Run.CloseStale, db, ns.Now())
	ns.Protect(ns.Tracker.FarmLogin) -- before any event can credit a farm left on
end

--------------------------------------------------------------------------
-- Reports
--------------------------------------------------------------------------

local function Sorted(map, value)
	local keys = {}
	for key in pairs(map) do
		keys[#keys + 1] = key
	end
	table.sort(keys, function(a, b)
		local va, vb = value(map[a]), value(map[b])
		if va ~= vb then
			return va > vb
		end
		return tostring(a) < tostring(b)
	end)
	return keys
end

local function PrintStats(sessionOnly)
	local db, now = ns.db, ns.Now()
	local s = Stats.Compute(db, now, sessionOnly and db.session and db.session.id or nil)
	local hasRuns = s.runs > 0 -- without, only zones were farmed: no "a run" figures
	if not hasRuns and s.zones == 0 then
		ns.Print("No runs recorded yet. Walk into a dungeon to start one.")
		return
	end
	ns.Print((sessionOnly and "This session" or "All time") .. ": "
		.. (hasRuns and (s.runs .. " runs, " .. s.clears .. " full clears.") or (ns.Count(s.zones, "zone") .. " farmed.")))
	print("  Gold: " .. ns.Money(s.gold) .. " (coin " .. ns.Money(s.coin) .. ", items at vendor price "
		.. ns.Money(s.itemValue) .. ")" .. (hasRuns and (", " .. ns.Money(s.avgGold) .. " a run") or "") .. ".")
	print("  Per hour: " .. (s.perHour and ns.Money(s.perHour) or "-") .. " over " .. ns.Duration(s.elapsed)
		.. " played" .. (hasRuns and ("; " .. (s.killPerHour and ns.Money(s.killPerHour) or "-")
		.. " counting only the " .. ns.Duration(s.killTime) .. " of run time") or "") .. ".")
	if s.market > s.gold then
		print("  With auction prices where they beat the vendor: " .. ns.Money(s.market) .. ", "
			.. (s.marketPerHour and ns.Money(s.marketPerHour) or "-") .. " an hour.")
	end
	local known = db.open and db.profs[db.open.char]
	local hours = s.elapsed / 3600
	print("  Where it came from - vendor / auction value, share, " .. (hasRuns and "a run, " or "") .. "an hour:")
	for _, row in ipairs(Stats.Rows(s.buckets, s.market, known)) do
		local fromRuns = row.vendor - s.world.buckets[row.key].vendor -- a zone entry is no run
		local count = (row.key ~= "coin" and row.key ~= "other") and (" (" .. row.count .. ")") or ""
		print(string.format("    %s%s: %s / %s, %d%%, %s%s an hour", row.label, count,
			ns.Money(row.vendor), ns.Money(row.market), row.share * 100 + 0.5,
			hasRuns and (ns.Money(fromRuns / s.runs) .. " a run, ") or "", hours > 0 and ns.Money(row.vendor / hours) or "-"))
	end
	if s.splitRuns < s.runs then
		print("    (" .. ns.Count(s.runs - s.splitRuns, "run") .. " from before sources were recorded:"
			.. " their items are under Other.)")
	end
	print("  Actually sold to vendors: " .. ns.Money(s.vendored) .. ", repairs: " .. ns.Money(s.repairs)
		.. ", other purchases: " .. ns.Money(math.max(0, s.spent - s.repairs)) .. ".")
	if s.bestClear then
		print("  Clear time: best " .. ns.Duration(s.bestClear) .. " (run #" .. s.bestClearRun .. "), average "
			.. ns.Duration(s.avgClear) .. ", last " .. ns.Duration(s.lastClear) .. ".")
	end
	if not hasRuns then
		return
	end
	print("  Average run " .. ns.Duration(s.avgTime) .. ", " .. ns.Duration(s.avgDuration) .. " inside"
		.. (s.avgCycle and (", " .. ns.Duration(s.avgCycle) .. " from one entry to the next") or "") .. ".")
	print(string.format("  Extra mobs looted: %d (%.1f a run)%s. Pulls: %d, in combat %s, deaths %d.",
		s.trashTotal - s.world.trash, s.avgTrash,
		s.world.trash > 0 and (", and " .. s.world.trash .. " in the open world") or "",
		s.pulls, ns.Duration(s.combat), s.deaths))
end

local function PrintRuns(count)
	local runs = Stats.DungeonRuns(ns.db)
	if #runs == 0 then
		ns.Print("No runs recorded yet.")
		return
	end
	local now = ns.Now()
	ns.Print("Last " .. math.min(count, #runs) .. " of " .. #runs .. " runs:")
	for i = math.max(1, #runs - count + 1), #runs do
		local run = runs[i]
		print(string.format("  #%d  %s  %s  %s  %s  %d bosses, %d extra mobs%s",
			run.id, date("%m-%d %H:%M", run.startAt), Data.Name(Run.Dungeon(run), ns.db), ns.Duration(Run.Time(run, now)),
			ns.Money(Run.Gold(run)), #run.kills, run.trashTotal,
			run.clearAt and (", clear " .. ns.Duration(run.clearAt)) or ""))
	end
end

local function PrintBosses()
	local s = Stats.Compute(ns.db, ns.Now())
	if not next(s.bosses) then
		ns.Print("No boss kills recorded yet.")
		return
	end
	ns.Print("Bosses (time into the run when they died):")
	for _, id in ipairs(Sorted(s.bosses, function(boss) return boss.kills end)) do
		local boss = s.bosses[id]
		local line = string.format("  %s: %d kills, average %s, fastest %s", tostring(boss.name), boss.kills,
			ns.Duration(boss.sumAt / boss.kills), ns.Duration(boss.bestAt))
		if boss.fights > 0 then
			line = line .. string.format("; fight %s average, %s best",
				ns.Duration(boss.sumFight / boss.fights), ns.Duration(boss.bestFight))
		end
		print(line)
	end
end

local function PrintMobs()
	local s = Stats.Compute(ns.db, ns.Now())
	if s.trashTotal == 0 then
		ns.Print("No extra mobs looted yet.")
		return
	end
	-- The list below counts both, so what came from open world is said apart.
	local parts = {}
	if s.runs > 0 then
		parts[1] = string.format("%d over %s (%.1f a run)", s.trashTotal - s.world.trash, ns.Count(s.runs, "run"),
			s.avgTrash)
	end
	if s.world.trash > 0 then
		parts[#parts + 1] = s.world.trash .. " in the open world"
	end
	ns.Print("Extra mobs looted: " .. table.concat(parts, ", ") .. ".")
	for _, npc in ipairs(Sorted(s.trash, function(count) return count end)) do
		print(string.format("  %s: %d", ns.db.npcNames[npc] or Data.mobs[npc] or ("NPC " .. npc), s.trash[npc]))
	end
end

local QUALITY = { [0] = "grey", "white", "green", "blue", "purple", "orange" }

local function PrintLoot()
	local s = Stats.Compute(ns.db, ns.Now())
	if s.itemCount == 0 then
		ns.Print("No loot recorded yet.")
		return
	end
	local parts = {}
	for quality = 0, 5 do
		if s.quality[quality] then
			parts[#parts + 1] = s.quality[quality] .. " " .. QUALITY[quality]
		end
	end
	ns.Print(s.itemCount .. " items looted over " .. ns.Count(s.runs, "run")
		.. (s.zones > 0 and (" and " .. ns.Count(s.zones, "zone")) or "") .. ": " .. table.concat(parts, ", ") .. ".")
	for _, key in ipairs(Sorted(s.items, function(item) return item.count end)) do
		local item = s.items[key]
		print(string.format("  %s x%d (%s each at a vendor%s)", tostring(item.name), item.count,
			ns.Money(item.value), item.ah and (", " .. ns.Money(item.ah) .. " at auction") or ""))
	end
	for _, entry in ipairs(Data.gathering) do
		local kind = entry.key
		if s.gathered[kind] > 0 then
			local names = {}
			for _, name in ipairs(Sorted(s.gather[kind], function(count) return count end)) do
				names[#names + 1] = name .. " x" .. s.gather[kind][name]
			end
			local casts, each = s.casts[kind], s.avgGathered[kind]
			print(string.format("  %s: %d items%s%s - %s", entry.label,
				s.gathered[kind],
				casts > 0 and (" from " .. casts .. (kind == "skin" and " corpses skinned" or " nodes picked")) or "",
				each and string.format(" (%.1f a run)", each) or "", table.concat(names, ", ")))
		end
	end
	if s.destroyed > 0 then
		print("  Grey items destroyed for bag space: " .. s.destroyed .. ".")
	end
end

-- The route of the dungeon the player is in, else of the last run's dungeon.
local function Route(text)
	local db = ns.db
	local key = ns.Tracker.CurrentDungeon() or Run.LastDungeon(db)
	local dungeon = Data.Get(key, db)
	local route = Data.Route(db, key)
	if text ~= "" then
		local id = Data.Find(text, key, db)
		if not id then
			ns.Print("No " .. dungeon.name .. " boss matches \"" .. text .. "\".")
			return
		end
		route[id] = not route[id] or nil
		ns.Changed(db)
	end
	local names = {}
	for _, id in ipairs(dungeon.order) do
		if route[id] then
			names[#names + 1] = dungeon.bosses[id]
		end
	end
	if #names == 0 then
		ns.Print(dungeon.name .. ": no route, so a run is timed from entry to exit."
			.. " Add a boss with /stackin route <boss name>.")
		return
	end
	ns.Print(dungeon.name .. ": a run counts as cleared after " .. table.concat(names, ", ")
		.. ". Change with /stackin route <boss name>.")
end

--------------------------------------------------------------------------
-- Slash command
--------------------------------------------------------------------------

local function Help()
	ns.Print("version " .. ns.Version())
	print("  /stackin - show or hide the tracker panel;  /stackin full - open the window")
	print("  /stackin reset - reset the instance (from outside the dungeon)")
	print("  /stackin farm - start or stop open world farming: counts what you pick up outdoors, by zone")
	print("  /stackin stats - all-time numbers;  /stackin session - this session's")
	print("  /stackin runs [n] - the last n runs (10 by default)")
	print("  /stackin bosses,  /stackin mobs,  /stackin loot - the breakdowns")
	print("  /stackin route [boss] - this dungeon's route: list, or add / remove a boss that makes a clear")
	print("  /stackin history - the window (pick a session at its top);  /stackin new - end this session")
	print("  /stackin config - settings (also the cog on the panel)")
	print("  /stackin junk - destroy the next grey item you looted in a dungeon")
	print("  /stackin kit - at the bank, refill your farm kit;  /stackin kit preview - what it would do")
	print("  /stackin sound - turn sounds on or off;  /stackin sound test - hear each one")
	print("  /stackin end - close the current run now and stop open world farming;  /stackin pos - put the panel back")
	print("  /stackin same - walked back into the same instance: join this run to the one before")
	print("  /stackin split - a reset was missed: this instance is a new run from when you came in")
	print("  /stackin debug - print each tracked event;  /stackin wipe confirm - delete all saved runs")
end

SLASH_STACKIN1 = "/stackin"
SLASH_STACKIN2 = "/stack"
local function Command(msg)
	local command, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
	local db = ns.db
	if command == "" then
		ns.UI.Toggle()
	elseif command == "full" or command == "history" then
		ns.Window.Toggle()
	elseif command == "reset" then
		ns.Tracker.ResetInstance()
	elseif command == "stats" then
		PrintStats(false)
	elseif command == "session" then
		PrintStats(true)
	elseif command == "runs" then
		PrintRuns(tonumber(rest) or 10)
	elseif command == "bosses" then
		PrintBosses()
	elseif command == "mobs" then
		PrintMobs()
	elseif command == "loot" then
		PrintLoot()
	elseif command == "route" then
		Route(rest)
	elseif command == "new" then
		ns.Tracker.NewSession()
	elseif command == "farm" then
		ns.Tracker.ToggleFarm()
	elseif command == "same" then
		ns.Tracker.SameRun()
	elseif command == "split" then
		ns.Tracker.SplitRun()
	elseif command == "config" or command == "settings" or command == "options" then
		ns.Settings.Toggle()
	elseif command == "junk" then
		ns.Junk.DestroyNext()
	elseif command == "kit" then
		if rest == "preview" then
			ns.FarmkitBank.Preview()
		else
			ns.FarmkitBank.Press()
		end
	elseif command == "sound" then
		if rest == "test" then
			ns.Sound.Test()
		else
			db.sounds.on = not db.sounds.on
			ns.Print("Sounds " .. (db.sounds.on and "on." or "off.") .. " /stackin sound test plays them.")
		end
	elseif command == "end" then
		local closed = Run.Finish(db)
		if closed or not ns.Farm.On(db) then
			ns.Print(closed and ("Run #" .. closed.id .. " closed.") or "No run with anything in it to close.")
		end
		ns.Tracker.StopFarm()
		ns.Tracker.CheckZone()
	elseif command == "pos" then
		ns.UI.ResetPosition()
		ns.UI.Show()
	elseif command == "debug" then
		db.debug = not db.debug
		ns.Print("Debug notes " .. (db.debug and "on." or "off."))
		if db.debug and ns.missingEvents then
			ns.Print("Events this client refused: " .. table.concat(ns.missingEvents, ", "))
		end
	elseif command == "wipe" then
		if rest == "confirm" then
			db.runs, db.open, db.session, db.lastAt = {}, nil, nil, nil
			db.runSeq, db.sessionSeq, db.resetSeen, db.sessions = nil, nil, nil, {}
			db.farm, db.worldRuns = nil, nil
			ns.Changed(db, true)
			ns.Print("All saved runs deleted.")
			ns.Tracker.CheckZone()
		else
			ns.Print("This deletes every saved run. Type /stackin wipe confirm to do it.")
		end
	else
		Help()
	end
	ns.UI.Refresh()
end

-- Protected: a command that throws is told once in chat instead of as a game error.
SlashCmdList["STACKIN"] = function(msg)
	ns.Protect(Command, msg)
end

--------------------------------------------------------------------------
-- Start-up
--------------------------------------------------------------------------

ns.On("ADDON_LOADED", function(name)
	if name ~= addonName then
		return
	end
	ns.Protect(LoadSaved)
	ns.Tracker.Start() -- tracking starts even when loading the save went wrong
end)

ns.On("PLAYER_LOGIN", function()
	ns.Lockout.Prune(ns.db, ns.Now())
	if ns.db.hud.shown then
		ns.UI.Show()
	end
	ns.Debug("loaded on", ns.Call(UnitName, "player"), "version", ns.Version())
	ns.Print("loaded. /stackin (or /stack) shows the tracker, /stackin help lists the commands.")
end)
