# Premium Motion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the glance panel feel alive on stream: a living live-run graph, boss loot cards, run landing moments, ribbons, kills counted per mob type, a session kickoff, and a panel size setting.

**Architecture:** Every rule that can be tested lives in a game-free module (`src/Card.lua`, `src/Landing.lua`, `src/Ribbon.lua`, plus additions to `Anim`, `Source`, `Run`, `Career`, `View`) with busted specs. `src/UI.lua` and `src/Chart.lua` only draw and animate, and are proven in game. Tracker feeds both.

**Tech Stack:** Lua 5.1, WoW: Forever client (Interface 16001), busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-18-premium-motion-design.md`

## Global Constraints

- Read `CLAUDE.md` first. Every file starts `local _, ns = ...`; no new globals; new `src/` files go in `OneMoreRun.toc` above `src\Init.lua`, and game-free ones also in `LoadModel` in `spec/helper.lua`, in .toc order.
- Events only through `ns.On`. Never register `COMBAT_LOG_EVENT_UNFILTERED`. Declare every new WoW API in `.luacheckrc` `read_globals`.
- Values from the game go through `ns.Plain` / `ns.Call` before compare, index or concat.
- New saved fields are optional; runs saved by older versions must still load (`nil` means "not set").
- Gold shown is `Run.Market`; never fold auction into `Run.Gold`. An "AH" tag marks a worth that came from an auction price.
- Wording: "RICHEST RUN", "over avg", never ranking words. Corpses looted are never called kills; kills come only from death events.
- With `db.hud.reduceMotion` on: no springs, sparks, slides, sweeps, bursts or eased rescale; colours, tags, the star, cards and ribbons still show.
- No OnUpdate runs while nothing moves. Sparks, tags, card rows and cards come from pools.
- Colours from the active theme (`src/Theme.lua`), quality colours as today.
- One line per player-facing change under `## [Unreleased]` in `CHANGELOG.md`.
- Tabs for indentation. Commits `feat:` / `fix:` / `test:` / `docs:` / `chore:`, ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Done means `luacheck .` and `busted` pass; then `powershell -File scripts/install.ps1`. Say plainly which tasks are installed but not yet played.
- Work in the worktree `C:\Coding\OneMoreRun-motion` (branch `docs/premium-motion-design`, rename to `feat/premium-motion` before the first code commit). Never switch branches in `C:\Coding\OneMoreRun`.

## Review Focus

1. **A reload mid-run or mid-session** must not replay a landing moment, a ribbon or the kickoff (`run.landed`, `db.session.kicked` are saved). Tests in Tasks 8 and 12.
2. **Saves from before this change** (no `run.bossLoot`, `run.landed`, `run.mobKills`, `db.hud.scale`, `db.hud.cardTime`, `db.hud.cardRow`, `db.career.milestones.kills`) load and draw with no error, and an upgrade cheers for nothing. Tests in Tasks 6, 8, 11.
3. **Two bosses in one area-loot window** (Rotgrip dragged to Gizlock) give two cards, each with only its own items and its own share of the coin. Test in Task 5.
4. **An item whose info arrives late** (`RecordItem` retries after 1 s) still lands on its boss's card while the card is up. Gone cards drop it silently. Covered by claiming the boss at the first call (Task 7 step).
5. **A dungeon with no route** (pickpocket or trash farm) or a run abandoned before every route boss dies never lands and never errors. Test in Task 8.

---

### Task 1: Kill probe (log only)

**Files:**
- Modify: `src/Tracker.lua` (event registration block near `ns.On("PLAYER_DEAD"`)
- Modify: `.luacheckrc` only if a new API is called

**Interfaces:**
- Produces: debug lines tagged `"death"` in `OneMoreRunDB.log`, read after the player's run. Nothing else.

- [ ] **Step 1: Create the branch.** In `C:\Coding\OneMoreRun-motion`: `git branch -m feat/premium-motion`.
- [ ] **Step 2: Register `UNIT_DIED` and `PARTY_KILL` through `ns.On`, inside the instance only** (`ns.db.open and ns.db.open.inside`). For each, `ns.Debug("death", event, ...)` with: each GUID argument passed through `ns.Plain` and reported as `"secret"` when that returns nil for a non-nil input, else the GUID's `ns.NpcID` and its kind prefix (`Creature`, `Pet`, `Player`); for `PARTY_KILL`, whether the attacker equals `UnitGUID("player")` or `UnitGUID("pet")` (through `ns.Call`). No counting, no UI.
- [ ] **Step 3: Verify.** Run `luacheck .` → 0 warnings; `busted` → all pass.
- [ ] **Step 4: Commit.** `git commit -m "chore: log death events in the instance to learn what the client gives"`.
- [ ] **Step 5: Install and hand to the player.** `powershell -File scripts/install.ps1`. Ask the player to play one full run and `/reload` (or log out) after it. Task 10 waits for that log; Tasks 2–9 and 12 go on meanwhile.

### Task 2: Panel size

**Files:**
- Modify: `src/Init.lua` (hud defaults), `src/UI.lua`, `src/Settings.lua`, `src/View.lua`, `CHANGELOG.md`
- Test: `spec/View_spec.lua`

**Interfaces:**
- Produces: `View.Scale(value) -> number` (clamped to 0.8..2.0, rounded to 0.05; nil or non-number → 1). `UI.SetScale(scale)`. Settings helper `SliderRow(pane, y, label, min, max, step, get, set, format) -> y` (Task 7 reuses it).

- [ ] **Step 1: Failing test.**

```lua
it("clamps and rounds the panel scale", function()
	assert.equal(1, View.Scale(nil))
	assert.equal(0.8, View.Scale(0.5))
	assert.equal(2, View.Scale(3))
	assert.equal(1.25, View.Scale(1.27))
end)
```

- [ ] **Step 2: Run** `busted spec/View_spec.lua` → FAIL (`Scale` is nil).
- [ ] **Step 3: Implement `View.Scale`; default `hud.scale = 1` in `src/Init.lua`; `UI.SetScale(scale)` in `src/UI.lua`.** The frame's top-left in screen pixels (`GetLeft() * GetEffectiveScale()`, same for top) must not move: read it, `SetScale`, re-anchor so that pixel stays, then save the position the way dragging does (`StopMovingOrSizing` path near line 264). Apply `View.Scale(db.hud.scale)` on build.
- [ ] **Step 4: `SliderRow` in `src/Settings.lua`** (a `Slider` frame styled like the other rows, value text on the right via `format`), and a "Panel size" row in `Contents.look`'s Panel section: 80–200 %, step 5, `format` → `"125%"`.
- [ ] **Step 5: Run** `luacheck .` and `busted` → pass.
- [ ] **Step 6: Changelog** "Panel size setting (80–200%); the panel keeps its top-left corner when resized." **Commit** `feat: panel size setting`.

### Task 3: Spring and approach helpers

**Files:**
- Modify: `src/Anim.lua` (pure top half)
- Test: `spec/Anim_spec.lua`

**Interfaces:**
- Produces: `Anim.Spring(pos, vel, target, dt) -> pos, vel, settled` (stiffness 180, damping 13, semi-implicit Euler; with `eps = max(1, |target| * 0.001)`, once `|target - pos| <= eps` and `|vel| <= eps` it returns `target, 0, true`). `Anim.Approach(cur, target, dt, rate) -> value` (exponential: `cur + (target-cur) * min(1, dt*rate)`; returns `target` once within 0.1 % of it). Default rate for scale: `Anim.SCALE_RATE = 7`.

- [ ] **Step 1: Failing tests.**

```lua
it("springs past the target once and settles on it", function()
	local pos, vel, done, over = 0, 0, false, false
	for _ = 1, 200 do
		pos, vel, done = Anim.Spring(pos, vel, 100, 1 / 60)
		if pos > 100 then over = true end
		if done then break end
	end
	assert.is_true(over)
	assert.is_true(done)
	assert.equal(100, pos)
end)

it("approaches a target and lands on it", function()
	local v = 10
	for _ = 1, 120 do v = Anim.Approach(v, 50, 1 / 60, 7) end
	assert.equal(50, v)
end)
```

- [ ] **Step 2: Run** `busted spec/Anim_spec.lua` → FAIL.
- [ ] **Step 3: Implement both in the pure half of `src/Anim.lua`.**
- [ ] **Step 4: Run** `busted` → pass. **Commit** `feat: spring and approach helpers for the graph`.

### Task 4: The live run on the mini graph

**Files:**
- Modify: `src/View.lua` (`View.Graph`), `src/Chart.lua`, `src/UI.lua` (`UI.Gained`, `DrawGraph`), `CHANGELOG.md`
- Test: `spec/View_spec.lua`

**Interfaces:**
- Consumes: `Anim.Spring`, `Anim.Approach`, `Anim.SCALE_RATE` (Task 3).
- Produces: on the panel model only, `g.live = { value = <Run.Market(open)>, started = <bool>, runID = <id> }` when the last point is the open run; `started` is true once the run has any loot or coin (`(run.itemCount or 0) > 0 or (run.coin or 0) > 0`). `Chart:Gain(amount, text)` (sparks + tag at the tip; `text` already formatted, e.g. `"+9g"`). `Chart:Land(tier, text)` is added in Task 8.

- [ ] **Step 1: Failing test** in `spec/View_spec.lua`: with an open run holding no loot, `View.Graph(db, now, nil, true).live` has `started == false` and `value == 0`; after `Run.Loot` of one item, `started == true` and `value == Run.Market(db.open)`; with no open run, `live == nil`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** in `View.Graph` (panel only). **Step 4: Run** `busted` → pass.
- [ ] **Step 5: Chart (mini style only), drawing the live tip separately from the base draw:**
  - Base `Draw` leaves out the open point's span when `g.live` is set; a live layer draws the span from the last closed point to the tip each frame with pooled segments (`Graph.Smooth` on those two points, `STEPS`).
  - Not `started`: the span is dashed at alpha 0.35 and the tip a hollow, muted dot.
  - The tip's displayed value follows `g.live.value` through `Anim.Spring`; the plot's `lo`/`hi` follow the model's through `Anim.Approach(…, Anim.SCALE_RATE)`; a frame where either moves re-lays the points (no new regions after pools warm). Stop the OnUpdate when both have settled.
  - Over the cap: tip at the top edge with the existing over marker; it pulses on each `Chart:Gain`.
  - First time per `runID` the displayed value reaches `g.avg`: the tip turns `theme.pos` and a glint runs along the average line from `s.L` to the tip in 1 s.
  - `Chart:Gain(amount, text)`: 5–7 spark textures from the tip (rise, drift, fade < 0.9 s) and a tag on a dark backing (alpha 0.75) floating up for 1.4 s.
  - Reduce motion: no spring, rescale, sparks or glint; the colour and the tag still show.
- [ ] **Step 6: UI.** In `UI.Gained`, when a merged chip amount is shown (the `Anim.Merge` result), also call `w.chart:Gain(amount, "+" .. Money(amount))` when the strip is shown.
- [ ] **Step 7: Run** `luacheck .` and `busted` → pass. **Changelog** "The graph's live run springs up with sparks and a +gold tag on each loot; the graph eases when it rescales." **Commit** `feat: living live run on the panel graph`.

### Task 5: Per-boss claims in Source

**Files:**
- Modify: `src/Source.lua`
- Test: `spec/Source_spec.lua`

**Interfaces:**
- Produces: `Source.ClaimItem(pool, now, itemID, count) -> kind, bossNpc` (second value only when `kind == "boss"`). `Source.ClaimCoin(...)` result gains `split.bosses = { [npc] = copper }` whenever `split.boss > 0`; its values add up to `split.boss`. Existing callers keep working (extra return and field are ignored).

- [ ] **Step 1: Failing tests** (Rotgrip 13596 and Gizlock 13601 both in `bosses`, one window):

```lua
it("names the boss an item came from", function()
	twoBossWindow(T)  -- item 17732 on Rotgrip; item 9999 on Gizlock; coin 300 Rotgrip, 100 Gizlock
	local kind, npc = Source.ClaimItem(pool, T + 1, 9999, 1)
	assert.equal("boss", kind)
	assert.equal(13601, npc)
end)

it("splits boss coin by boss", function()
	twoBossWindow(T)
	local split = Source.ClaimCoin(pool, T + 1, 400)
	assert.equal(300, split.bosses[13596])
	assert.equal(100, split.bosses[13601])
end)
```

- [ ] **Step 2: Run** `busted spec/Source_spec.lua` → FAIL.
- [ ] **Step 3: Implement.** In `Source.Add`, when `which == "boss"`, also keep `entry.byBoss[npc]` (items) and `pool.coin.byBoss[npc]` (coin); `Zero()` must not put `byBoss` into `Total`. `ClaimItem` takes a boss unit from the first `byBoss` entry with quantity left. `ClaimCoin` splits `split.boss` across `byBoss` in proportion, rounding so the parts add up exactly.
- [ ] **Step 4: Run** `busted` → pass. **Commit** `feat: loot claims remember which boss they came from`.

### Task 6: The boss card model

**Files:**
- Create: `src/Card.lua` (add to `OneMoreRun.toc` after `src\Source.lua`, and to `LoadModel`)
- Modify: `src/Init.lua` (defaults `hud.cardTime = 10`, `hud.cardRow = 10000`)
- Test: `spec/Card_spec.lua`

**Interfaces:**
- Produces:
  - `Card.New(npc, name) -> card`
  - `Card.AddItem(card, item, worth, count)` where `item` is the table `Run.Loot` gets (`id, name, quality, value, link`); `worth` is `Run.Worth(item)` (best of vendor and auction, one item).
  - `Card.AddCoin(card, copper)`
  - `Card.Rows(card, threshold) -> rows, total`: `rows` in order — every item `quality >= 2` (`kind = "item"`), then every `quality <= 1` stack with `worth * count >= threshold` (`kind = "valuable"`, `ah = worth > item.value`), then one `kind = "common"` row `{ n = <stacks>, value = <sum> }` if any, then `kind = "coin"` `{ value }` if any. Each row has `value` (copper). `total` is the sum of every row's `value`.
  - `Card.THRESHOLD = 10000`.

- [ ] **Step 1: Failing tests** in `spec/Card_spec.lua`:
  - a blue, a green, a white worth 12000 (auction), two whites worth 300 and 900, a grey worth 50, and 9400 copper → rows are `item, item, valuable(ah=true), common(n=3, value=1250), coin(9400)` and `total` equals the sum of the rows;
  - with `threshold = 7500` (75s) a white stack worth 2 × 4000 is `valuable`;
  - a card with only coin has one `coin` row; an empty card has no rows and `total == 0`.
- [ ] **Step 2: Run** `busted spec/Card_spec.lua` → FAIL. **Step 3: Implement.** **Step 4: Run** `busted` → pass. **Commit** `feat: boss card model`.

### Task 7: Boss cards on the panel

**Files:**
- Modify: `src/Tracker.lua` (`OnLootOpened`, `RecordItem`, `OnMoney`), `src/UI.lua`, `src/Settings.lua`, `CHANGELOG.md`

**Interfaces:**
- Consumes: `Source.ClaimItem` / `ClaimCoin` boss values (Task 5), `Card` (Task 6), `SliderRow` (Task 2).
- Produces: `UI.BossCard(npc, name)`, `UI.CardItem(npc, item, worth, count)`, `UI.CardCoin(npc, copper)`. A card is found by `npc`; calls for an `npc` with no card up do nothing.

- [ ] **Step 1: Tracker.** In `OnLootOpened`, for each corpse whose `npc` is a boss of the dungeon (`Data.Get(Run.Dungeon(db.open), db).bosses[npc]`), call `UI.BossCard(npc, name)` once per window (name from that table, else `Data.bosses[npc]`). `RecordItem` keeps the `bossNpc` from its first claim through its retry (pass it alongside `source`), and for a boss item calls `UI.CardItem` *instead of* `UI.Drop`; mob and other drops still go to `UI.Drop`. `OnMoney` calls `UI.CardCoin` for each entry of `split.bosses`. All through `ns.Protect`.
- [ ] **Step 2: UI.** Cards hang under the panel where the drop box is, newest on top, stacking with a 6 px gap; the drop box sits under the stack. Card: header (boss name in accent, total counting up with `Anim.Tween`), rows from `Card.Rows(card, db.hud.cardRow)` in order, each sliding in from 10 px right over 0.3 s, 0.38 s apart (rows added after the card opened slide in on arrival; rows re-sort only on the next arrival); quality colour for `item`, an "AH" tag on `valuable` with `ah`, muted text for `common` (`"+ 3 common"`), accent for `coin`. A 2 px line along the bottom shrinks over `db.hud.cardTime` seconds; hovering pauses it and holds the card; then the card fades out and the stack closes up. Obeys `db.hud.toasts`. Reduce motion: rows and the card appear and leave at once.
- [ ] **Step 3: Settings,** under the "Drop cards" switch in `Contents.look`: `SliderRow` "Boss card stays for" 4–30 s, step 1, `format` → `"10 s"`; a gold/silver amount row "Own row for whites and greys worth … or more" bound to `db.hud.cardRow` (built like `SoundRow`'s boxes, `ns.ParseAmount`). Change the switch's sub-text to "boss loot cards, and a card for blue, epic or valuable mob drops".
- [ ] **Step 4: Run** `luacheck .` and `busted` → pass.
- [ ] **Step 5: Changelog** "A card for each boss's loot under the panel: highlighted items, valuable whites, the rest folded into one line, and coin; how long it stays and the row threshold are in Settings." **Commit** `feat: boss loot cards`.

### Task 8: Run landing and its tiers

**Files:**
- Create: `src/Landing.lua` (toc after `src\Graph.lua`; `LoadModel`)
- Modify: `src/Run.lua` (`Run.BossLooted`, shape comment), `src/Tracker.lua`, `src/View.lua` (`View.Graph` star), `src/Chart.lua` (`Chart:Land`, star), `src/UI.lua`, `CHANGELOG.md`
- Test: `spec/Landing_spec.lua`, `spec/Run_spec.lua`, `spec/View_spec.lua`

**Interfaces:**
- Produces:
  - `Run.BossLooted(db, now, npc)`: sets `db.open.bossLoot[npc] = true` (creates the table).
  - `Landing.Ready(run, route) -> bool`: `route` non-empty, every route id killed (`Run.Killed`), and each either in `run.bossLoot` or `run.inside == false`.
  - `Landing.Tier(value, avg, sessionBest, richest) -> 0..3`: 3 if `richest` and `value > richest`; else 2 if `sessionBest` and `value > sessionBest`; else 1 if `avg` and `value >= avg`; else 0.
  - `Landing.Check(db, now, route) -> moment or nil`, `moment = { tier, value, avg, was }` (`was` = the beaten richest, tier 3 only). Only for the open run; nil unless `Landing.Ready`. Plays only when `run.landed == nil` (then any tier, even 0) or `tier > run.landed`; sets `run.landed = tier`.
  - Averages inside `Check`: `avg` = mean `Run.Market` of the open run's session's other runs; if none, of every other run of the same dungeon; nil if none. `sessionBest` = max of the session's other runs (nil if none). `richest` = max of every other run of the same dungeon (nil if none).
  - `View.Graph` panel model: `point.best = true` on the session's richest point from the session's second run on.
  - `Chart:Land(tier, text)`.

- [ ] **Step 1: Failing tests** in `spec/Landing_spec.lua`:
  - `Ready` false until every route boss is killed; false with a boss killed but not looted while inside; true once looted; true with it unlooted after `inside = false`; false for an empty route.
  - `Tier` cases: `(80, 50, 70, 75) → 3`; `(72, 50, 70, 75) → 2`; `(55, 50, nil, 90) → 1`; `(40, 50, nil, nil) → 0`; first run of a session `(55, nil, nil, nil) → 0`.
  - `Check`: first call after ready returns tier and sets `run.landed`; a second call returns nil; after more loot lifts the value from tier 1 to tier 2, returns tier 2 once; a lower tier never returns; a run loaded with `landed = 2` returns nil (reload).
  - First run of a session judged against the dungeon's other runs when the session has none.
  - A dungeon with no route: `Check` returns nil and does not error.
  - In `spec/Run_spec.lua`: `Run.BossLooted` with no open run does nothing; an old run without `bossLoot` reads as not looted.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** `Run.BossLooted` (and add `bossLoot`, `landed` to the shape comment) and `src/Landing.lua`. **Step 4: Run** `busted` → pass.
- [ ] **Step 5: View.Graph `point.best`** with a test (session of three closed runs → only the richest has `best`; a one-run session → none). Run, pass.
- [ ] **Step 6: Tracker** calls `Run.BossLooted` for each boss corpse in `OnLootOpened`. **UI**, on each rebuild: `Landing.Check(ns.db, now, Data.Route(ns.db, Run.Dungeon(ns.db.open)))`; on a moment call `w.chart:Land(tier, text)` with text `Money(value)` (0), `"+" .. Money(value - avg) .. " over avg"` (1), `"Session best " .. Money(value)` (2), `"Richest run " .. Money(value)` (3); tier 3 also queues the ribbon in Task 9 (until then, nothing more).
- [ ] **Step 7: Chart.** `Chart:Land`: tier 1, a ring grows from the point and fades over 0.6 s; tier ≥ 2, a star scales in with 8 rays fading over 0.9 s (tier 3 bigger: rays to 26 px); every tier floats its tag on a dark backing for 2.2 s. `point.best` draws a star that is clearly not the epic `STAR` icon (e.g. a four-point gold sparkle); a point can carry both. Reduce motion: no ring, scale or rays; the tag and star show.
- [ ] **Step 8: Run** `luacheck .`, `busted` → pass. **Changelog** "Each run gets a moment when its bosses are looted: over average, session best (a star that stays on the graph), or richest run." **Commit** `feat: run landing moments`.

### Task 9: Ribbons

**Files:**
- Create: `src/Ribbon.lua` (pure queue; toc after `src\Anim.lua`; `LoadModel`)
- Modify: `src/UI.lua`, `src/Init.lua` (`hud.ribbons = true`), `src/Settings.lua`, `CHANGELOG.md`
- Test: `spec/Ribbon_spec.lua`

**Interfaces:**
- Produces: `Ribbon.Push(state, r)` with `r = { text, detail, hold, big }`; `Ribbon.Next(state, now) -> r or nil` returns the next queued ribbon when none is showing or the one showing has passed `shownAt + hold + Ribbon.FADE` (`Ribbon.FADE = 0.5`), and marks it showing at `now`. `UI.Ribbon(r)` pushes and shows (respects `db.hud.ribbons`).

- [ ] **Step 1: Failing tests:** two pushes at once show one, the second only after the first's hold and fade; an empty queue returns nil; a push while idle shows at once.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → pass.
- [ ] **Step 5: UI.** The band: full panel width, across the rate/run lines, dark backing (alpha 0.9), 1 px accent rules above and below, text in small caps with letter spacing, `detail` muted after a " · ". Opens with fade plus vertical scale from 0 over 0.25 s, holds `hold`, fades. On open, play the header crest sweep (`w.shineAnim`). `big` also plays `ns.Sound.Play("chaching")` when sounds are on. Driven from the panel's existing tick (no new OnUpdate). Reduce motion: shows and hides without scale or sweep. The tier-3 landing (Task 8) now calls `UI.Ribbon({ text = "RICHEST RUN", detail = "was " .. Money(was), hold = 4 })`.
- [ ] **Step 6: Settings** switch "Ribbons" ("richest run, kill milestones and session start") in the Panel section.
- [ ] **Step 7: Run** `luacheck .`, `busted` → pass. **Changelog** "Ribbons across the panel for a richest run." **Commit** `feat: ribbons`.

### Checkpoint: read the kill probe

The player has played a run with Task 1 installed. Read `OneMoreRunDB.log` from the SavedVariables file (path in CLAUDE.md) and write down, for `UNIT_DIED` and `PARTY_KILL`: did each fire per death, were GUIDs readable inside, did creature ids match the mobs and bosses of the run, did one death fire one or both events, any repeats. Report this to the player. If GUIDs are secret inside, stop and bring the player a fallback (for example "the next corpse looted names the death") before Task 10. Otherwise record the counting rule (which event, dedupe window) in the comment block at the top of the Tracker kill code and go on.

### Task 10: Kills per mob type

**Files:**
- Modify: `src/Run.lua` (`Run.MobKill`, shape comment), `src/Tracker.lua` (replace the probe with counting), `src/Career.lua`, `src/View.lua` (`View.Career`, Runs tab tooltip), `src/Window.lua` (Career tab drawing), `CHANGELOG.md`
- Test: `spec/Run_spec.lua`, `spec/Career_spec.lua`, `spec/View_spec.lua`

**Interfaces:**
- Produces: `Run.MobKill(db, now, npc) -> bool` (adds to `db.open.mobKills[npc]` when the open run is inside and `npc` is not a boss of the run's dungeon; returns whether it counted). `Career.Compute` adds `c.mobs = { [npc] = { name, kills } }`, `c.mobKills`, `c.allKills = c.kills + c.mobKills` (`c.kills` stays boss kills). `View.Career` lists mobs under the bosses (name from `Data.mobs[npc]`, else `"Mob #<npc>"`) with two totals: "Bosses" and "All kills".

- [ ] **Step 1: Failing tests:** `Run.MobKill` counts per npc, ignores a route boss, does nothing outside or with no run; an old run without `mobKills` sums as 0 in `Career`; `allKills` = boss kills + mob kills; `View.Career` shows both totals and the mob rows sorted by kills.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** with the dedupe rule from the checkpoint. **Step 4: Run** → pass.
- [ ] **Step 5: Runs tab tooltip** gains a "Kills" line listing bosses, then mobs with counts ("2 Deeprot Stomper"). Test in `View_spec` on the run tooltip builder.
- [ ] **Step 6: Run** `luacheck .`, `busted` → pass. **Changelog** "Kills counted per mob type: the Career tab lists every mob with totals for bosses and all kills; a run's tooltip lists what it killed." **Commit** `feat: kills per mob type`.

### Task 11: Kill milestone ribbons

**Files:**
- Modify: `src/Career.lua`, `src/View.lua` (`MILESTONE` label), `src/UI.lua` (`CheckMilestones`), `CHANGELOG.md`
- Test: `spec/Career_spec.lua`

**Interfaces:**
- Consumes: `c.allKills` (Task 10), `UI.Ribbon` (Task 9).
- Produces: `Career.KillLevel(n) -> step or nil` (highest step ≤ n of: every 50 to 500, every 100 to 2,500, every 250 after); `Career.KillRound(step) -> bool` (500, 1000, and every multiple of 2500). `Career.Passed` also reports `{ key = "kills", level }` using `KillLevel` on `c.allKills`, with the same silent fill for a missing `seen.kills`.

- [ ] **Step 1: Failing tests:** `KillLevel(49) == nil`, `(50) == 50`, `(499) == 450`, `(520) == 500`, `(2599) == 2500`, `(2740) == 2500`, `(2750) == 2750`; `KillRound` true for 500, 1000, 2500, 5000, 7500 and false for 450, 1100, 2750; `Passed` with no `seen.kills` and 900 kills fills `seen.kills = 900` and reports nothing; then 1010 kills reports `{ key = "kills", level = 1000 }`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → pass.
- [ ] **Step 5: UI.** In `CheckMilestones`, a `kills` passage also calls `UI.Ribbon({ text = <n formatted with commas> .. " KILLS", detail = "all time", hold = round and 5 or 3, big = round })`. Other milestones stay chat-only.
- [ ] **Step 6: Run** `luacheck .`, `busted` → pass. **Changelog** "Kill milestone ribbons: every 50 kills to 500, every 100 to 2,500, then every 250." **Commit** `feat: kill milestone ribbons`.

### Task 12: Session kickoff

**Files:**
- Modify: `src/View.lua` (`View.Kickoff`, `View.Panel`), `src/UI.lua`, `src/Chart.lua` (ghost), `CHANGELOG.md`
- Test: `spec/View_spec.lua`

**Interfaces:**
- Consumes: `UI.Ribbon` (Task 9), landing state (`run.landed`, Task 8).
- Produces:
  - `View.Kickoff(db, now) -> k or nil` for the current session: `k = { title, last, ghost }`. `title` = `"SESSION " .. n .. " · " .. upper(dungeon name)` (`n` = the session's place among all sessions by `startAt`). `last` = `Money(rate) .. "/hr · " .. ns.Count(runs, "run")` for the previous session (best-of rate as Stats computes it), or `"first session"` when there is none. `ghost` = the previous session's panel graph model (`Graph.Points` with `panel = true`, its session) or nil.
  - `View.Panel` gains `p.kickoff = k` while the session has no landed run (no run of the session with `landed ~= nil` and no closed run); then `p.delta` is nil. Once a run has landed, `p.kickoff` is nil and the rate and delta show as today.
  - `db.session.kicked = true` once the kickoff ribbon has shown.

- [ ] **Step 1: Failing tests:** a session after a previous one → title `"SESSION 2 · MARAUDON"`, `last` from the previous session, `ghost` with its points; the first session ever → `last == "first session"`, `ghost == nil`; `View.Panel` shows `kickoff` and no `delta` until the open run has `landed` set, then `delta` as before.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → pass.
- [ ] **Step 5: UI.** While `p.kickoff`: the rate line shows muted "last session" + `last` (no percentage); "this run" reads "waiting for first loot" with a slow shimmer until `g.live.started`; the strip shows `ghost` as a dashed, faint (alpha 0.35) line labelled "last session" with the live tip over it, and fades the ghost out over 0.8 s when the session's own graph has two points. On entering for the session's first run and `not db.session.kicked`: `UI.Ribbon({ text = k.title, hold = 3.2 })` and set `kicked`. No ghost and a hidden strip on a first session. Reduce motion: no shimmer, the ghost is swapped without a fade.
- [ ] **Step 6: Run** `luacheck .`, `busted` → pass. **Changelog** "Each session starts with a kickoff: a session ribbon, last session's rate in place of -100%, and last session's graph as a ghost." **Commit** `feat: session kickoff`.

### Task 13: Install and hand over

- [ ] **Step 1:** `powershell -File scripts/install.ps1` → lint, tests and install succeed.
- [ ] **Step 2:** Tell the player what to do in game and what they should see, task by task (panel size slider; sparks and tag on loot; boss cards with two bosses together; a landing moment; a richest-run ribbon if earned; kill counts in Career; the kickoff on the next session's first entry). Say plainly that it is installed but not yet played, and that `/omr debug` shows each event.
- [ ] **Step 3:** Push the branch and open a PR into `main` only when the player asks.
