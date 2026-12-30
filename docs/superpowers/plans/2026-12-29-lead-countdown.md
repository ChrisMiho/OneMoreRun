# Lead countdown Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A bar in the middle of the screen that counts down the ~2 minutes until party
lead passes to this character, ending with "Lead is yours: reset now".

**Architecture:** Pure timing in `src/Lead.lua` (tested). The frame and the
leader-offline check, which make game calls, go in a new `src/LeadBar.lua`; `src/UI.lua`
is already 2,700 lines. `src/Tracker.lua` wires the events, and `Sound.LeaderCheck`
tells the bar when lead lands.

**Tech Stack:** Lua 5.1, WoW Forever API, busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-29-lead-countdown-design.md`

## Global Constraints

- `Lead.WAIT = 120` seconds; a logout note is fresh for `Lead.FRESH = 180` seconds.
- Copy: "Party lead in 1:40", "Party lead any moment", "Lead is yours: reset now".
- Setting `db.hud.leadBar` (default true), label "Lead countdown", hint "a bar counts
  down until party lead comes to you".
- Events only through `ns.On`; new APIs in `.luacheckrc` `read_globals`; new files in
  the `.toc` above `src\Init.lua`; tabs; a CHANGELOG line.

## Review Focus

- The leader is already offline at login (alt logs in late): the bar shows at once, from
  the note if fresh, else from now. Test: `Lead.Start` with only a note.
- The note was written by this same character (a /reload as leader): it must be ignored.
  Test: `Lead.Start` ignores a note from `char`.
- An old note from an earlier swap: it must be ignored. Test: a note older than `FRESH`.
- The clock went past 0 and lead hasn't come: "any moment", not a negative time. Test:
  `Lead.Label`.
- The seen time and the note disagree: use the earlier one. Test: `Lead.Start` with both.

---

### Task 1: Timing logic

**Files:** Create `src/Lead.lua`, `spec/Lead_spec.lua`; modify `spec/helper.lua`
(LoadModel loads `src/Lead.lua` after Landing), `OneMoreRun.toc` (after `src\Sound.lua`).

**Interfaces (Produces):**
- `Lead.Start(db, now, char, seenAt) -> number`: the earliest of `seenAt` and a fresh
  `db.leadOff.at` from another character; `now` when neither applies.
- `Lead.Left(start, now) -> number`: `max(0, start + WAIT - now)`.
- `Lead.Label(left) -> string`: `"Party lead in M:SS"`, or `"Party lead any moment"`
  at 0.
- `Lead.Note(db, now, char)` writes `db.leadOff = { at = now, char = char }`;
  `Lead.Clear(db)` removes it.

- [ ] Write the spec: Start with nothing gives now; with seenAt gives seenAt; with a
  fresh note from "Alt" gives its `at`; with both, the smaller; a note from `char` or
  older than 180 s is ignored. Left(100, 160) == 60, Left(100, 400) == 0.
  Label(100) == "Party lead in 1:40", Label(5) == "Party lead in 0:05",
  Label(0) == "Party lead any moment". Note then Clear leaves `db.leadOff` nil.
- [ ] `busted spec/Lead_spec.lua`: FAIL (no file).
- [ ] Implement `src/Lead.lua`, with a header comment holding the why.
- [ ] `busted spec/Lead_spec.lua`: PASS. Commit `feat: lead countdown timing`.

### Task 2: Bar, check and wiring

**Files:** Create `src/LeadBar.lua` (after `src\UI.lua` in the toc); modify
`src/Tracker.lua`, `src/Sound.lua`, `src/Settings.lua`, `src/Init.lua` (defaults
`leadBar = true`), `.luacheckrc`, `CHANGELOG.md`.

**Interfaces:**
- Consumes `Lead.*`, `Sound.LeaderWanted(db, now)`, `UI.Kit` (Text, Solid, Fill, Ink),
  `Theme.Get(Theme.Key(db, faction))`.
- Produces `LeadBar.Check()` (re-reads group state; shows, updates or hides),
  `LeadBar.Done()` (lead landed), `LeadBar.Hide()`, `LeadBar.Logout()`.

- [ ] `LeadBar.Check`: find the leader unit (`party1..4` with `UnitIsGroupLeader`).
  "Waiting" = setting on, `Sound.LeaderWanted`, `IsInGroup`, not leader, and the leader
  unit exists and `UnitIsConnected` is false. When waiting becomes true during play,
  `seenAt = ns.Now()`; on the first check after login, `seenAt` stays nil. Show with
  `start = Lead.Start(db, now, char, seenAt)`. When it stops being true, hide (unless
  in the done state).
- [ ] Frame: 260×16 bar on UIParent at `CENTER`, offset `(db.hud.leadX or 0,
  db.hud.leadY or 180)`, track in the theme's `panel` colour, fill in `accent` with its
  width = left / WAIT, label above. It updates once a second (OnUpdate throttle) and is
  movable unless `db.hud.locked`, with its position saved on drag stop.
- [ ] `LeadBar.Done()`: full bar in `accent2`, "Lead is yours: reset now", hide after
  10 s; `Lead.Clear`. Call it from `Sound.LeaderCheck` where lead is gained while
  farming. Call `LeadBar.Hide()` and `Lead.Clear` where Tracker sees the reset.
- [ ] `LeadBar.Logout()` on `PLAYER_LOGOUT`: if leader, grouped and
  `Sound.LeaderWanted`, then `Lead.Note`.
- [ ] Tracker: call `LeadBar.Check` (protected) on `GROUP_ROSTER_UPDATE`,
  `PARTY_LEADER_CHANGED`, `UNIT_CONNECTION`, `PLAYER_ENTERING_WORLD` and zone checks.
- [ ] Settings switch after Screen flash; CHANGELOG line; `.luacheckrc` adds
  `UnitIsConnected` and `UnitName` if missing.
- [ ] `luacheck .` and `busted` pass. Commit `feat: lead countdown bar`.
