# Open world farming

Date: 2027-01-02. Status: built on `feat/open-world` on 2027-01-02, not played in game
yet. Decisions are the user's where marked (theirs); the rest are mine for them to
correct.

## Intent

The user farms Un'Goro Crater: a lot of herbing, killing mobs, and the odd random drop.
Stackin' ignores all of it, because a run only starts by walking into a 5-man dungeon.
They want to start a farm themselves and have it "just kind of run" while they are out
in the world, counting everything they pick up, filed under the zone they are in.

Their words on the core of it: "track everything I do within a zone, but I may leave
the zone or forget to end a session, but just keep letting it run, take all the stats,
maybe the session spreads a few zones, we can tell a story with that data."

The any-dungeon design (2026-12-18) left open world out "for now". This takes it up. It
fits the README vision: every farming style, with results that can be compared.

## Goals

- Open world farming starts only when the player says so (theirs): a slash command or
  the panel's session button. Nothing starts by walking into a zone; they called that
  "very annoying".
- Once started it follows the player across zones without asking or announcing
  anything, and files each pickup under the zone it was picked up in (theirs).
- It forgives a forgotten stop and a trip away (theirs).
- Open world stats live in their own organisation, apart from the dungeons: one general
  open world summary that everything rolls up into, with the runs broken down under it
  (theirs).
- Two new glance bar views (theirs): a value heat bar and a by-zone bar.

## Non-goals

- A map heatmap, or saving where in a zone a pickup happened.
- A minute-by-minute timeline of pickups. The story is told from per-zone and per-item
  totals for now; a light pickup log can be added later without undoing this.
- Starting or suggesting a farm automatically.
- Raids, battlegrounds and cities as places to farm.
- Income that is not loot: quest rewards, mail, trade, auction sales.

## Anti-goals

- Anything that changes how a dungeon run starts, splits or ends. Those heuristics were
  chosen run by run; open world gets its own small rules beside them.
- A night left running that drags gold per hour towards zero.
- A bar whose length stops meaning the run's worth.
- Open world entries counted against the hourly instance cap.

## What the code does today

- Everything hangs off a run (`src/Run.lua`): `db.open`, closed runs in `db.runs`, and
  sessions that group runs less than 30 minutes apart. `Tracker.CheckZone` starts a run
  only for a `party` instance. Loot, coin and gathering are credited only while
  `run.inside` (boxes from the bags excepted).
- A dungeon with no route already has the shape a zone needs: no clear, timed to the
  exit, loot by source, gathering from the player's casts.
- A run stays open after the player leaves, so vendor money and boxes still reach it,
  and is closed when the next run starts.
- The panel's loot bar has five views (`src/Flavor.lua`), each adding up to
  `Run.Market(run)`, with a test.
- The panel's flag ends the session, armed by a first click.
- `PLAYER_MONEY` gains are credited as looted coin whenever the run is inside. In a
  dungeon almost nothing else pays the player; in the world much does.
- GatherMate2 and others installed on this client read `C_Map` positions and zone
  events, so zone lookups have working examples to follow. Not yet tried in Stackin'.

## Approaches

1. **A zone's farming is a run (picked, theirs).** Reuse the run model with a run marked
   as open world and keyed by zone. Loot, worth, gathering, sessions, the bar views and
   the Runs tab come along. Cost: every place that assumes a run is a dungeon must learn
   the difference.
2. **A separate open world tracker** with its own data and screens. Nothing in dungeons
   can be disturbed, but loot valuing, buckets and bar views are written twice, and two
   copies of the money logic drift apart.
3. **A pickup log**: one saved line per pickup, everything derived. Best for a story
   and a timeline, but a much larger saved file and a second way of computing stats.

The user chose 1 after I recommended it: it is the shortest way to real numbers in
Un'Goro, and the rule that the bar adds up keeps holding.

## Design

### Starting and stopping

- **The flag does both, and there is no new button** (theirs): "used to start open
  world runs when there isn't one already running, or to stop a current run."
  - Nothing running (no live session) and outdoors: one click starts a farm.
  - Anything running (a farm, or a session from dungeon runs): it is the end flag as
    today, two clicks, and ends the session and any farm with it.
  - So on the vendor trip after a dungeon run the flag still ends the session, and a
    click after that starts a farm. In a dungeon with nothing running it does nothing
    new.
  - Its tooltip says which of the two a click will do.
- **The command** `/stackin farm` (the name is my call) starts a farm outdoors, also
  while a session from dungeon runs is live, which the flag cannot do; the farm then
  joins that session. Given again it stops the farm and leaves the session live (my
  call), so starting again within 30 minutes carries on the same zone entries.
  `/stackin end` closes the open entry and stops the farm, leaving the session live as
  it does today.
- **Forgotten**: after 30 minutes with nothing recorded (`db.lastAt`, the existing
  `Run.STALE`; a vendor or a dungeon keeps it alive) the farm stops by itself, and its
  clock is cut back to the last thing recorded. The session ends at that moment too, as
  a quiet session does today. The farm then stays off until started again; one chat
  line says so.
- **Login and `/reload`**: a farm that was on stays on, unless the idle rule has passed.
- The farm is one flag on the saved table (`db.farm = { startAt, char }`, nil when off;
  nil on older saves). It is per character: another character logging in does not
  inherit it.

### Zones as entries

- An open world run has `world = true` and `dungeon = "zone:<id>"`. Every run keeps a
  `dungeon`, so code that reads it keeps working; `Data.Name` gives the zone's name,
  learned from the game and saved like a learned dungeon name.
- **One entry per zone per session** (theirs: Un'Goro twice in an evening is one Un'Goro
  total). Coming back to a zone farmed earlier in the session reopens its entry.
- **An entry is made on the first pickup in a zone**, not on arrival, and is timed from
  the arrival. Flying over a zone, or standing in a city, makes nothing: that time is
  the session's only. This is what keeps cities out without a list of cities.
- **A world run's time is the sum of its stays**, arrival to leaving (or to the last
  pickup when it went idle), so time spent elsewhere between two visits is not in it.
  `Run.Duration` and `Run.Time` return that sum for a world run.
- **Leaving the zone** leaves the entry open but not inside, as leaving a dungeon does.
  Vendor money, repairs and boxes opened on the way still reach it. It is closed by the
  first pickup in another zone, by a dungeon entry, or by the farm stopping.
- The zone is the zone-level map the player is on (Un'Goro Crater, not a sub-area such
  as Fire Plume Ridge). Which call gives that reliably on Forever is left to verify.

### What counts

- While a farm is on and the player is outdoors (not in any instance), loot windows are
  read as they are in a dungeon: corpses are mobs, Pick Pocket is pickpocket, an
  `Item-` window is a box, gathering is told from the Herb Gathering, Mining and
  Skinning casts, chests and other objects are "other". No zone has bosses or a route.
- **Coin only from loot.** Outdoors a money gain counts only when a loot window showed
  coin for it (`src/Source.lua` already claims coin per window). A gain with no such
  claim is a quest, mail, trade or sale, and is ignored. Merchant money is handled as
  today.
- Corpses looted are counted per creature id, as "extra mobs" are in a dungeon, and are
  still corpses looted, not kills. Whether mob names are readable outdoors is left to
  verify; if they are, the mob list shows names.
- Deaths, pulls and combat time are kept as on any run.
- With no farm on, nothing outdoors is tracked. That is today's behaviour.
- Fishing and chests are "other". The trash can (`src/Junk.lua`) is not widened: greys
  looted outdoors are not offered for destroying.

### Dungeons during a farm

- Walking into a dungeon closes the open world entry and tracks a dungeon run exactly
  as today, filed under that dungeon (not under open world).
- Walking out leaves the farm on, with no second click.
- **A dungeon run is never closed, replaced or made unjoinable by open world farming**
  (my call, from the anti-goal). Stepping out, picking a herb at the entrance and
  walking back in must resume or rejoin the dungeon run exactly as today. So while a
  dungeon run is open the zone entry lives beside it, not in its place: outdoor pickups
  go to the zone entry, and vendor money, repairs and boxes go to the dungeon run as
  now. How the second slot is held is the builder's; `Run.Enter`, `Run.Join` and
  `Run.Copy` must see the same `db.open` and `db.runs` they would have seen with no
  farm on, and there is a test for the herb-at-the-entrance case.
- The session's clock and gold per hour cover both, as they cover several dungeons now.
- Ending the session from inside a dungeon ends the farm too.
- With no live dungeon run, vendor money and repairs during a farm go to the open zone
  entry, else to the session's newest one, else to the next one made, and a vendor
  keeps the farm alive.

### Where it shows

- **Stats organisation (theirs).** "Open World" is one entry wherever dungeons are
  listed or picked. Its summary rolls up every open world run: gold, time, gold per
  hour, loot by source, what was gathered. Under it the breakdown is by zone, then by
  run. Clear records, route columns and boss lists do not apply and are not shown.
- `Run.Focus` is "open world" as a whole when the open or latest run is a world run, so
  the screens compare world runs with world runs and never with a dungeon.
- **Counts (my call).** A zone entry is not a "run" in any count: run totals, gold per
  run, run milestones and records stay dungeon runs only. Gold, time and per-hour
  figures for a session or all time include open world. The Open World summary counts
  its own sessions and zones.
- **The hourly cap** ignores world runs (`src/Lockout.lua`).
- **The panel** shows the current zone's entry the way it shows a run with no route.
  Chat lines name the zone ("Un'Goro Crater: 14g in 42:10"), and print only when the
  farm starts, stops or goes idle, never on a zone change.

### The value heat bar (theirs, drawing B)

A sixth view of the loot bar. The bar is a value scale, cheap on the left and dear on
the right, and the heat shows where the run's pickups sit on it, with the average
marked:

```
1s        10s        1g        10g
░▒▓██▓▒░░░░░░░░▒▓▒░░░░░░░░░░░█░░░░
  herbs         cloth        one epic
             ^ avg 30s
```

- The scale is logarithmic with fixed ends (1s to 10g is my call; anything cheaper or
  dearer sits in the end cell), so the same spot means the same value on every run.
- Each item is placed by its worth each (`run.loot[id].w`); a cell's heat is how many
  were picked up there (`n`), relative to the run's fullest cell. Colour runs from the
  theme's cool end to red.
- The average is total item worth over items picked up. Coin has no per-pickup value
  and is left out of this view.
- This view shows a distribution, so it is the one view whose length does not split
  into segments adding up to `Run.Market`. The existing adds-up test covers the other
  views; this one gets its own tests (placement, heat, average).
- It reads what a run already saves; nothing new is stored. It works for dungeon runs
  too.

### The by-zone bar (theirs)

A seventh view: the session's worth split by where it was made, one segment per zone
and one per dungeon, largest first, small ones folded into "other". Unlike the other
views it is about the session, not the run, and its title says so; its segments add up
to the session's market worth.

## Saved data

- `db.farm` as above, which also holds the zone the player is in and the open zone
  entry. Closed zone entries are kept in their own list (`db.worldRuns`), never in
  `db.runs`, so the dungeon rules read the same data with or without a farm (settled
  while planning). A zone entry has `world = true` and `stays` (seconds from stays
  already finished; the current stay is timed from `lastEntryAt`). Zone names are saved
  beside learned dungeon names.
- Older saves load unchanged: no run has `world`, and `db.farm` is nil.

## Left to the builder

- The exact calls for the zone id and name on Forever, after grepping the installed
  addons for a working example.
- How stats caches are told when a zone entry is closed or reopened.
- The heat bar's cell count and drawing, within the panel's existing bar.
- Names and layout of the Open World entry on each tab, following the existing tabs.
- The order of work. A sensible cut: the farm flag and zone entries with tests, then
  what counts, then the screens, then the two bar views.

## Left to verify in game (agents cannot run the client)

- Which map call gives the zone-level id and name outdoors, and that sub-areas do not
  change it.
- That outdoor loot windows give readable creature GUIDs and names.
- That coin from a corpse is claimed by its loot window with Leatrix fast loot on.
- That herbs picked in Un'Goro are recognised as gathering by the cast, as in Maraudon.
