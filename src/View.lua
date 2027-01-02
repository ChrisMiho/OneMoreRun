local _, ns = ...

-- What the glance panel and each tab of the window show, worked out ahead of
-- drawing, so src/UI.lua and src/Window.lua only place text and textures. No game
-- calls (spec/View_spec.lua).
--
-- Conventions for every table returned here:
--   * Text fields are ready to show: plain ASCII with no colour codes, except
--     money (ns.Gold with colour): its g / s / c letters are coloured, the same
--     in every theme, and the drawing code could not colour them inside a string.
--     The digits take the font string's colour, so a theme colour still applies.
--   * Anything whose colour depends on meaning comes as a flag beside the text,
--     for the drawing code to colour from the Theme: `up` (rate rose), `flat`
--     (it rounds to no change: no arrow, plain text colour), `ahead` (split
--     faster than the best), `est` (auction prices raised the figure),
--     `best` / `open` (badges), `q` (item quality), `colourKey` (a Theme.bar key, or
--     on the panel's bar "q0" .. "q5" for an item quality colour).
--   * Where drawing needs the number (bar widths, heights), it sits beside the
--     text as `value` (copper), `share` (0..1 of the total) or `height` (0..1).
--   * "-" stands for a figure there is nothing to work out from.
--   * A tab with no runs to show has `empty = true`; View.EMPTY is its text.
--
-- The tabs: Overview answers "where did the gold come from" (header, one row per
-- source, top items); Runs holds the per-run table plus the kill-times timeline
-- and the gold-per-run chart; Graph (View.Graph) formats the gold-per-run graph
-- for the Overview tab and the panel; Loot and Records are as named.
--
-- An open world zone entry (run.world, src/Farm.lua) is never a "run" in a count: where
-- runs are counted, the zones farmed are said beside them (Counted).

local Run, Stats, Data, Lockout, Farm = ns.Run, ns.Stats, ns.Data, ns.Lockout, ns.Farm

local View = {}
ns.View = View

-- The panel's size setting, as a safe multiplier: 0.8 to 2, in steps of 0.05.
-- Old saves have none (nil), and that means full size.
function View.Scale(value)
	if type(value) ~= "number" or value ~= value then
		return 1
	end
	value = math.floor(value * 20 + 0.5) / 20
	return math.max(0.8, math.min(2, value))
end

-- The glance panel's width, dragged from its corner grip (db.hud.width): whole
-- pixels from its designed width up to MAX_WIDTH. Nil (never dragged) or a broken
-- value is the designed width.
View.PANEL_WIDTH, View.PANEL_MAX_WIDTH = 268, 460

function View.PanelWidth(value)
	if type(value) ~= "number" or value ~= value then
		return View.PANEL_WIDTH
	end
	return math.max(View.PANEL_WIDTH, math.min(View.PANEL_MAX_WIDTH, math.floor(value + 0.5)))
end

View.EMPTY = "No runs yet: walk into a dungeon to start"
View.FOOTER = "Values: best of vendor / auction"
View.PRICES = "Prices from Auctionator"

-- WoW has `date`; the tests run under plain Lua, which has os.date.
local Date = date or os.date

local COLOUR = { colour = true }

-- Boss names short enough for the panel's split line.
local SHORT = {
	[12236] = "Vyletongue", [12237] = "Meshlok", [12225] = "Celebras",
	[13601] = "Gizlock", [12201] = "Theradras",
}

local EACH = { boss = "per kill", mob = "per corpse", pick = "per pocket", box = "per box", coin = "per pickup" }
local QUALITY = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact", "Heirloom" }

local function Money(copper)
	return ns.Gold(copper, COLOUR)
end

-- A share as an unsigned whole percent, "42%".
local function Percent(share)
	return math.floor(share * 100 + 0.5) .. "%"
end

local function PerHour(rate)
	return (rate and Money(rate) or "-") .. " / hr"
end

local function Rate(copper, seconds)
	return seconds > 0 and copper / seconds * 3600 or nil
end

local function Short(id, name, db)
	return SHORT[id] or Data.BossName(id, db and Run.Focus(db), db, name)
end

-- nil for all runs, else the session id.
local function Scope(sessionID)
	if sessionID == "all" then
		return nil
	end
	return sessionID
end

-- Whether there is nothing to show: no dungeon run and no zone entry, open or closed.
local function Nothing(db)
	return #db.runs == 0 and not db.open and #(db.worldRuns or {}) == 0 and not (db.farm and db.farm.run)
end

-- Whether zone entry `run` is being farmed now, not waiting for the player to come back.
local function Farming(db, run)
	return db.farm ~= nil and run == db.farm.run and run.inside == true
end

-- "3 runs", "3 runs, 1 zone", or "2 zones" where there was only farming.
local function CountedText(runs, zones)
	if zones == 0 then
		return ns.Count(runs, "run")
	end
	return (runs > 0 and (ns.Count(runs, "run") .. ", ") or "") .. ns.Count(zones, "zone")
end

-- CountedText for stats `s` of a session (nil for all time). Each zone once, however
-- many evenings it was farmed on (s.zones counts its entries).
local function Counted(db, s, sessionID)
	local zones, seen = 0, {}
	if s.zones > 0 then
		for _, run in ipairs(Stats.List(db, sessionID)) do
			if run.world and not seen[run.dungeon] then
				seen[run.dungeon] = true
				zones = zones + 1
			end
		end
	end
	return CountedText(s.runs, zones)
end

-- The route bosses of dungeon `key` (the focus dungeon when nil), in the order a
-- clear meets them.
local function Route(db, key)
	key = key or Run.Focus(db)
	local route, list = Data.Route(db, key), {}
	for _, id in ipairs(Data.Get(key, db).order) do
		if route[id] then
			list[#list + 1] = id
		end
	end
	return list
end

-- The session's rate (stats `s`) against all time (`all`): { pct = "+6%", up },
-- or { pct = "0%", flat = true } when it rounds to no change. Direction comes
-- from the rounded figure, so "-0.4%" never shows as a fall. nil without both
-- rates, or when all time is only this session (nothing else to compare with).
local function Delta(s, all)
	local rate, base = s.marketPerHour, all.marketPerHour
	if not rate or not base or base <= 0 or s.runs + s.zones >= all.runs + all.zones then
		return nil
	end
	local ratio = rate / base - 1
	if math.floor(math.abs(ratio) * 100 + 0.5) == 0 then
		return { pct = "0%", flat = true }
	end
	return { pct = ns.Pct(ratio), up = ratio > 0 }
end

-- The fastest clear among `runs` but `exclude`, of dungeon `key` only when given.
local function FastestClear(runs, exclude, key)
	local best
	for _, run in ipairs(runs) do
		local here = not key or Run.In(run, key)
		if here and run ~= exclude and run.clearAt and (not best or run.clearAt < best.clearAt) then
			best = run
		end
	end
	return best
end

-- The session the window opens on and the panel counts: the one being played,
-- else the latest, else "all".
local function FindDefault(db)
	local latest
	for _, run in ipairs(Stats.List(db)) do
		if db.session and run.session == db.session.id then
			return run.session
		end
		if not latest or run.session > latest then
			latest = run.session
		end
	end
	return latest or "all"
end

-- Kept until the next change (Stats.Memo): the panel asks for it several times a rebuild.
function View.DefaultSession(db)
	return Stats.Memo(db, "defaultSession", FindDefault)
end

-- One pass over every session (Stats.Sessions, the costly part) for what the
-- window keeps between refreshes: list, the dropdown ({ { id, label } }, newest
-- session first, then all time).
-- Each label names where the session was: the dungeon or zone, "2 dungeons" or
-- "2 zones" for a session that mixed them, "Maraudon + 2 zones" for both kinds.
function View.SessionInfo(db, now)
	-- [session id] = { dungeons, zones (counts), dungeon, zone (first keys), [key] = true }
	local places = {}
	for _, run in ipairs(Stats.List(db)) do
		if run.session ~= nil then
			local p = places[run.session]
			if not p then
				p = { dungeons = 0, zones = 0, seen = {} }
				places[run.session] = p
			end
			local key = Run.Dungeon(run)
			if not p.seen[key] then
				p.seen[key] = true
				if run.world then
					p.zones, p.zone = p.zones + 1, p.zone or key
				else
					p.dungeons, p.dungeon = p.dungeons + 1, p.dungeon or key
				end
			end
		end
	end
	local function Place(count, key, noun)
		return count == 1 and Data.Name(key, db) or ns.Count(count, noun)
	end
	local list = {}
	for _, session in ipairs(Stats.Sessions(db, now, { noLoot = true })) do
		local p = places[session.id]
		local parts = {}
		if p and p.dungeons > 0 then
			parts[1] = Place(p.dungeons, p.dungeon, "dungeon") .. (p.zones > 0 and (" + " .. ns.Count(p.zones, "zone")) or "")
		elseif p then
			parts[1] = Place(p.zones, p.zone, "zone")
		end
		if session.stats.runs > 0 then
			parts[#parts + 1] = ns.Count(session.stats.runs, "run")
		end
		local rate = ""
		if session.stats.runs >= 2 then
			local pace = Lockout.Pace(db, session.id, now)
			rate = (pace.perHour and (", " .. string.format("%.1f", pace.perHour) .. "/hr") or "")
				.. (pace.capped and ", capped" or "")
		end
		list[#list + 1] = {
			id = session.id,
			label = Date("%b %d %H:%M", session.startAt) .. ", " .. table.concat(parts, ", ") .. rate
				 .. (session.live and " (now)" or ""),
		}
	end
	list[#list + 1] = { id = "all", label = "All time" }
	return { list = list }
end

-- The window's header line: session length and what it held (Counted).
function View.Header(db, now, sessionID)
	local s = Stats.Compute(db, now, Scope(sessionID), { noLoot = true })
	return {
		length = ns.Duration(s.elapsed), runs = Counted(db, s, Scope(sessionID)),
		empty = s.runs + s.zones == 0 or nil,
	}
end

-- The panel's split: the last kill against the best before this run, or,
-- before any kill, the first route boss's best time.
local function PanelSplit(db, run)
	local last = run.kills[#run.kills]
	if last then
		local split = { name = Short(last.id, last.name, db), at = ns.Duration(last.at) }
		local best = Stats.BestAt(db, last.id, run.id)
		if best and last.at < best then
			split.delta, split.ahead = ns.Signed(last.at - best), true
		end
		return split
	end
	local id = Route(db, Run.Dungeon(run))[1]
	if id then
		return { name = Short(id, nil, db), at = ns.Duration(Stats.BestAt(db, id, run.id)), best = true }
	end
	return nil
end

-- A bar's segments (src/Flavor.lua) with their figures as text, each share out of
-- `total`, the copper they add up to.
local function Bar(bar, total)
	for _, seg in ipairs(bar) do
		local share = total > 0 and seg.value / total or 0
		seg.gold, seg.share, seg.pct = Money(seg.value), share, Percent(share)
	end
	return bar
end

-- A whole-coin value as an end of the heat scale is labelled: "1s", "10g".
local function ScaleEnd(copper)
	return copper >= 10000 and copper / 10000 .. "g" or copper / 100 .. "s"
end

-- The heat view (Flavor.Heat) for the panel: { cells = heats 0 .. 1, at = where the
-- average sits (0 .. 1) and average its text, both nil with no items, count = "41 items",
-- low / high = the scale's ends }.
local function Heat(run)
	local heat, scale = ns.Flavor.Heat(run), ns.Flavor.HEAT
	return {
		cells = heat.cells, at = heat.at, average = heat.average and Money(heat.average),
		count = heat.count .. (heat.count == 1 and " item" or " items"),
		low = ScaleEnd(scale.min), high = ScaleEnd(scale.max),
	}
end

local DOT = " \194\183 " -- a middle dot between spaces (UTF-8), as the ribbons use

-- How long until a slot frees, as the tooltip says it: "1h 00m" from an hour,
-- "19 min" (rounded up) from ten minutes, "6:12" under that, "now" at nothing.
function View.Wait(seconds)
	if seconds <= 0 then
		return "now"
	end
	local s = math.ceil(seconds)
	if s < 600 then
		return string.format("%d:%02d", math.floor(s / 60), s % 60)
	end
	local m = math.ceil(s / 60)
	if m >= 60 then
		return string.format("%dh %02dm", math.floor(m / 60), m % 60)
	end
	return m .. " min"
end

-- The instance cap for the panel: used / capped / nextAt, five pips (the oldest
-- used slot drains, so it carries how full it still is) and the tooltip text. The
-- tooltip leads with how long until a slot frees, not the clock: the player asked
-- to see that at a glance (design doc 2026-12-29). A slot frees an hour after its
-- instance was left (src/Lockout.lua), so each row shows in-out ("22:41-22:52", or
-- "-now" while inside). Rows go next-to-free first (`next`), each with its wait and
-- its clock apart.
local function PanelLockout(db, now, char)
	local state = Lockout.State(db, now, char)
	local pips = {}
	for i = 1, Lockout.LIMIT do
		if i > state.used then
			pips[i] = { state = "free", fill = 0 }
		elseif i == 1 then
			pips[i] = { state = "drain", fill = (state.slots[1].freesAt - now) / Lockout.WINDOW }
		else
			pips[i] = { state = "used", fill = 1 }
		end
	end
	local lines = {}
	for i, slot in ipairs(state.slots) do
		local wait = View.Wait(slot.freesAt - now)
		lines[i] = {
			left = slot.name .. "  " .. Date("%H:%M", slot.at) .. "-"
				.. (slot.inside and "now" or Date("%H:%M", slot.leftAt)),
			wait = (i == 1 and "frees in " or "in ") .. wait,
			clock = Date("%H:%M", slot.freesAt),
			next = i == 1 or nil,
		}
	end
	local summary, tone, foot
	local free = Lockout.LIMIT - state.used
	if state.capped then
		summary = "Full" .. DOT .. "next run in " .. View.Wait(state.nextAt - now)
			.. " (at " .. Date("%H:%M", state.nextAt) .. ")"
		tone = "full"
	else
		if state.used == 0 then
			summary = "All " .. Lockout.LIMIT .. " free"
		else
			summary = free .. " free now" .. DOT .. "another frees in " .. View.Wait(state.slots[1].freesAt - now)
		end
		tone = "free"
		if db.open then
			foot = "This run " .. ns.Duration(now - db.open.startAt) .. " of " .. ns.Duration(Lockout.RHYTHM)
		end
	end
	return {
		char = char, used = state.used, capped = state.capped, nextAt = state.nextAt, pips = pips,
		tip = {
			title = "Instances this hour: " .. state.used .. " of " .. Lockout.LIMIT,
			summary = summary, tone = tone, lines = lines, foot = foot,
		},
	}
end

-- The session the panel is about: the one being played, or, with none, the latest. A
-- farm that has picked nothing up yet is a session of its own, not the one before it.
local function PanelSession(db)
	return db.farm and db.session and db.session.id or View.DefaultSession(db)
end

-- The character the panel speaks for: the open run's, else `char` (the one
-- logged in), else the latest run's.
local function PanelChar(db, char)
	if db.open then
		return db.open.char
	end
	if char then
		return char
	end
	local last = db.runs[#db.runs]
	return last and last.char
end

-- The instance cap alone, for the tooltip to rebuild each second while hovered.
function View.Lockout(db, now, char)
	char = PanelChar(db, char)
	return char and PanelLockout(db, now, char) or nil
end

-- The session kickoff for the open run's session, or nil with no run open:
-- { title = "SESSION 14 · MARAUDON" (the session's place among all sessions by when
-- they started, and the open run's dungeon), last = the previous session's rate (as
-- the panel shows it) and run count, or "first session" with none before it, ghost =
-- that session's panel graph (Graph.Points, panel), or nil }. "Previous" is by start
-- time, in any dungeon.
function View.Kickoff(db, now)
	local run = db.open
	if not run then
		return nil
	end
	local starts, ids = {}, {}
	for _, r in ipairs(Stats.List(db)) do
		local id = r.session
		if not starts[id] then
			ids[#ids + 1] = id
		end
		starts[id] = math.min(starts[id] or r.startAt, r.startAt)
	end
	table.sort(ids, function(a, b)
		if starts[a] ~= starts[b] then
			return starts[a] < starts[b]
		end
		return a < b
	end)
	local n = 0
	for i, id in ipairs(ids) do
		if id == run.session then
			n = i
		end
	end
	local k = { title = "SESSION " .. n .. DOT .. string.upper(Data.Name(Run.Dungeon(run), db)), last = "first session" }
	local prev = ids[n - 1]
	if prev then
		local s = Stats.Compute(db, now, prev, { noLoot = true })
		k.last = (s.marketPerHour and Money(s.marketPerHour) or "-") .. "/hr" .. DOT .. Counted(db, s, prev)
		local ghost = ns.Graph.Points(db, now, { session = prev, panel = true })
		k.ghost = #ghost.points > 0 and ghost or nil
	end
	return k
end

local Time = time or os.time

-- Money for the idle ledger: as the panel shows it, but 10,000g and over as
-- "24.5k" (100,000g and over "245k") so the line fits.
local function Ledger(copper)
	local gold = copper / 10000
	if gold >= 100000 then
		return string.format("%dk", math.floor(gold / 1000 + 0.5))
	elseif gold >= 10000 then
		return string.format("%.1fk", math.floor(gold / 100 + 0.5) / 10)
	end
	return Money(copper)
end

local function LedgerOrDash(copper)
	return copper > 0 and Ledger(copper) or "-"
end

-- Whether a session is being played: the same test as Stats' live session.
local function Live(db, now)
	return db.session ~= nil and db.lastAt ~= nil and now - db.lastAt <= Run.SESSION_GAP
end

-- The idle ledger, the panel between sessions: gold today, this week and all
-- time over every run, character and dungeon, each run by the day it started in
-- (local; weeks from Monday). { today, week, all (text), todayValue, weekValue,
-- allValue (copper), chars = { { name, today, week, all, runs } }, latest played
-- first; "-" for nothing }.
function View.Idle(db, now)
	local d = Date("*t", now)
	local dayStart = Time({ year = d.year, month = d.month, day = d.day, hour = 0 })
	local weekStart = ns.Graph.Monday(now)
	local total = { today = 0, week = 0, all = 0 }
	local byChar, order = {}, {}
	for _, run in ipairs(Stats.List(db)) do
		local gold = Run.Market(run)
		local name = run.char or "?"
		local c = byChar[name]
		if not c then
			c = { name = name, today = 0, week = 0, all = 0, runs = 0, zones = 0, seen = {}, lastAt = 0 }
			byChar[name] = c
			order[#order + 1] = c
		end
		if not run.world then
			c.runs = c.runs + 1
		elseif not c.seen[run.dungeon] then
			c.seen[run.dungeon] = true
			c.zones = c.zones + 1
		end
		c.lastAt = math.max(c.lastAt, run.startAt)
		for _, t in ipairs({ total, c }) do
			t.all = t.all + gold
			if run.startAt >= weekStart then
				t.week = t.week + gold
			end
			if run.startAt >= dayStart then
				t.today = t.today + gold
			end
		end
	end
	table.sort(order, function(a, b)
		if a.lastAt ~= b.lastAt then
			return a.lastAt > b.lastAt
		end
		return a.name < b.name
	end)
	local chars = {}
	for i, c in ipairs(order) do
		chars[i] = {
			name = c.name, today = LedgerOrDash(c.today), week = LedgerOrDash(c.week), all = LedgerOrDash(c.all),
			runs = CountedText(c.runs, c.zones),
		}
	end
	return {
		today = Ledger(total.today), week = Ledger(total.week), all = Ledger(total.all),
		todayValue = total.today, weekValue = total.week, allValue = total.all, chars = chars,
	}
end

-- What the panel says in place of a fall against all time: the session's runs
-- and its richest run, "3 runs · best 9g 40s". The panel cheers and never
-- scolds: a slower session or split is left unsaid (the window still says it). A
-- session of farming alone has its zones and its best zone: "2 zones · best 9g 40s".
local function Cheer(db, s, sessionID)
	local best = 0
	for _, run in ipairs(s.runs > 0 and Stats.DungeonRuns(db, sessionID) or Stats.List(db, sessionID)) do
		best = math.max(best, Run.Market(run))
	end
	local what = s.runs > 0 and ns.Count(s.runs, "run") or Counted(db, s, sessionID)
	return what .. DOT .. "best " .. Money(best)
end

-- A zone's name as the panel's title; "OPEN WORLD" where the game gave none.
local function ZoneTitle(db, key)
	local learned = type(db.learned) == "table" and db.learned[key or Farm.UNKNOWN]
	return string.upper(learned and learned.name or Data.Name(Farm.WORLD, db))
end

-- The glance panel. { empty = true } with no runs; with no session live,
-- { idle = View.Idle, lockout, countdown } and nothing of the last session; outside a run only perHour
-- (and perHourValue, copper, for counting it up), delta and lockout. split.best
-- marks a best time shown before any kill. runValue is runGold in copper.
-- lockout is the instance cap (PanelLockout); rhythm is how far the open run is
-- through one 12-minute slot (not clamped); countdown is true while capped with
-- no run in progress, when the panel shows the wait in place of the timer.
-- `char` (optional) is the logged-in character, whose cap is shown when no run
-- is open; an open run's character always wins.
-- bar is the run's gold as the chosen view (flavor, barTitle) splits it: segments, each
-- with its gold and pct as text and its share; barVendor and barEst are its vendor-only
-- total and whether auction prices raised it. The by-place view splits the session the panel
-- is about instead of the run. The heat view is no split: bar is {} and heat has it.
-- While the open run is its session's only run: ghost (View.Kickoff's, the strip's
-- faint "last session" line, until the session's own graph has two points), and
-- until that run lands also kickoff (View.Kickoff), shown in place of the rate, with
-- no delta then. A session behind all time has cheer (Cheer) and no delta; a
-- split slower than the best has no delta.
-- While an open world farm is on and the player is `outdoors` (default false) the run
-- shown is the entry of the zone they are in (Farm.Focus): `world` is set, the title is
-- the zone's name, and there is no split, rhythm or kickoff. Before the first pickup in a
-- zone an open dungeon run is shown, as ever; with none, only the zone's name and the time
-- since the arrival (timer, and zoneAt for it to tick from), over the session's rate as it
-- stands: rateText, with no perHourValue to count up and no comparison. Both zone views set
-- hidePips (the name needs the room the cap's pips take) and never countdown.
function View.Panel(db, now, char, outdoors)
	if Nothing(db) and not db.farm then
		return { empty = true }
	end
	if not Live(db, now) then
		local p = { idle = View.Idle(db, now) }
		char = PanelChar(db, char)
		if char then
			p.lockout = PanelLockout(db, now, char)
		end
		p.countdown = p.lockout and p.lockout.capped or nil
		return p
	end
	local lean = { noLoot = true }
	local default = PanelSession(db)
	local s = Stats.Compute(db, now, default, lean)
	local all = Stats.Compute(db, now, nil, lean)
	local p = {
		perHour = PerHour(s.marketPerHour), perHourValue = s.marketPerHour,
		delta = Delta(s, all),
	}
	if p.delta and not p.delta.up and not p.delta.flat then
		p.delta, p.cheer = nil, Cheer(db, s, default)
	end
	char = PanelChar(db, char)
	if char then
		p.lockout = PanelLockout(db, now, char)
	end
	local run = Farm.Focus(db, outdoors)
	if not run and outdoors and db.farm then
		local farm = db.farm
		p.title, p.zoneAt, p.hidePips = ZoneTitle(db, farm.zone), farm.zoneAt, true
		p.timer = farm.zoneAt and ns.Duration(now - farm.zoneAt) or nil
		p.rateText = Money(s.marketPerHour)
		p.perHourValue, p.delta, p.cheer = nil, nil, nil
		return p
	end
	local waiting = not run or (not run.world and (not run.inside or run.clearAt ~= nil))
	p.countdown = p.lockout and p.lockout.capped and waiting or nil
	if not run then
		return p
	end
	local number = 0
	local sessionRuns = Stats.DungeonRuns(db, run.session)
	for i, mine in ipairs(sessionRuns) do
		if mine == run then
			number = i
		end
	end
	p.runID, p.world = run.id, run.world
	if run.world then
		p.title, p.hidePips = ZoneTitle(db, run.dungeon), true
	else
		p.title, p.rhythm = "RUN " .. number, (now - run.startAt) / Lockout.RHYTHM
	end
	p.timer, p.cleared = ns.Duration(Run.Time(run, now)), run.clearAt ~= nil
	p.runGold, p.runValue, p.est = Money(Run.Market(run)), Run.Market(run), Run.Market(run) > Run.Gold(run)
	p.vendorOnly = Money(Run.Gold(run))
	p.split = not run.world and PanelSplit(db, run) or nil
	-- Walked back in alive: the run it may be joined to (the "Same run?" link).
	p.maybe = run.maybe
	p.flavor = ns.Flavor.Valid(type(db.hud) == "table" and db.hud.flavor or nil)
	p.barTitle = ns.Flavor.TITLES[p.flavor]
	if run.world then
		p.barTitle = p.barTitle:gsub("([Tt])his run", "%1his zone")
	end
	p.barVendor, p.barEst = p.vendorOnly, p.est
	if p.flavor == "zones" then
		-- The session's gold, not the run's, and so are its tooltip's totals.
		p.bar = Bar(ns.Flavor.Zones(db, default), s.market)
		p.barVendor, p.barEst = Money(s.gold), s.market > s.gold
	else
		p.bar = Bar(ns.Flavor.Bar(run, p.flavor), Run.Market(run))
	end
	p.heat = p.flavor == "heat" and Heat(run) or nil
	if #sessionRuns == 1 and not run.world then
		local k = View.Kickoff(db, now)
		p.ghost = k.ghost
		if run.landed == nil then
			p.kickoff, p.delta, p.cheer = k, nil, nil
		end
	end
	return p
end

-- This run against the fastest clear before it, split at each route boss. Each
-- row also has thisValue / bestValue, the kill times in seconds, for the timeline.
local function VsBest(db, run)
	local key = Run.Dungeon(run)
	local best = FastestClear(Stats.List(db), run, key)
	local rows = {}
	for _, id in ipairs(Route(db, key)) do
		local mine, theirs = Run.Killed(run, id), best and Run.Killed(best, id)
		local row = {
			name = SHORT[id] or Data.BossName(id, key, db),
			this = ns.Duration(mine and mine.at), best = ns.Duration(theirs and theirs.at),
			thisValue = mine and mine.at, bestValue = theirs and theirs.at,
		}
		if mine and theirs then
			row.delta, row.ahead = ns.Signed(mine.at - theirs.at), mine.at < theirs.at
		end
		rows[#rows + 1] = row
	end
	return { thisLabel = "This run", bestLabel = "Fastest clear", rows = rows }
end

local function ByValue(a, b)
	if a.value ~= b.value then
		return a.value > b.value
	end
	return a.name < b.name
end

-- A trash mob's name: the dungeon tables, then any name saved in db.npcNames,
-- then a boss of another dungeon, else its id. Only Maraudon's trash is listed in
-- Data, and the client hides names in the instance, so the id is the last resort.
local function MobName(npc, db)
	local stored = db and type(db.npcNames) == "table" and db.npcNames[npc]
	return Data.mobs[npc] or (type(stored) == "string" and stored) or Data.bosses[npc]
		or ("Mob #" .. tostring(npc))
end

-- What a source row opens to: bosses, mobs or one profession's materials.
local function Expand(s, key, order, db)
	local list = {}
	if key == "boss" then
		local seen = {}
		local function Add(id)
			local b = s.bosses[id]
			if b and not seen[id] then
				seen[id] = true
				list[#list + 1] = {
					name = b.name or Short(id), kills = tostring(b.kills), bestFight = ns.Duration(b.bestFight),
					avgFight = b.fights > 0 and ns.Duration(b.sumFight / b.fights) or "-",
				}
			end
		end
		for _, id in ipairs(order) do
			Add(id)
		end
		for id in pairs(s.bosses) do
			Add(id)
		end
	elseif key == "mob" then
		for npc, count in pairs(s.trash) do
			list[#list + 1] = {
				name = MobName(npc, db), count = tostring(count), value = count,
			}
		end
		table.sort(list, ByValue)
	elseif Data.Gathering(key) then
		for id in pairs(s.lootByKind[key] or {}) do
			local e = s.loot[id]
			list[#list + 1] = {
				name = e.name, q = e.q, n = tostring(e.n), gold = e.countOnly and "-" or Money(e.wt), value = e.wt,
			}
		end
		table.sort(list, ByValue)
	else
		return nil
	end
	return list
end

-- Stats.Rows, without Bosses for open world alone (`outdoors`): no zone has any.
local function SourcesOf(buckets, total, known, outdoors)
	local rows = Stats.Rows(buckets, total, known)
	for i = #rows, 1, -1 do
		if outdoors and rows[i].key == "boss" and rows[i].count == 0 and rows[i].market == 0 then
			table.remove(rows, i)
		end
	end
	return rows
end

-- What one counted thing of a source is: "per herb", "per corpse".
local function EachLabel(key)
	local gathering = Data.Gathering(key)
	return gathering and ("per " .. gathering.unit) or EACH[key]
end

-- One row per source, then the total, for the Overview. Rows =
-- { key, label, colourKey, share, pct, gold, vendor, perRun, perHour, count, each,
-- eachLabel, expand }. `known` is the professions the character has used
-- (db.profs[char]); others show only when they hold something.
local function SourceRows(s, known, order, db)
	local rows = {}
	for _, row in ipairs(SourcesOf(s.buckets, s.market, known, s.runs == 0)) do
		local fromRuns = row.market - s.world.buckets[row.key].market -- a zone entry is no run
		rows[#rows + 1] = {
			key = row.key, label = row.label, colourKey = row.key,
			share = row.share, pct = Percent(row.share),
			gold = Money(row.market), vendor = Money(row.vendor),
			perRun = Money(s.runs > 0 and fromRuns / s.runs or nil), perHour = Money(Rate(row.market, s.elapsed)),
			count = tostring(row.count), each = Money(row.each),
			eachLabel = EachLabel(row.key),
			expand = Expand(s, row.key, order, db),
		}
	end
	local total = {
		label = "Total", share = 1, pct = "100%", gold = Money(s.market), vendor = Money(s.gold),
		perRun = Money(s.avgMarket), perHour = Money(s.marketPerHour),
	}
	return rows, total
end

-- The most valuable priced items (count-only entries have no price), at most `n`.
local function TopItems(s, n)
	local list = {}
	for id, e in pairs(s.loot) do
		if not e.countOnly then
			list[#list + 1] = {
				id = id, name = e.name, q = e.q or 1, n = tostring(e.n), gold = Money(e.wt), value = e.wt,
			}
		end
	end
	table.sort(list, ByValue)
	for i = #list, n + 1, -1 do
		list[i] = nil
	end
	return list
end

-- Overview, "where the gold came from": header = { perHour, delta, gold, est, runs,
-- length }, sources and total (SourceRows), topItems (at most 3: id, name, q, n,
-- gold, value), and pace = { perHour, avgCycle, capped, waited } (text; capped
-- and waited nil when there were none), present only with 2 or more runs (see
-- Lockout.Pace). `known` is the character's professions (see SourceRows). All
-- time has nothing to compare with, so no delta.
function View.Overview(db, now, sessionID, known)
	local s = Stats.Compute(db, now, Scope(sessionID))
	if s.runs + s.zones == 0 then
		return { empty = true }
	end
	-- Against all time only the rate is read, so its loot is left out.
	local all = sessionID ~= "all" and Stats.Compute(db, now, nil, { noLoot = true })
	local v = {
		header = {
			perHour = PerHour(s.marketPerHour), delta = all and Delta(s, all) or nil,
			gold = Money(s.market), est = s.market > s.gold,
			runs = Counted(db, s, Scope(sessionID)), length = ns.Duration(s.elapsed),
		},
		topItems = TopItems(s, 3),
	}
	-- The boss list keeps its dungeon's order while the screens are about open world.
	local focus = Run.Focus(db)
	focus = focus == Farm.WORLD and Run.LastDungeon(db) or focus
	v.sources, v.total = SourceRows(s, known, Data.Get(focus, db).order, db)
	if s.runs >= 2 then
		local pace = Lockout.Pace(db, Scope(sessionID), now)
		v.pace = {
			perHour = pace.perHour and string.format("%.1f", pace.perHour) or "-",
			avgCycle = ns.Duration(pace.avgCycle and math.floor(pace.avgCycle)),
			capped = pace.capped and (pace.blocks .. "x") or nil,
			waited = pace.waited > 0 and ns.Duration(pace.waited) or nil,
		}
	end
	return v
end

local GRAPH_TITLE = {
	run = "GOLD PER RUN", hour = "GOLD PER RUN, HOURLY", session = "GOLD PER RUN, BY SESSION",
	day = "GOLD PER RUN, DAILY", week = "GOLD PER RUN, WEEKLY", month = "GOLD PER RUN, MONTHLY",
}

-- The point's name, also the group tooltip's title.
local function GraphLabel(unit, point)
	if unit == "run" then
		return "#" .. point.index
	elseif unit == "hour" then
		return (Date("%I%p", point.at):lower():gsub("^0", ""))
	elseif unit == "week" then
		return "Week of " .. Date("%b %d", ns.Graph.Monday(point.at))
	elseif unit == "month" then
		return Date("%b", point.at)
	end
	return Date("%b %d", point.at) -- day, session
end

-- The short name under the x axis: the label, but a week loses its "Week of".
local function GraphAxis(unit, point)
	if unit == "week" then
		return Date("%b %d", ns.Graph.Monday(point.at))
	end
	return point.label
end

local function GraphDrops(point)
	local drops = {}
	for i, d in ipairs(point.drops) do
		drops[i] = { name = d.name, q = d.q, n = d.n }
	end
	return drops
end

-- Tooltip: { title, pairs = { { left, right, up? } }, drops }. `up` rides on the
-- "vs your average" pair only. Built on hover, not for every point on every rebuild:
-- View.Graph leaves g.Tip (this function) and g.now, and src/Chart.lua calls
-- g.Tip(g, point). `now` is the rebuild's, as when the tip was built up front.
function View.GraphTip(g, point)
	local pairs_, now, title = {}, g.now
	if g.unit == "run" then
		local run = point.runs[1]
		title = "Run #" .. point.index .. (point.open and " (open)" or "")
		pairs_[1] = { "Gold", point.money }
		pairs_[2] = { "Run time", (point.open and not run.clearAt) and "-" or ns.Duration(Run.Time(run, now)) }
	else
		title = point.label
		pairs_[1] = { "Gold per run", point.money }
		pairs_[2] = { "Runs", tostring(point.n) }
	end
	if g.avg and g.avg > 0 then
		local ratio = point.value / g.avg - 1
		pairs_[#pairs_ + 1] = { "vs your average", ns.Pct(ratio), ratio > 0 }
	end
	return { title = title, pairs = pairs_, drops = GraphDrops(point) }
end

-- Sets best on the panel point of the session's richest run (closed, or open and
-- landed), when the session has two such runs or more and that run is in view.
local function SessionBest(db, points, sessionID)
	local best, n = nil, 0
	for _, run in ipairs(Stats.DungeonRuns(db, Scope(sessionID))) do
		if run ~= db.open or run.landed ~= nil then
			n = n + 1
			if not best or Run.Market(run) > Run.Market(best) then
				best = run
			end
		end
	end
	if n < 2 then
		return
	end
	for _, point in ipairs(points) do
		if point.runs[1] == best then
			point.best = true
		end
	end
end

-- The gold-per-run graph: the Graph model with text added. Graph fields (unit, avg,
-- lo, hi, capped, best, points[].value / spike / epic / over / open) are kept for
-- drawing. Adds title, bestText, avgText (nil without an average), switchable (panel:
-- the session has more runs than the panel shows) and per point label, axis (the
-- short x-axis label), money and above (nil without an average); the tooltip is
-- g.Tip(g, point) (View.GraphTip), built on hover from g.now. `panel`
-- ignores sessionID for the default session; `all` makes the panel show every run.
-- The panel only: live = { value (Run.Market so far), started (any loot or coin yet),
-- runID } when the last point is the open run, for the strip's animated tip.
-- Also the panel only: point.best on the session's richest run, from the session's
-- second run on (the star that stays). The open run counts once it has landed, so
-- the star moves with its moment, not before.
function View.Graph(db, now, sessionID, panel, all)
	if panel then
		sessionID = PanelSession(db)
		if sessionID == "all" then
			return { empty = true }
		end
	end
	local g = ns.Graph.Points(db, now, { session = Scope(sessionID), panel = panel, all = all })
	if #g.points == 0 then
		return { empty = true }
	end
	g.title = GRAPH_TITLE[g.unit]
	g.now, g.Tip = now, View.GraphTip
	g.bestText = Money(g.points[g.best].value)
	g.avgText = g.avg and Money(g.avg) or nil
	if panel then
		g.switchable = #Stats.DungeonRuns(db, Scope(sessionID)) > ns.Graph.PANEL_RUNS
		local run = db.open
		if run and g.points[#g.points].open then
			g.live = {
				value = Run.Market(run),
				started = (run.itemCount or 0) > 0 or (run.coin or 0) > 0,
				runID = run.id,
			}
		end
		SessionBest(db, g.points, sessionID)
	end
	for _, point in ipairs(g.points) do
		point.label = GraphLabel(g.unit, point)
		point.axis = GraphAxis(g.unit, point)
		point.money = Money(point.value)
		if g.avg then
			point.above = point.value >= g.avg
		end
	end
	return g
end

local function Priced(entry)
	if entry.b == 1 or entry.b == 4 then
		return "vendor (soulbound)"
	elseif (entry.w or 0) > (entry.v or 0) then
		return "auction"
	end
	return "vendor"
end

-- Loot: items (most valuable first: id, name, q, n, each, total, value, priced;
-- each, total and priced are "-" for an item gathered in an older run, which has no price),
-- count (every item looted), quality = { q, label, count, n, share } and cash (vendored,
-- repairs, purchases (spent less repairs), destroyed, destroyedValue). With `limit`,
-- items holds only the top `limit` (the window shows 15): the rest are sorted but
-- never formatted, and count still says how many there were.
function View.Loot(db, now, sessionID, limit)
	local s = Stats.Compute(db, now, Scope(sessionID))
	local v = { items = {}, quality = {}, empty = s.runs + s.zones == 0 or nil }
	local raw = {}
	for id, e in pairs(s.loot) do
		raw[#raw + 1] = { id = id, e = e, name = e.name, value = e.wt }
	end
	table.sort(raw, ByValue)
	v.count = #raw
	for i = 1, math.min(#raw, limit or #raw) do
		local id, e = raw[i].id, raw[i].e
		v.items[i] = {
			id = id, name = e.name, q = e.q or 1, n = tostring(e.n), value = e.wt,
			each = e.countOnly and "-" or Money(e.w), total = e.countOnly and "-" or Money(e.wt),
			priced = e.countOnly and "-" or Priced(e),
		}
	end
	local count = 0
	for _, n in pairs(s.quality) do
		count = count + n
	end
	for q = 0, #QUALITY do
		local n = s.quality[q]
		if n and n > 0 then
			v.quality[#v.quality + 1] = { q = q, label = QUALITY[q], count = n, n = tostring(n), share = n / count }
		end
	end
	local destroyedValue = 0
	for _, run in ipairs(Stats.Runs(db, Scope(sessionID))) do
		destroyedValue = destroyedValue + (run.destroyedValue or 0)
	end
	v.cash = {
		vendored = Money(s.vendored), repairs = Money(s.repairs),
		purchases = Money(math.max(0, s.spent - s.repairs)),
		destroyed = tostring(s.destroyed), destroyedValue = Money(destroyedValue),
	}
	return v
end

-- The gold-per-run chart shows at most this many bars: the latest runs.
View.CHART_MAX = 120

-- Gold per run, one bar each for the latest View.CHART_MAX: runs = { label, value,
-- gold, height, best, open }. Labels keep the run's number ("#417"); heights and
-- the richest are of the bars shown.
local function Chart(db, runs)
	local chart, max, richest = { runs = {} }, 0, nil
	local first = math.max(1, #runs - View.CHART_MAX + 1)
	for i = first, #runs do
		local value = Run.Market(runs[i])
		if value > max then
			max, richest = value, i
		end
	end
	for i = first, #runs do
		local run = runs[i]
		local value = Run.Market(run)
		chart.runs[#chart.runs + 1] = {
			label = "#" .. i, value = value, gold = Money(value), height = max > 0 and value / max or 0,
			best = i == richest, open = run == db.open,
		}
	end
	return chart
end

-- Runs: title ("Runs", "Zones" or "Runs and zones": what the rows are), columns (the
-- focus dungeon's route boss names, none for open world), count (the rows) and rows =
-- { id, number, char, started,
-- dungeon (name), elsewhere (another dungeon's run, when there are columns: its splits
-- are "-"), routed (its dungeon has a route), time,
-- cleared, splits (one per column), gold, est, deaths, best (fastest clear), open,
-- cycle / waited (text) and cycleValue / timeValue (seconds, nil when unknown) },
-- killTimes (the latest run against the fastest clear, see VsBest) and chart.
-- An open world zone entry's row has `zone` (its name) set, number and cycle
-- "" and no splits: it is no run, and has nothing to clear.
-- All time can hold hundreds of runs and the window shows a screenful, so rows is
-- lazy: rows[i] is formatted the first time it is read, then kept. Its length is
-- count (`#` and ipairs do not see unread rows).
function View.Runs(db, now, sessionID)
	local focus = Run.Focus(db)
	local runs, route = Stats.Runs(db, Scope(sessionID)), Route(db, focus)
	local dungeonRuns, numbers = Stats.DungeonRuns(db, Scope(sessionID)), {}
	for i, run in ipairs(dungeonRuns) do
		numbers[run] = "#" .. i
	end
	local v = { columns = {}, chart = Chart(db, dungeonRuns), count = #runs, empty = #runs == 0 or nil }
	v.title = #dungeonRuns == #runs and "Runs" or (#dungeonRuns == 0 and "Zones" or "Runs and zones")
	v.killTimes = #dungeonRuns > 0 and VsBest(db, dungeonRuns[#dungeonRuns]) or nil
	for i, id in ipairs(route) do
		v.columns[i] = Short(id, nil, db)
	end
	local pace = Lockout.Pace(db, Scope(sessionID), now)
	local fastest = FastestClear(runs, nil, focus)
	local stamp = sessionID == "all" and "%b %d %H:%M" or "%H:%M"
	local function Build(i)
		local run = runs[i]
		if run.world then
			local name = Data.Name(run.dungeon, db)
			return {
				id = run.id, zone = name, number = "", char = run.char, started = Date(stamp, run.startAt),
				dungeon = name, time = ns.Duration(Run.Time(run, now)), cleared = false, splits = {}, cycle = "",
				gold = Money(Run.Market(run)), est = Run.Market(run) > Run.Gold(run), deaths = tostring(run.deaths),
				best = false, open = Farming(db, run), timeValue = Run.Time(run, now),
			}
		end
		-- A run from another dungeon has no place in these columns.
		local splits, here = {}, Run.In(run, focus)
		for j, id in ipairs(route) do
			local kill = here and Run.Killed(run, id)
			splits[j] = ns.Duration(kill and kill.at)
		end
		return {
			id = run.id, number = numbers[run], char = run.char, started = Date(stamp, run.startAt),
			dungeon = Data.Name(Run.Dungeon(run), db), elsewhere = not here and #route > 0 or nil,
			routed = next(Data.Route(db, Run.Dungeon(run))) ~= nil,
			time = ns.Duration(Run.Time(run, now)), cleared = run.clearAt ~= nil, splits = splits,
			gold = Money(Run.Market(run)), est = Run.Market(run) > Run.Gold(run), deaths = tostring(run.deaths),
			best = run == fastest, open = run == db.open,
			cycle = ns.Duration(pace.cycles[run.id]), cycleValue = pace.cycles[run.id],
			timeValue = Run.Time(run, now),
			waited = pace.waits[run.id] and ("waited " .. ns.Duration(pace.waits[run.id])) or nil,
		}
	end
	v.rows = setmetatable({}, { __index = function(rows, i)
		if type(i) ~= "number" or not runs[i] then
			return nil
		end
		local row = Build(i)
		rawset(rows, i, row)
		return row
	end })
	return v
end

-- "Me, Dec 18, 1:02:00, 5.4 runs/hr"; the rate is left off when it can't be worked out.
local function BestSessionSub(db, b, now)
	local sub = (b.char or "?") .. ", " .. Date("%b %d", b.startAt) .. ", " .. ns.Duration(b.elapsed)
	local perHour = Lockout.Pace(db, b.id, now).perHour
	return perHour and (sub .. ", " .. string.format("%.1f", perHour) .. " runs/hr") or sub
end

-- Where and by whom a zone entry's record was set: "Tanaris, Me".
local function ZoneSub(db, record)
	for _, run in ipairs(Stats.List(db)) do
		if run.id == record.runID then
			return Data.Name(run.dungeon, db) .. ", " .. (run.char or "?")
		end
	end
	return record.char
end

-- Records (all time): rows = { key, label, value, sub, q }, fights per route boss
-- = { name, value, sub }. For open world (Run.Focus) they are over the zone entries:
-- no fastest clear, no fights, and a zone visit in place of a run.
function View.Records(db, now)
	if Nothing(db) then
		return { empty = true, rows = {}, fights = {} }
	end
	local r = Stats.Records(db, now, Run.Focus(db))
	local b, clear, rich, drop, skins = r.bestSession, r.fastestClear, r.richestRun, r.bestDrop, r.mostSkins
	local lucky = r.luckiestRun
	local outdoors = Run.Focus(db) == Farm.WORLD
	local function Sub(record)
		return outdoors and ZoneSub(db, record) or record.char
	end
	local v = {
		rows = {
			{
				key = "bestSession", label = "Best session", value = b and PerHour(b.perHour) or "-",
				sub = b and BestSessionSub(db, b, now) or not outdoors and "Needs 30 minutes and 3 runs" or nil,
			},
			{
				key = "fastestClear", label = "Fastest clear (" .. Data.Name(Run.Focus(db), db) .. ")",
				value = ns.Duration(clear and clear.time),
				sub = clear and clear.char,
			},
			{ key = "richestRun", label = outdoors and "Richest zone visit" or "Richest run",
				value = Money(rich and rich.gold), sub = rich and Sub(rich) },
			{
				key = "bestDrop", label = "Best drop", value = drop and drop.name or "-", q = drop and drop.q,
				sub = drop and (Money(drop.w) .. ", dropped " .. ns.Count(drop.times or 0, "time")),
			},
			{ key = "mostSkins", label = outdoors and "Most skins in a zone visit" or "Most skins in a run",
				value = skins and tostring(skins.count) or "-", sub = skins and Sub(skins) },
			{ key = "luckiest", label = outdoors and "Luckiest zone visit" or "Luckiest run",
				value = lucky and ns.Count(lucky.count, "blue") or "-", sub = lucky and Sub(lucky) },
		},
		fights = {},
	}
	if outdoors then
		table.remove(v.rows, 2) -- the fastest clear
	end
	for _, id in ipairs(Route(db)) do
		local f = r.fastestFight[id]
		v.fights[#v.fights + 1] = { name = Short(id, nil, db), value = ns.Duration(f and f.fight), sub = f and f.char }
	end
	return v
end

--------------------------------------------------------------------------
-- Career (all time): see src/Career.lua
--------------------------------------------------------------------------

-- "5h 11m", "52m": the Career tab's long durations.
local function Hours(seconds)
	local minutes = math.floor((seconds or 0) / 60)
	if minutes >= 60 then
		return math.floor(minutes / 60) .. "h " .. (minutes % 60) .. "m"
	end
	return minutes .. "m"
end

local function Thousands(n)
	local text = tostring(math.floor(n + 0.5))
	while true do
		local done
		text, done = text:gsub("^(%d+)(%d%d%d)", "%1,%2")
		if done == 0 then
			return text
		end
	end
end

-- "1 run", "2,500 runs"; `plural` where adding "s" is wrong.
local function Many(n, noun, plural)
	return Thousands(n) .. " " .. (n == 1 and noun or plural or (noun .. "s"))
end

local MILESTONE = {
	runs = function(n) return Many(n, "run") end,
	hours = function(n) return Many(n, "hour") end,
	gold = function(n) return Thousands(n / 10000) .. "g" end,
	blues = function(n) return Many(n, "blue") end,
}

-- A milestone as the player reads it: "25 runs", "10 hours", "250g", "100 blues".
function View.MilestoneLabel(key, n)
	return MILESTONE[key](n)
end

local TOP_BOSSES = 5

-- The Career tab's chips and the key of the chosen one: the five most killed, one per
-- dungeon with a kill (the listed dungeons in their order, then any other by name), and
-- Open World when any zone was farmed (`outdoors`). With no dungeon run only the last.
local function CareerChips(db, c, pick, outdoors)
	local has = {}
	for _, boss in pairs(c.bosses) do
		has[boss.dungeon] = true
	end
	local chips = { c.runs > 0 and { key = "top", label = "Top 5" } or nil }
	for _, d in ipairs(Data.List(db)) do
		if has[d.key] then
			chips[#chips + 1], has[d.key] = { key = d.key, label = d.name }, nil
		end
	end
	local rest = {}
	for key in pairs(has) do
		rest[#rest + 1] = { key = key, label = Data.Name(key, db) }
	end
	table.sort(rest, function(a, b)
		if a.label ~= b.label then
			return a.label < b.label
		end
		return a.key < b.key
	end)
	for _, chip in ipairs(rest) do
		chips[#chips + 1] = chip
	end
	if outdoors then
		chips[#chips + 1] = { key = Farm.WORLD, label = Data.Name(Farm.WORLD, db) }
	end
	-- A pick with nothing to show (or none given) is the first: the top five.
	local shown = chips[1].key
	for _, chip in ipairs(chips) do
		if chip.key == pick then
			shown = pick
		end
	end
	for _, chip in ipairs(chips) do
		chip.on = chip.key == shown or nil
	end
	return chips, shown
end

-- What each profession gathered: { key, label, count (text), text = "Gromsblood x4,
-- Dreamfoil x2", items = { { name, n (text) } } }, the most gathered first.
local function Gathered(gather)
	local rows = {}
	for _, entry in ipairs(Data.gathering) do
		local items, total = {}, 0
		for name, n in pairs(gather[entry.key] or {}) do
			items[#items + 1] = { name = name, n = Thousands(n), value = n }
			total = total + n
		end
		if total > 0 then
			table.sort(items, ByValue)
			local parts = {}
			for i, item in ipairs(items) do
				parts[i] = item.name .. " x" .. item.n
			end
			rows[#rows + 1] = {
				key = entry.key, label = entry.label, count = Thousands(total), text = table.concat(parts, ", "),
				items = items,
			}
		end
	end
	return rows
end

-- The Career tab's Open World page: View.Career's shape with no bosses, no time bar and
-- no milestones, and world = { sources (as Overview's, with no perRun and nothing to
-- open), gathered (see Gathered), zones = { key, name, gold, est, time, perHour,
-- entries = { started, char, gold, est, time, perHour, open } } }. Rates are over the
-- time spent in the zones.
local function OpenWorld(db, now, chips, known)
	local s = Farm.Summary(db, now)
	local sessions, chars, seen = 0, 0, { session = {}, char = {} }
	local items, blues, corpses, deaths, count, firstAt = 0, 0, 0, 0, 0, nil
	local zones = {}
	for i, zone in ipairs(s.zones) do
		local entries = {}
		for j, run in ipairs(zone.entries) do
			if run.session and not seen.session[run.session] then
				seen.session[run.session], sessions = true, sessions + 1
			end
			if run.char and not seen.char[run.char] then
				seen.char[run.char], chars = true, chars + 1
			end
			items, corpses, deaths = items + run.itemCount, corpses + run.trashTotal, deaths + run.deaths
			for q, n in pairs(run.quality) do
				blues = blues + (q >= ns.Career.RARE and n or 0)
			end
			count, firstAt = count + 1, math.min(firstAt or run.startAt, run.startAt)
			local market, seconds = Run.Market(run), Run.Duration(run, now)
			entries[j] = {
				started = Date("%b %d %H:%M", run.startAt), char = run.char or "?", gold = Money(market),
				est = market > Run.Gold(run) or nil, time = ns.Duration(seconds), perHour = Money(Rate(market, seconds)),
				open = Farming(db, run) or nil,
			}
		end
		zones[i] = {
			key = zone.key, name = zone.name, gold = Money(zone.market), est = zone.market > zone.gold or nil,
			time = ns.Duration(zone.seconds), perHour = Money(Rate(zone.market, zone.seconds)), entries = entries,
		}
	end
	local sources = {}
	for i, row in ipairs(SourcesOf(s.buckets, s.market, known, true)) do
		sources[i] = {
			key = row.key, label = row.label, colourKey = row.key, share = row.share, pct = Percent(row.share),
			gold = Money(row.market), vendor = Money(row.vendor), perHour = Money(Rate(row.market, s.seconds)),
			count = tostring(row.count), each = Money(row.each), eachLabel = EachLabel(row.key),
		}
	end
	return {
		title = Data.Name(Farm.WORLD, db), gold = Money(s.market), est = s.market > s.gold or nil,
		since = firstAt and Date("%b %d", firstAt) or "-",
		sub = ns.Count(#zones, "zone") .. " - " .. ns.Count(sessions, "session") .. " - " .. ns.Count(chars, "character"),
		tiles = {
			{ label = "Gold per hour", value = s.marketPerHour and Money(s.marketPerHour) or "-", sub = "in the zones" },
			{ label = "Farming time", value = Hours(s.seconds), sub = ns.Count(count, "zone visit") },
			{ label = "Items looted", value = Thousands(items), sub = Many(blues, "blue") },
			{ label = "Corpses looted", value = Thousands(corpses), sub = Many(deaths, "death") },
		},
		pick = Farm.WORLD, chips = chips, bosses = {}, extras = {}, quality = {}, milestones = {},
		time = { segments = {}, extras = {} },
		world = { sources = sources, gathered = Gathered(s.gather), zones = zones },
	}
end

-- The Career tab: { empty, title, gold, est, since, sub, tiles = { label, value, sub },
-- pick ("top" or a dungeon key), chips = { key, label, on },
-- bosses = { id, rank, name, place, value, sub, share, tip = { pairs } }, extras = { text },
-- time = { total, segments = { key, label, value, share }, extras = { text } },
-- quality = { q, label, n, share }, bestDrop = { name, q, value } or nil,
-- hunt = { name, q, sub, found }, milestones = { key, label, share } }.
-- The Kills list is long over many dungeons, so `pick` chooses what it shows: the
-- five most killed (nil or "top"; `place` then names each boss's dungeon), or one
-- dungeon's bosses in route order. Everything else on the tab is all time.
-- Open World is a pick too (see CareerChips; what the tab opens on with no dungeon run
-- at all): the whole tab is then OpenWorld's. `known` as Overview's.
function View.Career(db, now, pick, known)
	if Nothing(db) then
		return {
			empty = true, tiles = {}, bosses = {}, chips = {}, extras = {}, quality = {}, milestones = {},
			time = { segments = {}, extras = {} },
		}
	end
	local Career = ns.Career
	local c = Career.Compute(db, now)
	local outdoors = #(db.worldRuns or {}) > 0 or (db.farm ~= nil and db.farm.run ~= nil)
	local chips, shown = CareerChips(db, c, pick, outdoors)
	if shown == Farm.WORLD then
		return OpenWorld(db, now, chips, known)
	end
	local bossCount = 0
	for _ in pairs(c.bosses) do
		bossCount = bossCount + 1
	end
	local v = {
		title = "Career",
		gold = Money(c.gold), est = c.gold > c.vendor or nil,
		since = c.firstAt and Date("%b %d", c.firstAt) or "-",
		sub = ns.Count(c.runs, "run") .. " - " .. ns.Count(c.sessions, "session") .. " - "
			.. ns.Count(c.chars, "character"),
		tiles = {
			{ label = "Boss kills", value = Thousands(c.kills), sub = Many(bossCount, "boss", "bosses") },
			{ label = "Farming time", value = Hours(c.elapsed), sub = "all sessions" },
			{ label = "Items looted", value = Thousands(c.itemCount), sub = Many(c.blues, "blue") },
			{ label = "Deaths", value = Thousands(c.deaths), sub = c.deaths == 0 and "never died" or "all runs" },
		},
		bosses = {}, extras = {}, quality = {}, milestones = {}, pick = shown, chips = chips,
	}

	-- Boss keys can be numbers or strings, so ties are settled on their text.
	local function Earlier(a, b)
		local x, y = c.bosses[a], c.bosses[b]
		if x.firstAt ~= y.firstAt then
			return x.firstAt < y.firstAt
		end
		return tostring(a) < tostring(b)
	end
	local order = {}
	if v.pick == "top" then
		for id in pairs(c.bosses) do
			order[#order + 1] = id
		end
		table.sort(order, function(a, b)
			local x, y = c.bosses[a], c.bosses[b]
			if x.kills ~= y.kills then
				return x.kills > y.kills
			end
			return Earlier(a, b)
		end)
		for i = #order, TOP_BOSSES + 1, -1 do
			order[i] = nil
		end
	else
		-- The order a clear meets them, then any the data does not know.
		local listed = {}
		for _, id in ipairs(Data.Get(v.pick, db).order) do
			if c.bosses[id] and c.bosses[id].dungeon == v.pick and not listed[id] then
				order[#order + 1], listed[id] = id, true
			end
		end
		local unknown = {}
		for id, boss in pairs(c.bosses) do
			if boss.dungeon == v.pick and not listed[id] then
				unknown[#unknown + 1] = id
			end
		end
		table.sort(unknown, Earlier)
		for _, id in ipairs(unknown) do
			order[#order + 1] = id
		end
	end
	for rank, id in ipairs(order) do
		local boss = c.bosses[id]
		local nextAt = Career.Next(boss.kills, Career.BOSS_START)
		local tip = {
			{ "Killed", ns.Count(boss.kills, "time") },
			{ "First kill", Date("%b %d, %H:%M", boss.firstAt) },
		}
		if boss.fights > 0 then
			tip[#tip + 1] = { "Average fight", ns.Duration(boss.sumFight / boss.fights) }
			tip[#tip + 1] = { "Time spent fighting", Hours(boss.sumFight) }
		end
		v.bosses[#v.bosses + 1] = {
			id = id, rank = rank, name = Data.BossName(id, boss.dungeon, db, boss.name),
			place = v.pick == "top" and Data.Name(boss.dungeon, db) or nil,
			value = Thousands(boss.kills), sub = (nextAt - boss.kills) .. " to " .. nextAt,
			share = boss.kills / nextAt, tip = tip,
		}
	end

	v.extras[1] = ns.Count(c.trash, "extra mob corpse") .. " looted"
	for _, entry in ipairs(Data.gathering) do
		local n = c.casts[entry.key] or 0
		if n > 0 then
			v.extras[#v.extras + 1] = ns.Count(n, entry.unit)
		end
	end
	v.extras[#v.extras + 1] = ns.Count(c.pulls, "pull")

	local total = c.clearing + c.after + c.outside
	local function Part(key, label, seconds)
		return { key = key, label = label, value = Hours(seconds), share = total > 0 and seconds / total or 0 }
	end
	v.time = {
		total = Hours(c.elapsed),
		segments = {
			Part("clearing", "Clearing", c.clearing),
			Part("after", "Inside after the last boss", c.after),
			Part("outside", "Outside: vendor, reset, travel", c.outside),
		},
		extras = { "In combat " .. Hours(c.combat) },
	}
	if c.longest then
		v.time.extras[#v.time.extras + 1] = "Longest session " .. Hours(c.longest)
	end
	if c.avgSession then
		v.time.extras[#v.time.extras + 1] = "Average session " .. Hours(c.avgSession)
	end

	-- Every quality looted, high to low, with epic always there: it is the hunt.
	local count = 0
	for _, n in pairs(c.quality) do
		count = count + n
	end
	for q = #QUALITY, 0, -1 do
		local n = c.quality[q] or 0
		if n > 0 or q == Career.EPIC then
			v.quality[#v.quality + 1] = { q = q, label = QUALITY[q], n = Thousands(n), share = count > 0 and n / count or 0 }
		end
	end
	-- Low to high reads like the Loot tab's bar; epic stays last.
	table.sort(v.quality, function(a, b)
		return a.q < b.q
	end)

	local best
	for _, entry in pairs(c.loot) do
		if not entry.countOnly and (not best or entry.w > best.w) then
			best = entry
		end
	end
	if best then
		v.bestDrop = { name = best.name, q = best.q, value = Money(best.w) }
	end

	local hunt = Data.Get(Run.Focus(db), db).hunt
	if hunt then
		local bossName = Short(hunt.boss, nil, db)
		local found = c.hunt.found
		v.hunt = { name = hunt.name, q = Career.EPIC, found = found and true or nil }
		if found then
			v.hunt.sub = "Found " .. Date("%b %d", found.at) .. ", on run " .. found.run .. ", after "
				.. ns.Count(found.kills, bossName .. " kill") .. "."
		else
			v.hunt.sub = "Not yet. " .. ns.Count(c.hunt.kills, bossName .. " kill") .. " and counting."
		end
	end

	for _, m in ipairs(Career.Milestones(c)) do
		v.milestones[#v.milestones + 1] = { key = m.key, label = MILESTONE[m.key](m.next), share = m.share }
	end
	return v
end

-- One chat line (at most 255 characters) for the share button.
function View.ShareLine(db, now, sessionID)
	local s = Stats.Compute(db, now, Scope(sessionID))
	local parts = {
		ns.TITLE .. ": " .. (s.marketPerHour and ns.Gold(s.marketPerHour) or "-") .. "/hr over "
			.. ns.Duration(s.elapsed),
		Counted(db, s, Scope(sessionID)),
	}
	if s.bestClear then
		parts[#parts + 1] = "best clear " .. ns.Duration(s.bestClear)
	end
	local line = table.concat(parts, ", ")
	if s.market > s.gold then
		line = line .. " (est. AH prices)"
	end
	return line:sub(1, 255)
end
