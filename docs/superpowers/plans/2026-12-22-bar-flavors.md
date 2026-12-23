# Loot Bar Flavors Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The panel's loot bar shows the current run's worth in one of five splits (source, rarity, type, sells, big hitters), and a left click moves to the next.

**Architecture:** A new pure module, `src/Flavor.lua`, turns a run and a flavor key into the segment list the bar already draws. `src/View.lua` asks it for the flavor saved in `db.hud.flavor`; `src/UI.lua` draws, handles the click and colours the "+gold" chip. Item class is saved on each `run.loot` entry so the type flavor has something to read.

**Tech Stack:** Lua 5.1, busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-22-bar-flavors-design.md`

## Global Constraints

- Every flavor's segment values add up to `Run.Market(run)`.
- `Run.Gold` stays vendor only; no auction figure is added to it.
- `src/Flavor.lua` and `Data.TypeOf` make no game calls and create no globals.
- A run saved by an older version (no `run.loot`, or entries without `c` / `sc` / `e`) loads and draws.
- Tabs for indentation; share through `ns`; new file goes in `OneMoreRun.toc` above `src\Init.lua` and in `spec/helper.lua` `LoadModel`.
- A line under `## [Unreleased]` in `CHANGELOG.md`.

## Review Focus

- `db.hud.flavor` is missing or a key this version does not know: the bar is the source flavor.
- A run with no `run.loot` at all: flavors 2 to 5 show coin and one "other" segment worth the rest.
- The entries' worth adds up to more than the run's item worth (should not happen): "other" is never negative and no segment is.
- Big hitters with fewer than three items, and two items of equal worth: no empty segment, and the same order every draw (higher item id last).
- An item whose class the game returned as nil or a secret: saved without `c`, lands in "other", no error.

Each is pinned by a test in Task 2 except the last, which is Task 1's.

---

### Task 1: Save the item's class and group it

**Files:**
- Modify: `src/Data.lua`, `src/Run.lua` (`Run.Loot`, shape comment), `src/Tracker.lua` (`RecordItem`)
- Test: `spec/Data_spec.lua`, `spec/Run_spec.lua`

**Interfaces:**
- Produces: `Data.TypeOf(classID, subclassID, slot, quality, kind) -> key`, `Data.TYPES` (ordered keys), `Data.TYPE_LABELS[key]`.
  Keys in order: `weapon, armor, jewel, cloth, leather, herbs, ore, cook, potion, recipe, junk`; anything else returns `"other"`.
- Produces: `run.loot[id].c` (class id), `.sc` (subclass id), `.e` (slot string, equippable items only). `Run.Loot` reads them from `item.class`, `item.subclass`, `item.slot`; a non-number class is not saved.

Rules for `TypeOf`, first match wins:
1. `quality == 0` -> `junk`
2. class 2 -> `weapon`
3. class 4: slot `INVTYPE_TRINKET`, `INVTYPE_FINGER` or `INVTYPE_NECK` -> `jewel`, else `armor`
4. class 7: subclass 5 `cloth`, 6 `leather`, 7 `ore`, 8 `cook`, 9 `herbs`
5. class 0 -> `potion`; class 9 -> `recipe`
6. class nil: kind `herb` -> `herbs`, `mine` -> `ore`, `skin` -> `leather`
7. `other`

- [ ] **Step 1:** Check the class and subclass ids against an installed addon (grep the game's `Interface/AddOns` for `classID` / `Enum.ItemClass` use); correct the table above if Forever differs.
- [ ] **Step 2:** Failing tests: one `TypeOf` assertion per rule; `Run.Loot` with `class = 7, subclass = 5` saves `c = 7, sc = 5`; with `class = nil` saves no `c`.
- [ ] **Step 3:** Run `busted spec/Data_spec.lua spec/Run_spec.lua`; expect the new tests to fail.
- [ ] **Step 4:** Implement; in `RecordItem` take the slot (ninth value of `GetItem`) through `ns.Plain` and pass `class`, `subclass`, `slot` on `item`.
- [ ] **Step 5:** Run the two spec files; expect pass. Commit `feat: each looted item keeps its class`.

### Task 2: `src/Flavor.lua`

**Files:**
- Create: `src/Flavor.lua`, `spec/Flavor_spec.lua`
- Modify: `OneMoreRun.toc` (after `src\Stats.lua`), `spec/helper.lua` (same place)

**Interfaces:**
- Consumes: `Stats.RunBuckets`, `Stats.BUCKETS`, `Stats.LABELS`, `Run.Market`, `Data.TypeOf`, `Data.TYPES`, `Data.TYPE_LABELS`.
- Produces:
  - `Flavor.ORDER = { "source", "rarity", "type", "sells", "hitters" }`
  - `Flavor.TITLES[key]`: the spec's tooltip titles, verbatim.
  - `Flavor.Valid(key) -> key or "source"`; `Flavor.Next(key) -> key` (wraps).
  - `Flavor.Bar(run, key) -> { { key, label, colourKey, value } }`, only segments with `value > 0`, in fixed order.
  - `Flavor.Token(key, source, item) -> colourKey` for the chip: the segment colour an item (`{ quality, class, subclass, slot, kind, value, ah, bind }`) or coin (`item == nil`) lands in.

`colourKey` is a token the UI resolves: `"q0"` .. `"q5"` is a quality colour, anything else a `theme.bar` key.

| Flavor | Segment keys in order | colourKey |
|--------|-----------------------|-----------|
| source | `Stats.BUCKETS` | the key |
| rarity | `q4` (quality 4 and up, label "Epic"), `q3` "Rare", `q2` "Uncommon", `q1` "Common", `q0` "Poor", `coin`, `other` | the key |
| type | `Data.TYPES`, `coin`, `other` | the key |
| sells | `ah` "Auction (est)" (entry `w > v`), `vendor` "Vendor", `coin`, `other` | the key |
| hitters | up to three `"i" .. itemID` (label the item's name, by `wt` descending then id ascending), `rest` "Everything else", `coin`, `other` | `"q" .. entry.q` for items, `rest` for the rest |

In flavors 2 to 5: `coin = run.coin or 0`; items by `entry.wt`; `other = max(0, Run.Market(run) - coin - sum of wt)`. Label for `coin` is "Coin", for `other` "Other". Chip token for hitters is the item's quality token.

- [ ] **Step 1:** Failing tests in `spec/Flavor_spec.lua`, built on one run made through `Run.Enter` / `Run.Loot` / `Run.Coin` the way `spec/View_spec.lua` builds its runs: coin, a grey, a cloth stack with an auction price, a blue weapon, an item with no class, and one grey destroyed. Assert for every key in `Flavor.ORDER` that the values add up to `Run.Market(run)`; the rarity, type and sells segments by key and value; hitters picks the top three and breaks a tie by id; `Flavor.Next("hitters") == "source"`; `Flavor.Valid("nope") == "source"`; a run with `run.loot = nil` gives coin plus `other`; an entry with `wt` above the run's item worth gives `other` 0, not negative.
- [ ] **Step 2:** Run `busted spec/Flavor_spec.lua`; expect fail (no module).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `busted` and `luacheck .`; expect pass. Commit `feat: the run's worth split five ways`.

### Task 3: Colours and the panel model

**Files:**
- Modify: `src/Theme.lua`, `src/View.lua` (`Bar`, panel model, header comment)
- Test: `spec/Theme_spec.lua`, `spec/View_spec.lua`

**Interfaces:**
- Produces: `theme.bar` gains, the same in every theme: `weapon E04A3A`-like distinct colours for `weapon, armor, jewel, cloth, cook, potion, recipe, ah, vendor`; aliases `leather = skin`, `herbs = herb`, `ore = mine`; `junk` and `rest` the muted colour.
- Produces: panel model `p.flavor` (valid key), `p.barTitle` (`Flavor.TITLES`), `p.bar` segments as today (`key, label, colourKey, value, gold, share, pct`) from `Flavor.Bar(run, db.hud and db.hud.flavor)`.

- [ ] **Step 1:** Failing tests: every `Data.TYPES` key, `ah`, `vendor`, `rest` has a colour in each theme; the nine new colours are distinct from each other within a theme; `View.Panel` with `db.hud.flavor = "rarity"` has `p.flavor == "rarity"`, a bar adding up to the run, and the rarity title; with no `hud.flavor` the bar is today's.
- [ ] **Step 2:** Run; expect fail. Implement. Run `busted`; expect pass. Commit `feat: the panel model carries the chosen flavor`.

### Task 4: The click, tooltip and chip

**Files:**
- Modify: `src/UI.lua` (bar frame, `DrawBar`, `UI.BarTooltip`, `ShowChip`, `UI.Gained`), `src/Tracker.lua` (the `UI.Gained` calls), `CHANGELOG.md`

**Interfaces:**
- Consumes: `Flavor.Next`, `Flavor.Valid`, `Flavor.Token`, `p.flavor`, `p.barTitle`.
- `UI.Gained(key, amount, item)`: `item` is the looted item or nil for coin; the chip's key is `Flavor.Token(flavor, key, item)`.

- [ ] **Step 1:** One local resolver for a colour token (`"q%d"` through `QualityColour`, else `theme.bar[token] or theme.bar.other`), used by the segments, legend dots, tooltip lines and chip.
- [ ] **Step 2:** A left mouse-up on the bar that did not follow a drag (flag set in the bar's own drag start, cleared on mouse down) sets `ns.db.hud.flavor = Flavor.Next(...)`, refreshes the panel, plays the shine unless `Anim.Reduced()`, and reshows the tooltip if the mouse is still over the bar.
- [ ] **Step 3:** Tooltip title from `p.barTitle`; last line "Click for the next view". Legend text: `LEGEND[seg.key] or seg.label`, cut to 14 characters with "..." for hitters.
- [ ] **Step 4:** Pass the item from `RecordItem` to `UI.Gained` with `class`, `subclass`, `slot` on it; coin calls pass nil.
- [ ] **Step 5:** Changelog line. Run `luacheck .` and `busted`; expect pass. Commit `feat: click the loot bar to change what it shows`.

### Task 5: Install

- [ ] Run `powershell -File scripts/install.ps1`; expect lint and tests to pass and the files copied. Tell the user what to check in game.
