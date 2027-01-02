# Open World Farming Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A farm the player starts by hand that follows them through the open world, files every pickup under the zone it was picked up in, and shows up as its own "Open World" organisation with two new glance bar views.

**Architecture:** A new pure module, `src/Farm.lua`, owns the farm flag and the zone entries. A zone entry is a run table (`world = true`, `dungeon = "zone:<id>"`) that never sits in `db.open` or `db.runs`: the open one is `db.farm.run`, closed ones are `db.worldRuns`. To credit a pickup, `Farm.Do` puts the zone entry in `db.open` for the length of one call to the existing `Run.*` function, then puts the dungeon run back, so the run model's loot and money code is reused and the dungeon heuristics never see a world run. Stats read both lists through one merged accessor.

**Tech Stack:** Lua 5.1, WoW: Forever client API (Interface 16001), busted, luacheck.

**Spec:** `docs/superpowers/specs/2027-01-02-open-world-farming-design.md`. Read it and `CLAUDE.md` before any task.

## Global Constraints

- Open world farming starts only by `/stackin farm` or the flag. Nothing starts by entering a zone.
- `Run.Enter`, `Run.Join`, `Run.Copy`, `Run.BossStart` and `Run.BossKill` must see the same `db.open` and `db.runs` they would with no farm on. No world run is ever appended to `db.runs`.
- Every existing spec must pass unchanged, except `spec/Flavor_spec.lua` where Task 7 says so.
- A zone entry is not a "run" in any count: run totals, gold per run, milestones and records are dungeon runs only. Gold, time and per-hour figures include open world.
- World runs never count against the hourly cap and never write to `db.instances`.
- Outdoors, coin counts only when a loot window claimed it.
- `src/Junk.lua` is not widened: greys looted outdoors are never offered for destroying.
- Idle is `Run.STALE` (30 minutes) measured on `db.lastAt`.
- Heat bar scale: logarithmic, 1s (100 copper) to 10g (100000 copper), fixed.
- `src/Farm.lua` makes no game calls. Game calls stay in `src/Tracker.lua`, `src/UI.lua`, `src/Init.lua`.
- Older saves (no `db.farm`, no `db.worldRuns`, no `run.world`) load and compute unchanged.
- Repo rules from `CLAUDE.md` apply: tabs, `ns.Print` / `ns.Debug`, `ns.On` for events, `.luacheckrc` for every API used, grep the installed addons before using an API, a `CHANGELOG.md` line, commit prefixes, no-reply author address.
- Each task ends with `luacheck .` at 0 warnings and `busted` at 0 failures.

## Review Focus

1. **A `/reload` in the middle of a stay.** The entry carries on; the time before the reload is counted once, not twice and not dropped. Test in Task 2.
2. **A money gain outdoors with no loot claim** (quest, mail, trade, auction). Nothing is credited. Test in Task 5 (`Farm.Coin`).
3. **A save from before this feature.** `Stats.Compute`, `Stats.Runs` and `Lockout.State` give the same results as before. Test in Task 4.
4. **The zone cannot be read** (map call returns nil or a secret). Pickups are still counted, under the zone's name or `"zone:unknown"` ("Unknown zone"), with no error. Test in Task 2.
5. **Another character logs in while a farm is on.** The farm is stopped at the last thing recorded; the new character's pickups are not credited. Test in Task 3.

## File Structure

- Create `src/Farm.lua`: the farm flag, zone entries, stays, idle, the flag's meaning, the Open World summary. No game calls.
- Create `spec/Farm_spec.lua`, `spec/FarmStats_spec.lua`, `spec/Heat_spec.lua`, `spec/Zones_spec.lua`.
- Modify `src/Run.lua`: split `Start`; world time; `Run.Copy` ignores world runs; `Run.Focus` / `Run.In`.
- Modify `src/Stats.lua`, `src/Lockout.lua`, `src/Data.lua`, `src/Career.lua`: merged run list, counts, names.
- Modify `src/Flavor.lua`: `heat` and `zones` views.
- Modify `src/View.lua`: the panel's run, Runs rows, Open World summary.
- Modify `src/Tracker.lua`, `src/Init.lua`, `src/UI.lua`, `src/Window.lua`, `src/Theme.lua`: wiring and drawing.
- Modify `Stackin.toc` (`src\Farm.lua` after `src\Run.lua`), `spec/helper.lua` (`LoadModel` loads it after `src/Run.lua`), `.luacheckrc`, and the stand-in's file list under `scripts/standin/` if it names `src` files.

---

### Task 1: Run model groundwork

**Files:**
- Modify: `src/Run.lua` (`Start` at ~165, `Run.Duration` at ~119, `Run.Time` at ~284, `Run.Copy` at ~682, top comment)
- Test: `spec/Farm_spec.lua` (new; this task's `describe("Run groundwork")`)

**Interfaces:**
- Produces:
  - `Run.Session(db, now) -> session`: the first block of today's `Start` (starts or rolls the session, returns `db.session`).
  - `Run.Blank(db, now, char, dungeon) -> run`: the run table today's `Start` builds, with `db.runSeq` advanced and `session` set, **not** placed in `db.open`, and touching neither `db.resetSeen` nor `db.cashAhead`.
  - A world run (`run.world == true`) has `run.stays` (seconds of finished stays, default 0). `Run.Duration(run, now)` and `Run.Time(run, now)` return `stays` plus `now - run.lastEntryAt` while `run.inside`.
  - `Run.Copy` returns the run untouched when `run.world`.

- [ ] **Step 1: Write the failing tests**

```lua
describe("Run groundwork", function()
	local ns, Run, db
	local T = 1000000
	before_each(function()
		ns = LoadModel()
		Run = ns.Run
		db = { runs = {} }
	end)

	it("makes a blank run without touching the open run or the reset flag", function()
		local open = Run.Enter(db, T, "Me", false, "brd")
		db.resetSeen = true
		local blank = Run.Blank(db, T + 10, "Me", "zone:1449")
		assert.equal(open, db.open)
		assert.is_true(db.resetSeen)
		assert.equal(open.id + 1, blank.id)
		assert.equal(open.session, blank.session)
		assert.equal("zone:1449", blank.dungeon)
	end)

	it("times a world run by its stays, not from start to end", function()
		local run = Run.Blank(db, T, "Me", "zone:1449")
		run.world, run.stays, run.inside, run.lastEntryAt = true, 600, true, T + 5000
		assert.equal(660, Run.Duration(run, T + 5060))
		assert.equal(660, Run.Time(run, T + 5060))
		run.inside = false
		assert.equal(600, Run.Duration(run, T + 9000))
	end)

	it("never splits or settles a world run by a copy id", function()
		local run = Run.Blank(db, T, "Me", "zone:1449")
		run.world, run.inside, run.lastEntryAt = true, true, T + 100
		db.open = run
		local same, closed = Run.Copy(db, T + 110, "A")
		same, closed = Run.Copy(db, T + 120, "B")
		assert.equal(run, same)
		assert.is_nil(closed)
		assert.is_nil(run.copy)
		assert.is_nil(db.loose)
	end)
end)
```

- [ ] **Step 2: Run** `busted spec/Farm_spec.lua`. Expected: FAIL, `attempt to call field 'Blank'`.
- [ ] **Step 3: Implement.** Split `Start` into `Run.Session` and `Run.Blank`; `Start` becomes `Run.Session`, then `Run.Blank`, then what is left (place in `db.open`, clear `db.resetSeen`, apply `db.cashAhead`). Behaviour of `Start` must not change. Add the world branches. Describe `world` and `stays` in the run shape comment at the top of the file.
- [ ] **Step 4: Run** `busted`. Expected: 0 failures (all 694 existing plus 3).
- [ ] **Step 5: Commit** `feat: run groundwork for zone entries`.

---

### Task 2: The farm and its zone entries

**Files:**
- Create: `src/Farm.lua`
- Modify: `Stackin.toc`, `spec/helper.lua`, `.luacheckrc` if needed
- Test: `spec/Farm_spec.lua`

**Interfaces:**
- Consumes: `Run.Session`, `Run.Blank`, `Run.Market`, `ns.Changed`, `ns.Data.LearnName`.
- Produces (all in `ns.Farm`):
  - Saved shape: `db.farm = { startAt, char, zone, zoneAt, run }` (nil when off; `zone` is the key the player is in or nil when in an instance; `zoneAt` when they arrived; `run` the open zone entry or nil). `db.worldRuns` = closed zone entries, oldest first (nil on older saves).
  - `Farm.UNKNOWN = "zone:unknown"`; `Farm.IsZone(key) -> boolean` (key starts with `zone:`).
  - `Farm.On(db) -> boolean`.
  - `Farm.Start(db, now, char, key, name) -> true | nil`: nil when already on. Starts or joins the session (`Run.Session`), sets `db.lastAt = now`, arrives in `key`.
  - `Farm.Arrive(db, now, key, name)`: the player is outdoors in zone `key` (nil becomes `Farm.UNKNOWN`). A no-op when `key` is already `db.farm.zone`. Otherwise ends the open entry's stay and records the new zone and arrival time. Learns `name` through `Data.LearnName`. Does nothing when the farm is off.
  - `Farm.Away(db, now)`: the player is in an instance. Ends the stay; `db.farm.zone = nil`. The entry stays in `db.farm.run`.
  - `Farm.Entry(db, now) -> run | nil`: the zone entry for the zone the player is in, made on demand. nil when off or `zone` is nil. If `db.farm.run` is for another zone it is parked first. Then, in order: the open entry if it is this zone's (a new stay starts at `zoneAt` if it was not inside); this session's closed entry for this zone, taken out of `db.worldRuns`; or `Run.Blank(db, zoneAt, char, zone)` with `world = true`, `stays = 0`. The returned run has `inside = true`.
  - Parking (local): ends the stay, sets `endAt`, clears `inside`; appended to `db.worldRuns` when `Run.Market(run) > 0`, dropped otherwise; `ns.Changed(db, true)`. Never touches `db.runs` or `db.instances`.
  - `Farm.Do(db, now, fn, ...) -> fn's results`: with `Farm.Entry` in `db.open`, calls `fn(db, now, ...)`, then restores the previous `db.open` and stores whatever `db.open` was after the call back in `db.farm.run` (restore even if `fn` throws, then rethrow). Returns nothing and calls nothing when there is no entry.
  - `Farm.Stop(db, now) -> entries | nil`: parks the open entry, clears `db.farm`; returns the zone entries this farm touched (`lastAt >= startAt`), largest market first. nil when off.
  - Ending a stay: `stays = stays + (at - lastEntryAt)`, `inside = false`, `exitAt = at`, where `at` is never before `lastEntryAt`.

- [ ] **Step 1: Write the failing tests** in `describe("Farm", ...)`, with helpers `local HERB = { id = 8846, name = "Gromsblood", quality = 1, count = 2, value = 250, source = "herb" }` and `local function pick(at) return Farm.Do(db, at, Run.Loot, HERB) end`:

```lua
it("is off until started, and starting twice does nothing", function()
	assert.is_false(Farm.On(db))
	assert.is_true(Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater"))
	assert.is_nil(Farm.Start(db, T + 1, "Me", "zone:1449", "Un'Goro Crater"))
	assert.equal(1, db.session.id)
	assert.equal("Un'Goro Crater", ns.Data.Name("zone:1449", db))
end)

it("makes an entry on the first pickup, timed from the arrival", function()
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	assert.is_nil(db.farm.run)
	pick(T + 300)
	local run = db.farm.run
	assert.is_true(run.world)
	assert.equal("zone:1449", run.dungeon)
	assert.equal(T, run.startAt)
	assert.equal(500, Run.Gold(run))
	assert.equal(300, Run.Duration(run, T + 300))
	assert.is_nil(db.open)
	assert.equal(0, #db.runs)
end)

it("makes nothing for a zone only passed through", function()
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	Farm.Arrive(db, T + 60, "zone:1446", "Tanaris")
	Farm.Arrive(db, T + 120, "zone:1449", "Un'Goro Crater")
	assert.is_nil(db.farm.run)
	assert.equal(0, #(db.worldRuns or {}))
end)

it("keeps one entry per zone per session across a trip away", function()
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	pick(T + 300)
	Farm.Arrive(db, T + 600, "zone:1446", "Tanaris")
	pick(T + 700)
	Farm.Arrive(db, T + 900, "zone:1449", "Un'Goro Crater")
	pick(T + 1000)
	local run = db.farm.run
	assert.equal("zone:1449", run.dungeon)
	assert.equal(1000, Run.Gold(run))
	assert.equal(600 + 100, Run.Duration(run, T + 1000)) -- two stays, not the gap
	assert.equal(1, #db.worldRuns)
	assert.equal("zone:1446", db.worldRuns[1].dungeon)
end)

it("leaves the dungeon run alone: a herb at the entrance, then back in", function()
	Run.Enter(db, T, "Me", false, "brd")
	Run.Copy(db, T + 5, "A")
	Run.BossKill(db, T + 60, 9019, "Emperor Dagran Thaurissan", {})
	Run.Leave(db, T + 300)
	Farm.Start(db, T + 310, "Me", "zone:1428", "Burning Steppes")
	pick(T + 320)
	assert.equal(1, db.open.id)
	assert.equal(0, #db.runs)
	Farm.Away(db, T + 400)
	local again = Run.Enter(db, T + 400, "Me", false, "brd")
	assert.equal(1, again.maybe)
	local joined, _, didJoin = Run.Copy(db, T + 410, "A")
	assert.is_true(didJoin)
	assert.equal(1, joined.id)
	assert.equal(0, Run.Gold(joined)) -- the herb is the zone's
	assert.equal(500, Run.Gold(db.farm.run))
end)

it("counts a stay once across a reload", function() -- Review Focus 1
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	pick(T + 300)
	Farm.Arrive(db, T + 400, "zone:1449", "Un'Goro Crater") -- the zone check after /reload
	pick(T + 500)
	assert.equal(500, Run.Duration(db.farm.run, T + 500))
end)

it("files pickups under an unknown zone rather than losing them", function() -- Review Focus 4
	Farm.Start(db, T, "Me", nil, nil)
	pick(T + 10)
	assert.equal(Farm.UNKNOWN, db.farm.run.dungeon)
	assert.equal("Unknown zone", ns.Data.Name(Farm.UNKNOWN, db))
end)

it("stops, parks the entry and reports what the farm made", function()
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	pick(T + 300)
	local entries = Farm.Stop(db, T + 400)
	assert.is_false(Farm.On(db))
	assert.equal(1, #entries)
	assert.equal(400, Run.Duration(entries[1], T + 9999))
	assert.equal(1, #db.worldRuns)
	assert.is_nil(db.instances)
end)

it("puts the dungeon run back when the credited function throws", function()
	local open = Run.Enter(db, T, "Me", false, "brd")
	Run.Leave(db, T + 10)
	Farm.Start(db, T + 20, "Me", "zone:1428", "Burning Steppes")
	assert.has_error(function() Farm.Do(db, T + 30, function() error("boom") end) end)
	assert.equal(open, db.open)
end)
```

- [ ] **Step 2: Run** `busted spec/Farm_spec.lua`. Expected: FAIL, `ns.Farm` is nil.
- [ ] **Step 3: Implement `src/Farm.lua`** to the Interfaces block, starting with a comment block that says why zone entries live beside `db.open` (the herb-at-the-entrance case). Add `"Unknown zone"` for `Farm.UNKNOWN` in `Data.Name`. Add the file to `Stackin.toc` and `LoadModel`.
- [ ] **Step 4: Run** `busted`. Expected: 0 failures.
- [ ] **Step 5: Commit** `feat: open world farm and zone entries`.

---

### Task 3: Idle, ending the session, logging in

**Files:**
- Modify: `src/Farm.lua`
- Test: `spec/Farm_spec.lua`

**Interfaces:**
- Consumes: Task 2; `Run.EndSession(db, now)`, `Run.STALE`.
- Produces:
  - `Farm.Idle(db, now) -> entries | nil`: when the farm is on and `now - db.lastAt > Run.STALE`, stops the farm at `db.lastAt` (the open stay ends there) and ends the session at that moment; returns what `Farm.Stop` returns. nil otherwise.
  - `Farm.Login(db, now, char) -> entries | nil`: `Farm.Idle`, and a farm started by another character is stopped at `db.lastAt`.
  - `Farm.EndSession(db, now) -> sessionID | nil, entries | nil`: `Farm.Stop` then `Run.EndSession`.
  - `Farm.Flag(db, now, outdoors) -> "start" | "end" | "none"`: `"end"` when a farm is on or the session is live (`db.session` set and `now - db.lastAt <= Run.SESSION_GAP`); `"start"` when not and `outdoors`; else `"none"`.

- [ ] **Step 1: Write the failing tests**

```lua
it("stops a forgotten farm at the last thing recorded", function()
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	pick(T + 300)
	assert.is_nil(Farm.Idle(db, T + 300 + Run.STALE))
	local entries = Farm.Idle(db, T + 301 + Run.STALE)
	assert.equal(300, Run.Duration(entries[1], T + 99999))
	assert.is_false(Farm.On(db))
	assert.is_nil(db.session)
	assert.equal(T + 300, db.sessions[1].endAt)
end)

it("stops a farm another character left on", function() -- Review Focus 5
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	pick(T + 300)
	Farm.Login(db, T + 400, "Alt")
	assert.is_false(Farm.On(db))
	assert.is_nil(Farm.Do(db, T + 410, Run.Loot, HERB))
	assert.equal(500, Run.Gold(db.worldRuns[1]))
end)

it("ends the farm with the session", function()
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	pick(T + 300)
	local id, entries = Farm.EndSession(db, T + 400)
	assert.equal(1, id)
	assert.equal(1, #entries)
	assert.is_false(Farm.On(db))
end)

it("says what the flag does", function()
	assert.equal("start", Farm.Flag(db, true))
	assert.equal("none", Farm.Flag(db, false))
	Farm.Start(db, T, "Me", "zone:1449", "Un'Goro Crater")
	assert.equal("end", Farm.Flag(db, true))
	Farm.Stop(db, T + 10) -- the session is still live
	assert.equal("end", Farm.Flag(db, true))
end)
```

- [ ] **Step 2: Run** the file. Expected: FAIL on `Farm.Idle`.
- [ ] **Step 3: Implement** the four functions.
- [ ] **Step 4: Run** `busted`. Expected: 0 failures.
- [ ] **Step 5: Commit** `feat: idle stop, session end and the flag's meaning for a farm`.

---

### Task 4: Stats, names, the cap and the focus

**Files:**
- Modify: `src/Stats.lua` (`Stats.Runs` at 16, the direct `db.runs` reads at ~550-595, `Stats.Records`), `src/Lockout.lua` (`Collect`, the read at ~126), `src/Data.lua` (`Data.Name`, `Data.List`), `src/Run.lua` (`Run.Focus`), `src/Career.lua`, `src/Landing.lua:98`
- Test: `spec/FarmStats_spec.lua`

**Interfaces:**
- Consumes: `db.worldRuns`, `db.farm.run`, `Farm.IsZone`.
- Produces:
  - `Farm.WORLD = "world"`; `Data.Name("world", db) == "Open World"`.
  - `Stats.Runs(db, sessionID)` returns dungeon runs and zone entries together (closed and open), ordered by `startAt`.
  - `Stats.Compute(...)`: `runs` counts dungeon runs only; new field `zones` = zone entries counted; `gold`, `market`, `elapsed` and the per-hour figures include both. Per-run averages and bests divide by and range over dungeon runs only.
  - `Run.Focus(db) -> key`: `Farm.WORLD` when the run the screens are about is a world run (the open zone entry while the player is outdoors with a farm on and no dungeon run inside; else the newest of `db.open`, `db.runs` and `db.worldRuns` by `lastAt`).
  - `Run.In(run, focus) -> boolean`: for `Farm.WORLD`, `run.world == true`; otherwise not world and `Run.SameDungeon(Run.Dungeon(run), focus)`.
  - `Data.List(db)` never lists a `zone:` key. `Data.Route(db, Farm.WORLD)` and `Data.Route(db, "zone:...")` are empty.
  - `Stats.Records(db, now, dungeon)`, Career and Landing consider only runs with `Run.In(run, dungeon)`; for `Farm.WORLD` there are no clear or boss records.
  - `Lockout` ignores every world run.
  - `Career.Compute` counts and cheers dungeon runs only; its gold and time totals include open world.

- [ ] **Step 1: Write the failing tests.** Build a `db` with one cleared Maraudon run (`clear(T)` as in `spec/Run_spec.lua`, with 500 coin) then a farm with one 500-copper pickup and a 400-second stay:

```lua
it("lists zone entries with the runs, oldest first", function()
	local list = Stats.Runs(db)
	assert.equal(2, #list)
	assert.is_nil(list[1].world)
	assert.is_true(list[2].world)
end)

it("counts dungeon runs only, and gold and time for everything", function()
	local s = Stats.Compute(db, T + 2000, db.sessions and 1)
	assert.equal(1, s.runs)
	assert.equal(1, s.zones)
	assert.equal(1000, s.gold)
end)

it("keeps zone entries out of the hourly cap", function()
	local state = ns.Lockout.State(db, T + 2000, "Me")
	assert.equal(1, state.used)
end)

it("focuses on open world as a whole, with no records to clear", function()
	assert.equal("world", Run.Focus(db))
	assert.equal("Open World", ns.Data.Name("world", db))
	assert.is_true(Run.In(db.worldRuns[1], "world"))
	assert.is_false(Run.In(db.runs[1], "world"))
	assert.same({}, ns.Data.Route(db, "world"))
end)

it("never offers a zone as a dungeon", function()
	for _, d in ipairs(ns.Data.List(db)) do
		assert.is_false(ns.Farm.IsZone(d.key))
	end
end)

it("computes an older save exactly as before", function() -- Review Focus 3
	local old = { runs = {} }
	db = old
	clear(T)
	Run.Reset(old)
	clear(T + 600)
	local s = Stats.Compute(old, T + 5000)
	assert.equal(2, s.runs)
	assert.equal(0, s.zones)
	assert.equal(Run.Gold(old.runs[1]) + Run.Gold(old.open), s.gold)
	assert.equal(2, #Stats.Runs(old))
	assert.equal(2, ns.Lockout.State(old, T + 5000, "Me").used)
end)
```

- [ ] **Step 2: Run** `busted spec/FarmStats_spec.lua`. Expected: FAIL, `Stats.Runs` returns 1.
- [ ] **Step 3: Implement.** One merged, cached accessor in `src/Stats.lua` (`Stats.Closed(db)`: `db.runs` and `db.worldRuns` by `startAt`, rebuilt when `db.closedRev` changes) replaces each direct `db.runs` read in Stats; grep `Run.Dungeon(` and `Run.Focus(` across `src/` and move each comparison of a run's dungeon with the focus to `Run.In`. Leave `src/Run.lua`'s own `db.runs` reads alone.
- [ ] **Step 4: Run** `busted`. Expected: 0 failures.
- [ ] **Step 5: Commit** `feat: stats, names and the hourly cap know zone entries`.

---

### Task 5: Tracking in the game

**Files:**
- Modify: `src/Tracker.lua`, `src/Init.lua`, `src/Farm.lua` (`Farm.Coin`), `.luacheckrc`
- Test: `spec/Farm_spec.lua` (`Farm.Coin` only; the rest is proven in game)

**Interfaces:**
- Consumes: Tasks 2-4.
- Produces:
  - `Farm.Coin(split) -> copper`: the sum of a `Source.ClaimCoin` split's values; 0 for nil or an empty split.
  - `Tracker.CurrentZone() -> key, name`: outdoors only (`GetInstanceInfo` kind `"none"`). The zone-level map id as `"zone:<id>"` and its name; when the map cannot be read, `"zone:" .. name` from the zone text; nil, nil in an instance.
  - `Tracker.Outdoors() -> boolean`; `Tracker.StartFarm()`, `Tracker.StopFarm()`, `Tracker.ToggleFarm()`.

- [ ] **Step 1: Write the failing test**

```lua
it("counts only coin a loot window claimed", function() -- Review Focus 2
	assert.equal(0, Farm.Coin(nil))
	assert.equal(0, Farm.Coin({}))
	assert.equal(350, Farm.Coin({ mob = 300, box = 50 }))
end)
```

- [ ] **Step 2: Run** it. Expected: FAIL. Implement `Farm.Coin`; run again, PASS.
- [ ] **Step 3: Find the zone calls.** Grep `Interface/AddOns` (GatherMate2, Leatrix_Maps, NovaInstanceTracker) for `GetBestMapForUnit`, `GetMapInfo`, `parentMapID`, `mapType` and `GetRealZoneText`; use the pattern that walks up to the zone-level map. Every value goes through `ns.Plain` / `ns.Call`. Declare each API in `.luacheckrc`.
- [ ] **Step 4: Wire `Tracker.CheckZone`.** In a dungeon: `Farm.Away(db, now)` before the existing `Run.Enter` path. Outdoors: after the existing `Run.Leave` path, `Farm.Arrive(db, now, Tracker.CurrentZone())`. Both only when `Farm.On(db)`. Add `ns.Debug("farm zone", key, name)` when the zone changes.
- [ ] **Step 5: Route pickups.** One local helper decides the target for an event: the zone entry when `Farm.On(db)`, the player is outdoors, and the event is not a box that today's rule gives to the open dungeon run (`Run.Loot`'s box rule). For those events call the existing handler body through `Farm.Do` so it runs with the zone entry as `db.open`: the loot window handler (`LOOT_READY` / `LOOT_OPENED`), `CHAT_MSG_LOOT`, the gathering and Pick Pocket cast handlers, combat start and end, and death. Inside that path: skip `SawCopy`, and skip the junk registration at the `item.quality == 0 and run.inside` line when `run.world`.
- [ ] **Step 6: Coin.** In `OnMoney`, for a gain outdoors with a farm on and not at a merchant: take `Source.ClaimCoin`, and credit `Farm.Coin(split)` (not `delta`) through `Farm.Do(db, now, Run.Money, amount, false, split)`; credit nothing when it is 0, and `ns.Debug("farm coin ignored", ns.Coins(delta))`. Merchant money and dungeon coin are unchanged.
- [ ] **Step 7: Start, stop, idle, login.**
  - `Tracker.StartFarm()`: refuses in an instance ("Open world farming starts outdoors."); else `Farm.Start` and prints `Open world farming started in <zone>.`
  - `Tracker.StopFarm()`: `Farm.Stop`, then one line per entry, `<zone>: <money> in <duration>`, or `Open world farming stopped: nothing picked up.`
  - Idle: a 60-second `ns.After` loop while a farm is on calls `Farm.Idle`; when it returns entries, print `Open world farming stopped after 30 quiet minutes.` and the same per-zone lines.
  - `src/Init.lua`: after `Run.CloseStale` on load, `Farm.Login(db, now, char)`. `/stackin farm` calls `Tracker.ToggleFarm()`. `/stackin end` also stops the farm. `Tracker.NewSession` uses `Farm.EndSession` in place of `Run.EndSession`. `/stackin wipe` clears `db.farm` and `db.worldRuns`.
- [ ] **Step 8: Run** `luacheck .` and `busted`. Expected: 0 warnings, 0 failures.
- [ ] **Step 9: Commit** `feat: track pickups outdoors while a farm is on`.

---

### Task 6: The panel, the flag and the screens

**Files:**
- Modify: `src/View.lua` (`View.Panel`, `View.Runs`, `View.Career`, `View.Records`), `src/Farm.lua` (`Farm.Focus`, `Farm.Summary`), `src/UI.lua` (the flag at ~662-700), `src/Window.lua`
- Test: `spec/FarmStats_spec.lua`

**Interfaces:**
- Consumes: Tasks 2-5.
- Produces:
  - `Farm.Focus(db, outdoors) -> run | nil`: the zone entry when a farm is on, `outdoors`, and there is one; otherwise `db.open`. `View.Panel` draws this run (it takes `outdoors` from the caller; default false keeps every existing spec as is).
  - `Farm.Summary(db, now, sessionID) -> { gold, market, seconds, marketPerHour, buckets, gather, zones = { { key, name, gold, market, seconds, entries } } }`: every zone entry (of one session when given), zones largest market first; `buckets` as `Stats.NewBuckets` filled by `Stats.AddRunBuckets`; `marketPerHour` nil when `seconds` is 0.
  - `View.Runs` rows for a zone entry carry the zone's name and no clear or split columns.
  - `View.Career(db, now, "world")` returns the summary in the shape the Career tab draws, with no boss list.

- [ ] **Step 1: Write the failing tests**

```lua
it("sums open world by zone, largest first", function()
	-- Un'Goro 1000 copper over 700 s in two stays, Tanaris 500 copper over 200 s
	local s = ns.Farm.Summary(db, T + 5000)
	assert.equal(1500, s.gold)
	assert.equal(900, s.seconds)
	assert.equal("Un'Goro Crater", s.zones[1].name)
	assert.equal(1000, s.zones[1].market)
	assert.equal(2, #s.zones)
	assert.equal(1500, s.buckets.herb.market)
end)

it("draws the zone entry on the panel while farming outdoors", function()
	assert.equal(db.farm.run, ns.Farm.Focus(db, true))
	assert.equal(db.open, ns.Farm.Focus(db, false))
	local p = ns.View.Panel(db, T + 1000, "Me", true)
	assert.equal("UN'GORO CRATER", p.title) -- the zone's name in capitals, where a run shows "RUN 12"
end)

it("shows no clear records for open world", function()
	local r = ns.View.Records(db, T + 5000)
	assert.same({}, r.bosses or {}) -- use the fields View.Records really returns for clears and splits
end)
```

- [ ] **Step 2: Run** the file. Expected: FAIL on `Farm.Summary`.
- [ ] **Step 3: Implement** the model functions and the View changes. Where a test names a field by a comment, read the real field name in `src/View.lua` and assert on that.
- [ ] **Step 4: The flag** (`src/UI.lua`). On click and on tooltip, ask `Farm.Flag(ns.db, ns.Now(), ns.Tracker.Outdoors())`:
  - `"start"`: one click calls `ns.Tracker.StartFarm()`; tooltip `Start open world farming` with the line `Counts what you pick up out here, by zone.`
  - `"end"`: today's two-click path, unchanged.
  - `"none"`: today's "No session running." tooltip.
  The flag must be visible on the idle ledger panel; if it is hidden there today, show it.
- [ ] **Step 5: The window.** "Open World" appears once wherever dungeons are picked (the Career picker, and any other list built from `Data.List`), and its page draws `Farm.Summary`: totals, by source, what was gathered, then zones, then each zone's entries. Follow the layout of the existing Career and Runs tabs.
- [ ] **Step 6: Run** `luacheck .` and `busted`. Expected: 0 warnings, 0 failures.
- [ ] **Step 7: Commit** `feat: open world on the panel, the flag and the window`.

---

### Task 7: The value heat bar

**Files:**
- Modify: `src/Flavor.lua`, `src/UI.lua` (the loot bar's drawing and its click-to-cycle), `src/Theme.lua`, `spec/Flavor_spec.lua` (the adds-up loop)
- Test: `spec/Heat_spec.lua`

**Interfaces:**
- Produces:
  - `Flavor.ORDER` gains `"heat"` after `"hitters"`; `Flavor.TITLES.heat = "This run's pickups by value"`.
  - `Flavor.SEGMENTED = { source = true, rarity = true, type = true, sells = true, hitters = true }`: the views whose segments add up to `Run.Market(run)`. In `spec/Flavor_spec.lua` the loops that check a view adds up (lines ~44, 117, 125) run over these instead of `Flavor.ORDER`, and the assertion of `Flavor.ORDER`'s contents (line ~131) gains `"heat"` (and `"zones"` in Task 8). No other existing spec changes.
  - `Flavor.HEAT = { min = 100, max = 100000, cells = 24 }`.
  - `Flavor.HeatAt(copper) -> 0..1`: `log10(copper / min) / log10(max / min)`, clamped.
  - `Flavor.Heat(run) -> { cells = { [1..24] = 0..1 }, average = copper | nil, at = 0..1 | nil, count = n }`: each `run.loot` entry adds its `n` to the cell of its worth each (`w`, else `v`, else 0); heats are each cell's count over the fullest cell's; `average` is the sum of `wt` over the sum of `n`, nil with no items; `at = Flavor.HeatAt(average)`. Coin is left out.

- [ ] **Step 1: Write the failing tests**

```lua
it("places values on a fixed log scale from 1s to 10g", function()
	assert.equal(0, Flavor.HeatAt(100))
	assert.equal(0, Flavor.HeatAt(5))
	assert.equal(1, Flavor.HeatAt(100000))
	assert.equal(1, Flavor.HeatAt(2000000))
	assert.near(1 / 3, Flavor.HeatAt(1000), 1e-9)
	assert.near(2 / 3, Flavor.HeatAt(10000), 1e-9)
end)

it("heats the cells where pickups landed and marks the average", function()
	local run = { coin = 999, loot = {
		[1] = { n = 40, w = 1200, wt = 48000 },
		[2] = { n = 1, w = 200000, wt = 200000 },
	} }
	local h = Flavor.Heat(run)
	assert.equal(41, h.count)
	assert.equal(1, h.cells[9])            -- 12s: the fullest cell
	assert.equal(1 / 40, h.cells[24])      -- the epic, in the end cell
	assert.equal(0, h.cells[1])
	assert.near(248000 / 41, h.average, 1e-6)
	assert.near(Flavor.HeatAt(248000 / 41), h.at, 1e-9)
end)

it("is empty, not an error, for a run with no items", function()
	local h = Flavor.Heat({ coin = 500 })
	assert.equal(0, h.count)
	assert.is_nil(h.average)
	assert.equal(0, h.cells[12])
end)
```

(Cell of a value: `math.min(cells, math.floor(HeatAt(v) * cells) + 1)`; 1200 copper gives cell 9.)

- [ ] **Step 2: Run** `busted spec/Heat_spec.lua`. Expected: FAIL.
- [ ] **Step 3: Implement** the model, and make the `spec/Flavor_spec.lua` edits named above. `Flavor.Bar(run, "heat")` and `Flavor.Bar(run, "zones")` return `{}`: those two views are drawn from `Flavor.Heat` and `Flavor.Zones`.
- [ ] **Step 4: Draw it** (`src/UI.lua`). When the chosen view is `heat`, the bar is 24 equal cells coloured from `Theme` key `heatCool` to `heatHot` by each cell's heat (an unheated cell is the bar's empty colour), a thin marker at `at`, and the tooltip lists the scale ends, the average and the count. Add `heatCool` and `heatHot` to each of the three themes in `src/Theme.lua`, `heatHot` a red.
- [ ] **Step 5: Run** `luacheck .` and `busted`. Expected: 0 warnings, 0 failures. Then `sh scripts/standin/build.sh` must still build.
- [ ] **Step 6: Commit** `feat: value heat bar`.

---

### Task 8: The by-zone bar

**Files:**
- Modify: `src/Flavor.lua`, `src/UI.lua`, `src/Theme.lua`
- Test: `spec/Zones_spec.lua`

**Interfaces:**
- Consumes: `Stats.Runs(db, sessionID)`, `Run.Market`, `Run.Dungeon`, `Data.Name`.
- Produces:
  - `Flavor.ORDER` gains `"zones"` last; `Flavor.TITLES.zones = "This session by place"`; `Flavor.ZONES = 4`.
  - `Flavor.Zones(db, sessionID) -> segments`: one `{ key, label, colourKey, value }` per place (a zone or a dungeon, keyed by `Run.Dungeon`), `value` the sum of `Run.Market` of that session's runs there, largest first; the first four get `colourKey` `"place1"` .. `"place4"`, the rest fold into `{ key = "other", label = "Other", colourKey = "other" }`. The values add up to the session's market worth.

- [ ] **Step 1: Write the failing tests**

```lua
it("splits the session by where it was made, largest first", function()
	-- Maraudon 3000, Un'Goro 1000, Tanaris 500, all in session 1
	local bar = Flavor.Zones(db, 1)
	assert.equal("Maraudon", bar[1].label)
	assert.equal("place1", bar[1].colourKey)
	assert.equal("Un'Goro Crater", bar[2].label)
	local sum = 0
	for _, seg in ipairs(bar) do sum = sum + seg.value end
	assert.equal(Stats.Compute(db, T + 9000, 1).market, sum)
end)

it("folds the sixth place and beyond into other", function()
	-- six places, each worth less than the one before
	local bar = Flavor.Zones(db, 1)
	assert.equal(5, #bar)
	assert.equal("other", bar[5].key)
end)

it("is empty for a session with nothing in it", function()
	assert.same({}, Flavor.Zones({ runs = {} }, 1))
end)
```

- [ ] **Step 2: Run** `busted spec/Zones_spec.lua`. Expected: FAIL.
- [ ] **Step 3: Implement**, and add `place1` .. `place4` to `Theme.bar` in each theme. In `src/UI.lua` the `zones` view draws `Flavor.Zones(db, db.session and db.session.id)` with the existing segment drawing.
- [ ] **Step 4: Run** `luacheck .`, `busted`, and the stand-in build. Expected: clean.
- [ ] **Step 5: Commit** `feat: by-zone bar`.

---

### Task 9: Docs, install, and the in-game check

**Files:**
- Modify: `CHANGELOG.md` (`## [Unreleased]`), `README.md` ("What it tracks", the command list, the vision line that says dungeons only if there is one), `CLAUDE.md`

- [ ] **Step 1: `CHANGELOG.md`** lines: open world farming started by the flag or `/stackin farm`; the Open World summary; the value heat bar; the by-zone bar.
- [ ] **Step 2: `CLAUDE.md`** gotchas, short: zone entries live in `db.farm.run` and `db.worldRuns`, never in `db.open` or `db.runs`, and why; coin outdoors only from a loot claim; a zone entry is not a run in any count; the farm starts only by hand.
- [ ] **Step 3: Run** `powershell -File scripts/install.ps1`. Expected: 0 warnings, 0 failures, "Installed to ...".
- [ ] **Step 4: Hand the user this check list** (agents cannot run the game), and read `StackinDB.log` from the SavedVariables file after their reload before asking what they saw:
  1. `/reload`, stand in Un'Goro, click the flag: chat says farming started in Un'Goro Crater.
  2. Pick a herb and loot a mob with coin: the panel shows the zone, the herb under Herbalism, the coin counted.
  3. Turn in a quest or take mail with money: the total does not move (`farm coin ignored` in the log).
  4. Walk into Tanaris and back with no pickup there: no Tanaris entry. Pick one thing there: a Tanaris entry.
  5. `/reload` mid-farm: the entry and its time carry on.
  6. Enter a dungeon, leave, pick a herb at the door, go back in: the dungeon run carries on and the herb is the zone's.
  7. Click the bar through to the heat view and the by-place view.
  8. Two clicks on the flag: the session ends with one line per zone.
  Report honestly which of these were played and which were only installed.
- [ ] **Step 5: Commit** `docs: open world farming`.

---

## Notes for whoever executes this

- Work on a branch off `docs/open-world-design` (it carries the spec and sits on the Dire Maul fix); open a pull request into `main`.
- Tasks 1-4, 7's model and 8's model are fully covered by busted. Tasks 5 and 6's game wiring and all drawing are proven only by Task 9's check list.
- In Task 6 the records assertion names its field by a comment because the shape lives in `View.Records`; read it there and assert that the clear and split records are empty. That is the only place the plan leaves a name open.
