# Marketing images

The images for the CurseForge listing (and the GitHub README if wanted): 1920x1080 PNGs
in this folder, made from `src/slides.html`.

**To rebuild them:** in Git Bash, run `cd docs/marketing/src` and then `sh render.sh`.
It needs Chrome. Each `<div class="slide" id="sN">` in `slides.html` is one image, and
`render.sh` saves slide N as `NN-<name>.png`.

**Real screenshots only.** Every picture of the addon in these slides is a screenshot
the user took in game, saved in `src/`. The addon's UI is never redrawn or mocked up.
Until a screenshot exists, its slide shows a dashed box labelled "Screenshot needed"
with the file name to save it as. Drop the file in `src/` and run `render.sh`; the box
goes away by itself when the image loads.

## Slide plan

| # | File | Headline | Pitch | State |
|---|------|----------|-------|-------|
| 1 | `01-hero.png` | Stackin' | Gold Farm & Dungeon Run Tracker. *Because it's never really the last run.* | Finished |
| 2 | `02-glance-panel.png` | Your run at a glance | The numbers that matter, while you farm. | Needs `glance.png` |
| 3 | `03-loot-bar.png` | Five ways to read your loot | Click the bar: source, rarity, type, auction or vendor, big hitters. | Needs 5 bar shots |
| 4 | `04-overview.png` | Know your gold per hour | See where the gold really comes from. | Finished |
| 5 | `05-loot.png` | Every drop, priced | Vendor or auction, whichever pays more. | Finished |
| 6 | `06-runs.png` | Beat your best clear | Every boss timed, every run, in any dungeon. | Finished |
| 7 | `07-records.png` | Chase your records | Your best session, richest run and best drop. | Finished |
| 8 | `08-career.png` | It all adds up | Every boss you've killed, in every dungeon, since day one. | Finished |
| 9 | `09-reset.png` | Reset right on time | A crown counts down party lead; click it to reset. Know when your next instance frees. | Needs `lead-ring.png`, `lead-reset.png`, `hourly.png` |
| 10 | `10-more.png` | And there's more | Between-sessions totals, session picker, kickoff ribbons, farm kit, grey trash can, lead flash. | Needs 5 shots (1 tile done) |

Where each new feature from `CHANGELOG.md` (Unreleased) is shown:

- **Lead countdown crown ring** (click to reset, size setting): slide 9.
- **Hourly-instances tooltip** with countdowns: slide 9.
- **Loot bar's five flavors:** slide 3.
- **Career's Kills list:** slide 8 (`career.png` already shows Top 5 and the dungeon buttons).
- **Session picker naming the dungeon:** slide 10 (opened), and the top bar of every
  window shot ("Dec 19 01:47, Maraudon, 8 runs").
- **Between-sessions panel** (today, this week, all time): slide 10 (`idle.png`, done).
- **Session kickoff and ribbons:** slide 10.
- **Farm kit refill at the bank:** slide 10.
- **Grey junk destroying:** slide 10.
- **Screen-edge flash when party lead lands:** slide 10.

Choices made:

- The hero uses the Overview window with the between-sessions panel over it, both real
  screenshots. The old hero and glance slide used an HTML copy of the panel, which is
  gone. Once `glance.png` exists, it could replace `idle.png` on the hero; that is a
  one-line change in `slides.html`.
- Records and Career stay as two slides; Career is the one place the Kills list shows.
- The small features share slide 10 as tiles rather than each getting a slide, so the
  listing stays at ten images.

## Shot list

All in one game session. Save each as a PNG in `docs/marketing/src/` under the name
given. Take them at your normal UI scale with the Stackin' theme you stream with, and
crop tight with a few pixels of margin. No chat, names of other players, or other
addons' frames in the crop. Where a slide shows a tooltip, keep the mouse pointer out
of the shot if you can.

Most of these are easiest mid-session with a few runs done (so the graph and gold have
something in them).

### Slide 2: the glance panel

1. **`glance.png`**: the glance panel during a run, after at least one boss.
   - **On screen:** the header with pips, timer, and icons (trash can on), the gold per
     hour line, the run line with a boss name and time, the loot bar on **by source**
     with its legend, and the graph strip unfolded. A ribbon or drop card in the shot is
     fine but not needed.
   - **Bring up:** `/stackin`; turn on the trash can in Settings > Loot so all icons show;
     Settings > Look > Panel size around 150-200% makes the crop sharper.
   - **Crop:** the panel only, its border included. It is shown about 1100 px wide.

### Slide 3: the loot bar's five flavors

Five crops of the same panel, one per flavor. Take them one after another in the same run
by clicking the bar. Crop each to **the loot bar and its legend only** (from the bar's
left end to its right end, bar above, legend below). Each is shown about 1100 px wide, so
a large panel size (200%) helps.

2. **`bar-source.png`**: by source (Bosses, Mobs, Skinning, ...).
3. **`bar-rarity.png`**: by rarity (in the game's quality colours).
4. **`bar-type.png`**: by type (weapons, armor, cloth, herbs, ...). Use a run looted
   with this version, or it shows "Other".
5. **`bar-sells.png`**: by where it sells (auction or vendor).
6. **`bar-big.png`**: the big hitters (three named items against the rest).

### Slide 9: reset right on time

7. **`lead-ring.png`**: the crown ring counting down, about half drained.
   - **Bring up:** outside the instance, wait for party lead after your bank alt or leader
     logs off. If that's awkward, dragging Settings > Look > Lead ring size shows a full
     ring with 2:00 for a few seconds; a real half-drained ring is better.
   - **Crop:** square around the ring and the time under it, with a little of the game
     world behind it. Shown about 380 px tall. Size 200-300% makes it crisp.
8. **`lead-reset.png`**: the same ring full, saying RESET, after lead lands.
   - **Crop:** the same square as above.
9. **`hourly.png`**: the instances-this-hour tooltip.
   - **On screen:** hover the panel's pips. Best when capped (5 entered) so the amber
     "Full · next run in ..." line shows, with the next one in gold.
   - **Crop:** the tooltip, and the pips above it if they fit. Shown about 640 px wide.

### Slide 10: and there's more

Each tile shows a crop about 520x300; any shape near that works.

10. **`picker.png`**: the session picker open.
    - **Bring up:** `/stackin full`, click the session dropdown at the top left.
    - **On screen:** several sessions listed, ideally two dungeons and one "2 dungeons".
    - **Crop:** the open list and the dropdown above it.
11. **`ribbon.png`**: the session kickoff ribbon across the panel.
    - **Bring up:** start a new session with the panel's gold flag (click twice). The
      ribbon shows for a few seconds, then the ghost of last session's graph. A
      richest-run ribbon is an equally good shot.
    - **Crop:** the panel with the ribbon on it.
12. **`kit.png`**: the farm kit at the bank.
    - **Bring up:** open the bank. The **Refill kit** button sits on the bank window.
      Press it (or `/stackin kit preview`) so the summary is in chat.
    - **Crop:** the Refill kit button with part of the bank window. If the summary line in
      chat reads well, a second crop of it can replace this. Keep your own chat channels
      out.
13. **`junk.png`**: the grey trash can.
    - **Bring up:** the panel's trash can icon (on in Settings > Loot) with its tooltip
      showing, after a run with greys in the bags. Settings > Loot's bag check ("can be
      destroyed / your limit keeps") is a good alternative.
    - **Crop:** the icon and its tooltip, or the bag check section.
14. **`flash.png`**: the screen-edge glow.
    - **Bring up:** `/stackin sound test` (the first of its three sounds glows the edges).
      Press Print Screen as the glow peaks; it lasts about a second.
    - **Crop:** the whole screen scaled down, or one corner where the glow reads well.
      Don't hide the UI with Alt+Z: the glow hides with it. Close other windows instead.

### Optional retakes

- **`records.png`**: Fastest clear shows "-" because the screens follow the last farmed
  dungeon (Blackrock Spire), where no clear is timed. A retake while Maraudon is the focus
  would show a time.
