# Stackin'

*Because it's never really the last run.*

A farm tracking and analytics companion for World of Warcraft: Forever. It began as a
Maraudon gold farm tracker (as MaraFarmer) and now answers one question for any dungeon
or zone: is my farm actually worth the time? A Maraudon clear, a rogue picking pockets in
Blackrock Depths, a Dire Maul jump run, a mage pulling all of SM or an evening of herbs in
Un'Goro Crater.

Walk into a dungeon and it starts a run. It records how long the run took, when each boss
died, what you looted and what that is worth (the better of vendor and auction), and
works out your gold per hour across the whole session, vendor trips and resets included.

Out in the world, start a farm yourself and it counts what you pick up, filed by zone.

## Vision

Stackin' is more than just a gold farming addon — it's a comprehensive farm tracking
and analytics companion for World of Warcraft: Forever.

Originally built to optimize Maraudon gold farming, Stackin' has evolved into a tool for
tracking dungeon runs and open world farming, analyzing profitability, measuring farming
efficiency, and reviewing historical performance across all dungeons and zones.

The vision is to bring a community-driven aspect to farming, where players can
share their results, compare strategies, discover profitable farms, and learn from one
another.

Whether you're a casual dungeon runner, a dedicated solo farmer, or someone who simply
enjoys optimizing their gameplay, Stackin' helps you make every run count.

Because it's never really the last run.

**Status: proof of concept.** It has not been through enough real runs to trust every
number yet.

## What it tracks

| | |
|---|---|
| Run time | From walking in to the last boss on that dungeon's route dying (Settings > Route). With no route, as for a pickpocket or trash farm, from walking in to walking out. Herbing and the trip out afterwards count towards the session, not the run |
| Boss splits | When each boss died in the run, and how long the fight lasted |
| Gold | Looted coin plus each looted item at the better of its vendor and auction price (after the 5% cut; soulbound and quest items at vendor). The vendor-only figure is in the tooltips; real vendor sales are kept alongside |
| Gold per hour | Over the whole session, and counting only time inside instances and on zone visits |
| Extra mobs | Non-boss corpses you looted (the hydras that came along with Rotgrip) |
| Breakdown | Bosses, Mobs, Pickpocket, Boxes (opened from your bags, even after you leave), your professions (Skinning, Herbalism, Mining), raw gold and chests: share, average per run and per hour. Each item counts at the better of vendor and auction (after the 5% cut); soulbound items at vendor |
| Gathering | How many skins, herbs and ores you gathered, by name |
| Also | Pulls, time in combat, deaths, and every blue-or-better or valuable drop |
| Open world | Started by you, with the panel's flag or `/stackin farm`. Loot, gathering and looted coin outdoors, one entry per zone per session. Open World has its own summary in the Career tab, by zone and then by visit. A zone visit is never counted as a run, but its time and gold are in your totals |
| Loot bar | Click it to change the view. Pickups by value is a heat bar from 1s to 10g with the average marked; this session by place splits the session's worth by zone and dungeon |

## Commands

`/stack` works anywhere `/stackin` does.

| Command | |
|---|---|
| `/stackin` | Show or hide the tracker panel (drag it to move it) |
| `/stackin full`, `/stackin history` | Open the window: five tabs for a session or all time, Career for everything farmed (also the panel's window button) |
| `/stackin reset` | Reset the instance, from outside the dungeon (also the panel's reset button) |
| `/stackin farm` | Start open world farming, from outdoors. Again to stop it; the session carries on |
| `/stackin new` | End this session, and any open world farm with it; the next run starts a fresh one (the panel's flag, clicked twice, or the window's End session button) |
| `/stackin stats`, `/stackin session` | All-time numbers, or this session's |
| `/stackin runs [n]` | The last n runs |
| `/stackin bosses`, `/stackin mobs`, `/stackin loot` | The breakdowns |
| `/stackin route [boss]` | The route of the dungeon you're in: list it, or add / remove a boss that makes a clear |
| `/stackin config` | Settings: theme and the panel, sounds and their amounts, prices and grey items, which bosses make a clear (the panel's cog) |
| `/stackin junk` | Destroy the next grey item you looted in a dungeon |
| `/stackin sound`, `/stackin sound test` | Turn sounds on or off; hear each one |
| `/stackin split` | A reset was missed (a friend reset while you were logged out inside): this instance becomes a new run from when you came in |
| `/stackin end` | Close the current run now and stop open world farming |
| `/stackin pos` | Put the panel back where it started |
| `/stackin debug` | Print each tracked event as it happens |
| `/stackin wipe confirm` | Delete all saved runs |

With click-through on, the panel ignores the mouse except its cog, which still opens settings; `/stackin config` opens them too.

## Good to know

- The client hides the combat log and creature identities from addons, so a mob is
  counted when you loot it, not when it dies. A mob you never loot is not counted.
- The gold shown counts each item at the better of its vendor price and its auction
  price after the 5% cut; soulbound and quest items count at vendor. Auction prices
  come from Auctionator's last scan, so a figure they raised is marked "est": nothing
  is sold until it sells. Tooltips give the vendor-only figure.
- Greys are only destroyed when you click (Destroy next grey in the settings, or
  `/stackin junk`), one per click: the game allows no more. It only touches grey items the
  addon saw you loot in a dungeon, and never a stack Auctionator prices at your limit
  (1g unless you change it) or more. Destroyed items cannot be restored.
- A new run starts when you walk back in alive after killing a boss. Walking in as a
  ghost continues the run you died in.
- Open world farming never starts by itself. With nothing running, one click on the flag
  outdoors starts it; with anything running, two clicks end the session and the farm. It
  stops on its own after 30 quiet minutes, with the clock cut back to the last thing
  recorded. Coin from quests, mail, trades and auctions is not counted.

## Coming from OneMoreRun or MaraFarmer

The addon was called MaraFarmer, then OneMoreRun. The game keeps saved data under the
addon's name, so to keep your runs: close the game, delete the old folder in
`Interface/AddOns` (`OneMoreRun` or `MaraFarmer`), and in
`WTF/Account/<account>/SavedVariables` copy the old file (`OneMoreRun.lua` or
`MaraFarmer.lua`) to `Stackin.lua`, then change the first word inside it
(`OneMoreRunDB` or `MaraFarmerDB`) to `StackinDB`. The command is now `/stackin`,
or `/stack` for short.

## Development

`luacheck .` and `busted` must pass; `powershell -File scripts/install.ps1` runs both and
copies the addon into the game. See `CLAUDE.md`.
