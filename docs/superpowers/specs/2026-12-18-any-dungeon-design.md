# Any dungeon, any farm

Date: 2026-12-18. Status: built overnight on `feat/any-dungeon`. The user said "build what
you think is best based on what I've provided and I'll review in the morning", so they
have not approved this doc yet. The decisions below are mine unless marked as theirs.

## Intent

OneMoreRun tracks a Maraudon farm well. The user wants the same tracking for any
dungeon farm on WoW: Forever. Their examples were rogues pickpocketing, Dire Maul jump
runs, and players pulling all of SM. They also want a new name, which they are choosing
themselves.

Their words on how farms differ: a full SM clear might mean ticking every boss on the
route; a pickpocket run might tick none; and leaving and re-entering is the signal that
a new run has started. "We might have to approach it differently depending on what kind
of farm it is."

Scope (theirs): dungeons only, no open world for now.

## What research found (Dec 18, four agents)

- **Farm shapes on Forever.** A finished run comes in five forms:
  1. Trash pulls with no boss (SM wings, ZF, DME lashers, Strat paladin): over when
     they leave and reset.
  2. One target boss (Princess, Baron, Gandling): over when it dies.
  3. A chosen subset of bosses (DME jump run: three of the four, never Alzzin).
  4. A chest run (DMN Tribute: kill only Gordok, loot the chest).
  5. A full clear (the current Mara model).

  Gathering and chests run across all of these. Pickpocketing (BRD, BRS, Strat, Scholo,
  DM) is shape 1 with a different loot source.
- **Forever rules.** It is an official Blizzard ruleset game. The cap is 5 new instances
  an hour (cut from 10 on Nov 20). NovaInstanceTracker's Forever data says 5 per
  character, no daily cap, and the lockout tab already counts it that way, so that is
  unchanged. Runecloth is near worthless and Righteous Orbs sell well, so values come
  from the player's own Auctionator prices, as now.
- **Dungeon data.** Instance ids, boss creature ids and encounter ids for every vanilla
  5-man come from the installed DBM-Party-Vanilla and ForeverDungeonJournal data, as
  facts. No code was copied. The data:
  - Encounter ids confirmed firing on this account: Uldaman, ZF, ST, BRD, LBRS/UBRS,
    Scholo, Deadmines and SM GY/Lib.
  - Not seen firing: DM, Strat and the low dungeons.
  - Nine Forever-only dungeons exist (Blackmaw Hold, Dalaran and others). Only
    encounter ids are known for their bosses.
- **Shared instance ids.** Four instance ids each cover several wings: SM's four wings
  (189), Dire Maul's three (429), LBRS/UBRS (229) and both sides of Stratholme (329).
- **A new instance copy can be recognised.** A creature GUID carries the instance copy's
  id (its fifth field). Creature GUIDs from loot windows are readable in instances, and
  NovaInstanceTracker uses the same field to tell a re-entry from a fresh copy.
- **Pickpocket is mis-filed today.** Its loot window comes from a living creature, so
  the mob is counted as a looted corpse. Pickpocketing a route boss even records a kill.
- **Loot from objects and bags.** A chest or node loot window comes from a `GameObject-`
  GUID; a box opened from the bags comes from an `Item-` GUID. Rogues often open
  junkboxes after leaving, which today is not credited at all.

## Approaches considered

1. **A farm type the player picks** (pickpocket / trash / boss / chest), each with its
   own rules. This is explicit, but it adds a setting the player must remember to
   change, and one session often mixes shapes (a Mara run with herbs).
2. **The route decides it; sources sort the loot** (chosen). The per-dungeon route the
   Route tab already edits covers every shape:
   - Full clear: every boss ticked.
   - One target: the last boss only.
   - Jump run: a chosen subset.
   - Tribute: Gordok only.
   - Pickpocket or trash: none ticked.

   With no route, a run is timed from entry to exit. That is already what happens, so
   the pickpocket and trash shapes need no new mode. Pickpocket, boxes and chests become
   loot sources, the way gathering already is.
3. **Infer the farm from behaviour** (no kills plus Pick Pocket casts means a pickpocket
   run). Too clever: wrong guesses are hard to see and to fix.

Approach 2 matches what the user described (tick all for SM, none for pickpocket) and
needs no new screen.

## Design

### Dungeons (`src/Data.lua`)

- `Data.dungeons` lists every vanilla 5-man plus the Forever-only dungeons. Each entry
  has `key`, `name`, `instanceID`, `bosses` (creature id → name), `encounters`
  (encounter id → creature id), `order`, and optionally `wing` and `maps`.
- **SM** is four dungeons, told apart by `C_Map.GetBestMapForUnit("player")` (302 GY,
  303 Library, 304 Armory, 305 Cathedral). If the map is not known yet, SM resolves to
  "Scarlet Monastery" until it is.
- **Dire Maul, Blackrock Spire and Stratholme** are each one dungeon. Their bosses are
  named with the wing ("Zevrim (East)"), so one route can be any subset.
- **Unknown instances and bosses without data are learned.** Any party instance is
  tracked. An unknown instance becomes a dungeon keyed `i<instanceID>`, named from
  `GetInstanceInfo`. A boss whose encounter id has no data is keyed `e<encounterID>` and
  saved in `db.learned[dungeonKey]`, so it shows on the Route tab after the first fight.
  This covers the Forever dungeons and any id the data has wrong.
- Mara keeps its trash names and the Blade "hunt". Other dungeons have neither yet.

### Runs (`src/Run.lua`)

- **Every run records `dungeon`.** Saved runs without one are Maraudon.
- **Routes are per dungeon** (`db.routes[key]`). The old `db.route` becomes
  `db.routes.maraudon`. Every dungeon except Maraudon starts with no route.
- **Rules for a new run.** The old rules stay: the reset message; walking in alive after
  a boss kill; a repeat kill after re-entry; stale. Three are added:
  - Walking into a different dungeon than the open run's.
  - **Instance copy.** The run remembers the copy id from the first creature GUID it
    sees. A creature from a different copy splits the run at the last entry, the same
    split a repeat boss kill uses. This catches a pickpocket or trash run that was
    reset by someone else, or whose reset message was missed: walking back into a new
    copy is a new run, while walking back into the same copy (vendor trip, corpse run)
    resumes it.
  - The reset message now matches any dungeon's name, not one stored name.
- With no route there is no clear: the run's time is entry to exit, and "(not a full
  clear)" is not printed.

### Loot sources (`src/Source.lua`, `src/Tracker.lua`)

New buckets:

- **`pick`** ("Pickpocket"): the first loot window after a successful Pick Pocket cast
  (recognised by spell name, as gathering is). It does not count a corpse and never
  records a boss kill.
- **`box`** ("Boxes"): a loot window whose source is an `Item-` GUID (junkboxes,
  lockboxes, crates). It is credited to the open run even after walking out, so boxes
  opened on the way to the vendor still count. Coin from it counts too.

`other` ("Chests & other") stays for `GameObject-` sources and anything unplaced.

### What the screens show

- **The focus dungeon** is the open run's dungeon, else the last run's.
  - It sets the route columns on the Runs tab, the route splits on the panel, the
    clear and fight records, and the Career boss list.
  - Fastest-clear comparisons only compare runs in the same dungeon.
  - Gold, sessions and per-hour figures still cover everything: a session is time
    spent, whatever the dungeon.
- **Runs from another dungeon** show the dungeon name in the Runs tab's cycle/time
  tooltip and leave the split columns empty.
- **The Route tab** opens on the dungeon you're in, or the focus dungeon. Its dropdown
  lists every dungeon. A learned-only dungeon with no bosses yet says so.
- **Text.** "Maraudon" in messages becomes the run's dungeon name, or "the dungeon".

### Rename readiness

The name is the user's call and they are still choosing it, so nothing is renamed. To
keep the rename small:

- The display name lives in one place (`ns.TITLE`).
- Code paths to media use the folder name the game passes in (`addonName`).

The rename itself still needs:

- the TOC file name and title;
- `SavedVariables`;
- the slash command (keep `/omr` as an alias);
- the packaging files;
- the GitHub repo.

**Keeping saved history across the rename.** The game reads saved variables from a file
named after the addon folder, so a renamed folder cannot see `OneMoreRun.lua`, and an
addon cannot read another addon's file. The history survives only if the old file is
copied to the new name once, with the variable renamed inside it. A small script can do
that; it is written when the name is chosen.

## Non-goals

- Open world farms (theirs).
- Raids. Blackwing Lair and the rest are not tracked as runs. They still count against
  the cap, as now.
- Trade income (carries, Tribute sales): it is not loot. Forever also stopped Tribute
  sales on Dec 7.
- Per-dungeon trash names beyond Maraudon. Mobs show as "Mob #id" until named.

## Left to verify in game (agents cannot run the client)

- Whether `C_Map.GetBestMapForUnit` returns 302-305 in each SM wing on this client.
- The `Item-` GUID on a junkbox loot window, and the fifth GUID field changing between
  instance copies.
- Pick Pocket's loot window arriving within the cast window.
- Encounter ids for DM and Strat, which were not seen firing on this account. Learned
  bosses cover them if wrong.
