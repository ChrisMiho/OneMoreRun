local _, ns = ...

-- When a run "lands" and how good it was. No game calls: Check takes the saved
-- table and the route, so it is unit-tested (spec/Landing_spec.lua).
--
-- A run lands once every boss on its dungeon's route is killed and has been looted
-- (a loot window showed that boss as a source; run.bossLoot), in any order. A boss
-- corpse with nothing on it opens no window, so walking out with every route boss
-- dead lands it too. A dungeon with no route never lands. Landing never waits for
-- the run to close: logging to an alt or a new session would be the wrong moment,
-- and a run never lands while another character is logged in (walking out to swap
-- to the resetting alt sets inside = false too).
--
-- The loot window shows the boss before its items and coin arrive (separate events),
-- so a run landing on loot waits SETTLE seconds after the last boss looted, to be
-- judged with that boss's drop in it. Walking out needs no wait.
--
-- The landed run is judged into a tier (Landing.Tier) and the panel's graph plays
-- that tier's moment. The tier is kept on the run (run.landed), so a reload does not
-- replay it and later loot plays only a higher tier.

local Run, Stats = ns.Run, ns.Stats

local Landing = {}
ns.Landing = Landing

Landing.QUIET, Landing.GOOD, Landing.GREAT, Landing.RICHEST = 0, 1, 2, 3
Landing.SETTLE = 2 -- seconds after the last boss loot before a run lands on it

-- Whether `run` has landed on `route` ({ [bossID] = true }) at `now`. bossLoot holds
-- when each boss was looted; `true` (saved before times were kept) is long ago.
function Landing.Ready(run, route, now)
	if not run or type(route) ~= "table" or next(route) == nil then
		return false
	end
	local looted, out, latest = run.bossLoot or {}, run.inside == false, nil
	for id, on in pairs(route) do
		if on then
			if not Run.Killed(run, id) then
				return false
			end
			local at = looted[id]
			if not at and not out then
				return false
			end
			if type(at) == "number" then
				latest = latest and math.max(latest, at) or at
			end
		end
	end
	if out or not latest then
		return true
	end
	return type(now) == "number" and now - latest >= Landing.SETTLE
end

-- 3 richer than every other run of the dungeon, 2 richer than the session's other
-- runs, 1 at or over the average, else 0. A nil bar is never met.
function Landing.Tier(value, avg, sessionBest, richest)
	if richest and value > richest then
		return Landing.RICHEST
	elseif sessionBest and value > sessionBest then
		return Landing.GREAT
	elseif avg and value >= avg then
		return Landing.GOOD
	end
	return Landing.QUIET
end

-- Mean and max Run.Market of `runs` leaving `skip` out; nil, nil with none.
local function Measure(runs, skip)
	local sum, n, max = 0, 0, nil
	for _, run in ipairs(runs) do
		if run ~= skip then
			local value = Run.Market(run)
			sum, n = sum + value, n + 1
			max = max and math.max(max, value) or value
		end
	end
	if n == 0 then
		return nil, nil
	end
	return sum / n, max
end

-- The open run's moment, once per tier: { tier, value, avg, was } (`was` the richest
-- run beaten, tier 3 only), or nil. The average is the session's other runs' (the
-- panel graph's dashed line); a session's first run, which has none, is judged
-- against the dungeon's other runs. `char` is the logged-in character (run.char's
-- kind): a run started by another never lands here.
function Landing.Check(db, now, route, char)
	local run = db.open
	if not run or (run.char ~= nil and run.char ~= char) or not Landing.Ready(run, route, now) then
		return nil
	end
	local dungeon = Run.Dungeon(run)
	local same = {}
	for _, other in ipairs(db.runs or {}) do
		if Run.Dungeon(other) == dungeon then
			same[#same + 1] = other
		end
	end
	local avg, sessionBest = Measure(run.session and Stats.Runs(db, run.session) or {}, run)
	local dungeonAvg, richest = Measure(same, run)
	avg = avg or dungeonAvg
	local value = Run.Market(run)
	local tier = Landing.Tier(value, avg, sessionBest, richest)
	if run.landed ~= nil and tier <= run.landed then
		return nil
	end
	run.landed = tier
	ns.Changed(db)
	return { tier = tier, value = value, avg = avg, was = tier == Landing.RICHEST and richest or nil }
end
