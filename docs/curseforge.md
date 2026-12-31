# CurseForge project page

Everything to paste into the CurseForge project form, in the order the form asks for it.
Not shipped in the zip (`docs` is in `.pkgmeta` ignore).

## The form

- **Project name:** Stackin' - Gold Farm & Dungeon Run Tracker
- **Summary** (the one line under the name, 98 characters):
  Gold farm tracker for any dungeon: gold per hour at a glance, with a full gold and
  loot breakdown.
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
  It embeds the six slides from the GitHub repo's `main` branch, so paste it only once
  they are merged there.

## Description

![Stackin' - gold farm tracker for any dungeon](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/01-hero.png)

**Stackin'** tracks your gold farm in World of Warcraft: Forever. Walk into any 5-man
dungeon and it starts counting: how long the run took, what dropped, what it's worth
and what you're making per hour.

It works for any kind of farm: full clears, single bosses, trash pulls, or a rogue
picking pockets.

### At a glance

- A small panel stays on screen: gold per hour against your all-time rate, the run
  timer, this run's gold, boss kill times, loot by source, a run-by-run graph and
  your resets this hour.

![At a glance](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/02-glance.png)

### Gold breakdown

- Open the window for the whole session: gold per hour, vendor trips and resets
  included.
- Split by where it came from: bosses, mobs, pickpocket, boxes, skinning and herbs.

![Gold breakdown](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/03-gold-breakdown.png)

### Loot breakdown

- Every drop is listed with its count and what it's worth.
- Each item counts at the better of vendor and auction (Auctionator's last scan, after
  the 5% cut). Soulbound and quest items count at vendor.

![Loot breakdown](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/04-loot-breakdown.png)

### Resets

- For the alt you swap to for resets: a ring counts down the two minutes until
  party lead is yours.
- When lead lands, the screen edges flash, a sound plays and the ring says RESET.
  Click it to reset.
- Five pips on the panel show your instances this hour. Hover them to see when the
  next slot frees.

![Reset on time](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/05-reset.png)

### Pick your colors

- Three themes for the panel and the window: Horde, Alliance and Maraudon Crystal.

![Pick your colors](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/06-themes.png)

### Also in there

- A trash can for the grey items you looted, one click each.
- Every run logged with its time, boss kills and gold. You pick which bosses make a
  clear.
- Records, and a Career tab with everything you've farmed, dungeon by dungeon.
- A cha-ching for a good drop. Sounds are optional.
- Share a session to chat in one click.

Type `/stackin` (or `/stack`) to show the panel, and `/stackin help` for every command.

### Good to know

- Auction prices need Auctionator. Without it, everything counts at vendor price.
- The game hides the combat log from addons, so a mob is counted when you loot it, not
  when it dies.
- Coming from OneMoreRun or MaraFarmer? It's the same addon under a new name. The GitHub
  README explains how to keep your saved runs.

## Gallery

Remove the ten old images, then upload these from `docs/marketing/` in this order.
CurseForge asks for a title and a description for each.

| File | Title | Description |
|---|---|---|
| `01-hero.png` | Stackin' | Gold farm tracker for any dungeon. |
| `02-glance.png` | At a glance | The panel, with each part named. |
| `03-gold-breakdown.png` | Gold breakdown | Open the window to see where it came from. |
| `04-loot-breakdown.png` | Loot breakdown | Every drop and what it's worth. |
| `05-reset.png` | Reset on time | For the alt you swap to for resets. |
| `06-themes.png` | Pick your colors | Three themes for the panel and the window. |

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
