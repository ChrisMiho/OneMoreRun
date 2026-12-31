# CurseForge project page

Everything to paste into the CurseForge project form, in the order the form asks for it.
Not shipped in the zip (`docs` is in `.pkgmeta` ignore).

## The form

- **Project name:** Stackin' - Gold Farm & Dungeon Run Tracker
- **Summary** (the one line under the name, 98 characters):
  Gold farm tracker for any dungeon: gold per hour, every drop priced, boss splits and
  your records.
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

### Gold per hour

- Counted over the whole session, vendor trips and resets included.
- Split by where it came from: bosses, mobs, pickpocket, boxes, skinning and herbs.

![Gold per hour and where it came from](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/02-gold-per-hour.png)

### Every drop, priced

- Each item counts at the better of vendor and auction (Auctionator's last scan, after
  the 5% cut).
- Soulbound and quest items count at vendor.

![Every drop, priced](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/03-loot.png)

### Boss splits

- Each run is timed from the door to the last boss, with a split for every boss
  against your best.
- You pick which bosses make a clear. Each dungeon keeps its own route.

![Every boss timed, every run](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/04-runs.png)

### Resets

- Swap to your alt to reset and a ring counts down the two minutes until party lead
  is yours again. When it says RESET, click it.
- Five pips show your instances this hour. Hover them to see when the next slot frees.

![Reset on time](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/05-reset.png)

### Records

- Best session, richest run, fastest clear and best drop.
- The Career tab keeps everything you've ever farmed, dungeon by dungeon.

![Chase your records](https://raw.githubusercontent.com/ChrisMiho/Stackin/main/docs/marketing/06-records.png)

### Also in there

- A farm kit button at the bank that tops up your consumables.
- A trash can for the grey items you looted, one click each.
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
| `02-gold-per-hour.png` | Know your gold per hour | And exactly where it came from. |
| `03-loot.png` | Every drop, priced | Vendor or auction, whichever pays more. |
| `04-runs.png` | Beat your best clear | Every boss timed, every run. |
| `05-reset.png` | Reset on time | Counts down to party lead, and to your next free instance. |
| `06-records.png` | Chase your records | Best session, richest run, best drop. |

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
