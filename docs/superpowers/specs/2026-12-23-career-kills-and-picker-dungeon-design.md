# Dungeon in the session picker, and a Career Kills list you can filter

Short design, 2026-12-23. Mockup shown and picked in conversation ("Career A").

## Why

Since the move to any dungeon, two screens stopped scaling:

- The session picker lists sessions by date, run count and runs/hr. Nothing says
  which dungeon a session was, so finding "the Stratholme night" means opening each.
- Career's Kills section draws one card per boss ever killed, three per row, across
  every dungeon. With 82 bosses that is about 27 rows above Time, Loot and
  Milestones, and it names and orders them by the dungeon last run.

## Goals

- Each picker line names the session's dungeon.
- Career's Kills section opens on the five most killed bosses and can be narrowed
  to one dungeon.

Non-goals: filtering the rest of Career (gold, time, loot, deaths, milestones stay
all-time; that was option B, see below). No change to what is saved.

Anti-goal: a Kills section that again grows without bound on the default view.

## Approaches considered

- **A. Chips filter the Kills list only (picked).** Smallest change; the walk over
  runs already visits every kill and each run knows its dungeon.
- **B. Chips filter the whole Career tab.** Answers "what has this dungeon earned
  me", but needs every Career figure computed per dungeon. Set aside; A does not
  block doing it later.
- **Keep the card grid, add a scrollbar or collapse.** Does not help finding a
  boss and keeps the wall of cards. Dropped.

## Design

### Session picker

- `View.SessionInfo` adds the dungeon to each label, between the time and the
  run count: `Dec 22 23:47, Blackrock Spire, 2 runs, 1.8/hr`.
- The dungeon of a session is the set of `Run.Dungeon(run)` over its runs, named
  with `Data.Name`. One dungeon: its name. More than one: `2 dungeons` (the count).
- "All time" is unchanged.
- The closed dropdown button shows the same label; it is 190 wide today and is
  widened so a usual label fits, the header text to its right moving with it.
  (Builder's call: exact width, and whether long names are cut with "...".)

### Career, Kills section

- The section header carries chips: `Top 5`, then one chip per dungeon that has at
  least one boss kill, in the order of `Data.List`. Chips wrap to a second line if
  they do not fit.
- `Top 5` (the default each time the window is opened): the five bosses with the
  most kills over every dungeon, most first; ties go to the earlier first kill.
  Fewer than five bosses shows what there is.
- A dungeon chip: every boss killed in that dungeon, in that dungeon's route order
  (`Data.Get(key, db).order`), then any the data does not know.
- Bosses are compact rows instead of cards: position, name, kill count, milestone
  bar, "9 to 10". On `Top 5` each row also names its dungeon in muted text. The
  hover tip (killed, first kill, average fight, time fighting) is kept.
- Boss names come from the boss's own dungeon, not `Run.Focus`.
- The chosen chip is window state, not saved.
- The "Boss kills" tile and the extras line under Kills are unchanged (all-time).

### Code shape

- `Career.Walk` records each boss's dungeon (the dungeon of the run of its first
  kill) alongside its counts. No game calls; covered in `spec/Career_spec.lua`.
- `View.Career(db, now, pick)` returns `chips = { { key, label, on } }` and
  `bosses` already filtered and ordered for `pick` (`nil` or `"top"` is Top 5).
  Covered in the View spec: top-5 order and ties, a dungeon's route order, boss
  names from the right dungeon, a session's dungeon label for one and for mixed.
- `Window.lua` draws chips and rows and redraws the tab on a chip click. This part
  is only proven in game.
- `CHANGELOG.md` gets two lines under Unreleased.

## Left to the builder

Row height and spacing, chip styling (reuse what the Loot tab or bar flavors
already have if there is a fit), dropdown width.
