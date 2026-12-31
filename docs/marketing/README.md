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
- Six slides. A feature gets a slide only if a farmer would pick the addon for it; the
  rest get a line in the description (`docs/curseforge.md`).

## Slide plan

| # | File | Headline | Line under it | Shows |
|---|------|----------|---------------|-------|
| 1 | `01-hero.png` | Stackin' | Gold farm tracker for any dungeon | The icon and the panel mid-run |
| 2 | `02-gold-per-hour.png` | Know your gold per hour | And exactly where it came from. | Overview: gold per hour and its sources |
| 3 | `03-loot.png` | Every drop, priced | Vendor or auction, whichever pays more. | Loot: the item list |
| 4 | `04-runs.png` | Beat your best clear | Every boss timed, every run. | Runs: kill times and the session's runs |
| 5 | `05-reset.png` | Reset on time | Counts down to party lead, and to your next free instance. | The lead ring, RESET, the hourly tooltip |
| 6 | `06-records.png` | Chase your records | Best session, richest run, best drop. | Records: the six tiles |

Left off the slides on purpose: the loot bar's five views, Career, the session picker,
between-session totals, the kickoff ribbon, the farm kit, grey cleanup and the lead
flash. Their scenes are still built, so a shot is there if one is wanted later.

## Scene list

Each scene is `scripts/standin/scenes/<name>.lua` and becomes `src/<name>.png`. The order
is the build's (`ORDER` in `scripts/standin/run.lua`). The window scenes are shot at the
window's smallest width, so a part of one fills a slide with large text.

| Scene | What it stages | Slide | File |
|-------|----------------|-------|------|
| `glance` | The panel mid-run: header, gold per hour, run line, loot bar, graph | 1 | `glance.png` |
| `bar-source` | The loot bar and legend by source | - | `bar-source.png` |
| `bar-rarity` | The loot bar by rarity | - | `bar-rarity.png` |
| `bar-type` | The loot bar by item type | - | `bar-type.png` |
| `bar-sells` | The loot bar by auction or vendor | - | `bar-sells.png` |
| `bar-big` | The loot bar's big hitters | - | `bar-big.png` |
| `overview` | The window's Overview tab | 2 | `overview.png` |
| `loot` | The Loot tab | 3 | `loot.png` |
| `runs` | The Runs tab, down to its last run | 4 | `runs.png` |
| `records` | The Records tab | 6 | `records.png` |
| `career` | The Career tab | - | `career.png` |
| `lead-ring` | The crown ring half drained, nothing behind it | 5 | `lead-ring.png` |
| `lead-reset` | The ring full, saying RESET | 5 | `lead-reset.png` |
| `hourly` | The instances-this-hour tooltip, capped | 5 | `hourly.png` |
| `idle` | The panel between sessions, its ledger hovered | - | `idle.png` |
| `picker` | The session picker open | - | `picker.png` |
| `ribbon` | The session kickoff ribbon | - | `ribbon.png` |
| `kit` | The Refill kit button at the bank, with its tooltip | - | `kit.png` |
| `junk` | The grey trash can with its tooltip | - | `junk.png` |
| `flash` | The screen's top-right corner as party lead lands: panel, RESET ring, glowing edges | - | `flash.png` |
