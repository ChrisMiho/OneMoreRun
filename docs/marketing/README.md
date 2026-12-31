# Marketing images

The images for the CurseForge listing (and the GitHub README if wanted): 1920x1080 PNGs
in this folder, made from `src/slides.html`.

**To rebuild them:** from the repo root, in Git Bash, run `sh scripts/standin/build.sh`.
It needs LuaJIT (or Lua 5.1), Python and Chrome. Only LuaJIT is found by itself; with
Lua 5.1, set `LUA` to it (`LUA=lua5.1 sh scripts/standin/build.sh`). It shoots every scene into `src/`, then
renders the slides. To rebuild only the slides after changing words or layout, run
`sh render.sh` in `src/`. Each `<div class="slide" id="sN">` in `slides.html` is one
image, and `render.sh` saves slide N as `NN-<name>.png`.

**Every addon picture is drawn by the stand-in game from `src/`.** The stand-in
(`scripts/standin/`) loads the unchanged addon into a fake WoW, with made-up characters.
The addon's UI is never redrawn by hand. The font and the Blizzard textures are
stand-ins. A missing picture stops the build.

## Slide plan

| # | File | Headline | Pitch | State |
|---|------|----------|-------|-------|
| 1 | `01-hero.png` | Stackin' | Gold Farm & Dungeon Run Tracker. *Because it's never really the last run.* | Finished |
| 2 | `02-glance-panel.png` | Your run at a glance | The numbers that matter, while you farm. | Finished |
| 3 | `03-loot-bar.png` | Five ways to read your loot | Click the bar: source, rarity, type, auction or vendor, big hitters. | Finished |
| 4 | `04-overview.png` | Know your gold per hour | See where the gold really comes from. | Finished |
| 5 | `05-loot.png` | Every drop, priced | Vendor or auction, whichever pays more. | Finished |
| 6 | `06-runs.png` | Beat your best clear | Every boss timed, every run, in any dungeon. | Finished |
| 7 | `07-records.png` | Chase your records | Your best session, richest run and best drop. | Finished |
| 8 | `08-career.png` | It all adds up | Every boss you've killed, in every dungeon, since day one. | Finished |
| 9 | `09-reset.png` | Reset right on time | A crown counts down party lead; click it to reset. Know when your next instance frees. | Needs a fix: the hourly tooltip shows the panel through it |
| 10 | `10-more.png` | And there's more | Between-sessions totals, session picker, session kickoff, farm kit, grey trash can, lead flash. | Needs a fix: the kickoff tile shows old text under the banner, right edge cut |

Where each new feature from `CHANGELOG.md` (Unreleased) is shown:

- **Lead countdown crown ring** (click to reset, size setting): slide 9.
- **Hourly-instances tooltip** with countdowns: slide 9.
- **Loot bar's five flavors:** slide 3.
- **Career's Kills list:** slide 8 (`career.png` already shows Top 5 and the dungeon buttons).
- **Session picker naming the dungeon:** slide 10 (opened), and the top bar of every
  window shot ("Dec 30 20:50, Maraudon, 3 runs, 4.6/hr (now)").
- **Between-sessions panel** (today, this week, all time): slide 10 (`idle.png`).
- **Session kickoff and ribbons:** slide 10 shows the kickoff ribbon (the richest-run
  ribbon is not pictured).
- **Farm kit refill at the bank:** slide 10.
- **Grey junk destroying:** slide 10.
- **Screen-edge flash when party lead lands:** slide 10.

Choices made:

- The hero uses the Overview window with the between-sessions panel beside it.
- Records and Career stay as two slides; Career is the one place the Kills list shows.
- The small features share slide 10 as tiles rather than each getting a slide, so the
  listing stays at ten images.

## Scene list

Each scene is `scripts/standin/scenes/<name>.lua` and becomes `src/<name>.png`. The order
is the build's (`ORDER` in `scripts/standin/run.lua`).

| Scene | What it stages | Slides | File |
|-------|----------------|--------|------|
| `glance` | The panel mid-run: header, gold per hour, run line, loot bar, graph | 2 | `glance.png` |
| `bar-source` | The loot bar and legend by source | 3 | `bar-source.png` |
| `bar-rarity` | The loot bar by rarity | 3 | `bar-rarity.png` |
| `bar-type` | The loot bar by item type | 3 | `bar-type.png` |
| `bar-sells` | The loot bar by auction or vendor | 3 | `bar-sells.png` |
| `bar-big` | The loot bar's big hitters | 3 | `bar-big.png` |
| `overview` | The window's Overview tab | 1, 4 | `overview.png` |
| `loot` | The Loot tab | 5 | `loot.png` |
| `runs` | The Runs tab, down to its last run | 6 | `runs.png` |
| `records` | The Records tab | 7 | `records.png` |
| `career` | The Career tab | 8 | `career.png` |
| `lead-ring` | The crown ring half drained | 9 | `lead-ring.png` |
| `lead-reset` | The ring full, saying RESET | 9 | `lead-reset.png` |
| `hourly` | The instances-this-hour tooltip, capped | 9 | `hourly.png` |
| `idle` | The panel between sessions, its ledger hovered | 1, 10 | `idle.png` |
| `picker` | The session picker open | 10 | `picker.png` |
| `ribbon` | The session kickoff ribbon | 10 | `ribbon.png` |
| `kit` | The Refill kit button at the bank, with its tooltip | 10 | `kit.png` |
| `junk` | The grey trash can with its tooltip | 10 | `junk.png` |
| `flash` | The screen's top-right corner as party lead lands: panel, RESET ring, glowing edges | 10 | `flash.png` |
