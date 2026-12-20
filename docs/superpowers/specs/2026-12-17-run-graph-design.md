# Gold per run graph: Overview and glance panel

Date: 2026-12-17. Status: written for the user's approval. The mockup the user approved
is `.superpowers/mockups/graph-v4.html` (local only, git-ignored).

## Intent

The player farms Maraudon for gold, mostly hoping for a Blade of Eternal Darkness. For
them the addon is about **luck**, not performance: they want to look back and see that
"last night I got 8 rings" or "back-to-back runs where everything dropped weapons". They
farm as well as they can and do not want the addon to rank them or hold up a best
possible run to chase. Run times still matter, mostly so they don't run into the
instance lockout.

Below Top Items, the Overview tab is empty space. Farming apps they have used show
graphs of how the farm is going, and they want that here: **a line of gold per run that
grows through the session and goes up and down with their luck**, plus a smaller copy on
the glance panel they keep on screen while they farm.

## Goals

- Overview: a large, animated line graph of gold per run, under Top Items, filling the
  rest of the visible pane.
- Glance panel: a small version of that graph under the source bar, which the player
  can fold away.
- It should be fun to look at. Good runs should tower over the rest (the scale fits the
  data and does not start at zero), luck spikes and epics stand out, the line draws
  itself in, and hovering a run tells its story (gold, time, best drops).
- A quiet comparison: a dashed line at the all-time average per run, with green shading
  where the line is above it and red where it is below.

## Non-goals

- Loot, Runs and Records tabs stay as they are. The Runs tab's gold-per-run bars stay.
- Records per dungeon: the player wants an overall Records tab plus one per dungeon if
  the addon grows past Maraudon. That is a separate project, for later.
- A settings switch for the mini graph. Folding it is enough.
- Any lockout counter. It was mentioned but not asked for here.

## Anti-goals

- Nothing that reads as a score to beat: no "best possible run", no "you were slow".
  Wording is about luck ("vs your average"), never about skill.
- A flat line. If good runs don't stand out, the graph has failed.

## Decisions the user made

1. **Overview keeps its order:** header (gold per hour, session gold, runs, length),
   Where it came from, Top items (the user likes it as is), then the graph.
2. **The graph plots gold per run**, valued as everywhere else (`Run.Market`), going up
   and down run by run. It is not a running total.
3. **Dashed all-time average line**, so the player can see whether they are above or
   below it.
4. **Long spans are grouped and averaged** instead of plotting hundreds of points: a
   long session by hour, all time by bigger periods up to months.
5. **All time** adds up everything on Overview (totals, sources, top items), as it
   already does. Only the graph needs grouping.
6. **Look and motion as in the mockup (v4):** scaled to the data, smooth glowing curve,
   fade under the line, green/red shading against the average, gold labels on each
   point, the line drawing itself in, points popping in, the open run pulsing, and the
   hover guide line, ring and tooltip.
7. **The glance panel gets a smaller, simpler version** under the source bar, which
   the player can fold away.
8. **The panel shows the last 12 runs** by default (picked after comparing 5, 8, 10,
   12, 15 and 24 side by side in `.superpowers/mockups/mini-graph-experiment.html`).
   **A small button on the panel flips it to the whole session and back**, so the
   player never has to open the window for it.
9. **The panel's dashed line is this session's average**, so the player can see
   whether the current run is good or bad for tonight. Overview keeps the all-time
   average.

## My calls (the user can overturn any)

- **Luck spike:** a point worth at least 1.5× the average its graph shows (all-time on
  Overview, this session's on the panel) gets a gold point,
  a glow and a bold label. All 14 saved runs have several blue drops, so marking "a
  notable drop" would mark every point.
- **Epic:** a point whose runs looted an epic (quality 4 or better) gets a purple ★
  and a purple label. This is where the Blade will show up.
- **Spikes wait for an average:** no spike markers until the average they're measured
  against holds at least 3 closed runs. Before then it means too little.
- **The average** is the mean `Run.Market` of closed runs. On Overview that is every
  closed run across every session, the same line in every view. On the panel it is the
  closed runs of the session the panel counts (`View.DefaultSession`). The open run is
  left out of both, so the line doesn't move while you loot. With no closed run to
  average, no line is drawn.
- **Grouping ladder** (at most `MAX_POINTS = 20` points): use the finest grouping that
  fits.
  - One session: run, then clock hour.
  - All time: run, then session, then calendar day, week (starting Monday), month.
    Months are used even past 20.
  - A grouped point is the **average gold per run** of the runs it holds, so it stays
    comparable to the average line. A run belongs to the group its `startAt` falls in.
- **The open run** is drawn hollow and pulses. A group holding it is drawn the same way.
  It moves as loot comes in, with no animation.
- **Scale:** from the lowest to the highest of the points and the average, with 12% of
  that range added above and below, never below 0. Two gridlines are labelled in whole
  gold. With a single point, it sits in the middle.
- **Big runs poke out the top (both graphs).** The experiment showed that one huge run
  (an epic) squashes every other point flat. So the top of the scale is capped at the
  larger of 1.6× the 75th-percentile point and 1.3× the average. A point above the cap
  is drawn at the top edge with a small ▲ in its marker colour. Its label and tooltip
  give its real gold. Nothing is capped when no point is above the cap.
- **Too few runs:** with no runs, Overview shows nothing new (it is already empty).
  With 1 point, Overview shows that point and the average line. The panel strip stays
  hidden until there are 2 points.
- **Header line above the graph:** "GOLD PER RUN" (or "…, HOURLY", "…, BY SESSION",
  "…, DAILY", "…, WEEKLY", "…, MONTHLY"). On the right, "best <gold>" in coin colour
  and "avg <gold>".
- **Point labels (Overview only):** each point's gold, in green above the average and
  red below. Spike and epic labels are larger and bold. On the panel, only the last
  point is labelled, at the right end.
- **Tooltip:**
  - A run: "Run #n" (numbered as on the Runs tab), "(open)" if it's the open run, then
    Gold, Run time (`Run.Time`, or "-" if it didn't clear), vs your average (+/-%,
    green or red), and Best drops.
  - A group: its label (e.g. "10pm", "Dec 17", "Week of Dec 15", "May"), Gold per run,
    Runs, vs your average, and Best drops with counts ("Blackstone Ring ×3").
  - Best drops: up to 4, highest total worth first, in quality colour. Only drops of
    quality 3 or better, or worth `Run.KEEP_WORTH` or more, count. They come from
    `run.loot` (by `wt`), or from `run.items` for runs saved before `loot` existed.
  - The panel's tooltip is shorter: the run, its gold and vs-average, and its single
    best drop.
- **The panel always plots single runs, never grouped:** the last 12 runs of the
  session it counts (`View.DefaultSession`), or every run of it when switched. While
  farming, each run is the story, and long spans belong to Overview. So the panel has no
  group tooltip, and "2 points" means 2 runs.
- **The switch:** a small text button in the strip's top-left corner, reading
  "LAST 12" or "SESSION" in muted text (theme text on hover, with a tooltip "Show the
  whole session" / "Show the last 12 runs"). A click flips it and replays the draw-in.
  It is saved as `db.hud.graphAll` (default `false`). It is hidden when the session has
  12 runs or fewer, since both views would be the same.
- **Crowding:** when the panel shows more than 12 points, the ordinary point dots are
  left out. Spikes, the epic ★ and the pulsing open run stay marked, and hover still
  works for every run.
- **The strip shows in both panel states.** A run stays open after it is cleared,
  until the next one starts, so a new point appears when the player walks back in: the
  run just finished turns solid and a new hollow, pulsing point is added. When no run
  is open (rate-only, `BODY_RATE`, e.g. after a run went stale), the strip sits right
  under the gold-per-hour line. The fold tab is always the panel's last row, and the
  panel's height is the body plus the strip (if shown and unfolded) plus the tab.
- **Fold:** a 12 px tab under the panel's mini graph (▴ / ▾) slides it closed or open.
  The state is saved as `db.hud.graph` (default `true`, shown). This adds a field to
  `db.hud`, which `ApplyDefaults` fills in for older saves.
- **Reduce motion** (`Anim.Reduced`): no draw-in, pop or pulse. Everything is drawn at
  once.

## Approaches considered

1. **A curve made of game line segments (picked).** `CreateLine` works on Forever:
   AtlasLootClassic and BetterBlizzFrames' `forever` build use it. Each gap between
   points is split into short straight segments along a Catmull-Rom curve, so the line
   looks smooth. Underneath, thin texture columns (about 2 px wide, pooled) draw the
   purple fade and the green/red band, each column sized to the curve's height at its
   x. A second, wider and fainter line behind the first gives the glow. This matches
   the mockup closely, costs a few hundred pooled textures on Overview and far fewer on
   the panel, and is only redrawn when the data changes.
2. **Straight segments only, no fill.** Cheap and simple, but it looks like the flat
   chart the user rejected.
3. **Rotated textures instead of `CreateLine`** (the old way to draw lines before the
   API existed). More code for the same result, since `CreateLine` works here.

## Architecture

- **`src/Graph.lua` (new, no game calls, tested).**
  - `Graph.Points(db, now, sessionID, opts)` returns the model: `{ points = { { label,
    value, open, spike, epic, n, time, drops, ... } }, avg, lo, hi, unit, title, best }`.
  - It takes a `date` function in `opts`, so tests can pass `os.date` and the game
    passes `date`. Calendar grouping needs local time, and `src/` logic must stay free
    of game calls.
  - `Graph.Smooth(xs, ys, steps)` returns the curve's points.
  - `Graph.HeightAt(curve, x)` gives the column heights.
  - View-level formatting (money strings, labels, colour keys) goes through `View` as
    for every other tab. Either `View.Graph` wraps `Graph.Points`, or `Graph` returns
    formatted fields the way `View` does. That's left to the builder.
- **`src/Chart.lua` (new, game calls, proven in game).** One renderer used by both
  places: `Chart.New(parent, opts)` and `chart:Draw(model, size, animate)`.
  - It owns its pools (lines, columns, points, labels, hit frames) and its own
    hover, guide line, ring and tooltip.
  - `opts` picks the full style (labels, gridlines, bigger points) or the mini style.
- **`src/Window.lua`:** `Draw.overview` places the chart under Top Items, with a height
  equal to the visible pane height left over (at least 120 px).
- **`src/UI.lua`:** a 46 px strip and the fold tab below the source bar and legend.
  The panel's height accounts for them (`BODY_FULL` plus the strip when it's shown and
  there are 2 or more points).
- **New files** go in `OneMoreRun.toc` above `src\Init.lua`. Every new WoW API used
  (`CreateLine` / `SetStartPoint` / `SetEndPoint` / `SetThickness`, `date`) goes in
  `.luacheckrc` `read_globals`.

## When it animates

- **Overview:** the draw-in runs when the tab is shown, when the session picked
  changes, or when the number of points grows. It does not replay on the window's
  0.5 s redraws, which happen with every loot.
- **Panel:** the draw-in runs only when a new point appears (a new run started and
  the previous one closed). A redraw that only moves the open point is instant.
- Draw-in takes about 1.1 s with an ease-out. Each point and its label fades in as the
  line reaches it. The open point pulses (`Anim.Pulse`), and a spike point gets a soft
  gold glow.

## Testing

Busted specs for `src/Graph.lua`:
- the panel's last-12 window and whole-session mode, and the session average;
- the top cap: points above it are flagged and keep their real value, and there's no
  cap without an outlier;
- the grouping ladder at each step, for one session and for all time;
- group averages, and that the open run counts in its group and is flagged;
- the average leaves out the open run;
- the spike threshold, and that spikes wait for 3 closed runs;
- the epic flag;
- best drops from `loot`, and from `items` for older runs;
- 0, 1 and 2 points;
- `lo` and `hi` padding never below 0;
- the curve passes through every point.

The drawing, hover, fold and animation are proven only in game. After installing, the
user should open Overview on a session and on All time, hover a few points, watch the
panel's strip get a new point when a run closes, flip LAST 12 / SESSION, fold and
unfold it, and `/reload` to check both are remembered.

## Changelog

One line under `## [Unreleased]`: a gold-per-run graph on Overview and a foldable mini
graph on the panel.

## Left to the builder

- Whether formatting sits in `View` or `Graph`.
- How many segments per curve span, and how wide the columns are. Keep it smooth at
  560 px without visible steps.
- Exact colours, alpha and glow width, taken from the active theme as the mockup does.
- Where the tooltip sits so it stays inside the window or the screen.
