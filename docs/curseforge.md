# CurseForge project page

What to paste into the CurseForge project when it is created. Not shipped in the zip
(`docs` is in `.pkgmeta` ignore).

- **Name:** Stackin' - Gold Farm & Dungeon Run Tracker
- **Summary** (the one-liner under the name): Dungeon run tracker and farming analytics
  for WoW: Forever: run times, boss splits, gold per hour and loot by source.
- **Game:** World of Warcraft, the WoW: Forever flavor (interface 16001)
- **Category:** Dungeons & Raids (secondary: Auction & Economy)
- **License:** MIT
- **Source:** https://github.com/ChrisMiho/OneMoreRun
- **Issues:** https://github.com/ChrisMiho/OneMoreRun/issues

## Description

Stackin' is more than just a gold farming addon: it's a comprehensive dungeon tracking
and analytics companion for World of Warcraft: Forever.

Originally built to optimize Maraudon gold farming, Stackin' has evolved into a tool
for tracking dungeon runs, analyzing profitability, measuring farming efficiency, and
reviewing historical performance across all dungeons.

The vision is to bring a community-driven aspect to dungeon farming, where players can
share their results, compare strategies, discover profitable farms, and learn from one
another.

Whether you're a casual dungeon runner, a dedicated solo farmer, or someone who simply
enjoys optimizing their gameplay, Stackin' helps you make every run count.

Because it's never really the last run.

### What it does

- **Every run, timed.** Walk into any 5-man dungeon and a run starts. It is timed from
  entry to the last boss on your route, with a split for each boss.
- **Gold per hour that tells the truth.** It counts the whole session, vendor trips and
  resets included.
- **Loot by source.** You see what came from bosses, mobs, pickpocket, boxes,
  gathering and chests. Each item is counted at the better of vendor and auction
  (Auctionator's last scan, after the 5% cut).
- **Your route, your farm.** You can run a full clear, a single boss, a jump run, a
  Tribute run, or a trash or pickpocket farm. Each dungeon keeps its own route.
- **A glance panel and a full window.** The panel shows the run in four lines. The
  window has Overview, Loot, Runs, Records and Career tabs for a session or all time.
- **Grey cleanup.** Destroy the grey items you looted in a dungeon one click at a time,
  never anything worth more than your limit.

Type `/stackin` to show the panel, and `/stackin help` for every command.

### Good to know

The game hides the combat log from addons, so a mob is counted when you loot it, not
when it dies.

Coming from MaraFarmer? It's the same addon under its new name. The GitHub README says
how to keep your saved runs.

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
