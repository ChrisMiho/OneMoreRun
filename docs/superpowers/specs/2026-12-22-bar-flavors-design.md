# Loot bar flavors

## Intent

The panel's fourth line is a bar that fills with colour as the run's loot comes in,
split by where the gold came from. It is fun to watch. The player wants more ways to
see the same loot on that bar, and to flip between them with a click.

## Goals

- Five flavors of the bar, each a different split of the current run's worth.
- A left click on the bar moves to the next flavor; the choice is remembered.
- Every flavor adds up to the same total, `Run.Market(run)`, so the bar's length
  always means the same thing.

## Non-goals

- The window's tabs (Overview, Loot) keep their current breakdowns.
- No flavor sized by item count; all are sized by worth.
- No loot timeline: pickups are not saved with a time.

## Anti-goals

- A flavor whose segments do not add up to the run's worth.
- Folding auction estimates into `Run.Gold` (vendor only, as today).
- A click that also drags the panel, or a drag that also changes the flavor.

## The flavors

In click order. Each has a title for the tooltip and a fixed segment order, so a
colour stays in the same place from run to run.

| # | Flavor | Tooltip title | Segments |
|---|--------|---------------|----------|
| 1 | Source | This run by source | As today: bosses, mobs, pickpocket, boxes, skinning, herbalism, mining, raw gold, other. Unchanged, and the default. |
| 2 | Rarity | This run by rarity | Epic and better, rare, uncommon, common, poor, coin. Item segments use the game's quality colours; coin is the theme's coin gold. |
| 3 | Type | This run by type | Weapons, armor, jewelry (trinkets, rings, necks), cloth, leather, herbs, ore and stone, cooking, consumables, recipes, junk (every grey), coin, other. |
| 4 | Sells | Where this run sells | Auction (items whose auction price after the cut beats vendor), vendor (the rest), coin. |
| 5 | Big hitters | This run's big hitters | The three items worth the most in the run, each its own segment in its quality colour and named in the legend; everything else; coin. |

In flavors 2 to 5 every coin of the run, whatever it came from, is the coin segment.
Whatever worth the run has that its saved items do not explain (a run open across the
upgrade, an item with no type saved) goes in a muted "other" segment, so the total
always holds.

## Approaches

1. **One pure module that turns a run into segments per flavor** (picked). A new
   `src/Flavor.lua` takes a run and a flavor key and returns the segment list the bar
   already draws. `src/View.lua` asks it for the chosen flavor; `src/UI.lua` only draws
   and handles the click. Testable without the game, and a sixth flavor is one more
   function.
2. Compute every flavor inside `src/UI.lua` when the bar is drawn. Fewer files, but
   UI code is only proven in game, and the adds-up rule could not be tested.
3. Keep a running tally per flavor on the run as loot arrives, the way sources are
   kept (`run.by`). Fastest to draw, but four more tallies to keep right when junk is
   destroyed, and a bigger saved file, for a bar that covers one run of a few dozen
   items.

The user handed over the how; 1 is my call.

## Design

- **Data.** Rarity, sells and big hitters read what each run already saves per item
  (`run.loot`: quality, count, vendor each, worth total). Type needs the item's class,
  which the game reports at loot time and is not kept today. Each `run.loot` entry
  gains the class id, subclass id and, for equippable items, the slot. Entries saved
  before this have none and fall in "other". Storing the raw ids, not the group name,
  lets the grouping change later without losing old runs (my call).
- **Type grouping** lives in `src/Data.lua` as a table from class / subclass / slot to
  a group. Forever's ids are not documented: the builder checks them against an
  installed addon, and the first time an item lands in "other" its ids go to
  `ns.Debug`, so a wrong mapping shows in the log after a run.
- **Colours.** Source keeps `theme.bar`. Rarity and big hitters use
  `Kit.QualityColour`. Type and sells get fixed colours added to each theme in
  `src/Theme.lua`, reusing the source colours where the meaning matches (herbs, leather,
  ore, coin).
- **The click.** A left click on the bar that was not a drag moves to the next flavor
  and wraps after the fifth. The choice is saved account-wide with the panel's other
  settings. The bar redraws at once, the shine sweeps across it (skipped with reduce
  motion), and the tooltip, which is open because the mouse is there, changes to the
  new title.
- **Tooltip.** Title per flavor, the segments with gold and share as today, the
  vendor-only line, then "Click for the next view".
- **Legend.** As today: a dot and a short name, as many as fit. Big hitters shows item
  names, cut short to fit.
- **The "+gold" chip** on a pickup takes the colour of the segment that item landed in
  under the current flavor.
- **Tests** (`spec/Flavor_spec.lua`): every flavor's segments add up to
  `Run.Market(run)` for a run with coin, auction-priced items, destroyed junk and an
  entry with no type; the type grouping; big hitters picks the top three by worth; a
  run saved by an older version still loads and draws.

## Left to the builder

- The exact type colours and short legend names.
- How a click is told from a drag on the bar.
- Whether `src/View.lua` or `src/Flavor.lua` formats the gold and percent text.
