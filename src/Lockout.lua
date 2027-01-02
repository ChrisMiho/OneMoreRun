local _, ns = ...

-- The game lets a character enter 5 new instances per rolling hour, and there is
-- no daily limit. This module counts them so the panel can say how many slots are
-- used and when the next one frees. It makes no game calls, so it is tested.
--
-- An instance holds its slot until an hour after the player last left it, not an
-- hour after walking in: it stays theirs while they are in it. Counting from entry
-- freed each slot one run early and disagreed with Nova Instance Tracker, which
-- counts from leaving; a player's logged timeline shows the hour starting at the
-- exit too (Dec 29). The instance the player is in holds its slot until they leave.
--
-- One instance is one entry even when it spans two runs: ending the session inside
-- splits the run there, and the second run carries the first's entryAt (Run.Enter).
--
-- Dungeon entries come from the runs themselves: a run's `startAt` is one entry,
-- and a corpse-run re-entry resumes the same run, so it never adds one. Raids
-- are not tracked as runs, so Tracker reports them through Note, and they are
-- kept in db.instances (entries older than two windows are pruned), as are runs
-- dropped for having nothing in them.
-- Open world zone entries (run.world) hold no slot and are no part of the rhythm.
-- Blocks (the game refusing an entry) are kept in db.blocks for good: the run
-- that follows uses them to show how long the player waited.
local Lockout = {}
ns.Lockout = Lockout

Lockout.LIMIT = 5
Lockout.WINDOW = 3600
Lockout.RHYTHM = Lockout.WINDOW / Lockout.LIMIT -- one entry every 12 minutes
Lockout.BLOCK_MERGE = 60 -- blocked messages this close are the same block

-- Whether `name` is a dungeon whose entries the runs already count.
local function Tracked(name)
	for _, d in ipairs(ns.Data.dungeons) do
		if d.name == name then
			return true
		end
	end
	return false
end

local function List(db, key)
	if type(db[key]) ~= "table" then
		db[key] = {}
	end
	return db[key]
end

-- When a run's instance was walked into, and when the player last left it (`now`
-- while still inside, with `inside` true).
local function RunTimes(run, now)
	local at = run.entryAt or run.startAt
	if run.inside then
		return at, now, true
	end
	return at, run.exitAt or run.endAt or run.lastAt or run.startAt
end

-- Entries for one character as { at, leftAt, inside, name }, one per instance (runs
-- that share an entry merge, keeping the latest exit), oldest first.
local function Merge(list)
	local byAt, out = {}, {}
	for _, e in ipairs(list) do
		local same = byAt[e.at]
		if same then
			if e.leftAt > same.leftAt then
				same.leftAt, same.inside = e.leftAt, e.inside
			end
		else
			byAt[e.at] = e
			out[#out + 1] = e
		end
	end
	table.sort(out, function(x, y) return x.at < y.at end)
	return out
end

local function FromRun(run, now, db)
	local at, leftAt, inside = RunTimes(run, now)
	return { at = at, leftAt = leftAt, inside = inside, name = ns.Data.Name(ns.Run.Dungeon(run), db) }
end

local function FromInstance(entry)
	return { at = entry.at, leftAt = entry.left or entry.at, name = entry.name }
end

-- Every entry for a character, one per instance, oldest first.
local function Collect(db, char)
	local list = {}
	for _, run in ipairs(ns.Stats.Runs(db)) do
		if run.char == char and run.startAt and not run.world then
			list[#list + 1] = FromRun(run, math.huge, db)
		end
	end
	for _, entry in ipairs(List(db, "instances")) do
		if entry.char == char then
			list[#list + 1] = FromInstance(entry)
		end
	end
	return Merge(list)
end

function Lockout.Entries(db, char)
	local times = {}
	for i, entry in ipairs(Collect(db, char)) do
		times[i] = entry.at
	end
	return times
end

-- The entries for a character that still hold a slot at `now`, oldest first.
-- db.runs and db.instances are saved oldest first, so each is walked back from
-- the newest and left at the first entry left more than an hour ago: this runs on
-- every panel rebuild, and a long history must not cost more than the last hour.
local function Recent(db, char, now)
	local from = now - Lockout.WINDOW
	local list = {}
	local function Add(e)
		if e.at <= now and e.leftAt > from then
			list[#list + 1] = e
		end
	end
	local open = db.open
	if open and open.startAt and open.char == char and not open.world then
		Add(FromRun(open, now, db))
	end
	local runs = db.runs
	for i = #runs, 1, -1 do
		local run = runs[i]
		if run.startAt then
			local e = FromRun(run, now, db)
			if e.leftAt <= from then
				break
			end
			if run.char == char then
				Add(e)
			end
		end
	end
	local instances = List(db, "instances")
	for i = #instances, 1, -1 do
		local e = FromInstance(instances[i])
		if e.leftAt <= from then
			break
		end
		if instances[i].char == char then
			Add(e)
		end
	end
	return Merge(list)
end

function Lockout.State(db, now, char)
	local slots = {}
	for _, entry in ipairs(Recent(db, char, now)) do
		slots[#slots + 1] = {
			at = entry.at, leftAt = entry.leftAt, inside = entry.inside, name = entry.name,
			freesAt = entry.leftAt + Lockout.WINDOW,
		}
	end
	-- The one to free next first.
	table.sort(slots, function(x, y) return x.freesAt < y.freesAt end)
	local used = #slots
	local capped = used >= Lockout.LIMIT
	return {
		used = used,
		capped = capped,
		nextAt = capped and slots[1].freesAt or nil,
		slots = slots,
	}
end

-- An entry into another dungeon. It counts when it is not the instance the
-- character was last in, or when a reset was seen for it since. A dungeon with
-- runs is never noted: its runs already count it (Tracker notes raids only).
function Lockout.Note(db, now, char, name)
	if not char or not name or Tracked(name) then
		return false
	end
	local last = List(db, "lastInstance")
	if last[char] == name then
		return false
	end
	last[char] = name
	local instances = List(db, "instances")
	instances[#instances + 1] = { at = now, char = char, name = name }
	ns.Changed(db)
	return true
end

-- The game said "<name> has been reset": the next entry is a new one.
function Lockout.Reset(db, name)
	local last = List(db, "lastInstance")
	for char, saved in pairs(last) do
		if saved == name then
			last[char] = nil
		end
	end
	ns.Changed(db)
end

-- The game refused an entry. Messages close together are one block.
function Lockout.Block(db, now, char)
	if not char then
		return false
	end
	local blocks = List(db, "blocks")
	for i = #blocks, 1, -1 do
		local block = blocks[i]
		if block.char == char then
			if now - block.at < Lockout.BLOCK_MERGE then
				return false
			end
			break
		end
	end
	blocks[#blocks + 1] = { at = now, char = char }
	ns.Changed(db)
	return true
end

function Lockout.Prune(db, now)
	local instances = List(db, "instances")
	local before = #instances
	local kept = {}
	for _, entry in ipairs(instances) do
		if now - (entry.left or entry.at) <= 2 * Lockout.WINDOW then
			kept[#kept + 1] = entry
		end
	end
	for i = #instances, 1, -1 do
		instances[i] = nil
	end
	for i, entry in ipairs(kept) do
		instances[i] = entry
	end
	if #kept ~= before then
		ns.Changed(db)
	end
end

-- The first index in `list` (sorted by `at`) whose `at` is above `t`.
local function After(list, t)
	local lo, hi = 1, #list + 1
	while lo < hi do
		local mid = math.floor((lo + hi) / 2)
		if list[mid].at > t then
			hi = mid
		else
			lo = mid + 1
		end
	end
	return lo
end

-- Blocks per character, each list oldest first (ties keep their saved order).
-- Kept per blocks table while its length holds (blocks are only ever added):
-- View.SessionInfo asks for it once per session. Shared: read only.
local blocksCache = setmetatable({}, { __mode = "k" })

local function SortBlocks(blocks)
	local byChar, index = {}, {}
	for i, block in ipairs(blocks) do
		index[block] = i
		local list = byChar[block.char]
		if not list then
			list = {}
			byChar[block.char] = list
		end
		list[#list + 1] = block
	end
	for _, list in pairs(byChar) do
		table.sort(list, function(a, b)
			if a.at ~= b.at then
				return a.at < b.at
			end
			return index[a] < index[b]
		end)
	end
	return byChar
end

local function BlocksByChar(blocks)
	local hit = blocksCache[blocks]
	if not hit or hit.n ~= #blocks then
		hit = { n = #blocks, byChar = SortBlocks(blocks) }
		blocksCache[blocks] = hit
	end
	return hit.byChar
end

-- The earliest block in `list` strictly between two times, or nil.
local function BlockBetween(list, from, to)
	local block = list and list[After(list, from)]
	if block and block.at < to then
		return block
	end
	return nil
end

-- Run starts per character, as { at, session } oldest first. Kept until the
-- next change (Stats.Memo), so it is read only.
local function SortStarts(db)
	local byChar = {}
	for _, run in ipairs(ns.Stats.DungeonRuns(db)) do
		if run.startAt then
			local list = byChar[run.char]
			if not list then
				list = {}
				byChar[run.char] = list
			end
			list[#list + 1] = { at = run.startAt, session = run.session }
		end
	end
	for _, list in pairs(byChar) do
		table.sort(list, function(a, b) return a.at < b.at end)
	end
	return byChar
end

local function StartsByChar(db)
	return ns.Stats.Memo(db, "startsByChar", SortStarts)
end

-- The rhythm of a session (or of every session when `sessionID` is nil):
-- a cycle is the gap between two run starts in the same session, and a run
-- waited when the game refused its character an entry between the previous
-- run's start and its own. `blocks` counts the distinct blocks that explain a
-- wait, plus blocks for the last run's character after its start: a block the
-- player is still waiting out has no next run yet. That trailing window ends at
-- `now`, an hour after the last start (the cap cannot hold past it), or that
-- character's first run in a later session, whichever comes first; the session's
-- endAt cannot bound it, because a block does not touch db.lastAt.
-- Cycles and waits never cross a session.
function Lockout.Pace(db, sessionID, now)
	local blocks = List(db, "blocks")
	local pace = { cycles = {}, waits = {}, blocks = 0, waited = 0 }
	local order, bySession = {}, {}
	for _, run in ipairs(ns.Stats.DungeonRuns(db, sessionID)) do
		if run.startAt then
			local id = run.session
			if not bySession[id] then
				bySession[id] = {}
				order[#order + 1] = id
			end
			local list = bySession[id]
			list[#list + 1] = run
		end
	end

	local total, count = 0, 0
	local counted = {}
	local blocksBy = BlocksByChar(blocks)
	local startsBy = order[1] and StartsByChar(db) or {}
	for _, id in ipairs(order) do
		local list = bySession[id]
		for i, run in ipairs(list) do
			local previous = list[i - 1]
			if previous then
				local cycle = run.startAt - previous.startAt
				pace.cycles[previous.id] = cycle
				total, count = total + cycle, count + 1
				local block = BlockBetween(blocksBy[run.char], previous.startAt, run.startAt)
				if block then
					pace.waits[run.id] = run.startAt - block.at
					pace.waited = pace.waited + pace.waits[run.id]
					counted[block] = true
				end
			end
		end
		local last = list[#list]
		local nextStart = math.huge
		local starts = startsBy[last.char] or {}
		for i = After(starts, last.startAt), #starts do
			if starts[i].session ~= id then
				nextStart = starts[i].at
				break
			end
		end
		local stop = math.min(now, last.startAt + Lockout.WINDOW, nextStart)
		local mine = blocksBy[last.char] or {}
		for i = After(mine, last.startAt), #mine do
			local block = mine[i]
			if block.at > stop then
				break
			end
			counted[block] = true
		end
	end
	for _ in pairs(counted) do
		pace.blocks = pace.blocks + 1
	end

	pace.capped = pace.blocks > 0
	pace.avgCycle = count > 0 and total / count or nil
	local stats = ns.Stats.Compute(db, now, sessionID, { noLoot = true })
	pace.runs = stats.runs
	pace.perHour = stats.elapsed > 0 and stats.runs / (stats.elapsed / 3600) or nil
	return pace
end
