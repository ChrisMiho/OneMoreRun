# Career Tab Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A fifth window tab, Career, with all-time farming totals, the Blade hunt and milestones.

**Architecture:** A new pure module `src/Career.lua` (no game calls) computes the career
figures and milestones from the saved runs; `View.Career` turns them into display text;
`Draw.career` in `src/Window.lua` places it. The milestone cheer is checked from the
panel's tick in `src/UI.lua`.

**Tech Stack:** Lua 5.1, WoW Forever (Interface 16001), busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-18-career-tab-design.md`

## Global Constraints

- No game calls in `src/Career.lua` or `src/View.lua`; `db` and `now` are arguments.
- Extra mobs are "corpses looted", never kills.
- Gold shown is `Run.Market`; "est" when it exceeds `Run.Gold`.
- `db.career` is new and optional: older saves (nil) load without error or cheer.
- New file goes in `OneMoreRun.toc` above `src\Init.lua` (after Stats, before View) and in `spec/helper.lua` LoadModel.
- Tabs for indentation; CHANGELOG line under Unreleased.

## Review Focus

- No runs at all: Career is the empty state, no error (View spec).
- Only an open run, nothing cleared: figures are finite, no division by zero (Career spec).
- Old run without `casts`, `items` with no id, or no `kills.fight`: no error (Career spec).
- First load with an existing career: no cheer, levels stored silently (Career spec).
- Passing two levels at once (e.g. import): one cheer for the highest (Career spec).

---

### Task 1: Career model (`src/Career.lua`)

**Files:** Create `src/Career.lua`, `spec/Career_spec.lua`; modify `src/Data.lua`
(`Data.hunt`, `Data.dungeons[1].hunt`), `OneMoreRun.toc`, `spec/helper.lua`.

**Interfaces (produces):**
- `Career.Next(value, start) -> next round number above value` (ladder 1/2.5/5 x 10^k, from `start`)
- `Career.Level(value, start) -> highest ladder value <= value, or nil`
- `Career.Compute(db, now) -> c` with `runs, sessions, chars, firstAt, gold, vendor, elapsed, inside, killTime, combat, pulls, deaths, trash, itemCount, quality, casts, bosses[id] = {name, kills, firstAt, fights, sumFight}, longest, hunt = {kills, found = {at, run, kills} | nil}, epics`
- `Career.MILESTONES = { {key, start, unit...} }` and `Career.Milestones(c) -> { {key, value, next, share} }`
- `Career.Passed(seen, c) -> list of {key, level}`; mutates `seen` (silently fills nil keys)

Tests: ladder values (19->25, 5.18h->10h, 185g->250g, 84->100, 0->start, exact 25->50);
Compute on two clears (boss counts, first kill, time parts add up to elapsed, hunt not
found); hunt found on run 2 with kills counted; Passed silent first, cheers on crossing,
one cheer for a double jump; empty db.

### Task 2: View.Career and Records' luckiest run

**Files:** `src/View.lua`, `src/Stats.lua` (`rec.luckiestRun`), `spec/View_spec.lua`, `spec/Stats_spec.lua`.

`View.Career(db, now) -> { empty, title, gold, est, since, sub, tiles[4], bosses[], extras[], time = {segments[3], extras[]}, quality[], bestDrop, hunt, milestones[] }`.
Records row `lifetime` becomes `luckiest` ("6 blues", sub char).

### Task 3: Draw, cheer, docs

**Files:** `src/Window.lua` (TAB_LIST, Draw.career, dim dropdown on records/career),
`src/UI.lua` (tick check, button tip), `src/Sound.lua` (`kits.milestone = 888`),
`.luacheckrc` if needed, `CHANGELOG.md`, `README.md` tab list.
Verify: `luacheck .`, `busted`, `powershell -File scripts/install.ps1`; in game only.
