# Farm kit Amendment 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The kit banks by kind of item. Soulbound items, materials and unready quest items go in; unbound gear, consumables, reagents, ready quest items and kit items stay. When the bank is short, items go in by priority and the planner works out what fits.

**Architecture:** All the deciding stays in the pure planner (`src/Farmkit.lua`). It gets a per-item rule (`Farmkit.Stays`), a priority group (`Farmkit.Group`), and a fit pass over the bank's free slots and stack room. The game side (`src/FarmkitBank.lua`) only adds the facts the planner needs to its snapshot.

**Tech Stack:** Lua 5.1, WoW: Forever client (Interface 16001), busted, luacheck.

**Spec:** `docs/superpowers/specs/2026-12-19-bank-kit-design.md`, section "Amendment 1". It supersedes decisions 2 and 4 where they disagree.

## Global Constraints

- Everything in the first kit plan's Global Constraints still holds (`docs/superpowers/plans/2026-12-19-bank-kit.md`): `local _, ns = ...`, tabs, under 120 characters, `.luacheckrc` globals, `ns.Call`/`pcall`/`ns.Plain`, `ns.On`, `ns.Print`, never in combat, never with the bank closed, nothing destroyed or sold.
- Always kept stays as it is: conjured, `Farmkit.ALWAYS`, special bags, keyring, keep list, locked slots, skipped slots.
- **Kit items are never banked, at any count.** A carry/stock count is a minimum.
- An empty kit still plans nothing.
- An item whose kind is unknown (no class id yet, for an uncached item) stays.
- Item classes: 0 consumable, 5 reagent, 7 trade goods, 12 quest. Bind type 4 is a quest item.
- Priority groups: 1 merges into a bank stack (no new slot), 2 gear the kit took off this run, 3 other soulbound, 4 quest item not ready, 5 trade goods. Within a group, higher `value` first.
- Each player-facing change gets a line under `## [Unreleased]` in `CHANGELOG.md`, folded into the existing "**Farm kit at the bank.**" entry.

## Review Focus

1. **An uncached item (class nil) in the bags** stays, not banked. Test in Task 1.
2. **A bound consumable**, for example a soulbound quest-reward potion, stays: the consumable rule wins over the bound rule. Test in Task 1.
3. **A bank with 0 free slots but room in an existing herb stack** still takes the herbs, and nothing else. Test in Task 1.
4. **Gear the kit takes off when the bank has exactly one free slot and materials are waiting**: that slot is kept for the gear across re-plans, before and after the equip. Test in Task 1 (convergence).
5. **A quest that is complete but whose objective name doesn't match the bag item's name** (the item info is uncached): the item stays when its name is unknown. Runner rule in Task 2.

---

### Task 1: The planner banks by kind, by priority, and only what fits

**Files:**
- Modify: `src/Farmkit.lua` (top comment, `Plan`, `Describe`, plus the new `Stays` and `Group`)
- Modify: `spec/Farmkit_spec.lua`

**Interfaces:**
- Consumes: the bag slot fields added in Task 2. Tests build them by hand:
  - `bound` is a bool;
  - `class` is a number or nil;
  - `bindType` is a number or nil;
  - `questReady` is a bool;
  - `value` is the copper worth of one item;
  - `stackMax` is a number, and bank stacks have it too.
  - The state also carries `state.bankFree` (number) and `state.swapped` (`{ [id] = true }`: ids the kit took off this run).
- Produces:
  - `Farmkit.Stays(s) -> bool`. These rules apply in order, first match wins:
    1. A nil `class` stays.
    2. Class 0 or 5 stays.
    3. A quest item (class 12 or bind type 4) stays exactly when `questReady`.
    4. Class 7 is banked.
    5. A `bound` item is banked.
    6. Anything else stays.
  - `Farmkit.Group(s, swapped) -> 2|3|4|5`:
    - 2 when `swapped[s.id]`;
    - 4 for a quest item;
    - 5 for class 7;
    - otherwise 3.
    - Group 1 is decided in the fit pass, not here.
  - `Plan(kit, state)` returns `{ moves, missing, didntFit = { { id, count }... } }`.
  - `Describe` adds a last line `Won't fit: <name> ×n, …` when `didntFit` is not empty.

Rules:
- **Deposit candidates** are the bag stacks that are bankable (the existing `bankable` check), not in the kit, not used by an equip, and for which `Stays(s)` is false.
- **The have > want branch goes away.** Extra kit copies stay in the bags.
- **The fit pass** works out what goes in:
  1. Work out the room per id from the non-special, unlocked bank stacks: `sum(stackMax - count)`.
  2. Every candidate whose whole count fits in its id's room is planned first (group 1), and the room goes down by that count.
  3. Sort the rest by `Group`, then by `value * count` from high to low.
  4. `reserve` is the number of wear entries not yet worn whose item can be found (in the bags or the bank) and whose slot holds an item not in the kit. That item comes off and needs a bank slot.
     - A wear item found nowhere reserves nothing.
     - A two-hander that takes off two items reserves 1. That's acceptable, because whatever then doesn't fit is named in the summary.
  5. Group 2 candidates may use all of `bankFree`. Groups 3 to 5 may use only `bankFree - reserve`. Each planned candidate uses 1 slot.
  6. A candidate that doesn't get a slot goes in `didntFit`, with no move planned.
- **Older callers:** a state with no `bankFree` gives unlimited slots, so the old tests and an off-bank preview keep working.

- [ ] **Step 1: Write the failing tests.** Add a helper `stack(t)` that fills in `class = 7, bound = false, value = 1, stackMax = 20`, so the existing bank-the-rest tests keep their meaning. Then add:
  - **"Stays: the kinds that stay"** checks one case per rule in order:
    - class nil → stays;
    - class 0 bound → stays;
    - class 5 → stays;
    - class 12 not ready → banked;
    - class 12 ready → stays;
    - class 4 with bindType 4, ready → stays;
    - class 7 unbound → banked;
    - class 2 bound → banked;
    - class 2 unbound → stays;
    - class 9 unbound → stays.
  - **"keeps kit items above their count"**: stock 13446 count 10 with bag stacks 5, 5 and 4 gives no deposit.
  - **"merges first even with no free slot"**: `bankFree = 0`. The bank holds a herb stack of 10 with `stackMax` 20. The bags hold a herb stack of 8 and a bound class 2 item. Expect one deposit (the herbs), and `didntFit` holds the bound item.
  - **"priority when space is short"**: `bankFree = 2`. The bags hold a material worth 1000, a not-ready quest item, and two bound items worth 50 and 500. Expect the deposits to be the two bound items, the 500 one first. The quest item and the material go in `didntFit`.
  - **"keeps a slot for gear coming off"**: a wear entry for slot 1 with id 200, while `worn[1] = 100`, 200 is in the bags, and 100 is not in the kit. `bankFree = 1` and a material sits in the bags. Expect no deposit for the material (it goes in `didntFit`) and an equip for 200.
    - Convergence: in the fake world, after the equip, 100 is in the bags with `bound = true` and `swapped[100] = true`. Expect 100 to be deposited.
  - **"a state with no bankFree has no limit"**: the old "banks what is not in the kit" test still passes.
  - **"Describe lists what won't fit"**: the exact string `Won't fit: Item7 ×3`.
  - **Update the existing tests** that assumed exact counts or banking everything, so they match the amendment. Do not delete their cases; turn each into the new expectation.

- [ ] **Step 2: Run `busted.bat spec/Farmkit_spec.lua`**. Expected: the new tests fail.

- [ ] **Step 3: Implement it in `src/Farmkit.lua`**, and update the top comment to say what is banked and why: the user's trip back from questing, and that unbound means sellable.

- [ ] **Step 4: Run `busted.bat` and `luacheck.bat .`**. Expected: all pass, including the convergence tests, with 0 warnings.

- [ ] **Step 5: Commit** `feat: kit banks by kind and by priority when the bank is short`.

### Task 2: The snapshot carries what the planner needs

**Files:**
- Modify: `src/FarmkitBank.lua` (`readSlot`, `readBags`, `readBank`, `Snapshot`, the run's equip step, the summary)
- Modify: `.luacheckrc` (the new APIs)
- Modify: `CHANGELOG.md`

**Interfaces:**
- Consumes: Task 1's `Plan` (with `didntFit`), `Stays`, `Group`, `Describe`, and `Summary(done, missing, nameOf, didntFit)` (`didntFit` is a list of ids).
- Produces: a snapshot of the shape Task 1 reads.

- [ ] **Step 1: Find working examples** in the installed addons (read-only, copy nothing), and note them in the top comment:
  - `isBound` in `C_Container.GetContainerItemInfo`: Mastercraft `Loot.lua` ~437-444.
  - The classID (return 12) and bindType (14) of `GetItemInfo`: Mastercraft `Loot.lua:437`.
  - The quest log: `GetNumQuestLogEntries`, `GetQuestLogTitle` (its isHeader and isComplete returns), `GetNumQuestLeaderBoards`, `GetQuestLogLeaderBoard`, or Forever's `C_QuestLog` versions: WhyDoIHaveThisItem `src/Quests.lua`, Questie `Modules/Tooltips/Forever.lua`.

  If the quest log calls have no example, stop and report.

- [ ] **Step 2: Fill in the bag slot fields.**
  - Read `bound` from `isBound`.
  - Read `class`, `bindType`, `stackMax` and the vendor price from `GetItemInfo`. If it isn't cached, `class` is nil and the item stays.
  - `value` is the better of vendor and auction for one item, the way `src/Junk.lua` gets an auction price (`ns.Tracker.AuctionPrice(link, bindType)`), with `ns.Run.Worth` as the rule.
  - `questReady` is true when the item's name is in the "ready" set:
    - Build the set once per snapshot from complete quests' leader boards whose type is `"item"`.
    - Take the name from the text before `": "`.
    - An item whose name is unknown is never ready, so a quest item stays only when its name matches.
- [ ] **Step 3: Add the bank fields.**
  - Bank stacks get `stackMax`.
  - `bankFree` counts the empty slots of ordinary bank containers. Only add it while the bank is open; otherwise leave it nil.
  - `state.swapped` is the run's set of ids taken off. The equip step records `worn[invSlot]` before the equip, when it differs from the item going on.
- [ ] **Step 4: Merge the planner's `didntFit`** (from the last plan of the run) with the run's own skipped ids for the summary. List each id once.
- [ ] **Step 5: Fold the amendment into the "Farm kit at the bank." changelog entry.** Say what stays (unbound gear, consumables, ready quest items, the kit at any count) and what goes in (soulbound, materials, unready quest items). Also say what goes first when the bank is short, and that what doesn't fit is named.
- [ ] **Step 6: Run `luacheck.bat .` and `busted.bat`**. Expected: they pass.
- [ ] **Step 7: Commit** `feat: kit snapshot reads bound, kind, quest and bank room`.
