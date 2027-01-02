# Stackin'

World of Warcraft: Forever addon (Lua 5.1, Interface 16001) that tracks a gold farm in
any 5-man dungeon (it began as Maraudon only) and, when the player starts a farm, in the
open world: run times, boss splits, gold per hour, loot by source (bosses, mobs,
pickpocket, boxes, gathering), and the extra mobs dragged along. The design for the move
to any dungeon is `docs/superpowers/specs/2026-12-18-any-dungeon-design.md`, and for open
world farming `docs/superpowers/specs/2027-01-02-open-world-farming-design.md`.
The vision (README `## Vision`): any dungeon, every farming style, and results players
can share and compare; weigh features against it. Saved account-wide in `StackinDB`. The comment block at the top of each `src/` file
holds the "why" for that module.

This file follows https://code.claude.com/docs/en/best-practices: it lists only what
cannot be read from the code. Keep it short; a rule with no exceptions belongs in a hook
(`.claude/settings.json`), not here.

## Commands

Run from the repo root.

| Task | Command |
|------|---------|
| Lint | `luacheck .` |
| Unit tests | `busted` |
| One test file | `busted spec/Run_spec.lua` |
| Lint, test and install into the game | `powershell -File scripts/install.ps1` |
| Marketing images | `sh scripts/standin/build.sh` |

Lint and tests must pass before work is done; the Stop hook (`.claude/hooks/check.sh`)
runs both. When reporting work as done, show the command you ran and its result.

## Verifying in game

Agents cannot run the game. Lint and tests cover `src/Run.lua`, `src/Stats.lua`,
`src/Data.lua`, `src/Source.lua`, `src/Farm.lua` and the parsing in `src/Util.lua`; everything in `src/Tracker.lua` and `src/UI.lua` is only proven
by a real run. After installing, tell the user what to do in game and what they should
see (`/stackin debug` prints each tracked event), and say plainly when a change is installed
but not yet played.

## Conventions

- Every file starts with `local addonName, ns = ...` (or `local _, ns = ...`); share
  through `ns`, never new globals.
- Run and stats logic takes `db` and `now` as arguments and makes no game calls, so it
  stays testable. Game calls live in `src/Tracker.lua`, `src/UI.lua` and `src/Init.lua`.
- Declare every WoW API used in `.luacheckrc` `read_globals`, every global created in
  `globals`. New `src/` files go in `Stackin.toc` above `src\Init.lua`.
- A change to the shape of `StackinDB` must still load runs an older version saved
  (`src/Run.lua` describes the shape).
- Player messages go through `ns.Print`; tracking notes through `ns.Debug`.
- Tabs for Lua indentation (`.editorconfig`).
- Each player-facing change gets a line under `## [Unreleased]` in `CHANGELOG.md`.

## Gotchas

- The client blocks the combat log: never register `COMBAT_LOG_EVENT_UNFILTERED`. Boss
  kills come from encounter events, mob counts from looted corpses.
- Values from the game can be "secret" and throw when compared, indexed or concatenated.
  Pass them through `ns.Plain` / `ns.Call` first.
- Forever's API is not documented anywhere reliable. Before using an API or event, grep
  the installed addons (`Interface/AddOns`, e.g. NovaInstanceTracker, DBM) for a working
  example, and register events only through `ns.On`, which survives an unknown event.
  Never edit those addons or copy their code in.
- "Extra mobs" counts corpses looted, not kills. In the instance the client hides unit
  GUIDs and names (nameplates returned nil for both), so a mob cannot be recognised
  by looking at it. Do not describe the number as a kill count.
- The user pulls Rotgrip first and drags him to Gizlock, so two encounters overlap:
  per-boss state must be keyed by boss, never a single "current fight".
- Every run has a `dungeon` (a `src/Data.lua` key; saved runs without one are
  Maraudon), and routes are per dungeon (`Data.Route`). Anything that compares clears
  or shows route columns must stay within one dungeon (`Run.Focus` is the one the
  screens are about). Gold, sessions and per-hour figures cover every dungeon.
- Boss keys are creature ids, except bosses learned from encounter events, which are
  strings (`"e3315"`). Never assume a boss key is a number.
- A farm with no route (pickpocket, trash) has no clear and no boss to split on. Its
  run is split by the reset message, or by a creature from a new instance copy after
  re-entry (`Run.Copy`, the GUID's fifth field). Change those rules only with a test.
- The first zone check after a login or `/reload` that finds the player inside counts
  as an entry (`Run.Enter`'s `login`): a party member can reset the instance while the
  player is logged out in it, and the game then logs them into the new copy with no
  exit and no reset message (Dec 30: three clears folded into run 83).
- The copy id is read from looted creatures (`run.copy`). A cast GUID's fifth field looked
  like a copy too (Nova reads it), but two casts in one instance gave different values on
  Dec 30, so casts are only logged (`NoteCast`); `Run.Copy`'s "cast" source stays unused
  until the log shows which casts are stable (Jan 1: none were, so only a run's first
  five are logged). In Dire Maul every creature has its own fifth field too: two
  different ones in one stay mark the dungeon in `db.loose`, and `Run.Copy` ignores
  copies there (`Run.Loose`). A run closed idle while inside is `stale`, and the
  same copy rejoins it after any break, with the break taken out (`Run.Join`).
- A Pick Pocket loot window is a living creature: it must never count a corpse or a
  boss kill. A loot window from an `Item-` GUID is a box opened from the bags, and is
  the only loot a dungeon run is credited with while outside.
- Zone entries live in `db.farm.run` and `db.worldRuns`, never in `db.open` or `db.runs`
  (`Farm.Do` swaps one in for a single call): with one there, a herb picked at a dungeon's
  door would close its run or stop it being rejoined.
- Outdoors, coin counts only when a loot window showed it (`Source.ClaimCoin`): quests,
  mail and trades pay out there too.
- A zone entry is not a run in any count (run totals, gold per run, milestones, the hourly
  cap, dungeon records). Open world has its own records over entries; gold and time
  include them.
- A farm starts only by hand (the flag or `/stackin farm`), never from a zone change: the
  user calls that "very annoying".
- An instance holds an hourly slot until an hour after it was last left, not after
  entry (`src/Lockout.lua`; Nova Instance Tracker counts the same). One instance is one
  slot even across a session ended inside (`run.entryAt`).
- A run's time is entry to the last route boss (`Run.Time`). Do not fold herbing,
  looting or the trip out into it; that time belongs to the session clock.
- The addon was MaraFarmer until v0.2 (`MaraFarmerDB`, `/mf`), then OneMoreRun until
  Dec 30 2026 (`OneMoreRunDB`, `/omr`); the GitHub repo was renamed to Stackin on Dec 31. The
  game names the saved file after the addon folder, so old data does not load by itself;
  players move it by hand (README, "Coming from OneMoreRun or MaraFarmer"). The display
  name `Stackin'` (with the apostrophe) lives only in `ns.TITLE`, the `.toc` Title and
  `DISPLAY_NAME` in `release.yml`; folder, files and code use `Stackin`. Media paths use
  the folder name (`ns.name`).
- `scripts/install.ps1` can run with the game open: Forever re-reads the AddOns folder
  on `/reload`, new files and bindings included, so no restart is needed.
- Every `ns.Debug` note is kept in `StackinDB.log` whether or not `/stackin debug` is on.
  After the user reloads, read it from the SavedVariables file (`Stackin.lua` under
  the game's `WTF/Account/<account>/SavedVariables`) before asking what they saw.
- The user runs Leatrix Plus fast loot, which empties the loot window on `LOOT_READY`.
  Anything that reads the loot window must listen to `LOOT_READY` and `LOOT_OPENED`.
- How a new run is told from a corpse run (top of `src/Run.lua`) is a set of heuristics
  chosen without a combat log. Change them only with a test for the case.
- Item class does not say "skinned": Deeprock Salt, a mob drop, is class 7 / 6 like
  leather. Gathering is recognised from the player's Skinning / Herb Gathering cast.
- Loot is attributed to a boss or a mob from the loot window (`src/Source.lua`), but
  the items and coin arrive later as separate events. Keep the claim at the moment the
  event arrives. The displayed buckets (`Stats.RunBuckets`) must always add up to
  `Run.Gold` and `Run.Market`; there is a test for it.
- The display is a four-line glance panel plus a tabbed window (Overview, Loot, Runs,
  Records, Career). Each item shows one best-of figure; tooltips show vendor only. A
  profession row shows only for a profession the character has used.
- `src/Junk.lua` destroys the player's items, which cannot be undone. Its rules (grey
  only, only ids looted in the instance, under the worth limit, one item per click,
  verify after each destroy) are the feature; do not widen them without the user
  asking, and keep `Junk.Allowed` and `Junk.Split` covered by tests. The client refuses
  a destroy without a click, so there is no automatic destroy.
- Gold (`Run.Gold`) is vendor value only. Auction prices are estimates from a scan and
  must never be folded into it. The figure shown is `Run.Market`: per item the better of
  vendor and auction after the 5% cut, vendor for soulbound and quest items.
- `media/*.mp3` are generated by `scripts/make_sounds.py` (needs `pip install numpy lameenc`),
  not recorded. Edit the script and regenerate; do not add audio from elsewhere.
  Likewise `media/trash.tga`, `flag.tga`, `crown.tga`, `ring.tga` and `icon.tga` (the AddOns
  list icon; its 512 px twin `docs/marketing/icon.png` is the CurseForge logo) come from
  `scripts/make_icons.py`.
  `media/examples/` (the user's reference recordings) and `media/drafts/` are ignored by
  git, the packager and the installer: third-party audio must never ship. The cha-ching
  is approved as is; a regenerated `chaching.mp3` must come out byte-identical.
- `@project-version@` in the `.toc` is filled in by the packager; the git tag is the
  version. Never hand-edit a version number, and keep the token out of `src/`.
- Marketing images come from the stand-in game (`scripts/standin/`), which loads `src/`
  unchanged. Never redraw the addon's UI by hand; fix the stand-in instead. Its font and
  Blizzard textures are stand-ins; no Blizzard asset goes in the repo.

## Git and releases

- Work on a branch and open a pull request into `main`; do not push to `main` directly.
- Commit messages: `feat:`, `fix:`, `docs:`, `chore:`, `test:`, then what changed.
- Do not tag or push tags unless asked. Steps and conditions are in the `/release`
  skill. Nothing is called a beta or a release that the user has not played.
- Every published file is named with the addon and the version, e.g.
  `Stackin-v0.1.0`, on GitHub and as the CurseForge display name, never the bare
  version. That is the packager's `-n "<zip name>:<CurseForge name>"` argument in
  `.github/workflows/release.yml`; keep both halves when editing it.
- CurseForge is not set up yet; the header of `release.yml` lists what turning it on
  needs.
- Commit with the GitHub no-reply address; write no local paths or emails into the repo
  (the default path in `scripts/install.ps1` is the one exception).
