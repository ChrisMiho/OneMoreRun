# UI Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the panel's big table with a four-line glance panel, add a tabbed
window (Overview / Sources / Loot / Runs / Records) that replaces History, value every
item at the better of vendor and auction (after the 5% cut), add Mining, and add three
themes and animations.

**Architecture:** Numbers stay in testable files that make no game calls:
- `Run.lua` records the numbers.
- `Stats.lua` totals them.
- A new `View.lua` turns them into ready-to-draw tables for each screen.
- A new `Theme.lua` holds the palettes.

The drawing files only read those tables. They are `UI.lua` (the glance panel,
rewritten), `Window.lua` (the tabbed window, new) and `Anim.lua` (the tween driver and
animation helpers, new). Each data change is additive, and runs saved earlier still
load.

**Tech Stack:** Lua 5.1, WoW: Forever client (Interface 16001), busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-17-ui-redesign-design.md`. Read it first; this
plan does not repeat its tables (palettes, animation timings, tab contents).

## Global Constraints

- Every file starts `local _, ns = ...`. Share through `ns`. Create no new globals
  except frame names.
- Tabs for indentation. Lines are at most 120 characters (`.luacheckrc`).
- Add each WoW API to `.luacheckrc` `read_globals` when it is first used. New files
  go in `OneMoreRun.toc` above `src\Init.lua`, in this order:
  - `src\Util.lua`
  - `src\Data.lua`
  - `src\Run.lua`
  - `src\Source.lua`
  - `src\Stats.lua`
  - `src\Theme.lua`
  - `src\View.lua`
  - `src\Sound.lua`
  - `src\Tracker.lua`
  - `src\Junk.lua`
  - `src\Anim.lua`
  - `src\UI.lua`
  - `src\Window.lua`
  - `src\Settings.lua`
  - `src\Init.lua`
- `Run`, `Stats`, `Theme` and `View` take `db` and `now` as arguments and make no game
  calls. Add `Theme.lua` and `View.lua` to `LoadModel` in `spec/helper.lua`.
- Every API used in a drawing file must have a working example in an installed addon
  (`Interface/AddOns`). Wrap gradients in `pcall`, and guard `SetScaleFrom`. Never
  register `COMBAT_LOG_EVENT_UNFILTERED`.
- Text shown in game is ASCII only. The game font has no ▲ ▼ ✓ ✕ × −. Use these
  instead:
  - arrows: the textures `Interface\Buttons\Arrow-Up-Up` and `Arrow-Down-Up`;
  - a "done" tick: `Interface\RaidFrame\ReadyCheck-Ready`;
  - text: "x" and "-".
- `Run.Gold` stays vendor-only and is never mixed with auction prices. The figure
  shown is `Run.Market`.
- The auction cut is 5%: worth = `max(vendor, floor(ah * 0.95))`.
- Records qualify a session only when it lasts at least 1800 s and has at least 3
  runs.
- The default theme follows `UnitFactionGroup("player")`. `db.hud.theme` (nil means
  auto) overrides it.
- Before calling a task done, run `luacheck .` and `busted` and report their output.
  Commit messages use the `feat:` / `fix:` / `test:` / `docs:` prefixes and end with
  the attribution line. Work stays on branch `docs/ui-redesign-design` or a branch
  cut from it, never `main`.

## Review Focus

1. **An older save with no `loot`, `mine`, `casts.mine` or `by.mine`.** The window
   opens without errors, and the Loot tab falls back to `run.items`. A test is in
   Task 3.
2. **No runs at all (fresh install) and no live session.** `View.Panel` and every
   `View.*` tab returns an empty state, never nil arithmetic. A test is in Task 6.
3. **Destroying junk after looting.** `run.loot`, the buckets and `marketValue` still
   add up. A test is in Task 3.
4. **A fast-loot burst: 10 loot events inside 0.5 s.** One chip shows the merged
   amount, not ten. A test is in Task 7 (`Anim.Merge`).
5. **The open run sets a new best split.** The delta compares with the previous best
   (negative), not with itself (0). A test is in Task 5.

---

### Task 1: Item worth with the auction cut, and the bind type

**Files:**
- Modify: `src/Run.lua` (`Run.Worth`, `Run.AH_CUT`)
- Modify: `src/Tracker.lua` (`RecordItem`, pass `bind`)
- Test: `spec/Run_spec.lua`

**Interfaces:**
- Produces: `Run.AH_CUT = 0.95`. `Run.Worth(item) -> copper`, where
  `item = { value, ah, bind }`. `item.bind` is the raw `bindType` (1 = bind on pickup,
  4 = quest).

- [ ] **Step 1: Write the failing tests** in `spec/Run_spec.lua`:

```lua
describe("Run.Worth", function()
	it("takes the 5% auction cut before comparing", function()
		assert.equal(950, Run.Worth({ value = 100, ah = 1000 }))
		assert.equal(100, Run.Worth({ value = 100, ah = 105 }))   -- 99 after the cut
	end)
	it("is the vendor price with no auction price", function()
		assert.equal(100, Run.Worth({ value = 100 }))
		assert.equal(0, Run.Worth({}))
	end)
	it("ignores an auction price on a soulbound or quest item", function()
		assert.equal(100, Run.Worth({ value = 100, ah = 5000, bind = 1 }))
		assert.equal(0, Run.Worth({ value = 0, ah = 5000, bind = 4 }))
	end)
end)
```

- [ ] **Step 2:** Run `busted spec/Run_spec.lua`. Expected: FAIL (950 vs 1000).
- [ ] **Step 3:** Implement `Run.Worth` in `src/Run.lua` with the cut, flooring the
  result. Bind 1 or 4 returns the vendor price.
  - In `Tracker.RecordItem`, add `bind = bindType` to `item`.
  - The Sound note ("at auction") keeps using `Run.Worth`.
- [ ] **Step 4:** Run `busted`. Expected: PASS. Existing tests that assumed no cut
  must be updated to the cut value, not deleted.
- [ ] **Step 5:** Run `luacheck .`, then commit:
  `feat: value auction prices after the 5% cut`.

### Task 2: Gathering professions from one table, Mining added

**Files:**
- Modify: `src/Data.lua` (add `Data.gathering`)
- Modify: `src/Run.lua` (`Run.Gathered`, `Run.Loot`: any kind in `Data.gathering`)
- Modify: `src/Stats.lua` (`BUCKETS`, `LABELS`, `NewBuckets`, `RunBuckets`, `Compute`
  casts and gather, `Rows` profession rule)
- Modify: `src/Tracker.lua` (`OnSpellcast` loops over `Data.gathering`)
- Test: `spec/Run_spec.lua`, `spec/Stats_spec.lua`

**Interfaces:**
- Produces:
  - `Data.gathering`, an ordered list:

    ```lua
    { { key = "skin", spell = 8613, label = "Skinning", unit = "skin" },
      { key = "herb", spell = 2366, label = "Herbalism", unit = "herb" },
      { key = "mine", spell = 2575, label = "Mining", unit = "node" } }
    ```

  - `Data.Gathering(key) -> entry | nil`.
  - `Stats.BUCKETS = { "boss", "mob", "skin", "herb", "mine", "coin", "other" }`.
  - `Stats.LABELS.mine = "Mining"`. `Stats.LABELS.herb` becomes `"Herbalism"`.
  - `s.casts`, `s.gather` and `s.gathered` have a key for every gathering profession.

- [ ] **Step 1: Write the failing tests:**

```lua
it("files mined ore under mine and counts the node", function()
	Run.Enter(db, T, "Me", false)
	Run.Gathered(db, T + 5, "mine")
	Run.Loot(db, T + 6, { id = 2772, name = "Iron Ore", count = 2, value = 150, kind = "mine" })
	local run = db.open
	assert.equal(1, run.casts.mine)
	assert.equal(2, run.gather.mine["Iron Ore"])
	assert.equal(300, run.by.mine.items)
	local b = Stats.RunBuckets(run)
	assert.equal(300, b.mine.vendor)
	assert.equal(1, b.mine.count)
end)
it("loads a run saved before mining existed", function()
	local old = { id = 1, session = 1, startAt = T, endAt = T + 60, kills = {}, coin = 0, itemValue = 50,
		vendored = 0, spent = 0, itemCount = 1, quality = {}, items = {}, trash = {}, trashTotal = 0,
		pulls = 0, combat = 0, deaths = 0, casts = { skin = 1, herb = 0 }, gather = { herb = {}, skin = {} },
		by = { skin = { coin = 0, items = 50, market = 50, count = 1 } } }
	db.runs = { old }
	local s = Stats.Compute(db, T + 100)
	assert.equal(0, s.casts.mine)
	assert.equal(0, s.buckets.mine.vendor)
	assert.equal(50, s.buckets.skin.vendor)
end)
```

  Also adapt the existing "Rows" test: a `mine` row shows only when it is used or
  `known.mine` is set.

- [ ] **Step 2:** Run `busted`. Expected: FAIL (`casts.mine` nil).
- [ ] **Step 3:** Implement. `Run.Gathered` starts `run.casts` with a 0 for every
  `Data.gathering` key.
  - `Run.Loot` treats `item.kind` as a gathering kind when `Data.Gathering(kind)`
    exists. `run.gather[kind]` is created on demand.
  - `Stats.Compute` initialises `casts`, `gather` and `gathered` from
    `Data.gathering`, and tolerates a run whose `gather` table lacks a key.
  - `RunBuckets` sets `count` from `run.casts[key]` for each gathering key.
  - `Tracker.OnSpellcast` compares the cast's name against `SpellName(entry.spell)`
    for each entry.
  - `Stats.Rows` applies the "known or used" rule to every gathering key.
- [ ] **Step 4:** Run `busted`. Expected: PASS. Run `luacheck .`. Expected: no
  warnings.
- [ ] **Step 5:** Commit: `feat: count Mining as a gathering source`.

### Task 3: Per-item counts per run (`run.loot`)

**Files:**
- Modify: `src/Run.lua` (`Run.Loot`, `Run.Destroyed`, header comment on the shape)
- Modify: `src/Junk.lua:127` (pass the item id)
- Test: `spec/Run_spec.lua`

**Interfaces:**
- Produces:
  - `run.loot[itemID] = { name, q, n, v, w, b, k }`:
    - `name`, `q` (quality), `n` (count);
    - `v` (vendor each), `w` (worth each, from `Run.Worth`);
    - `b` (bind type or nil), `k` (gathering kind or nil).
  - `Run.Destroyed(db, now, count, value, worth, itemID)`. `itemID` is optional.

- [ ] **Step 1: Write the failing tests:**

```lua
it("keeps a count of every item, and the counts add up to the run", function()
	Run.Enter(db, T, "Me", false)
	Run.Loot(db, T + 1, { id = 4304, name = "Thick Leather", quality = 1, count = 3, value = 100, ah = 1000,
		kind = "skin" })
	Run.Loot(db, T + 2, { id = 4304, name = "Thick Leather", quality = 1, count = 2, value = 100, ah = 1000,
		kind = "skin" })
	Run.Loot(db, T + 3, { id = 9, name = "Junk", quality = 0, count = 1, value = 7, source = "mob" })
	local run, vendor, worth = db.open, 0, 0
	assert.same({ name = "Thick Leather", q = 1, n = 5, v = 100, w = 950, k = "skin" }, run.loot[4304])
	for _, e in pairs(run.loot) do vendor, worth = vendor + e.n * e.v, worth + e.n * e.w end
	assert.equal(run.itemValue, vendor)
	assert.equal(run.marketValue, worth)
end)
it("takes destroyed junk off the item counts", function()
	Run.Enter(db, T, "Me", false)
	Run.Loot(db, T + 1, { id = 9, name = "Junk", quality = 0, count = 3, value = 7, source = "mob" })
	Run.Destroyed(db, T + 2, 2, 7, 7, 9)
	assert.equal(1, db.open.loot[9].n)
	assert.equal(7, db.open.itemValue)
end)
it("destroys without an item id, as older callers do", function()
	Run.Enter(db, T, "Me", false)
	Run.Loot(db, T + 1, { id = 9, name = "Junk", quality = 0, count = 1, value = 7, source = "mob" })
	assert.has_no.errors(function() Run.Destroyed(db, T + 2, 1, 7, 7) end)
end)
```

- [ ] **Step 2:** Run `busted spec/Run_spec.lua`. Expected: FAIL (`run.loot` nil).
- [ ] **Step 3:** Implement. `run.loot` is created on demand, so older runs stay
  valid.
  - `Run.Destroyed` lowers `n`, and removes the entry at 0.
  - In `Junk.lua`, pass `item.itemID` as the 6th argument.
  - Update the shape comment at the top of `Run.lua`.
- [ ] **Step 4:** Run `busted` and `luacheck .`. Expected: PASS and clean.
- [ ] **Step 5:** Commit: `feat: record each item's count per run`.

### Task 4: Money and delta formatting

**Files:**
- Modify: `src/Util.lua` (add `ns.Gold`, `ns.Signed`, `ns.Pct`)
- Test: `spec/Util_spec.lua`

**Interfaces:**
- Produces:
  - `ns.Gold(copper, opts) -> string`, where `opts = { colour = bool, compact = bool }`:
    - copper of 100g or more: gold only;
    - 1g up to 100g: gold and silver;
    - under 1g: silver and copper;
    - `compact` and 10g or more: one decimal plus "g".
    - With `colour`, only the letters g/s/c are wrapped in `|cffffd100` / `|cffc7c7cf` /
      `|cffeda55f`.
  - `ns.Signed(seconds) -> "-0:12" | "+0:03"`.
  - `ns.Pct(ratio) -> "+6%" | "-12%"`, where ratio is new / old - 1.
  - `ns.Money` and `ns.Coins` stay as they are, for chat output.

- [ ] **Step 1: Write the failing tests:**

```lua
it("formats gold the way the panel shows it", function()
	assert.equal("142g", ns.Gold(1425000))
	assert.equal("36g 60s", ns.Gold(366000))
	assert.equal("45s 20c", ns.Gold(4520))
	assert.equal("0c", ns.Gold(0))
	assert.equal("11.4g", ns.Gold(114000, { compact = true }))
	assert.equal("9g 50s", ns.Gold(95000, { compact = true }))
	assert.equal("142|cffffd100g|r", ns.Gold(1425000, { colour = true }))
	assert.equal("-5g 00s", ns.Gold(-50000))
end)
it("signs deltas", function()
	assert.equal("-0:12", ns.Signed(-12))
	assert.equal("+1:03", ns.Signed(63))
	assert.equal("+6%", ns.Pct(0.06))
	assert.equal("-12%", ns.Pct(-0.124))
end)
```

- [ ] **Step 2:** Run `busted spec/Util_spec.lua`. Expected: FAIL.
- [ ] **Step 3:** Implement in `src/Util.lua`. Silver shows as two digits after gold,
  as `ns.Coins` already does.
- [ ] **Step 4:** Run `busted` and `luacheck .`. Expected: PASS and clean.
- [ ] **Step 5:** Commit: `feat: panel money and delta formatting`.

### Task 5: Stats for the new screens

**Files:**
- Modify: `src/Stats.lua`
- Test: `spec/Stats_spec.lua`

**Interfaces:**
- Consumes: `run.loot` (Task 3) and `Data.gathering` (Task 2).
- Produces:
  - `Stats.Rows(buckets, total, known)`: `share` is now `bucket.market / total`.
    Callers pass the best-of total (`s.market`). Each row gains
    `each = count > 0 and market / count or nil`.
  - `Stats.Compute` adds:
    - `s.avgMarket` (market per run) and `s.marketInsidePerHour`;
    - `s.loot[itemID] = { name, q, n, v, w, b, k }`, summed over runs. A run without
      `loot` contributes its `run.items` entries, with `w = Run.Worth(item)`;
    - `s.lootByKind[kind] = { [itemID] = true }`, the ids gathered with each
      profession, for the expandable rows.
  - `Stats.FindRun(db, runID) -> run | nil`.
  - `Stats.BestAt(db, bossID, excludeRunID) -> seconds | nil`: the fastest `kill.at`
    for that boss in any run other than `excludeRunID`.
  - `Stats.RECORD_MIN_TIME = 1800`, `Stats.RECORD_MIN_RUNS = 3`.
  - `Stats.Records(db, now)` returns:
    - `bestSession = { perHour, id, startAt, elapsed, char }`, best-of gold per
      wall-clock hour, qualifying sessions only;
    - `fastestClear = { time, runID, char }`;
    - `richestRun = { gold, runID, char }` (`Run.Market`);
    - `bestDrop = { id, name, q, w, times }`;
    - `fastestFight = { [bossID] = { fight, char } }`;
    - `lifetime = { gold, runs, elapsed }`;
    - `mostSkins = { count, runID, char }`.
    - A session's `char` is the `char` of its first run.

- [ ] **Step 1: Write the failing tests** (use the existing `clear` helper):

```lua
it("shares and each are of the best-of figure", function()
	clear(T, 240, 5000)
	local s = Stats.Compute(db, T + 300)
	local byKey = {}
	for _, row in ipairs(Stats.Rows(s.buckets, s.market, {})) do byKey[row.key] = row end
	assert.equal(5000 / s.market, byKey.coin.share)
	assert.equal(s.buckets.boss.market / s.buckets.boss.count, byKey.boss.each)
end)
it("best split ignores the run being compared", function()
	clear(T, 240, 0)              -- Gizlock at 50
	Run.Enter(db, T + 600, "Me", false)
	Run.BossKill(db, T + 640, GIZLOCK, "Tinkerer Gizlock", route) -- 40, a new best
	assert.equal(50, Stats.BestAt(db, GIZLOCK, db.open.id))
	assert.equal(40, Stats.BestAt(db, GIZLOCK))
end)
it("records only count sessions of 30 minutes and 3 runs", function()
	clear(T, 240, 900000)         -- one rich short session
	local r = Stats.Records(db, T + 400)
	assert.is_nil(r.bestSession)
	assert.equal(1, r.lifetime.runs)
	assert.equal(1, r.richestRun.runID)
end)
it("totals loot, falling back to notable items for old runs", function()
	clear(T, 240, 0)              -- the clear helper loots a Blue Sword (id 20)
	db.runs[1].loot = nil         -- as if saved before run.loot existed
	local s = Stats.Compute(db, T + 300)
	assert.equal(1, s.loot[20].n)
	assert.equal(10000, s.loot[20].w)
end)
it("is empty, not nil, with no runs", function()
	local r = Stats.Records(db, T)
	assert.equal(0, r.lifetime.runs)
	assert.is_nil(r.fastestClear)
end)
```

- [ ] **Step 2:** Run `busted spec/Stats_spec.lua`. Expected: FAIL.
- [ ] **Step 3:** Implement.
  - `Records` calls `Stats.Sessions(db, now)` for the session figures.
  - "Most skins" uses `run.casts.skin`.
  - The best drop is the highest `w` in `s.loot` across all time. `times` is the
    number of runs it appeared in.
- [ ] **Step 4:** Run `busted` and `luacheck .`. Expected: PASS and clean.
- [ ] **Step 5:** Commit: `feat: stats for sources, loot, splits and records`.

### Task 6: Themes and view models

**Files:**
- Create: `src/Theme.lua`, `src/View.lua`
- Modify: `OneMoreRun.toc`, `spec/helper.lua` (`LoadModel` loads both, after
  `Stats.lua`)
- Modify: `src/Data.lua` (add `Data.mobs = { [npcID] = name }` for Maraudon trash;
  ids from DBM-Party-Vanilla or the user's saved `trash` keys, read-only)
- Test: `spec/Theme_spec.lua`, `spec/View_spec.lua`

**Interfaces:**
- Produces in `Theme.lua`:
  - `Theme.ORDER = { "neutral", "horde", "alliance" }`.
  - `Theme.LABELS = { neutral = "Maraudon Crystal", horde = "Horde", alliance = "Alliance" }`.
  - `Theme.Key(db, faction) -> key`: `db.hud.theme` if valid, else "horde" or
    "alliance" by faction, else "neutral".
  - `Theme.Get(key)` returns colours: `bg, panel, accent, accent2, text, muted, pos,
    neg, hdr1, hdr2`, and `bar = { boss, mob, skin, herb, mine, coin, other }`. Each
    is `{ r, g, b }` in 0..1, converted from the spec's hex values. `other` is the
    `muted` colour.
  - `crest = { texture, coords }`.
  - `Theme.Hex("FFD100") -> 1, 0.819, 0`.
- Produces in `View.lua` (every function returns plain tables and strings, already
  formatted with `ns.Gold`):
  - `View.Panel(db, now)` returns:
    - `runID` (nil with no open run), `timer`, `cleared` (bool);
    - `perHour`, and `delta = { pct, up }` (session best-of per hour against
      all-time);
    - `runGold`, and `est` (true when `Run.Market(run) > Run.Gold(run)`);
    - `split = { name, at, delta, ahead }` (last kill against
      `Stats.BestAt(..., run.id)`, or the next route boss's best when there is no
      kill yet);
    - `bar = { { key, value, colourKey } }` and `vendorOnly`.
    - With no runs, it returns `{ empty = true }`. With runs but no open run (outside
      Maraudon), `runID` is nil and only `perHour` and `delta` are filled: the
      panel shows the session line only.
  - `View.SessionList(db, now) -> { { id, label } }`: newest first, plus
    `{ id = "all", label = "All time" }`.
  - `View.DefaultSession(db, now) -> id`: the live session, else the latest, else
    "all".
  - `View.Overview(db, now, sessionID)`, `View.Sources(db, now, sessionID, known)`,
    `View.Loot(db, now, sessionID)` and `View.Runs(db, now, sessionID)`: one table per
    tab, holding what the spec's tab lists. `sessionID == "all"` means all runs.
  - `View.Records(db, now)`.
  - `View.ShareLine(db, now, sessionID) -> string`, at most 255 characters, e.g.
    `"OneMoreRun: 142g/hr over 2:14:05, 7 runs, best clear 12:41 (est. AH prices)"`.
  - Sources expand rows:
    - boss: `{ name, kills, avgFight, bestFight }`. This differs from the spec,
      which asks for gold per boss: loot is only attributed to "boss" as a whole
      (`src/Source.lua`), so per-boss gold is not recorded. Recording it is a
      separate change.
    - mob: `{ name = Data.mobs[npc] or ("Mob #" .. npc), count }`;
    - gathering kinds: `{ name, n, gold }` from `s.loot` filtered by `k`.

- [ ] **Step 1: Write the failing tests** (`spec/Theme_spec.lua`):

```lua
it("follows the faction until a theme is chosen", function()
	assert.equal("horde", Theme.Key({ hud = {} }, "Horde"))
	assert.equal("alliance", Theme.Key({ hud = {} }, "Alliance"))
	assert.equal("neutral", Theme.Key({ hud = {} }, nil))
	assert.equal("neutral", Theme.Key({ hud = { theme = "neutral" } }, "Horde"))
	assert.equal("horde", Theme.Key({ hud = { theme = "bogus" } }, "Horde"))
end)
it("has every colour in every theme", function()
	for _, key in ipairs(Theme.ORDER) do
		local t = Theme.Get(key)
		for _, k in ipairs({ "bg", "panel", "accent", "accent2", "text", "muted", "pos", "neg" }) do
			assert.is_number(t[k][1], key .. "." .. k)
		end
		for _, k in ipairs(ns.Stats.BUCKETS) do assert.is_table(t.bar[k], key .. ".bar." .. k) end
	end
end)
```

  `spec/View_spec.lua` (reuse a `clear` helper like the one in Stats_spec):

```lua
it("is an empty state with no runs", function()
	local db = { runs = {} }
	assert.is_true(View.Panel(db, T).empty)
	assert.equal("all", View.DefaultSession(db, T))
	assert.has_no.errors(function()
		View.Overview(db, T, "all"); View.Sources(db, T, "all", {}); View.Loot(db, T, "all")
		View.Runs(db, T, "all"); View.Records(db, T)
	end)
end)
it("shows the open run's split against the previous best", function()
	clear(T, 240, 0)
	Run.Enter(db, T + 600, "Me", false)
	Run.BossKill(db, T + 640, GIZLOCK, "Tinkerer Gizlock", route)
	local p = View.Panel(db, T + 650)
	assert.equal("-0:10", p.split.delta)
	assert.is_true(p.split.ahead)
end)
it("puts the run's gold in the bar, adding up to the run", function()
	clear(T, 240, 5000)
	local p, sum = View.Panel(db, T + 250), 0
	for _, seg in ipairs(p.bar) do sum = sum + seg.value end
	assert.equal(ns.Run.Market(db.open), sum)
end)
it("keeps the share line to one chat message", function()
	clear(T, 240, 5000)
	assert.is_true(#View.ShareLine(db, T + 300, View.DefaultSession(db, T + 300)) <= 255)
end)
```

- [ ] **Step 2:** Run `busted`. Expected: FAIL (modules missing).
- [ ] **Step 3:** Implement both files, add them to the `.toc` and to `LoadModel`, and
  fill in `Data.mobs`.
- [ ] **Step 4:** Run `busted` and `luacheck .`. Expected: PASS and clean.
- [ ] **Step 5:** Commit: `feat: themes and view models for the panel and window`.

### Task 7: Animation helpers

**Files:**
- Create: `src/Anim.lua` (add it to the `.toc`; the pure functions are loaded in
  tests by `LoadAddonFile("src/Anim.lua", ns)`)
- Modify: `.luacheckrc` (`CreateColor` and any new API)
- Test: `spec/Anim_spec.lua`

**Interfaces:**
- Produces, pure (no game calls at load or when called):
  - `Anim.EaseOut(p) -> 0..1`, cubic.
  - `Anim.Merge(state, now, amount, key) -> show | nil`. `state` is a table the
    caller keeps. Amounts that arrive within `Anim.CHIP_GAP = 0.5` s of the last
    chip are added up, and `Anim.Flush(state, now)` returns the merged
    `{ amount, key }` once the gap has passed. `key` is the source of the largest
    part.
- Produces, game-side (frames are created on first use, never at load):
  - `Anim.Tween(fontString, from, to, seconds, format)`: one shared OnUpdate frame;
    with reduce motion it sets the value at once.
  - `Anim.Pulse(frame)`, `Anim.Flash(region, r, g, b)` and
    `Anim.FadeIn(frame, seconds, dy)`: built from AnimationGroups, following
    `DoesItDie/Display.lua` and `LaguneXP/Notify.lua`.
  - `Anim.Gradient(texture, "VERTICAL", c1, c2)`: tries `SetGradient` with
    `CreateColor`, then `SetGradientAlpha`, then a flat `c2`.
  - `Anim.Reduced() -> bool`, from `ns.db.hud.reduceMotion`.

- [ ] **Step 1: Write the failing tests:**

```lua
it("eases out", function()
	assert.equal(0, Anim.EaseOut(0)); assert.equal(1, Anim.EaseOut(1))
	assert.is_true(Anim.EaseOut(0.5) > 0.5)
end)
it("merges a fast-loot burst into one chip", function()
	local st, shown = {}, 0
	for i = 0, 9 do
		if Anim.Merge(st, 100 + i * 0.04, 1000, "mob") then shown = shown + 1 end
	end
	assert.equal(1, shown)                         -- the first shows at once
	local rest = Anim.Flush(st, 100.9)
	assert.same({ amount = 9000, key = "mob" }, rest)
	assert.is_nil(Anim.Flush(st, 101.5))
end)
```

- [ ] **Step 2:** Run `busted spec/Anim_spec.lua`. Expected: FAIL.
- [ ] **Step 3:** Implement `src/Anim.lua`.
- [ ] **Step 4:** Run `busted` and `luacheck .`. Expected: PASS and clean.
- [ ] **Step 5:** Commit: `feat: animation helpers`.

### Task 8: The glance panel

**Files:**
- Modify: `src/UI.lua` (rewrite. Keep `UI.Button`, `Place`, the drag-and-pin
  behaviour and `UI.ResetPosition`. Remove `UI.Lines`, `UI.CompactLines` and
  `UI.SetCompact`)
- Modify: `src/Tracker.lua` (call `UI.Gained(key, amount)` after `Run.Loot` /
  `Run.Money`, and `UI.Drop(item, worth)` for quality 3 or higher or
  `worth * count >= Run.KEEP_WORTH`)
- Modify: `.luacheckrc`

**Interfaces:**
- Consumes: `View.Panel`, `Theme.Key`/`Theme.Get`, `Anim.*` and `ns.Gold`.
- Produces:
  - `UI.Refresh()`, `UI.Show()`, `UI.Hide()`, `UI.Toggle()` and
    `UI.ResetPosition()`, all as before.
  - `UI.ApplyTheme()`: repaints with the 0.3 s fade.
  - `UI.Gained(key, amount)` and `UI.Drop(item, worth)`.
  - `UI.SetLocked(bool)` and `UI.SetClickThrough(bool)`.

This task has no unit tests: the numbers come from `View.Panel` (tested in Task 6).

- [ ] **Step 1:** Build the four lines from the spec, about 250 px wide.
  - **Line 1:** the crest from `Theme.Get().crest`, round-masked for neutral; "MARAUDON
    - RUN n"; the timer (with a tick texture when cleared); three 14 px icon buttons
    with tooltips: Reset instance (`Tracker.ResetInstance`), Open window
    (`ns.Window.Toggle`) and Settings (`ns.Settings.Toggle`).
  - **Idle shimmer:** a shine across the crest every 30 s, only when
    `db.hud.shimmer` is set (off by default) and motion is not reduced.
  - **Line 2:** per hour at size 22, with the arrow texture and `delta.pct` coloured
    pos or neg.
  - **Line 3:** run gold, a small "est" when `est` is set, and the split.
  - **Line 4:** a segmented bar made of one texture per segment, widths from
    `bar[i].value`. On hover, a GameTooltip lists each segment, then vendor-only.
  - **Empty state:** "OneMoreRun - waiting for a run".
- [ ] **Step 2:** Add the animations, all off with reduce motion except those the
  spec keeps:
  - `UI.Gained` uses `Anim.Merge`/`Flush` (a 0.5 s ticker), a chip in the source's
    colour floating up, `Anim.Pulse` and a bar shine;
  - the gold numbers use `Anim.Tween`;
  - a new split flashes;
  - `UI.Drop` shows a toast under the panel for 4 s when `db.hud.toasts`, with a
    round-masked icon from `GetItemIcon` or `GetItemInfo` (whichever an installed
    addon uses).
  - Lock the panel by stopping drag; click-through is `EnableMouse(false)` on the
    body.
- [ ] **Step 3:** Run `luacheck .` and `busted`. Expected: clean and PASS.
- [ ] **Step 4:** Commit: `feat: glance panel with themes and animation`.

### Task 9: The tabbed window

**Files:**
- Create: `src/Window.lua` (frame name `OneMoreRunWindow`, in `UISpecialFrames` so
  Escape closes it)
- Delete: `src/History.lua` and its `.toc` line. Move any `History.Content` test into
  `spec/View_spec.lua` against `View.Runs`.
- Modify: `OneMoreRun.toc`, `.luacheckrc` (`UIDropDownMenu_*` or `MenuUtil`, and
  `ChatFrame_OpenChat`, whichever is used)

**Interfaces:**
- Consumes: `View.SessionList`, `View.DefaultSession`, `View.Overview`,
  `View.Sources`, `View.Loot`, `View.Runs`, `View.Records`, `View.ShareLine`,
  `Theme` and `Anim`.
- Produces: `ns.Window.Toggle()`, `ns.Window.Refresh()` and `ns.Window.ApplyTheme()`.

- [ ] **Step 1:** Build the window, about 560 px wide.
  - **Header:** crest, session dropdown, length and runs, "Prices from Auctionator".
  - **Tab strip:** an accent2 underline marks the active tab. The last tab is saved
    in `db.hud.tab`.
  - **Panes:** five, built lazily, with a 0.25 s fade-in on change.
  - **Footer:** "Values: best of vendor / auction"; Share to chat
    (`ChatFrame_OpenChat(View.ShareLine(...))`, which never sends); Start new session
    (`Tracker.NewSession`); Settings.
- [ ] **Step 2:** Lay out each pane from its `View` table, as the spec's tab list
  describes:
  - Overview: tiles, the two-row split timeline, and a bar per run.
  - Sources: rows that expand on click.
  - Loot: the top items with "auction" / "vendor" / "vendor (soulbound)", from
    `b` and `w > v`; the quality bar; and cash in hand.
  - Runs: a table, with the best run badged and the open run marked.
  - Records: a 2x4 grid.
  - Every pane shows "No runs yet: walk into Maraudon to start" when it is empty.
- [ ] **Step 3:** Run `luacheck .` and `busted`. Expected: clean and PASS.
- [ ] **Step 4:** Commit: `feat: tabbed window replaces History`.

### Task 10: Settings, commands, docs, install

**Files:**
- Modify: `src/Init.lua`:
  - `hud` defaults gain `theme = nil`, `reduceMotion = false`, `locked = false`,
    `clickThrough = false`, `toasts = true`, `shimmer = false`, `tab = "ov"`. `compact` is ignored.
  - Add `/omr reset`.
  - `/omr full` and `/omr history` open the window. Drop `/omr mini`.
  - Update `Help()`.
- Modify: `src/Settings.lua`:
  - A theme selector: Auto / Neutral / Horde / Alliance, as four checkboxes acting
    as radio buttons, using the existing `Check` helper.
  - Reduce motion, Lock panel, Click-through, Drop pop-ups and Crest shimmer. Each calls
    `UI.ApplyTheme` / `UI.Refresh` / `Window.ApplyTheme`.
- Modify: `CLAUDE.md` (Gotchas, as the spec's "What changes in the repo" says),
  `CHANGELOG.md` (Unreleased lines: panel, window, themes, Mining, the 5% cut,
  `/omr reset`) and `README.md` (the command list).

- [ ] **Step 1:** Make the changes above.
- [ ] **Step 2:** Run `luacheck .` and `busted`. Expected: clean and PASS.
- [ ] **Step 3:** Run `powershell -File scripts/install.ps1`. Expected: lint and tests
  pass and the addon is copied into the game.
- [ ] **Step 4:** Commit: `feat: theme and motion settings, /omr reset, docs`.
- [ ] **Step 5:** Tell the user it is installed, not yet played, and what to check in
  game:
  - each theme;
  - the chips during a fast-loot burst;
  - every tab, a Sources row expanding, and Share to chat;
  - Reset instance from the panel;
  - a `/reload` with old runs present.
  - `/omr debug` shows the events.
