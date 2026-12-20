# Premium motion: a living graph, boss cards, ribbons

Date: 2026-12-18. Status: written for the user's approval. The mockups were shown inline
in the design conversation; none are kept.

## Intent

Before the addon goes on CurseForge, the player wants a polish pass on motion: the
glance panel should feel premium and alive without being flashy. They also plan to
stream the panel (cropped by OBS) as part of a TikTok gold-farming stream, so it
should be a visual aid that viewers enjoy.

The finding that shaped everything: the player's eyes are on the farm, and the panel
sits in peripheral vision. Small motion at the edge of the screen never reaches them.
The only thing they reliably notice today is the drop toast under the panel: big, in a
spot they glance at, and up long enough to read. So this pass favours **fewer, bigger
moments that are worth a glance and land when the player would look anyway**, readable
text over anything, and ambient motion that serves the audience and stops when nothing
is happening. The player wants frequent small rewards ("a little more dopamine"), with
rare ones feeling bigger.

## Goals

1. The live run on the panel's graph feels alive while it is being farmed.
2. Each boss kill's loot shows as one readable card under the panel.
3. Good runs get a moment when they land, scaled by how good they were, often enough to
   be seen most sessions.
4. Ribbons across the panel for rare moments: the richest run and kill milestones.
5. Kills are counted per mob type (newly possible, see section 4), proven in a real
   run before anything is built on them.
6. The panel can be made bigger.
7. Every session gets a kickoff instead of an empty panel and a red "-100%".

## Non-goals (this pass)

- Motion in the full window (open/close, tab glide, hover fades, bars growing). Later,
  mocked from a screenshot of the real window.
- More ribbon types (fastest run, best session, run-count milestones).
- Any change to how runs, gold, the graph's scale or its cap are computed. Only how
  changes between them are shown.
- The Overview tab's large graph. Everything here is the panel's mini graph.

## Anti-goals

- Looping or idle motion when no run is open. Between runs the panel is still.
- Text that cannot be read over the game world: every floating label sits on a dark
  backing.
- Calling anything a kill that is not one. Corpses looted are still not kills
  (CLAUDE.md). The new count comes only from the game's killing-blow event.
- Wording that ranks the player's skill. Richest run, not "best performance"; "over
  avg", not "you beat your average" (the luck framing from the run-graph design).
- Celebrations that fire on the alt after logging over, or twice for the same thing.

## Approaches considered (the live run on the graph)

The open run is plotted at the gold it has so far, so a new run dives to the floor on
entry. Four ways were mocked:

- **A. Honest line, made alive** (picked). Keep the true value; add spring, sparks,
  tags. The player prefers seeing the real climb.
- B. Projected point (so far + an average rest of run, with a narrowing cone). Liked,
  but the player chose A.
- C. Hybrid of A and B. Not chosen.
- Rising column, or holding the dot at the previous run's height. Rejected: the column
  hides the line, the hold is dishonest and sits still early on.

The dive at the start is softened, not removed: the player said a faint start is enough.

## 1. The graph (src/Chart.lua "mini" style, src/UI.lua)

**Live run, while a run is open:**

- *Faint start.* Until the run's first loot, the segment from the last closed run to
  the open point is drawn faint and dashed, and the open point is a hollow, muted dot.
  It becomes the normal solid line with the first loot.
- *Spring.* When the open run's value rises, the tip does not jump: it moves to the new
  value with a slightly underdamped spring (a small overshoot that settles in about
  0.4 s). Only the tip and its segment move; the rest of the curve is not re-drawn in.
- *Sparks.* Each gain throws 5 to 7 small gold sparks from the tip that rise, drift
  and fade in under a second. Pooled textures.
- *Gain tag.* "+9g" (the amount gained, as one figure, merged per burst the same way
  the loot chips are, `Anim.Merge`) floats up beside the tip for about 1.4 s on a dark
  backing.
- *Crossing the average.* The first time in a run that the open run's value reaches the
  average, the tip turns green and a small glint runs along the dashed average line
  from left to the tip. Once per run.
- *Eased rescale.* When the graph's top changes (`Graph`'s model: fit plus the cap),
  the vertical range eases from the old top to the new one over about 0.5 s instead of
  snapping. The rules for the top and the cap stay as they are.
- *Capped live run.* When the open run is above the cap it stays pinned to the top edge
  with its marker, and keeps animating: the marker pulses on each gain, the label keeps
  counting up, sparks and tags fire from the top edge.

**When a run lands.** A run *lands* the moment every boss on its dungeon's route has
been looted (a loot window has shown that boss as a source), in any order. Trash before
or after does not matter. A boss corpse with nothing on it opens no window, so as a
fallback (builder's call; the player agreed an empty boss should only cost gold, never
the moment) a run whose route bosses are all killed also lands when the
player walks out of the instance, if it has not landed yet. A run whose dungeon has no
route, or that is abandoned before every route boss is killed (a death and reset),
never lands and gets no moment; it is plotted as normal. Landing never depends on the
run closing, so logging to an alt or a new session triggers nothing.

"The graph's average" is the dashed line the panel shows. The first run of a session
has none (the panel's average leaves the open run out), so it is judged against the
dungeon's all-time average instead (builder's call; otherwise the first run of every
session could never be Good).

At landing the run's value is judged into one tier:

| Tier | Rule | What plays |
|---|---|---|
| Good | value >= the graph's average | the point pops (a gold ring expands and fades) and a "+12g over avg" tag rises and fades over about 2 s |
| Great | richest run of this session, from the session's second run on | a star bursts in on the point (scales up, rotates a little, 8 rays fade) and stays on it; the session's previous star goes back to a dot |
| Richest | richer than every other run of this dungeon (`Stats.Records` richest run, the open run left out) | a bigger star burst, plus the "Richest run" ribbon (section 3) |

A below-average run lands quietly with its value as a plain tag. After landing, later
loot keeps updating the point quietly; if it lifts the run into a *higher* tier, that
tier's moment plays then. A tier never plays twice for a run (kept on the run, so a
reload does not replay it).

The session's richest run keeps its star on the graph whenever it is in view. The mini
graph already marks a point with an epic drop with a star icon (`STAR` in
src/Chart.lua); the richest-run star must look clearly different, and a point can carry
both (builder's call on how). The
light pillar under the best run, and a timed twinkle, were mocked and rejected.

## 2. The boss card (src/UI.lua, src/Source.lua, src/Tracker.lua)

One card per boss loot window, under the panel, where the drop box shows today.

- **Header:** the boss's name and the card's total, counting up as rows arrive.
- **Rows,** sliding in one after another (about 0.38 s apart), in this order:
  1. each item of quality green (2) or better, in its quality colour, with icon and
     value;
  2. each white or grey stack whose worth (`Run.Worth` x count) is at least the row
     threshold, with an "AH" tag when its worth came from an auction price;
  3. one line for every other white and grey: "+ 4 common · 38s";
  4. one line for the coin, when there is any.
- **Lifetime:** 10 s by default, set in Settings ("Card stays for", 4 to 30 s). A thin
  line along the card's bottom drains over its lifetime. Hovering the card holds it.
  It fades out.
- **Stacking:** a second boss's card while one is still up stacks above it (newest on
  top). The overlap is normal on this route (Rotgrip dragged to Gizlock).
- **Row threshold:** set in Settings with the gold and silver boxes the sound
  thresholds use (`ns.ParseAmount`). Default 1g. 75s must be possible.
- **Settings home:** the card's two settings sit with the existing toasts switch, and
  the card obeys that switch.
- **Mob drops** keep today's single drop box, unchanged.

The card's items and coin arrive after the window as separate events (CLAUDE.md), so
the card opens when the loot window shows a boss source and fills as claims arrive. A
claim must therefore carry which boss it came from, not only the kind "boss": the
source pool keeps the boss's creature id with its share. Leatrix fast loot empties the
window on `LOOT_READY`; the existing `LOOT_READY` / `LOOT_OPENED` handling already
covers reading it.

## 3. Ribbons (src/UI.lua, src/Career.lua)

A ribbon is a band across the middle of the panel: dark backing, gold rules above and
below, gold small-caps text and a quieter detail after it. It opens (fade and a vertical
scale from 0), holds, and fades. At the moment it opens a light sweeps once across the
panel's header crest.

- **Richest run:** "RICHEST RUN · was 66g 02s", about 4 s, fired by the landing tier
  above. It fires live, the moment it is earned, at most once per run.
- **Kill milestones:** "1,000 KILLS · all time". Steps: every 50 kills up to 500, every
  100 up to 2,500, every 250 after that. Ordinary steps hold about 3 s. Round numbers
  (500, 1,000, 2,500, 5,000 and every multiple of 2,500 after) hold about 5 s and also
  get the crest sweep and the cha-ching.
- **One at a time:** a ribbon that comes while another is up waits for it.
- **Settings:** one switch, "Ribbons", on by default.
- Kill milestones are a new `Career` milestone with its own step ladder (not
  `Career`'s 1 / 2.5 / 5 ladder), saved in `db.career.milestones` like the others, and
  filled in silently on first load so an upgrade cheers for nothing old.

## 4. Counting kills, by mob type (src/Tracker.lua, src/Run.lua, src/Career.lua)

The player wants to know how many kills they have collected, **broken down by mob**:
how often Rotgrip brings one hydra or two, what they pulled by falling into the wrong
room. The breakdown matters more than the total. Totals: one for bosses alone (as the
Career tab has today) and one for everything, never mobs mixed into the boss number.

**What the client offers.** The combat log is blocked, but two plain events remain:

- `UNIT_DIED` (a frame event on this client, with the dead unit's GUID). DBM-Core
  registers it on Forever (modules/Loading.lua) but only outside instances, and skips a
  GUID that comes through secret. Whether the GUID is readable inside Maraudon is
  unknown.
- `PARTY_KILL` (attacker GUID, target GUID): the player's or their pet's killing blow.
  ForeverPVPLog and SoulDex use it.

A creature GUID carries its creature id, which gives the mob type. Loot-window GUIDs
are already readable in the instance (src/Source.lua reads them), so dead-unit GUIDs
may be too. The player is confident this is solvable (DBM tracks kills), and it is
treated as a requirement, not a maybe.

**Step one, a probe:** register both events through `ns.On` and only log them
(`ns.Debug`, kept in `OneMoreRunDB.log`): time, every argument's readability, the
creature id when the GUID reads, and whether a `PARTY_KILL` attacker is the player or
the pet. The player plays one run; the log is read against the run's boss kills and
corpses looted (`run.trash` is per creature id). No count is shown and no milestone
fires in this step.

**Step two, built on what the probe shows:** each run keeps its kills per creature id
(a new field, e.g. `run.mobKills = { [npcID] = n }`; `run.kills` is the boss list);
route bosses come from their encounter events as today and are not counted twice. The
dedupe rule (`UNIT_DIED` and `PARTY_KILL` for the same death; a repeated event) is
settled from the log. If GUIDs come through secret inside, the probe's log decides the
fallback (for example attributing a death to the creature whose corpse is then looted);
choosing that fallback comes back to the player before it is built.

**Where it shows** (my proposal):
- Career tab: the existing boss list gains the mobs beneath it, each with its lifetime
  count, with two totals: bosses, and all kills.
- Runs tab: a run's tooltip lists its kills by type ("Rotgrip, Gizlock, Noxxion,
  2 Deeprot Stompers").
- The total starts at zero on upgrade for mobs (never seen before); the boss total keeps
  its history.

**Ribbons:** kill milestones (section 3) count all kills, bosses plus mobs.

## 5. Panel size (src/UI.lua, src/Settings.lua)

A "Panel size" slider in Settings, 80% to 200% (frame scale; the game redraws text at
the new size). The panel's top-left corner stays put on screen when the size changes,
so an OBS crop only grows. The boss cards and ribbons are parts of the panel and scale
with it.

## 6. Session kickoff (src/UI.lua, src/View.lua)

Today a session starts with 0g per hour and a red "-100%" (the session against the
all-time rate), an empty source bar, and no graph (the strip shows from two runs). The
player loved the replacement:

- **Kickoff ribbon** when the player walks in for a session's first run:
  "SESSION 14 · MARAUDON" (the session's number and the dungeon), with the crest sweep.
  Once per session, never on a reload.
- **Last session in place of the rate** until the session's first run lands: muted
  "last session 58g 20s/hr · 9 runs" (the previous session's best-of rate and run
  count). Then the live rate and its percentage take over. No "-100%" ever shows.
- **Ghost graph:** while the session has fewer than two runs, the strip shows the
  previous session's runs as a faint dashed line labelled "last session", and the new
  run's live tip climbs over it. When the session's second run lands the ghost fades out
  and the normal graph takes over.
- **Waiting shimmer:** until the run's first loot, "this run" reads "waiting for first
  loot" with a slow shimmer; it then fills in and the first gain tag fires.
- With no previous session (a first install), the rate line shows "first session" and
  the strip stays hidden as today.

## Across everything

- **Reduce motion** (`db.hud.reduceMotion`): springs, sparks, slides, sweeps, star
  bursts and the eased rescale are skipped (values set at once). What carries
  information stays: colours (the green tip, quality colours), tags and the star (shown,
  not burst), the boss card (rows appear at once), and ribbons (shown and hidden
  without the open and close motion).
- **Cost:** no OnUpdate runs while nothing is moving. Sparks, tags and the spring stop
  their updates when settled; the panel's existing once-a-second tick is unchanged.
- **Pools:** sparks, tags, card rows and cards come from pools and are reused.
- **Theme:** every colour comes from the active theme (src/Theme.lua), except quality
  colours, as today.
- **Tests:** the parts with no game calls get specs: the landing tier rule and its
  "never twice, only upward" state; "every route boss looted" from a run; the kill
  milestone ladder; the card's row split (highlighted, valuable white, common line,
  coin) and that its rows add up to its total; the per-boss claim in `Source`; kills
  per creature id and their dedupe; the kickoff's "last session" figures.
- **Saved data:** new fields are optional and older runs load as they are (CLAUDE.md).
- **Changelog:** one line per player-facing change under `## [Unreleased]`.

## Order of work

1. The kill probe (smallest, and it needs a real run, so it goes first and is played
   while the rest is built).
2. Panel size.
3. Graph: live run, eased rescale, capped tip.
4. Boss card.
5. Landing tiers.
6. Ribbons: richest run, then kill milestones once kills are counted.
7. Kills per mob type, from the probe's findings.
8. Session kickoff.

## Left to the builder

Exact timings, sizes and easing within the ranges above; texture choices for sparks,
star and rays; how the card's rows are laid out within the panel's width; Settings
wording beyond the labels named here.
