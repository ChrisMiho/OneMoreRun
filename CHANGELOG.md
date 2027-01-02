# Changelog

All notable changes to this addon are listed here.
Versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

- Fixed one instance being counted as several runs in Dire Maul: a corpse run or a `/reload` inside no longer starts a new run there.
- Open world farming: click the panel's flag outdoors with nothing running, or type `/stackin farm`, and what you pick up is filed by zone until you stop it or it sits quiet for 30 minutes. Only coin you loot counts, and walking into a dungeon still starts a dungeon run.
- Open World has its own summary in the Career tab, broken down by zone and then by visit. Its time and gold count in your totals and gold per hour, but a zone visit is never counted as a run.
- New loot bar view, pickups by value: a heat bar from 1s to 10g showing where your pickups landed, with the average marked. Click the bar to reach it.
- New loot bar view, this session by place: the session's worth split by zone and dungeon.

## [0.3.0] - 2026-12-31

The first full release of Stackin', a gold farming companion for WoW: Forever.

- Tracks a farm in any 5-man dungeon: each run timed from entry to the last boss on your route, with a split for each boss and a route of your own per dungeon.
- Gold per hour over the whole session, with every item valued at the better of vendor and auction (Auctionator), and where the gold came from: bosses, mobs, pickpocket, boxes, skinning and herbs.
- A four-line panel while you farm, with a loot bar that reads five ways and a count of your instances this hour that agrees with the game's limit.
- A crown that counts down party lead when you reset with an alt, then resets the instance in one click.
- A window with Overview, Loot, Runs, Records and Career tabs, for one session or all time.
- Farm kit at the bank, grey cleanup, sounds, themes and ribbons for a record run.
- Coming from OneMoreRun or MaraFarmer? It's the same addon under a new name; the README explains how to keep your saved runs.

### Every change since the first alpha

- The kickoff and record ribbons are a solid band now: the gold-per-hour line under them no longer shows faintly through.
- The addon's website link now points at the renamed GitHub repo, https://github.com/ChrisMiho/Stackin (the old OneMoreRun address still redirects there).
- The Overview's gold-per-run chart no longer prints a point's gold over the y-axis gold when the first run is the best: the label moves right, clear of the axis.
- The Overview's mob list names a mob from any names Stackin' has saved, before falling back to "Mob #<id>". Only Maraudon's trash has names built in, so Blackrock Spire and Dire Maul mobs still show their id until one is saved.
- Coming back to the same instance after a long break (logged out mid-run, pinged at work) carries the run on instead of starting a new one: the first loot from the same instance rejoins it, and the break counts in neither the run's time nor the session's.
- `/stackin split`: when the addon missed a reset, this makes the instance you're in a new run, starting from when you came in (or logged in). Use it straight away: loot from before you typed it stays with the old run.
- A friend resetting the instance while you're logged out inside it no longer folds your next clears into the old run. The game puts you straight into the new copy when you log in, and the first creature you loot there (or a boss you already killed coming up again) now starts a new run from your login. Chat says so: "New instance (a new copy): run #84 started.", or "Same instance as before" when it is.
- Stackin' has its own icon in the game's AddOns list: a stack of gold coins wearing a crown, in place of the plain coin.
- **OneMoreRun is now Stackin'.** The command is `/stackin`, or `/stack` for short (`/omr` is gone), and the addon folder and saved file are named Stackin. Coming from OneMoreRun: close the game, delete `Interface/AddOns/OneMoreRun`, and in `WTF/Account/<account>/SavedVariables` copy `OneMoreRun.lua` to `Stackin.lua` and change its first word from `OneMoreRunDB` to `StackinDB` to keep your runs.
- The instances-this-hour count now agrees with the game (and Nova Instance Tracker): a dungeon holds its slot until an hour after you last left it, not an hour after you walked in, so slots no longer free a run early. Each row of the tooltip shows when you were in ("22:41-22:52", or "-now" while inside). Ending a session while inside no longer counts that instance twice.
- The instances-this-hour tooltip says how long until a slot frees instead of making you do the sum: a line under the title says how many you can enter now and when the next one opens ("Full · next run in 3:20 (at 21:00)" in amber when you are capped), each entry shows "in 32 min" before its clock time, the next one to free is in gold, the clock times drop their seconds, and the countdowns tick while you hover.
- While you wait for party lead between runs, a crown in a ring near the middle of the screen counts down the two minutes from the leader going offline: the gold ring drains like a spell cooldown with the time under the crown, then fills and says RESET when lead lands. Click it then to reset the instance, the same as the panel's reset button; it waits for that click. Settings > Lead ring size makes it bigger or smaller (75% to 300%), with a quick preview while you drag. The crown and ring are drawn at high resolution, so they stay sharp when made bigger. Drag it where you like; Settings > Lead countdown turns it off.
- The session picker says where each session was: "Dec 22 23:47, Blackrock Spire, 2 runs, 1.8/hr". A session that mixed dungeons says "2 dungeons".
- Career's Kills is a short list instead of a wall of cards: it opens on your five most killed bosses, and a button for each dungeon you have a kill in shows that dungeon's bosses in route order. Each boss is one row (kills, the bar to its next round number, hover for the rest), named from its own dungeon.

- The panel's loot bar comes in five flavors: click it to move to the next, and your choice is kept. By source (as before), by rarity (epic, rare, uncommon, common, poor, in the game's colours), by type (weapons, armor, jewelry, cloth, leather, herbs, ore, cooking, consumables, recipes, junk), by where it sells (auction or vendor), and the big hitters (the three items worth the most, each named, against everything else). Every flavor adds up to the run's gold, and the "+gold" on a pickup takes the colour of the segment it landed in. The type flavor needs an item looted with this version: anything picked up before shows as "Other".
- Debug notes (`/stackin debug`) are headed "Stackin'" in grey instead of the old "MF".
- Stepping out of a dungeon alive (to vendor, mail, repair) and walking back in no longer has to split your run: the first thing you loot inside tells whether it is the same instance, and if it is, the run carries on as one. Until then the panel shows "Same run?" in place of the split to join them by hand, and `/stackin same` does the same. This works after ending the session outside too: walk back into the same instance within 30 minutes and the run, and the session, carry on.
- The panel can be made wider: drag the small grip in its bottom-right corner (hidden while the panel is locked or click-through). Its left edge stays put and the width is kept.
- Nothing on the panel runs into anything else: a long boss name beside the run's gold is cut short with "...", its times always show, and a large gold per hour drops "vs all-time" from its change when the two would meet.
- Lighter on the game, most of all with a long run history: the panel and window no longer recount every saved run on each refresh, the Runs tab only builds the rows on screen, charts skip redraws when nothing changed, and the addon no longer redraws on every zone, fight or party member's cast. The gold-per-run chart on the Runs tab shows the latest 120 runs.
- The kept log (`/stackin debug`) no longer fills with "death" notes, so loot and boss notes stay in it longer.
- Settings > Look > "Farm log: all time" hides the all-time figure on the panel between sessions, leaving today and this week.
- Repairs are tracked on their own: Repair All records its bill (not a guild-bank repair), and the window shows Repairs and Purchases apart. Selling or repairing between sessions is no longer lost: before your first run it counts for the new session, after ending a session it counts for that one. Selling the next day no longer keeps yesterday's session going.
- A session's first run shows "Run · waiting for first loot" as an in-progress bar across the whole line, "Run" included, until the first loot.
- Gold per hour against all time is right again: a session ended long after its last run (the flag pressed the next day) no longer counts the idle hours, which had made all time look slow and every session +200%. Sessions saved that way are corrected too.
- The coin sound is gone: a boss drop plays the cha-ching when it is worth your cha-ching amount, the choir when it is an epic, and nothing otherwise. A freed hourly slot flashes the pips without a sound.
- In a group, boss loot you win on a roll now plays its drop sound and counts as the boss's, however long the roll takes.
- The session button is now "End session", and its tooltip says what it does in two lines.
- The panel cheers and never scolds: a slower session shows its runs and best run instead of a red drop, a slower boss split shows no red time, and the graph strip has no red.
- The screen's edges glow in your theme's colour when party lead comes to you, beside the ping (Settings > Screen flash turns it off).
- Between sessions the panel shows gold made today, this week and all time across your characters (hover for each one, click for the window), instead of the last session's figures.
- The party lead ping now also plays right after you start a new session, before its
  first run, so passing lead to reset works straight away.
- **MaraFarmer was renamed** (OneMoreRun, now Stackin', above; `/mf` is gone). Coming from a
  MaraFarmer beta: with the game closed, delete `Interface/AddOns/MaraFarmer`, then in
  `WTF/Account/<account>/SavedVariables` copy `MaraFarmer.lua` to `Stackin.lua` and
  change its first word from `MaraFarmerDB` to `StackinDB` to keep your runs.
- Each session starts with a kickoff: a session ribbon, last session's rate in place of -100%, and last session's graph as a ghost.
- Ribbons across the panel for a richest run (Settings > Ribbons turns them off).
- Each run gets a moment when its bosses are looted: over average, session best (a star that stays on the graph), or richest run.
- A card for each boss's loot under the panel: highlighted items, valuable whites, the rest folded into one line, and coin; how long it stays and the row threshold are in Settings.
- The graph's live run springs up with sparks and a +gold tag on each loot; the graph eases when it rescales.
- The panel's rate now says 'vs all-time' (this session against every session), and the graph's last gold label has room to breathe.
- Panel size setting (80-200%); the panel keeps its top-left corner when resized.
- **Farm kit at the bank.** One press at the bank wears your farm gear (what it
  replaces goes to the bank), tops up spares and consumables to at least their count, and
  banks what's yours to keep out of the way.
  - **Stays in your bags:** unbound gear and odd finds (sell, mail or auction them),
    consumables, reagents, quest items whose quest is ready to turn in, and the kit at any count.
  - **Goes in the bank:** soulbound items, materials, and quest items whose quest isn't
    ready yet (4/15 of a collect quest).
  - **When the bank is short,** the gear you just took off goes first, then other
    soulbound items, then quest items, then materials, dearest first within each; what
    doesn't fit is named in the summary.
  - **Set it up in Settings > Kit.** Add what you wear or carry, or drop an item on the
    box; mark each Wear, Carry or Stock with a count; list items never to bank. "Add
    what I'm wearing" replaces the kit's gear with what you wear now, so an upgrade
    takes the old piece's place. Dropping an item already in the kit keeps its count
    ("Already in the kit.").
  - **Press it.** The "Refill kit" button on the bank window, `/stackin kit`, or a key set
    under Key Bindings > AddOns > Stackin'. Away from the bank, `/stackin kit` lists what's
    missing.
  - **Never banked:** conjured items (mage food and water, healthstones, soulstones),
    soul shards, the Hearthstone, profession and soul bags, the keyring, and your
    never-bank list. Nothing is ever destroyed or sold.
  - **A full bank doesn't stop it.** What won't fit stays in your bags and the summary
    lists it ("Didn't fit: ..."); your gear and supplies still come out. Full bags stop
    it with "No room for ...".
  - **Preview first.** The first press after a kit change only shows what it would do;
    press again to do it. `/stackin kit preview` shows it any time.
- **Destroyed greys come off the right run.** A grey looted in an earlier run and
  destroyed with the trash can now comes off the run that looted it, and a stack
  gathered over several runs is split between them. Before, all of it came off the
  run you were in, so its gold went too low and the bar's shares no longer added up.
- **A destroyed grey is no longer called refused when the bags are slow.** The
  trash can now waits for the bags to catch up (up to 4 seconds) before saying the
  game refused, so a grey that did go always comes off the run's gold.
- **Runs worth only auction prices are kept.** A run whose only loot has no vendor
  price but sells at auction is no longer dropped from the history.
- **One error no longer locks a window.** A part that fails is reported once in chat
  (and kept in the saved log) while the rest keeps working. The settings and history
  windows still open, a failed kit refill stops and can be retried, a broken count-up
  or animation stops instead of erroring every frame, and coin is never counted twice.
- **New session from the glance panel.** A gold flag in the panel's top row does what
  the window's "Start new session" does. Click it once to arm it (it turns amber),
  then again within 3 seconds, so a stray click mid-farm does nothing. The panel is
  a little wider to fit it.
- Any dungeon, any farm. A run now starts in every 5-man dungeon, WoW: Forever's own
  included, not only Maraudon; each run remembers its dungeon.
  - **Per-dungeon routes.** Each dungeon has its own route in Settings > Route, which
    opens on the dungeon you're in:
    - tick every boss for a full clear;
    - tick the last boss for a single-target run;
    - tick a few for a Dire Maul East jump run, or Gordok for a Tribute run;
    - tick none for a pickpocket or trash farm, whose run is timed from entry to exit.

    Maraudon keeps the route you had.
  - **Scarlet Monastery's four wings** are separate dungeons. Dire Maul, Blackrock
    Spire and Stratholme name the wing beside each boss.
  - **New bosses are learned.** A boss the addon has no data for is learned the first
    time you fight it, so it shows by name and can go on a route.
  - **Pickpocket and boxes are their own sources.** Pick Pocket loot (coin included)
    has its own row and colour, and no longer counts as a looted mob or a boss kill.
    Junkboxes and lockboxes opened from your bags count under Boxes, even when you
    open them up to 15 minutes after walking out. Chests are under "Chests & other".
  - **Resets are caught more reliably.** Walking back into a reset instance starts a
    new run even when you missed the reset message, because the addon recognises the
    new instance copy. Walking back into the same copy (a vendor trip, a corpse run)
    carries on the run.
  - **Clear comparisons stay within one dungeon.** The Runs tab's boss columns, the
    fastest clear and the Career boss list are for the dungeon you're in or last
    farmed. Gold, sessions and gold per hour cover everything.
- The window opens taller, so every tab fits without a scroll bar, and you can resize it
  from its bottom-right corner; the size you choose is kept.
- Mobs, Skinning and Mining now have clearly different colours in every theme.
- A trash can on the panel, off until you turn it on in Settings > Loot. Each click destroys
  one grey you looted in a dungeon that is worth under your limit, like Destroy next grey.
- First proof of concept: a run starts when you walk into Maraudon. Tracks the run timer,
  boss kill splits and fight lengths, looted coin, the vendor value of looted items, real
  vendor sales, extra mobs looted, pulls, time in combat and deaths.
- A glance panel in four lines (`/stackin`): the run's number and timer (with a tick once
  cleared), your gold per hour this session against your average, the run's gold and
  your last boss split against your best, and a bar of where the run's gold came from
  (hover it for each source and the vendor-only total). Icon buttons reset the
  instance, open the window and open settings. It takes your faction's colours, counts
  gold up as it lands, floats a "+12g" chip in the source's colour, flashes a new split
  green or red, and pops up good drops under the panel.
- A window in your theme's colours (`/stackin full`, `/stackin history` or the panel's window
  button). Pick a session, or all time, at the top; four tabs show it: Overview (gold
  per hour against your average, the session's gold, and a labelled bar per source with
  its share, gold and gold per hour; click a source for its bosses, mobs or materials;
  then the top three items), Loot (the most valuable items and how each was priced, the
  quality of everything looted, and cash in hand), Runs (kill times for this run against
  your fastest clear, gold per run, and each run's splits, gold and deaths) and Records
  (your all-time bests). Share to chat puts a summary in the chat box for you to send;
  Start new session ends this one, and its chat line gives the session's gold and gold
  per hour at the same best-of figures. Escape closes it.
- The window opens on where your gold came from; kill times and gold per run moved to
  Runs.
- Each item is shown at one figure: the better of its vendor price and its auction price
  (Auctionator) after the 5% auction house cut. Soulbound and quest items always count at
  their vendor price, and tooltips show the vendor price alone. Drops that beat the
  vendor get the coin and cha-ching sounds too.
- Gold is broken down into Bosses, Mobs, your professions (Skinning, Herbalism, Mining)
  and raw gold picked up, each with its share of the run and what it adds per run and per
  hour. Only professions you use are listed. Gathered materials are tallied by name.
- Themes: Auto follows your faction, or pick Maraudon Crystal, Horde or Alliance. Settings
  also hold animations, lock the panel, click-through and drop cards.
- A Career tab in the window: everything you have farmed, all time. Boss kills per boss
  (hover one for its first kill and time spent fighting it), extra mob corpses looted,
  your farming time split into clearing, inside after the last boss and outside, loot by
  quality, your best drop, the hunt for the Blade of Eternal Darkness, and the next round
  numbers ahead (runs, hours, gold, blues). Passing one prints a line in chat and plays
  the level-up sound. The session picker dims on Records and Career, which always cover
  all time.
- Records: "Luckiest run" (the most blues in one run) takes the Lifetime card's place,
  which moved to Career.
- Reports in chat: `/stackin stats`, `/stackin session`, `/stackin runs`, `/stackin bosses`, `/stackin mobs`,
  `/stackin loot`. `/stackin reset` resets the instance, like the panel's reset button.
- `/stackin route` sets which bosses make a full clear (Gizlock, Rotgrip and Princess
  Theradras by default).
- A run's timer stops when the last boss on your route dies. What you do afterwards
  (herbing, looting, vendoring, the bank alt) counts towards the session and your gold
  per hour, not the run time.
- Each boss's fight is timed on its own, so pulling Rotgrip into Gizlock times both.
- Sounds: a soft ping when party lead lands on you outside the instance (time to
  reset), and for boss loot only: a coin dropping for a drop worth 1s or more, a
  cash-register cha-ching for 2g or more, and a choir for an epic. Mob loot, chests
  and gathered materials stay silent. Drops from one loot window play one sound,
  the best of them. `/stackin sound` turns them off, `/stackin sound test`
  plays them.
- Destroy the grey items you loot in Maraudon, one per click, with Destroy next grey in
  Settings, Loot (or `/stackin junk`). Only greys looted there are touched, and never one
  worth more at auction than the limit you set. A destroyed grey comes off your gold at
  the value it was counted at.
- Settings window (the cog on the panel, or `/stackin config`) in four small tabs: Look
  (theme, lock, click-through, animations and drop cards, with the rarer panel options
  under More), Sounds (on or off, and each boss loot sound with what triggers it),
  Loot (auction prices and grey items) and Route (which bosses make a full clear, with
  tracking notes under Troubleshooting). It opens on the tab you last used, follows the
  theme, and changes save at once.
- The theme is picked from a list, each with its colour strip, so more themes fit.
- The coin and cha-ching amounts are typed in gold and silver, so any amount works; each
  sound has a button to hear it, even with sounds off. Cha-ching is never set below Coin.
- Loot shows a bag check: how many greys can be destroyed, how many your limit keeps
  (and the first of them with its auction worth). The limit is typed in whole gold.
- Route picks the dungeon from a list (Maraudon for now), shows the bosses in kill order
  with the last one on your route in gold and one line saying which boss clears the run,
  and has quick picks: full clear, last boss only, none.
- Removed: destroying greys automatically as you loot (the game only allows it on a
  click), and the crest shimmer.
- A gold-per-run graph on Overview (grouped by hour, session, day, week or month on long
  spans) with your average, luck spikes and epics marked, and a smaller one on the panel
  showing your last 12 runs or the whole session, which folds away.
- Instance cap on the panel: five pips for the instances you've entered this hour, a
  12:00 rhythm bar under the header, and a countdown to your next free instance when
  you're capped. Pace (runs per hour, cycle and waits) on Overview, Runs, the session list and
  Records.
