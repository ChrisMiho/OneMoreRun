# Farm kit: one press at the bank

Date: 2026-12-19. Status: built; **Amendment 2 (2026-12-20) replaces the banking parts.**

## Intent

Before a farm the player spends time at the bank pulling out the same things every time:
the gear they farm in, spare trinkets, riding gear, potions, the key. Bag space matters
while farming. So they want to press **one button** at the bank and walk away:

- wearing the gear they farm in,
- carrying the spares they swap in and out (trinkets, riding gear),
- topped up to a set number of each consumable, never more,
- with **a clean bag**: everything that is not part of the kit has gone into the bank.

Players set up their own kit, so it works for anyone using the addon, not only this player.

## Decisions the user made

1. **One kit per character**, which the player sets up themselves (approach A).
2. **Consumables refill up to a target count.** *Changed, see Amendment 1: the count is
   a minimum. Extra copies stay in the bags.*
3. **One press does the whole thing:** equip the wear gear, bring the carry items,
   restock, and bank the excess.
4. **Excess means everything in the bags that is not in the kit.** *Replaced by
   Amendment 1: what is banked depends on what kind of item it is.*
5. **The press is for heading out to the dungeon.** When the player comes back, they are
   expected to sell first. *Amendment 1 says more about that trip.*
6. **Things the player made are never banked**: conjured items (mage food and water,
   healthstones, soulstones and the like).

## Amendment 2 (2026-12-20): grab only, and a riding set

The user, after living with the build: automation that suits every player is very hard,
and deciding what is clutter is the player's business. So the kit **only grabs**. One
press puts on the farm gear and takes the kit's items out of the bank, up to at least
their counts. **Nothing is ever put back in the bank.** Clearing the bags before a farm is
the player's job; gear an equip takes off stays in the bags.

Cut with it: everything Amendment 1 describes (what stays, what is banked, bank-room
priority, "Didn't fit"), the "always kept" list, the keep list and its settings section,
and the first-press preview (it guarded against surprise banking; grabbing needs no
guard). `/omr kit preview` still prints what a press would do. The button and key are
now "Grab kit". Old saves' `keep` and `confirmed` fields are dropped on load.

Added: a **Ride** role for the riding set (riding trinkets, boots, gloves). The user once
banked theirs by mistake. Ride plans as Carry x1 (present in the bags, or worn in a slot
no Wear entry claims), so the next press grabs it back. "Add riding gear I'm wearing"
adds what is worn in slots 8, 10, 13 and 14 as Ride.

Everything below about deposits is kept as history only.

## Amendment 1 (2026-12-19): what goes in the bank, and what goes first

The user clarified the trip after the first build: they come back from questing or
dungeons, sell their loot, then go to the bank. One click should bank the clutter they
carry (materials, soulbound gear, quest items) and put on their farm gear, without
digging through 100+ bank items. Anything they could still sell, mail or auction stays in
the bags, and so do their consumables.

### Kept in the bags (never banked)

- Everything already always kept: conjured items and warlock stones, Hearthstone, soul
  shards, profession and soul bags, the keyring, the keep list.
- **Kit items, at any count.** Carry and Stock counts become a minimum: the press tops up
  to the count and never banks the extra.
- **Unbound gear** (bind on equip, or never binds). The player sells, mails or auctions it.
- **Consumables** (item class 0).
- **Spell reagents** (item class 5). *Builder's call: reagents are carried for use, like
  consumables.*
- **Unbound items of any other kind** (recipes, lockboxes, odd world finds), because
  unbound means sellable. *Builder's call.*
- **A quest item for a quest that is ready to turn in.** "Ready" means the quest log says
  the quest is complete and the item is one of its objectives, for example
  "Deeprock Salt: 15/15".

### Banked

- **Soulbound items** not covered above, including the gear the kit takes off.
- **Trade goods and materials** (item class 7), bound or not: leather, herbs, cloth, ore,
  Deeprock Salt.
- **Quest items for a quest that is not ready**, such as 4/15. That includes an item a
  quest handed over, like a letter to deliver. The player takes it out when they go to
  turn the quest in. *Builder's call: the user agreed to "not ready → bank" and didn't
  name any exceptions.*

How each item is told apart: bound comes from the bag slot's `isBound`; the kind comes
from `GetItemInfo`'s class id and bind type (bind type 4 is a quest item, as Mastercraft
`Loot.lua:437-444` reads it). A ready quest comes from the quest log's objectives, which
WhyDoIHaveThisItem `src/Quests.lua` and Questie read. Objectives are matched to bag items
by item name.

### When the bank is short of room

Deposits go in this priority order. Whatever doesn't fit stays in the bags and is named
in the summary (`Didn't fit: …`). Equipping and taking still go ahead while the bags have
room.

1. **Stacks that merge into a stack already in the bank.** These use no new slot.
2. **Gear the kit takes off.** The planner keeps bank slots free for it before anything
   below gets one, because those deposits only appear after the equips.
3. **Other soulbound items.**
4. **Quest items for quests not ready.**
5. **Materials last.** They are the easiest to sell, auction or mail instead.

Within each group, the most valuable goes first (the better of vendor and auction price,
as `Run.Worth` works it out). The cheapest are what stays behind to sell.

The planner works out the fit itself from the bank's free slots and the room left in
existing stacks (from each item's stack size). It does not wait for the game to refuse.
The runner's "skip what the bank refused" stays as a backstop.

## Approaches considered

- **A. One kit per character, refilled on a press.** Picked.
- B. Several named kits per character. More settings for a single-route addon. A can grow
  into B later: the saved shape below allows a list of kits without migrating.
- C. Refill automatically when the bank opens. Rejected: it would move items whenever the
  player visits the bank, which is the surprise a full bag cannot afford.

## The kit

Each kit entry is an item id plus a **role**:

| Role | Meaning | Count |
|------|---------|-------|
| Wear | equipped after the press | 1 (per slot, see below) |
| Carry | in the bags after the press, not equipped | how many to carry, default 1 |
| Stock | consumable, topped up | target count, e.g. 10 |

Carry and Stock differ only in default count and wording. Both are "have exactly N in the
bags". The difference helps the setup screen (stock shows a count box, carry shows "×1"),
so they stay one rule in code: `target count`.

**Kept no matter what**, so never banked even if not in the kit:
- conjured items (tooltip line equals the global `ITEM_CONJURED`);
- soul shards (item 6265), which are not marked conjured;
- the hearthstone (6948);
- anything in a profession or soul bag (a bag whose type is not 0), since those bags only
  hold their own kind and the player put it there on purpose;
- the player's **keep list**: item ids they add in settings ("never bank this").

Bags themselves are never touched, only their contents.

## What one press does

Only while the bank window is open and the player is out of combat. Otherwise it prints why
and does nothing.

1. **Plan.** Read bags, bank and equipped slots. `Kit.Plan(kit, bags, bank, worn, keep)`
   (no game calls, tested) returns an ordered list of moves:
   - `equip` an item (from the bags, or from the bank first);
   - `take` N of an item from a bank slot (splitting a stack when only part is needed);
   - `deposit` a bag slot (whole stack, or the part above the target count);
   - and what is missing (kit items found nowhere, with how many short).
2. **Wear first.** Equipping puts the old item in the bags. That item is then banked
   in step 4 unless it is in the kit itself.
3. **Take** from the bank what the bags are short of.
4. **Deposit** everything left that is excess.
5. **Check.** After the moves settle, read the bags again and print one line:
   `Kit ready: 2 equipped, 5 taken, 14 banked. Missing: Major Healing Potion ×3.`

The game moves items one at a time and confirms each with `BAG_UPDATE`. Moves therefore run
in a queue, one move each time the previous one lands (or after a short timeout). A locked
slot is skipped and retried, and the plan is rebuilt after each step, so it acts on what is
really there, not on a guess. The press is not undone halfway: if the bank fills or the
bags fill, the queue stops and the summary says what did not fit.

**The first press shows a preview** instead of acting ("This will bank: …, equip: …,
take: …. Press again to do it."). After the player confirms once, later presses just act.
`/mf kit preview` shows it again any time.

### Wear gear and slots

A wear item goes in its natural slot (`EquipItemByName` / `C_Item.EquipItemByName`). Rings
and trinkets have two slots. The kit stores which slot it was added from
(`slot = 13` or `14`, `11` or `12`), and equips into that slot. Two wear trinkets are
therefore two entries with different slots.

## Setting it up

A new **Kit** tab in settings:

- **Add what I'm wearing**: adds every equipped item as Wear, remembering its slot.
- **Add what's in my bags**: adds each bag item (not already in the kit) as Stock at the
  count currently carried. Gear goes in as Carry ×1.
- **Drop an item** on the add box (cursor item) to add it, or type its name.
- Each row: icon, name, a role dropdown (Wear / Carry / Stock), a count box (Carry and
  Stock), and a remove button.
- A **Keep list** section in the same style: items that are never banked.
- A **Refill kit** button and the preview, the same as the press.

## The button and the key

- When the bank window opens, a **Refill kit** button appears attached to the bank frame
  (or to the bag addon's bank frame if the default one is hidden; it falls back to the
  panel). It disappears when the bank closes.
- `/mf kit` does the same press.
- A key binding **MaraFarmer: Refill kit** (`Bindings.xml`) does the same press.
- Away from the bank, the button and command print what the bags are missing for the kit.

## Saved data

```
MaraFarmerDB.kits[character] = {
  items = { { id = 12345, role = "wear", slot = 13 }, { id = 13446, role = "stock", count = 10 } },
  keep = { [6948] = true },
  confirmed = true,   -- the preview has been accepted once
}
```

`character` is `UnitName("player")`, as the rest of the addon uses. A new top-level table,
so older saved data loads without change.

## Constraints and how they are met

- Forever's API is not documented: `C_Container.UseContainerItem` (moves bank ↔ bags while
  the bank is open), `C_Container.SplitContainerItem` + `C_Container.PickupContainerItem`
  (partial stacks), `BANKFRAME_OPENED` / `BANKFRAME_CLOSED`, `C_TooltipInfo.GetBagItem` are
  used by Mastercraft, RXPGuides and SchmendrickFishing. `C_Item.EquipItemByName` (falling
  back to `EquipItemByName`) is how Mastercraft and SchmendrickFishing swap fishing gear;
  TrinketMenu equips into a chosen slot with `PickupContainerItem` then
  `EquipCursorItem(slot)`, which is the one used for rings and trinkets. Each call goes
  through `ns.Call` with a fallback.
- Bank bags: the main bank container (`BANK_CONTAINER`, -1) plus `NUM_BAG_SLOTS + 1` to
  `NUM_BAG_SLOTS + NUM_BANKBAGSLOTS`.
- Moves need no click per item (unlike destroying junk). If the client refuses moves after
  the first, the queue advances one move per press instead, and the summary says so.
- Nothing is ever destroyed or sold. The worst case is an item ending up in the bank.

## Goals, non-goals, anti-goals

- Goal: one press, then walk out ready, with only the kit in the bags.
- Non-goal: multiple kits, selling, mailing, guild bank.
- Anti-goal: banking something the player made or needed and did not expect to lose
  access to. That is why there is a keep list, conjured items are kept, and the first press
  previews.

## Calls made without the user (check these)

- The module is `ns.Farmkit` (`src/Farmkit.lua`): `ns.UI.Kit` is already the UI toolkit.
- Bagnon and Bagnon_Bank are installed, so the button attaches to Bagnon's bank frame when
  it is shown, the default bank frame otherwise, and the panel as a last resort.
- A Carry item that is equipped in a slot with no Wear entry stays on and counts as present.
- The keyring counts as bags for finding kit items but is never deposited from.
- The skinning knife is on the default keep list, because this player skins.
- The preview shows again after the kit or keep list changes.
- Deposits run before takes, so full bags do not stop the queue at the first move.

## Left to the builder

- Exact look of the button and the Kit tab, following `src/Settings.lua`'s rows.
- The move timeout and retry count.
- Where `Kit.Plan` puts a deposit when the bank has partial stacks of the same item
  (the game merges on its own when `UseContainerItem` is used).

## Testing

`spec/Kit_spec.lua` covers `Kit.Plan`: top-up to exactly N across several stacks, a
partial take, deposit of extras above the count, conjured / soul shard / hearthstone /
keep list / profession-bag items never deposited, wear item already worn does nothing,
worn item replaced is deposited, missing items reported, nothing planned when the kit is
empty. Everything else is proven in game.
