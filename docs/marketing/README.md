# Marketing images

The images for the CurseForge listing (and the GitHub README if wanted): 1920x1080 PNGs
in this folder, made from `src/slides.html`.

**To rebuild them:** from the repo root, in Git Bash, run `sh scripts/standin/build.sh`.
It needs LuaJIT (or Lua 5.1), Python with Pillow (`pip install pillow`) and Chrome. Only LuaJIT is found by itself; with
Lua 5.1, set `LUA` to it (`LUA=lua5.1 sh scripts/standin/build.sh`). It shoots every scene into `src/`, then
renders the slides. To rebuild only the slides after changing words or layout, run
`sh render.sh` in `src/`. Each `<div class="slide" id="sN">` in `slides.html` is one
image, and `render.sh` saves slide N as `NN-<name>.png`.

**Every addon picture is drawn by the stand-in game from `src/`.** The stand-in
(`scripts/standin/`) loads the unchanged addon into a fake WoW, with made-up characters.
The addon's UI is never redrawn by hand. The font and the Blizzard textures are
stand-ins. A missing picture stops the build.

## The look

- It follows the icon: flat warm brown, gold, dark outlines and hard shadows. No
  gradient type, glows, frames or sparkles.
- The listing shows a slide at well under half its size. So a slide is one headline,
  one line under it, and one part of the addon blown up until its text can be read at
  that size. Never a whole window. Check a change at half size before keeping it.
- The headline font is Bahnschrift (condensed, bold), which comes with Windows. The
  slides are rendered on Windows.
- Six slides, high level: the panel with its parts named, the window's two
  breakdowns, the reset, then the three themes. Everything else gets a line in the description (`docs/curseforge.md`).

## Slide plan

| # | File | Headline | Line under it | Shows |
|---|------|----------|---------------|-------|
| 1 | `01-hero.png` | Stackin' | Gold farm tracker for any dungeon | The icon and the panel mid-run |
| 2 | `02-glance.png` | At a glance | (none) | The panel, each part named by a label and a line |
| 3 | `03-gold-breakdown.png` | Gold breakdown | Open the window to see where it came from. | Overview: gold per hour and its sources |
| 4 | `04-loot-breakdown.png` | Loot breakdown | Every drop and what it's worth. | Loot: the item list |
| 5 | `05-reset.png` | Reset on time | For the alt you swap to for resets. | The lead ring, RESET, and a list of its cues |
| 6 | `06-themes.png` | Pick your colors | Three themes for the panel and the window. | The panel in Horde, Alliance and Maraudon Crystal |

Slide 2's labels are placed by hand over the shot (the `.tag` paragraphs and the
`.lines` SVG in `slides.html`): if the panel's layout changes, move them.

Left off the slides on purpose: the loot bar's five views, the Runs tab (the addon is
for gold, not speed), Records, Career, the session picker, between-session totals, the
kickoff ribbon, the hourly tooltip, the farm kit (left out of the listing for now) and
grey cleanup. Their scenes are still built, so a shot is there if
one is wanted later.

## Scene list

Each scene is `scripts/standin/scenes/<name>.lua` and becomes `src/<name>.png`. The order
is the build's (`ORDER` in `scripts/standin/run.lua`). The window scenes are shot at the
window's smallest width, so a part of one fills a slide with large text.

| Scene | What it stages | Slide | File |
|-------|----------------|-------|------|
| `glance` | The panel mid-run: header, gold per hour, run line, loot bar, graph | 1, 2, 6 | `glance.png` |
| `glance-alliance` | The same panel in the Alliance theme | 6 | `glance-alliance.png` |
| `glance-neutral` | The same panel in the Maraudon Crystal theme | 6 | `glance-neutral.png` |
| `bar-source` | The loot bar and legend by source | - | `bar-source.png` |
| `bar-rarity` | The loot bar by rarity | - | `bar-rarity.png` |
| `bar-type` | The loot bar by item type | - | `bar-type.png` |
| `bar-sells` | The loot bar by auction or vendor | - | `bar-sells.png` |
| `bar-big` | The loot bar's big hitters | - | `bar-big.png` |
| `overview` | The window's Overview tab | 3 | `overview.png` |
| `loot` | The Loot tab | 4 | `loot.png` |
| `runs` | The Runs tab, down to its last run | - | `runs.png` |
| `records` | The Records tab | - | `records.png` |
| `career` | The Career tab | - | `career.png` |
| `lead-ring` | The crown ring half drained, nothing behind it | 5 | `lead-ring.png` |
| `lead-reset` | The ring full, saying RESET | 5 | `lead-reset.png` |
| `hourly` | The instances-this-hour tooltip, capped | - | `hourly.png` |
| `idle` | The panel between sessions, its ledger hovered | - | `idle.png` |
| `picker` | The session picker open | - | `picker.png` |
| `ribbon` | The session kickoff ribbon | - | `ribbon.png` |
| `kit` | The Refill kit button at the bank, with its tooltip | - | `kit.png` |
| `junk` | The grey trash can with its tooltip | - | `junk.png` |
| `flash` | The screen's top-right corner as party lead lands: panel, RESET ring, glowing edges | - | `flash.png` |
