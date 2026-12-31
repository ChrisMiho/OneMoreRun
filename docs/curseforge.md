# CurseForge project page

Everything to paste into the CurseForge project form, in the order the form asks for it.
Not shipped in the zip (`docs` is in `.pkgmeta` ignore).

## The form

- **Project name:** Stackin' - Gold Farm & Dungeon Run Tracker
- **Summary** (the one line under the name, 117 characters):
  A chill gold farming companion for WoW: Forever. Times every dungeon run, tracks gold
  per hour and prices every drop.
- **Game:** World of Warcraft, the WoW: Forever flavor (interface 16001)
- **Main category:** Dungeons & Raids
- **Other category:** Auction & Economy
- **License:** MIT
- **Logo / avatar:** `docs/marketing/icon.png` (512 x 512, the crowned coin stack; drawn by
  `scripts/make_icons.py`).
- **Source:** https://github.com/ChrisMiho/Stackin
- **Issues:** https://github.com/ChrisMiho/Stackin/issues
- **Description:** everything under "Description" below, from its first line to the
  end of "Good to know". CurseForge's editor takes Markdown.
  It embeds slides 1 to 8 from the GitHub repo's `main` branch. Slides 9 and 10 stay out
  until they're fixed (Gallery, below).

## Description

![Stackin' - Gold Farm & Dungeon Run Tracker](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/01-hero.png)

**Stackin'** is a gold farming companion for World of Warcraft: Forever. Put on some
music, run the same dungeon again and again, and let it keep the books: how long each run
took, what dropped, what it's worth, and what your evening was really worth per hour.

It began as a Maraudon farm tracker and now works in any 5-man dungeon, for any style of
farm: full clears, single bosses, jump runs, Tribute runs, trash pulls or a rogue picking
pockets.

*Because it's never really the last run.*

### Every run, timed

- Walk into a dungeon and a run starts. It's timed from entry to the last boss on your
  route, with a split for each boss, so you can see where a run was won or lost.
- The panel shows each boss split against your best, and Records keeps your fastest
  clear for each dungeon.
- Pick which bosses make a "clear" for your farm. Each dungeon keeps its own route.

![Every run and every boss split](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/06-runs.png)

### Gold per hour that tells the truth

- Counted over the whole session: vendor trips, resets and breaks included, not just
  the time inside.
- Every item is valued at the better of vendor and auction (Auctionator's last scan,
  after the 5% cut). Soulbound and quest items count at vendor.
- See where it came from: bosses, mobs, pickpocket, boxes, skinning and herbs.

![Gold per hour and where it came from](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/04-overview.png)

![Every drop, priced](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/05-loot.png)

### The panel

- Four lines while you farm: the run and its timer, gold this run and per hour, and a
  loot bar.
- Click the loot bar to read it five ways: by source, by rarity, by type, by where it
  sells (auction or vendor), or by the three items worth the most.
- Five pips show your instances this hour. Hover them for a countdown to the next free
  slot. It agrees with the game's hourly limit: an instance holds its slot until an hour
  after you last left it.
- Between sessions the panel shows gold made today, this week and all time across your
  characters.

![The glance panel mid-run](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/02-glance-panel.png)

![Five ways to read your loot](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/03-loot-bar.png)

### Resetting with an alt

- When you swap to your alt to reset, a crown in a ring counts down the two minutes
  until party lead comes back to you, then says RESET. Click it to reset the instance.
  Make it as big as you like for stream.
- A ping and a glow round the screen's edge when lead lands, so you can look away.

### The window

- Overview, Loot, Runs, Records and Career tabs, for one session or all time.
- Records: your best session, richest run, fastest clear and best drop.
- Career: everything you've ever farmed, and every boss you've killed, dungeon by dungeon.
- Share a session's numbers to chat in one click.

![Records](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/07-records.png)

![Career](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/08-career.png)

### Quality of life

- **Farm kit:** at the bank, one button (or a key) tops your bags back up with the
  consumables you farm with.
- **Grey cleanup:** a trash can destroys the grey items you looted in the dungeon, one
  click at a time, and never anything worth more than your limit.
- **Sounds:** a cha-ching for a good drop, a ping for party lead. All optional, with a
  test button.
- Themes, ribbons for a record run, a fresh kickoff for each session, and settings for
  just about everything.

Type `/stackin` (or `/stack`) to show the panel, and `/stackin help` for every command.

### Good to know

- The game hides the combat log from addons, so a mob is counted when you loot it, not
  when it dies. Bosses are counted from the game's encounter events.
- Auction prices need Auctionator. Without it, everything counts at vendor price.
- Coming from OneMoreRun or MaraFarmer? It's the same addon under a new name. The GitHub
  README explains how to keep your saved runs.

## Gallery

Upload the images from `docs/marketing/` in this order. CurseForge asks for a title and
a description for each.

| File | Title | Description |
|---|---|---|
| `01-hero.png` | Stackin' | Gold farm and dungeon run tracker for WoW: Forever. |
| `02-glance-panel.png` | Your run at a glance | The run, its timer, gold per hour and the loot bar, in four lines. |
| `03-loot-bar.png` | Five ways to read your loot | Click the bar: by source, rarity, type, auction or vendor, or the big hitters. |
| `04-overview.png` | Know your gold per hour | The whole session counted, and where the gold came from. |
| `05-loot.png` | Every drop, priced | Each item at the better of vendor and auction. |
| `06-runs.png` | Beat your best clear | Every run and every boss split, in any dungeon. |
| `07-records.png` | Chase your records | Best session, richest run, fastest clear and best drop. |
| `08-career.png` | It all adds up | Everything you've farmed and every boss you've killed. |
| `09-reset.png` | Reset right on time | A crown counts down party lead; click it to reset. |
| `10-more.png` | And there's more | Farm kit, grey cleanup, session totals, ribbons and more. |

Slides 1 to 8 are ready. Hold back 9 and 10 for now: on slide 9 the hourly tooltip lets the
panel's text show through it, and on slide 10 the Session kickoffs tile shows the old
"last session" text under the new banner, with its right edge cut off. Upload them, and
embed them in the description, once the stand-in renders them clean.

## Turning on uploads

1. Create the project on CurseForge with the details above. Copy its project ID from
   the project page's About box.
2. Put that ID in `CURSEFORGE_PROJECT_ID` in `.github/workflows/release.yml`. Also add
   it as `## X-Curse-Project-ID: <id>` in `Stackin.toc`.
3. Make an API token at https://legacy.curseforge.com/account/api-tokens. Add it as the
   `CF_API_KEY` secret of the GitHub repository (Settings > Secrets and variables >
   Actions).
4. The next beta or release tag uploads to CurseForge. Alphas never do. The first
   upload shows whether CurseForge accepts interface 16001 as the Forever version. If
   it doesn't, set the game version on the file by hand and tell Claude.
