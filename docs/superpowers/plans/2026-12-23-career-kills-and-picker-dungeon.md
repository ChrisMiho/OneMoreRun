# Career Kills Filter and Picker Dungeon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each session-picker line names its dungeon, and Career's Kills section opens on the five most killed bosses with a chip per dungeon to narrow it.

**Architecture:** `Career.Walk` notes each boss's dungeon. `View.SessionInfo` adds the dungeon to its labels; `View.Career(db, now, pick)` returns chips and an already filtered, ordered boss list. `Window.lua` draws chips and compact rows and keeps the pick as window state.

**Tech Stack:** Lua 5.1, busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-23-career-kills-and-picker-dungeon-design.md`

## Global Constraints

- Nothing saved changes shape; the pick is not saved.
- Tiles, extras, time, loot, hunt and milestones on Career stay all-time.
- No game calls in `src/Career.lua` or `src/View.lua`. Tabs. A line per player-facing change under `## [Unreleased]`.
- Boss keys can be strings (`"e3315"`); sort ties must not compare a number with a string.

## Review Focus

- A pick that names a dungeon with no kills (or a stale key): falls back to Top 5. (Task 2)
- Fewer than five bosses: Top 5 shows what there is. (Task 2, the existing three-boss test)
- A boss the dungeon's data does not list (learned, string key): shown after the route bosses, no error. (Task 2)
- A run in a dungeon `Data.List` hides or does not know (`"sm"`): still gets a chip, after the listed ones. (Task 2)
- A session whose only run is the open one: its label still names the dungeon. (Task 2)

---

### Task 1: the walk records each boss's dungeon

**Files:** Modify `src/Career.lua` (`Walk`); Test `spec/Career_spec.lua`

**Produces:** `c.bosses[id].dungeon` — the `Run.Dungeon` of the run of that boss's first kill.

- [ ] Test "notes the dungeon of each boss": one Maraudon clear, then `Run.Enter(db, t, "Me", false, "zf")` + `Run.BossKill(db, t + 60, 7267, "Chief Ukorz Sandscalp", { [7267] = true })` + leave; assert `c.bosses[PRINCESS].dungeon == "maraudon"` and `c.bosses[7267].dungeon == "zf"`.
- [ ] Run `busted spec/Career_spec.lua`, see it fail; implement; see it pass.
- [ ] Commit `feat: the career walk notes each boss's dungeon`.

### Task 2: View — picker labels, chips, filtered bosses

**Files:** Modify `src/View.lua` (`View.SessionInfo`, `View.Career`); Test `spec/View_spec.lua`

**Consumes:** `c.bosses[id].dungeon`.

**Produces:**
- `View.SessionInfo` labels: `"<date>, <place>, <n runs><rate><(now)>"`; place is `Data.Name(key, db)` for one dungeon, `"<n> dungeons"` for more.
- `View.Career(db, now, pick)`: `v.pick` (`"top"` or a dungeon key actually shown), `v.chips = { { key, label, on } }` (`{ "top", "Top 5" }` first, then `Data.List` order, then other keys by name), `v.bosses = { id, rank, name, place (Top 5 only), value, sub, share, tip }`.
- Top 5 order: kills descending, then earlier `firstAt`, then `tostring(id)`.
- Dungeon order: `Data.Get(key, db).order`, then the dungeon's other bosses by `firstAt`.

- [ ] Tests: label names Maraudon; a session with a Maraudon and a ZF run says `2 dungeons`; a session with only an open ZF run says `Zul'Farrak`; chips are Top 5, Zul'Farrak, Maraudon (Data.List order) with `top` on; Top 5 caps at five and orders by kills then first kill, with `place`; `pick = "zf"` shows only ZF bosses in route order with a learned string-key boss last and no `place`; `pick = "brs"` with no kills gives `v.pick == "top"`; an `"sm"` run gets a chip.
- [ ] Fail, implement, pass. Run the whole suite: the existing label and Career tests must still pass.
- [ ] Commit `feat: picker labels name the dungeon; career kills as top 5 or one dungeon`.

### Task 3: Window — chips and rows

**Files:** Modify `src/Window.lua` (`Draw.career`, `Window.Toggle`, header dropdown width); `CHANGELOG.md`

**Consumes:** `v.chips`, `v.bosses`, `v.pick`.

- [ ] Module local `careerPick`, set to nil in `Window.Toggle` on open; `Draw.career` passes it to `View.Career`.
- [ ] Replace the card grid with: a wrapping line of chips (pooled `Kit.FlatButton`s sized to their text, the `on` one edged and tinted `theme.accent2`; click sets `careerPick` and calls `Redraw`), then one `Row` per boss: rank, name (plus muted place), kills, `Progress` bar, "9 to 10". Row keeps `BossTip`. Remove `BOSS_H` and `NewTipCell` if nothing else uses them.
- [ ] Widen the dropdown button from 190 so `Dec 22 23:47, Blackrock Spire, 2 runs, 1.8/hr` fits; update the dropdown tip if needed.
- [ ] Two lines in `CHANGELOG.md`.
- [ ] `luacheck .` and `busted` pass. Commit `feat: career kills are rows with dungeon chips`.
- [ ] `powershell -File scripts/install.ps1`; in-game check is the user's.
