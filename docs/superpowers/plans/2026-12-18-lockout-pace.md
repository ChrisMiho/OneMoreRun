# Instance Lockout and Pace Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Count the 5-per-hour instance cap on the panel, with pips, a 12:00 rhythm bar and
a countdown, and record pace (cycle, waits, runs/hr) on Overview, Runs, the session list
and Records.

**Architecture:**
- `src/Lockout.lua` (pure, tested) works out the lockout state and session pace. It
  uses run start times plus two small new saved lists: `db.instances` (other dungeons)
  and `db.blocks` (cap messages).
- `src/Tracker.lua` feeds those lists.
- `src/View.lua` turns the results into text.
- `src/UI.lua` and `src/Window.lua` draw it.

**Tech Stack:** Lua 5.1, WoW Forever client (Interface 16001), busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-18-lockout-pace-design.md`. Approved mockup
(local, git-ignored): `.superpowers/mockups/pace-v1.html`.

## Global Constraints

- `LIMIT = 5`, `WINDOW = 3600`, `RHYTHM = 720` (`WINDOW / LIMIT`). The cap is per
  character, with no daily limit.
- A Maraudon entry is a run's `startAt` (with `run.char`). A corpse-run re-entry
  (`run.entries` > 1) never adds an entry.
- Other dungeons: `db.instances = { { at, char, name } }`. An entry counts only when the
  name differs from that character's last saved instance, or a reset was seen for that
  name since. Entries older than 2 × WINDOW are pruned.
- Blocks: `db.blocks = { { at, char } }`. Messages within 60 s of a character's last
  block are the same block. Blocks are kept, never pruned.
- A run "waited" when a block for its character falls in `(previousRun.startAt,
  run.startAt)` within its session. Waited = `run.startAt − first such block.at`.
- Cycle = the next run's `startAt` − this run's `startAt`, within the same session.
  The last run has none.
- runs/hr = the session's runs ÷ (`Stats.Compute(...).elapsed` / 3600).
- Older saves: `db.instances` and `db.blocks` default to `{}` through the `src/Init.lua`
  defaults.
- Wording is about rhythm and luck, never "slow". Labels: "next m:ss", "⧗ waited m:ss",
  "runs/hr", "avg cycle", "capped", "waited".
- No game calls in `Lockout.lua` / `View.lua`. Every new WoW global goes in
  `.luacheckrc` `read_globals`. New files go in `OneMoreRun.toc` above `src\Init.lua`.
  Lua is indented with tabs. Each player-facing change gets a line in `CHANGELOG.md`.
- Reduce motion: no hourglass drain animation and no flash. The pips still fill and the
  countdown still runs.
- Commits: `feat:` / `test:` / `fix:` / `docs:` prefixes, ending with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Alts:** two characters' entries interleaved. Each character's pips count only its
   own. Tested in Task 1 (`per character`).
2. **A corpse run mid-cap** (ghost walk-in) must not add a sixth entry or a cycle break.
   Tested in Task 1 (`re-entry does not count`).
3. **Older saves** with no `db.instances` / `db.blocks` (nil, before defaults apply in
   tests): no throw, no waits. Tested in Task 2 (`older saves`).
4. **The block message arrives several times** while the player retries the portal:
   one block, one wait. Tested in Task 1 (`blocks merge`).
5. **A session ending while capped** (the player logs off at 5/5): the countdown uses
   real time on the next login and reads "free" once past `nextAt`, never a negative
   time. Tested in Task 1 (`frees after an hour`), with Task 5's in-game check.

---

### Task 1: Lockout state

**Files:**
- Create: `src/Lockout.lua`
- Modify: `spec/helper.lua` (`LoadModel`: load `src/Lockout.lua` after `src/Stats.lua`),
  `OneMoreRun.toc` (`src\Lockout.lua` after `src\Stats.lua`), `src/Init.lua` (defaults
  `instances = {}`, `blocks = {}`, `lastInstance = {}`)
- Test: `spec/Lockout_spec.lua`

**Interfaces:**
- Consumes: `Stats.Runs(db, sessionID)`, run fields `startAt`, `char`, `session`.
- Produces: `ns.Lockout` with
  - `LIMIT`, `WINDOW`, `RHYTHM`;
  - `Lockout.Entries(db, char) -> { t, ... }`: ascending, from runs plus
    `db.instances`;
  - `Lockout.State(db, now, char) -> { used, capped, nextAt|nil, slots = { { at,
    freesAt, name } } }`. `slots` hold only entries with `freesAt > now`, oldest first.
    `nextAt` is `slots[1].freesAt` when `used >= LIMIT`. `name` is "Maraudon" or the
    instance's name;
  - `Lockout.Note(db, now, char, name) -> counted (bool)`;
  - `Lockout.Reset(db, name)`: a reset was seen for that instance name;
  - `Lockout.Block(db, now, char) -> isNew (bool)`;
  - `Lockout.Prune(db, now)`.

- [ ] **Step 1: Write the failing tests** in `spec/Lockout_spec.lua`. Build runs with
  `Run.Enter` / `Run.Leave` / `Run.Finish` (see `spec/Graph_spec.lua`), with tonight's
  start times as offsets of 0, 907, 1728, 2554 and 3330 s from a base T.
  - `tonight caps`: State at T+3400 has `used == 5`, `capped == true`, and
    `nextAt == T + 3600`.
  - `frees after an hour`: at T+3601, `used == 4`, `capped == false` and `nextAt == nil`.
    At T+20000, `used == 0`.
  - `per character`: runs by "Me" and "Alt" interleave, and each character's State
    counts only its own.
  - `re-entry does not count`: a ghost re-entry (`Run.Enter(db, t, "Me", true)` after
    `Run.Leave`) leaves `used` unchanged.
  - `other dungeons count once`:
    - `Note(db, t, "Me", "Scarlet Monastery")` returns true;
    - the same name again returns false;
    - after `Lockout.Reset(db, "Scarlet Monastery")` it returns true;
    - another name returns true;
    - each counted entry appears in State.
  - `blocks merge`: two `Block` calls 30 s apart give one entry, and the first returns
    true. A third, 120 s later, is new.
  - `prune`: an instance entry older than 7200 s is removed. Blocks stay.

- [ ] **Step 2: Run it to make sure it fails**

Run: `busted spec/Lockout_spec.lua`
Expected: FAIL. `ns.Lockout` is nil.

- [ ] **Step 3: Implement it in `src/Lockout.lua`**

Start with a header comment: the cap facts, and why entries come from run starts. Save
the last instance per character as `db.lastInstance[char] = name`. `Reset` clears the
name for every character. Guard the lists with `db.instances = db.instances or {}`, so a
nil from an older save in tests is safe.

- [ ] **Step 4: Run the tests and make sure they pass**

Run: `busted`, then `luacheck .`
Expected: all pass, 0 warnings.

- [ ] **Step 5: Commit**: `feat: count instances against the hourly cap`

### Task 2: Session pace

**Files:**
- Modify: `src/Lockout.lua`
- Test: `spec/Lockout_spec.lua`

**Interfaces:**
- Consumes: Task 1, `Stats.Compute(db, now, sessionID, { noLoot = true }).elapsed`,
  `Stats.Runs`.
- Produces: `Lockout.Pace(db, sessionID, now) -> { runs, perHour|nil, avgCycle|nil,
  capped (bool), blocks (n), waited (seconds), cycles = { [runID] = s }, waits =
  { [runID] = s } }`. `sessionID` nil means all sessions: cycles and waits are then
  worked out within each session, and perHour uses all-time elapsed.

- [ ] **Step 1: Write the failing tests**
  - `tonight's cycles`: cycles are 907, 821, 826 and 776 s, there's none for run 5, and
    `avgCycle == 832.5`.
  - `runs per hour`: `perHour == runs / (elapsed / 3600)`, with elapsed from
    `Stats.Compute` for the same session.
  - `waits`: a block at T+3500 for "Me" and run 6 starting at T+3800 → `waits[run6.id]
    == 300`, `capped == true`, `blocks == 1` and `waited == 300`. A block for "Alt" in
    the same gap adds no wait to "Me"'s run.
  - `cycles stay in their session`: there's no cycle across a session boundary.
  - `older saves`: with `db.blocks = nil` and `db.instances = nil`, Pace still works,
    with no waits and `capped == false`.

- [ ] **Step 2: Run it to make sure it fails**

Run: `busted spec/Lockout_spec.lua`
Expected: FAIL. `Lockout.Pace` is nil.

- [ ] **Step 3: Implement `Lockout.Pace`**

- [ ] **Step 4: Run the tests and make sure they pass**

Run: `busted`, then `luacheck .`
Expected: all pass, 0 warnings.

- [ ] **Step 5: Commit**: `feat: session pace from run starts and cap blocks`

### Task 3: Tracker feeds entries and blocks

**Files:**
- Modify: `src/Tracker.lua` (`Tracker.CheckZone`, the `CHAT_MSG_SYSTEM` handler, the
  header comment), `.luacheckrc` (`TRANSFER_ABORT_TOO_MANY_INSTANCES`), and the login
  path in `src/Init.lua` (call `Lockout.Prune`)

**Interfaces:**
- Consumes: `Lockout.Note`, `Lockout.Reset`, `Lockout.Block` and `Lockout.Prune`
  (Task 1).

- [ ] **Step 1: In `CheckZone`**, when not in Maraudon:
  - read `GetInstanceInfo()` through `pcall` and `ns.Plain`, as `InMaraudon` does;
  - if `kind` is "party" or "raid", call `Lockout.Note(db, now, Char(), name)`;
  - `ns.Debug("instance entry", name, counted)`;
  - then `Changed()`.
- [ ] **Step 2: In `CHAT_MSG_SYSTEM`:**
  - every `INSTANCE_RESET_SUCCESS` match (any instance name) also calls
    `Lockout.Reset(ns.db, instance)`;
  - when the text contains `TRANSFER_ABORT_TOO_MANY_INSTANCES` (a plain `find` with
    `plain = true`, after `ns.Plain`), call `Lockout.Block(ns.db, ns.Now(), Char())`,
    then `ns.Debug("too many instances")` and `Changed()`.
- [ ] **Step 3: Prune on login.** On `PLAYER_LOGIN` / `ADDON_LOADED` (wherever
  `src/Init.lua` applies defaults), call `Lockout.Prune(ns.db, ns.Now())`.
- [ ] **Step 4: Lint and run the tests**

Run: `luacheck .`, then `busted`
Expected: 0 warnings, all pass.

- [ ] **Step 5: Commit**: `feat: track other dungeon entries and cap messages`

### Task 4: View text for lockout and pace

**Files:**
- Modify: `src/View.lua` (`View.Panel`, `View.Overview`, `View.Runs`,
  `View.SessionInfo`, `View.Records`)
- Test: `spec/View_spec.lua`

**Interfaces:**
- Consumes: `Lockout.State`, `Lockout.Pace` and `Lockout.RHYTHM`.
- Produces:
  - **`p.lockout`** on the panel, for the character of `db.open`, or else of the
    latest run:
    - `{ used, capped, nextAt, pips = { { state = "used"|"free"|"drain", fill = 0..1 } }
      }`. Always 5 pips: the oldest used one is "drain", with
      `fill = (freesAt - now) / WINDOW`, then "used", then "free";
    - `tip = { title = "Instances this hour: n of 5", lines = { { left = "23:38:56
      Maraudon", right = "frees 00:38:56" } }, foot }`. The foot is "Next run allowed
      at hh:mm:ss" when capped, otherwise "This run m:ss of 12:00" when a run is open,
      otherwise nil.
  - **`p.rhythm`** when a run is open: `(now - run.startAt) / RHYTHM`, not clamped.
    The drawing caps it.
  - **`p.countdown`**: true when capped and either no run is inside or the open run is
    cleared. The panel then shows "next m:ss" in place of the timer.
  - **Overview `v.pace`** = `{ perHour = "5.4", avgCycle = "13:52", capped = "1x" or
    nil, waited = "4:30" or nil }`. The fields come from `Lockout.Pace`, with perHour to
    one decimal place. Leave it nil when the session has fewer than 2 runs.
  - **Runs rows** gain `cycle` (`ns.Duration`, or "-") and `waited`
    ("⧗ waited m:ss" or nil).
  - **SessionInfo labels** gain ", 5.4/hr" when the session has 2 or more runs, plus
    ", capped" when it has a block. Example: "Dec 17 23:38, 5 runs, 5.4/hr, capped".
  - **Records'** bestSession `sub` gains ", 5.4 runs/hr".

- [ ] **Step 1: Write the failing tests** (build tonight's five runs as in Task 1)
  - `panel lockout`:
    - at T+3400, `p.lockout.used == 5` and `capped`;
    - `pips[1].state == "drain"` with `fill` ≈ 200/3600;
    - `pips[2..5]` are "used";
    - `tip.foot == "Next run allowed at " .. os.date("%H:%M:%S", T+3600)`;
    - `p.countdown` is true once run 5 is cleared or left.
  - `panel rhythm`: with run 5 open, 360 s in → `p.rhythm == 0.5`.
  - `overview pace`: `v.pace.perHour` is the formatted runs/hr, and `avgCycle == "13:52"`.
  - `runs cycle and waited`: row cycles match `ns.Duration` of Task 2's cycles, the last
    is "-", and a waited run shows "⧗ waited 5:00".
  - `session label rate`: the label contains ", 5.4/hr" for a matching layout, and
    ", capped" only with a block.
  - `records best session pace`: the sub ends with " runs/hr".

- [ ] **Step 2: Run it to make sure it fails**

Run: `busted spec/View_spec.lua`
Expected: FAIL on the new tests.

- [ ] **Step 3: Implement the fields**

- [ ] **Step 4: Run the tests and make sure they pass**

Run: `busted`, then `luacheck .`
Expected: all pass, 0 warnings.

- [ ] **Step 5: Commit**: `feat: lockout and pace text for the panel and window`

### Task 5: Panel pips, rhythm bar and countdown

**Files:**
- Modify: `src/UI.lua` (`BuildHeader`, `Paint`, `Draw`, `Tick`, header comment),
  `CHANGELOG.md`

**Interfaces:**
- Consumes: `p.lockout`, `p.rhythm` and `p.countdown` (Task 4), `ns.Sound.Play("coin")`,
  `Anim.Reduced()` and `Anim.Flash`.

- [ ] **Step 1: Pips.** Add five 6 px round textures (masked like `Kit.Round`) in the
  header between the title and the timer.
  - A "used" pip is filled in `theme.accent2`.
  - A "free" pip is an outline: a 1 px ring at alpha 0.35.
  - A "drain" pip is filled from the bottom to `fill` (a second texture whose height is
    `fill × 6`).
  - When capped, all of them are amber (`1, 0.70, 0.28`).
  - Hovering the pips shows `GameTooltip` from `p.lockout.tip`.
  - They take no mouse when click-through is on.
- [ ] **Step 2: Rhythm rule.** Split `w.rule` into a 2 px track (the current colour at
  alpha 0.15) and a fill of width `INNER_RULE × min(rhythm, 1)`, plus a 1 px tick at the
  right end (12:00).
  - Under 1 the fill is `theme.accent`. At 1 and over it is `theme.muted`.
  - When capped the full rule is amber.
  - With no open run, the rule is drawn as before (solid accent).
- [ ] **Step 3: Countdown.**
  - When `p.countdown` is set, the timer shows "next " followed by
    `ns.Duration(nextAt - now)` in amber, and the tick is hidden.
  - The 1 s `Tick` updates it.
  - When `now >= nextAt`, the tick rebuilds the panel, flashes the pips (`Anim.Flash`,
    skipped with reduce motion), and calls `ns.Sound.Play("coin")` if
    `ns.db.sounds.on`. This happens only once per `nextAt`: keep it in `last`.
- [ ] **Step 4: Drain.** The drain fill is refreshed on the 1 s tick from the saved
  `freesAt` (no animation group), so reduce motion needs no special case beyond the
  flash.
- [ ] **Step 5: Changelog line** under `## [Unreleased]`: "Instance cap on the panel:
  five pips for the instances you've entered this hour, a 12:00 rhythm bar under the
  header, and a countdown to your next reset when you're capped. Pace (runs per hour,
  cycle and waits) on Overview, Runs, the session list and Records."
- [ ] **Step 6: Lint and run the tests**

Run: `luacheck .`, then `busted`
Expected: 0 warnings, all pass.

- [ ] **Step 7: Commit**: `feat: lockout pips, rhythm bar and countdown on the panel`

### Task 6: Pace on Overview, Runs and Records

**Files:**
- Modify: `src/Window.lua` (`Draw.overview`, `Draw.runs` / `RUN_COLUMNS` / `RunTip`,
  `Draw.records`)

**Interfaces:**
- Consumes: `v.pace`, row `cycle` / `waited`, and the Records sub (Task 4).

- [ ] **Step 1: Overview.** Under `OverviewHeader`, when `v.pace` is set, add one row:
  - "PACE" in `theme.accent2`, then "<perHour> runs/hr (cap 5)", "avg cycle <avgCycle>"
    and, when set, "capped <capped>" and "waited <waited>";
  - then five small pips matching the session's last State (reuse the colours; it
    doesn't need to be live);
  - the row is 16 px. Shift the rest down.
- [ ] **Step 2: Runs tab.**
  - Add a "Cycle" column after "Time". Make room by narrowing existing columns; keep the
    Gold column readable.
  - Show `waited` in amber after the run number.
  - `RunTip` gains the line "Cycle: <cycle> (run <time> + between <cycle − time>)" when
    both are known.
- [ ] **Step 3: Records.** No drawing change is needed if the sub string already carries
  the runs/hr. Check it fits, and shorten the date part if it doesn't.
- [ ] **Step 4: Lint and run the tests**

Run: `luacheck .`, then `busted`
Expected: 0 warnings, all pass.

- [ ] **Step 5: Commit**: `feat: pace on Overview, Runs and Records`

### Task 7: Install and in-game check

- [ ] **Step 1:** Run `powershell -File scripts/install.ps1`. Expected: lint and tests
  pass, and the addon is installed.
- [ ] **Step 2: Tell the user what to check.** It is installed, not yet played.
  1. `/reload`: the pips show this hour's entries. Hover them for the times.
  2. In a run: the rhythm rule fills toward the 12:00 tick.
  3. Hitting the cap:
     - the pips and rule turn amber;
     - "next m:ss" counts down;
     - the log has "too many instances" when the portal refuses you;
     - at 0, the pips flash and the coin sound plays.
  4. Overview's Pace line, the Runs tab's Cycle column and ⧗ waited, the session
     dropdown's rate, and Records' runs/hr.
  5. Entering another dungeon adds a pip. A corpse run does not.
