# OneMoreRun UI redesign: glance panel, deep window, themes

Date: 2026-12-17. Status: approved for planning by the user after the mockup
(`.superpowers/mockups/hud-v1.html`, local only, git-ignored).

## Intent

The player farms Maraudon for gold and wants to watch how they are doing while they
play, then share the results with other farmers. The current panel shows everything at
once: a table with a row per source and vendor and auction columns side by side, plus
share, per run, per hour and counts. It does everything that was asked, but nothing
stands out, so it cannot be read mid-pull. The player said the earlier request was
the problem, not the build.

What they want now:

- **A glance panel** that stays on screen while farming: one big number and the few
  things that tell them whether this run is going well.
- **A deep window** with everything the farm earns in the dungeon (bosses, mobs,
  skinning, herbalism, mining, coin and so on), good enough to screenshot and share.
- **A premium look**: easy-to-read text, good colours, tasteful animation, a polished
  feel overall.
- **Three themes** (Neutral, Horde, Alliance), so farmers can personalise it.

## Decisions the user made

1. **The headline number is gold per hour for the whole session**, on wall-clock time:
   resets, vendor trips and the walk out all count (`Stats.Compute` `elapsed`). The
   "inside only" and "clearing only" rates are secondary efficiency figures.
2. **Each item is valued at whichever is higher, its vendor price or its auction
   price.** Soulbound (bind on pickup) and quest items always count at vendor price.
   This is the number used everywhere: gold per hour, run gold, every source row. No
   screen shows vendor and auction side by side any more.
3. **Each item's count is recorded per run**, so the Loot tab can show "Thick Leather
   ×118". Runs saved before this show what they have and no more.
4. **Text uses the game's own font** (`Fonts\FRIZQT__.TTF` via `STANDARD_TEXT_FONT`).
   No font is bundled for now.
5. **They approved the mockup**: the layout, three themes, animations and tabs as
   shown.
6. **Every gathering profession counts, not only skinning and herbalism.** Maraudon
   has mining nodes too. Mining is added as its own source in this round (see
   "Gathering sources").
7. **Reset instance stays one click away.** The panel keeps a small row of icon
   buttons: Reset instance, open the window, Settings. `/omr reset` does the same. The
   window's session button is labelled "Start new session" so it can't be mistaken
   for an instance reset.
8. **A session dropdown in the window header drives every tab.** It opens on the
   current session, or the latest one if none is live, and lists earlier sessions
   and "All time". Records are always all-time.

## Calls Claude made (the user can still overrule these)

- **The auction house's 5% cut comes off the auction price before the comparison.**
  The worth of one item is `max(vendor, floor(ah * 0.95))`. Without the cut, items
  whose two prices are close would always look better at auction.
- **A figure that includes an auction price carries a small "est" marker.** A tooltip
  gives the vendor-only figure. Auctionator's price comes from a scan, not a sale.
- **The theme follows the character's faction by default** (`UnitFactionGroup`). A
  chosen theme is saved in `db.hud.theme` and overrides the faction.
- **"Share to chat" pre-fills the chat box with a one-line summary** and never sends
  it. The player presses Enter, and can pick the channel first.
- **The deep window replaces the History window and the full-table mode of the
  panel.** Chat commands (`/omr stats`, `/omr runs` and the rest) stay as they are.
  `/omr full` and `/omr history` now open the window.

## Goals, non-goals and anti-goals

**Goals**
- The glance panel can be read in under a second mid-fight.
- The deep window covers every income source in the dungeon and is fit to screenshot.
- The three themes look deliberate, not recoloured.
- Animation makes changes noticeable, and the player can turn it down.

**Non-goals**
- No new tracking of things that need the combat log (still blocked).
- No libraries (LibSharedMedia, Ace and the like). No bundled art or fonts.
- No session goals, bag-space warnings or scan-age tracking in this round. Those are
  later ideas.

**Anti-goals** (a build that does these has failed, even if it works)
- Folding auction prices into `Run.Gold`. `Run.Gold` stays vendor-only and is still
  recorded (CLAUDE.md). The headline uses the best-of figure, which is a separate
  number.
- Animation that distracts during a pull or blinks on every coin in a fast-loot burst.
- Calling the mob count a kill count (it counts corpses looted).

## Constraints

From CLAUDE.md and the client:

- Lua 5.1, Interface 16001. Forever's API is undocumented. Every API used must have a
  working example in an installed addon. The survey found these:
  - **AnimationGroup** with `Alpha`, `Translation` and `Scale`. Guard
    `SetScaleFrom`/`SetScale` (DoesItDie/Display.lua, LaguneXP/Notify.lua).
  - **Gradients**: `SetColorTexture(1,1,1,1)` then
    `pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(...), CreateColor(...))`. If
    that fails, try `SetGradientAlpha`, then a flat colour.
  - **Borders**: a 1px backdrop of `Interface\Buttons\WHITE8X8` (`BackdropTemplate`),
    or four thin textures.
  - **Bars**: a `StatusBar` with the `WHITE8X8` texture and a spark at the fill edge.
  - **Crests**: `Interface\TargetingFrame\UI-PVP-Horde` / `-Alliance`, and
    `Interface\BattlefieldFrame\Battleground-Horde` / `-Alliance`. Neutral uses a gem
    icon (`Interface\Icons\INV_Misc_Gem_Amethyst_02`, or another gem icon that exists).
  - **Round icons**: `CreateMaskTexture` with
    `Interface\CharacterFrame\TempPortraitAlphaMask`.
- Declare every new global and API in `.luacheckrc`.
- No logic in UI files that a test could cover. Anything numeric goes in
  `src/Stats.lua` / `src/Run.lua` and takes `db` and `now`.
- A change to the shape of `OneMoreRunDB` must still load older saves.
- Buckets must still add up to the run totals (there is a test). That holds for the
  best-of figure as well as vendor.
- Fast loot (Leatrix) means loot can arrive in bursts. Throttle animations: at most
  one floating chip every 0.5 s, with amounts merged in between.
- `UI.lua` and the new window can only be proven in game. Lint and tests cover
  everything else.

## Approaches considered

1. **Restyle the existing panel and table.** Cheapest, but it keeps the problem: one
   surface trying to be both the glance and the deep view. Rejected.
2. **Glance panel plus one tabbed window (chosen).** The panel shows only what matters
   mid-run. The window holds everything and replaces History. Each has one job, and
   the window is the shareable thing.
3. **A panel that grows into the full view in place.** One frame, but a big panel
   covers the screen while farming, and a tabbed layout does not fit an expanding HUD.
   Rejected.

## The design

### Values: one figure everywhere

- `Run.Worth(item)` becomes `max(value, floor(ah * 0.95))`. `ah` is already nil for
  BoP and quest items (`Tracker.AuctionPrice`, bindType 1 or 4), and when the
  "use auction" setting is off.
- `Run.Market(run)` (coin plus `marketValue`) is the figure shown as "gold". Rename it
  in the UI only: label it "gold" and mark it "est" when it differs from `Run.Gold`.
  Keep the stored field name.
- Old runs keep the `marketValue` they saved, which has no 5% cut. Do not recompute
  it.
- `Stats` gains best-of per-hour, per-run and per-count figures alongside the vendor
  ones (`marketPerHour` exists already). Shares are taken of the best-of total.

### New data: item counts per run

- `run.loot = { [itemID] = { n = count, v = vendor each, w = worth each } }`, filled
  in by `Run.Loot` for every item, not only the notable ones. `run.items` (notable
  drops) stays as it is.
- Runs without `loot` load normally. The Loot tab lists whatever it can from
  `run.items` and `gather` for those runs.
- Add a test that the per-item totals of a run add up to `itemValue` and
  `marketValue` for a run recorded after this change.

### Gathering sources: Mining added, room for more

Today `src/Tracker.lua` recognises only the Skinning (8613) and Herb Gathering (2366)
casts, so ore and gems from a node land in Other.

- **Mining becomes a source**, `mine`, recognised from the player's Mining cast
  (spell 2575; compare by name, as for the other two). The first loot window after
  the cast is the node's. Ore, stone and gems from it go to `mine`, and
  `run.gather.mine[name]` counts them.
- **Counts:**
  - `run.casts.mine`: nodes mined.
  - `db.profs[char].mine`: this character mines. The row only shows for characters
    who have used the profession, like the others.
- **On screen:** Mining gets its own colour on the panel's source bar, its own row
  in Sources (expanding to each ore and gem with count and gold), a "per node"
  figure, and a place in the Overview's "gathered" tile.
- **Other gathering professions** go in the same way: a spell id, a source key, a
  bucket colour and a label. Make it data-driven: one table in `src/Data.lua` lists
  the gathering professions as `{ key, spellID, label, unit }`. Then the Tracker,
  Stats and the UI all loop over that table, and adding one is a single entry. Only
  Mining is added now. Nothing else gathers in Maraudon.
- **Older runs:** they have no `mine` bucket and load as before. A Mining cast that
  is seen before this change is installed stays in Other.
- **Mining colours:**

  | Theme | Colour |
  |---|---|
  | Neutral | `8FA3B8` slate |
  | Horde | `A8A29A` |
  | Alliance | `B8C2D1` |

  Each stays distinct from the theme's mob colour.

### Glance panel (`src/UI.lua`, rewritten)

About 250px wide and four lines. It can be dragged, locked and set click-through, and
it remembers its position (the existing `db.hud.rx`/`ry` anchor).

```
[crest] MARAUDON · RUN 7          14:32  ▤
142g / hr                  ▲ +6% vs avg
Run 36g 60s est       Gizlock 8:21 −0:12
[████ boss ██ mob █████ skin ██ herb █ coin]
 legend
```

- **Line 1**: the crest, the run number, the run timer (`Run.Time`) and three small
  icon buttons with tooltips: Reset instance, open the window, Settings. Once the last route boss dies, the timer turns green and
  shows "✓ 13:51".
- **Line 2**: session gold per hour (best-of, wall-clock) in large type, and the
  change against the all-time average per hour (▲/▼ plus colour, so colour is never
  the only signal).
- **Line 3**: this run's gold (best-of, "est" marker) and the last boss killed with
  its split against the best (`bosses[id].bestAt`). Before any kill it shows the next
  route boss's best split.
- **Line 4**: a bar coloured by source for this run (boss, mob, skin, herb, mine,
  coin, and other when it isn't zero). Hovering it shows each source's gold and share, then the
  vendor-only total.
- **Drop pop-up**: a toast that slides in under the panel for any item of quality 3
  or higher, or worth at least `Run.KEEP_WORTH`. It shows a round icon, the coloured
  name, the source and the value, and fades after 4 s.
- Outside Maraudon with no open run, the panel shows the session line only.

### Deep window (`src/Window.lua`, new, replaces `src/History.lua`)

About 560px wide. The header shows the crest, a session dropdown (current or latest
session, earlier sessions, All time) that every tab except Records follows, the
session's length and run count, and "Prices from Auctionator" (no scan age yet).
With no runs at all, each tab shows a short "No runs yet: walk into Maraudon to
start" line. Five tabs:

1. **Overview**
   - Tiles: gold/hour (large, with the change against the average and the best),
     session gold (vendor-only underneath), per run, average clear (best
     underneath), average cycle, time in the dungeon as a % of the session, and the
     number gathered (skins, herbs and nodes).
   - "This run vs your best run": two rows split at each route boss.
   - "Gold per run this session": a bar for each run, with the best run in gold and
     the current run in the accent colour.
2. **Sources**
   - One row per source with a colour dot, a share bar with %, session gold, per
     run, per hour, count, and "each" (gold per kill, per corpse, per skin, per herb,
     per node, per pickup).
   - Clicking a row expands it:
     - **Bosses**: each boss with kills and gold.
     - **Mobs**: corpses looted for each npc id. The name comes from a static table
       of Maraudon mobs in `src/Data.lua`; an unknown id shows "Mob #id".
     - **Skinning, Herbalism and Mining**: each material with its count and gold.
   - A total row at the bottom.
   - The rule from CLAUDE.md stays: a profession row shows only when the character
     has used that profession.
3. **Loot**
   - The most valuable items this session (name in quality colour, count, each,
     total, and how it was priced: "auction", "vendor", or "vendor (soulbound)").
   - A quality bar with counts.
   - "Cash in hand": sold to vendors (`vendored`), repairs and purchases (`spent`),
     junk destroyed (`destroyed`, `destroyedValue`).
4. **Runs**
   - The selected session's runs (from the old History window), with a
     column per route-boss split, gold and deaths.
   - The best run is badged. The open run is marked.
5. **Records** (all-time; the screenshot tab)
   - Best session gold/hour, fastest clear, richest run, best drop (with how often
     it has dropped), fastest fight per route boss, lifetime gold, runs and hours,
     and most skins in a run.

The footer reads "Values: best of vendor / auction", with **Share to chat**, **Start new
session** (the existing new-session action) and **Settings** buttons.

### Themes

Three themes, as one table of colours each in a new `src/Theme.lua`. Every frame reads
its colours from the active theme. Changing theme repaints everything with a 0.3 s
fade.

| Role | Neutral "Maraudon Crystal" | Horde | Alliance |
|---|---|---|---|
| Background | `0F0B14` | `140808` | `080C16` |
| Panel | `1B1424` | `24100E` | `0F1729` |
| Border / accent | `9B6BD6` | `B3261E` | `3D6FD9` |
| Accent 2 (rules, tab underline) | `5FD38D` | `D9A441` | `E8C766` |
| Text / muted | `F2EEF7` / `A79BB8` | `F5ECE4` / `B8A396` | `EEF2FA` / `98A6BF` |
| Positive / negative | `5FD38D` / `E5534B` | `7BD35F` / `FF5A4A` | `5FD3A0` / `E5534B` |
| Header gradient | `2A1B3D`→`0F0B14` | `3A0E0B`→`140808` | `13234A`→`080C16` |
| Bars: boss / mob / skin / herb / coin | `C77DFF` / `7C8BA6` / `C98A4B` / `5FD38D` / `FFD100` | `E04A3A` / `9C7A5B` / `C98A4B` / `8FD35F` / `FFD100` | `5A8CFF` / `8896B3` / `C98A4B` / `5FD3A0` / `FFD100` |
| Crest | gem icon, round mask | `UI-PVP-Horde` | `UI-PVP-Alliance` |

Money colours are the same in every theme: gold `FFD100`, silver `C7C7CF`, copper
`EDA55F`. Only the g/s/c letters are coloured; the digits use the text colour.

### Typography and number formatting

Font: `STANDARD_TEXT_FONT` with a 1px shadow. Never a thick outline.

| Size | Used for |
|---|---|
| 22 | Panel gold/hour |
| 24 | Window hero tile |
| 13 | Timer and run gold |
| 11 | Rows |
| 9 | Section headers (uppercase, accent 2) |

Money formatting:
- 100g and over: gold only ("142g").
- 1g to 100g: gold and silver ("36g 60s").
- Under 1g: silver and copper.
- Tight table cells may use "11.4g".

Deltas are always signed and carry ▲/▼ ("−0:12", "+6%").

A pure formatting function goes in `src/Util.lua` with tests.

### Animation

One shared OnUpdate driver handles tweens. AnimationGroups handle fades and slides.

| Animation | Duration | With reduce motion |
|---|---|---|
| Gold counting up when it changes (ease-out) | 0.45 s | set instantly |
| Floating "+12g" chip in the source's colour (throttled to one per 0.5 s, amounts merged) | 1.4 s | off |
| Panel glow pulse on loot | 0.6 s | off |
| Shine passing over the source bar on loot | 0.9 s | off |
| Split chip flash: green if ahead of best, red if behind | 0.8 s | kept |
| Drop toast sliding in and fading after 4 s | | kept, no slide |
| Tab change fade-in | 0.25 s | off |
| Theme repaint | 0.3 s | instant |

Settings (`src/Settings.lua`) gain: theme (Auto by faction / Neutral / Horde /
Alliance), reduce motion, lock panel, click-through, and drop pop-ups on or off.
(The crest shimmer that was here was removed in settings v3.)

## Saved data changes (all additive)

| Key | What |
|---|---|
| `run.loot` | Per-item counts and values, as above |
| `run.by.mine`, `run.gather.mine`, `run.casts.mine`, `db.profs[char].mine` | Mining, as above |
| `db.hud.theme` | `nil` means auto (follow faction) |
| `db.hud.reduceMotion` | Reduce motion |
| `db.hud.locked` | Panel locked |
| `db.hud.clickThrough` | Panel click-through |
| `db.hud.toasts` | Drop pop-ups on or off |
| `db.hud.tab` | Last tab opened in the window |
| `db.hud.compact` | No longer used; ignore it on load |

## What changes in the repo besides code

- **CLAUDE.md, Gotchas**:
  - Replace the breakdown-shape line with this design's shape: the glance panel and
    the tabbed window, one best-of figure, with vendor-only in tooltips.
  - Keep the rule that `Run.Gold` is vendor-only.
  - Add a line saying the headline uses `Run.Market` (best of vendor and auction
    after the 5% cut, vendor for soulbound items).
- **CHANGELOG.md**: lines under Unreleased for the new panel, window, themes, Mining
  and the 5% cut.
- **`OneMoreRun.toc`**: add `src\Theme.lua` and `src\Window.lua`, and remove
  `src\History.lua` if it is retired. Keep the order above `src\Init.lua`.

## Smaller calls settled after review (Claude's)

- **Records only count sessions of at least 30 minutes and 3 runs.** This applies to
  best session gold/hour and to anything else measured per hour, so a short lucky
  session can't sit on the screenshot tab. Records cover the whole account, and each
  one names the character that set it.
- **A split delta when this run sets a new best** compares with the previous best,
  so it shows the time gained.
- **Route bosses are ordered by `Data.order`.** Rotgrip being dragged to Gizlock
  doesn't change that: each boss keeps its own kill time.
- **`run.loot` entries store the bind type** (`b`), so the Loot tab can show
  "vendor (soulbound)".
- **When junk is destroyed, `run.loot` is reduced** as well, so it still adds up to
  the run totals.
- **The "other" source uses the theme's muted text colour** for its bar and dot.

## Left to the builder

- Exact pixel spacing, how textures are split between files, and whether the
  window's tabs are separate frames or one frame that is repainted.
- The tween easing curve, and how the animation driver is organised.
- The static Maraudon mob-name table (which npc ids to include).
- Whether `History.Content` is kept as the data source for the Runs tab or replaced.
- The order the work lands in, provided lint and tests pass at each step.

## How it is verified

- Unit tests for:
  - `Run.Worth` with the 5% cut, including BoP items getting vendor price.
  - Mined loot going to the `mine` bucket, and an old save without `mine` still
    loading.
  - `run.loot` adding up to the run totals.
  - Best-of buckets adding up to `Run.Market`.
  - The money formatter and the delta formatter.
  - The new Stats figures (best-of per hour, per count, records).
- `luacheck .` and `busted` pass.
- In game, after `scripts/install.ps1`, the user:
  - farms a run with each theme;
  - checks that the panel stays readable mid-pull and the chips don't strobe during
    fast loot;
  - opens every tab, expands a Sources row and uses Share to chat;
  - reloads and confirms the old runs still load.

Until that is done, it is "installed, not yet played".
