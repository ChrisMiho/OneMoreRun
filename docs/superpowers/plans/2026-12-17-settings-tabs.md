# Tabbed Settings (Layout A): Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Replace the one-column settings window (25 controls) with layout A from
`.superpowers/mockups/settings-v1.html` (git-ignored, in the main checkout). The user
chose it on 2026-12-17. It is a small themed window with four tabs: Look, Sounds, Loot,
Route.

**Architecture:** Rewrite `src/Settings.lua`. Reuse `ns.UI.Kit` builders and the
window's look (header with crest, tab strip, footer) so the two feel like one addon.
The only pure logic is the threshold-choice helper, which goes in `src/View.lua` with a
test.

**Tech Stack:** Lua 5.1, WoW: Forever (Interface 16001), busted, luacheck.

**Spec (the approved mockup, layout A):**

```
[crest] ONEMORERUN - SETTINGS                       x
 LOOK | SOUNDS | LOOT | ROUTE
---------------------------------------------------
LOOK    Theme: [Auto] [Crystal] [Horde] [Alliance]   (colour swatches)
        Panel: Lock in place (switch)
               Click-through (switch), "only the cog stays clickable"
               Animations (switch: on = reduce motion off)
        + More: Show the panel when a run starts (switch)
                Crest shimmer (switch)
                Put the panel back  [Reset position]
SOUNDS  Sounds (switch), "boss loot only, one per loot window"
        Coin for a drop worth:      (1s) (10s) (50s) (1g)
        Cha-ching for a drop worth: (1g) (2g) (5g) (10g)
        Hear them [Test sounds]
        Pop up good drops (switch)
LOOT    Use auction prices (switch), "Auctionator, after the 5% cut"
        Grey items: Destroy greys as I loot (switch, red "cannot be undone")
                    Bags full now? [Destroy greys] (red-edged button)
ROUTE   A run is cleared when these are dead: 9 boss checkboxes in 2 columns
        + Troubleshooting: Print tracking notes in chat (switch)
---------------------------------------------------
Changes save at once                          [Done]
```

## Global Constraints

- **Settings:** every existing setting keeps its saved key and meaning. Nothing is
  dropped and there are no new saved fields, except `db.hud.settingsTab` for the last
  tab (default `"look"`).
- **"Animations" switch:** it is the inverse of `db.hud.reduceMotion`.
- **Theme swatches:** they set `db.hud.theme` (nil means Auto) and call
  `UI.ApplyTheme()`. The Settings window repaints with the theme too.
- **Threshold chips:**
  - Coin offers 100 / 1000 / 5000 / 10000 copper; cha-ching offers 10000 / 20000 /
    50000 / 100000.
  - A saved value that is not one of these shows as a fifth chip, selected, labelled
    with `ns.Gold`.
  - Clicking a chip sets `db.sounds.good` / `db.sounds.great`.
- **Destroy greys now:** keeps its current behaviour and confirmation exactly. The
  Junk rules are unchanged.
- **"More" and "Troubleshooting":** collapsible. They start closed, and Settings
  resizes or scrolls nothing when they open. A tab's height fits its open content, up
  to the window's fixed size.
- **Unchanged from the redesign:**
  - ASCII-only in-game text, with no ▲▼✓✕×−;
  - `ns` sharing and no new globals except the frame name;
  - tabs for indentation;
  - `.luacheckrc` declarations, and proof from an installed addon for any new API;
  - `UISpecialFrames` so Escape closes the window.
- **Commands:** `/omr config` and the panel cog still open Settings.
- **Before done:** `luacheck . -q` and `busted` are clean, and there is a CHANGELOG
  line under Unreleased.

## Review Focus

1. **Old saves with thresholds outside the chip lists** (e.g. good = 500). The extra
   chip shows and is selected. Tested.
2. **Switching theme with Settings open.** Settings, the panel and the window all
   repaint, and Settings does not reopen on another tab.
3. **Click-through on.** The cog still opens Settings, and Settings itself is always
   clickable.
4. **The route cleared to no bosses.** Allowed today; it must stay allowed and not
   error.
5. **Escape and Done both close the window**, and reopening shows the last tab.

---

### Task 1: Threshold choices (pure, tested)

**Files:** Modify `src/View.lua`. Test `spec/View_spec.lua`.

**Interface:** `View.Choices(presets, current)` returns
`{ { value, label, on } }`. These are the presets in order, plus `current` appended
when it is not among them. Labels come from plain-text `ns.Gold` (no colour).
Exactly one entry has `on = true`, or none when `current` is nil.

- [ ] **Step 1:** Write the failing tests:
  - `View.Choices({100,1000,5000,10000}, 1000)` gives 4 entries; the 2nd is on, and
    the labels are "1s", "10s", "50s", "1g".
  - With `current = 500`, there are 5 entries and the last is `{ value = 500, label =
    "5s", on = true }`.
  - With `current = nil`, there are 4 entries and none is on.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `busted` and `luacheck`. Expected: clean.
- [ ] **Step 5:** Commit: `feat: threshold choices for the settings chips`.

### Task 2: Tabbed Settings window

**Files:** Rewrite `src/Settings.lua`. Modify `src/UI.lua` (export any small builder
Settings needs on `ns.UI.Kit`, such as the switch and swatch), `src/Init.lua`
(`settingsTab` default) and `CHANGELOG.md`.

This task has no unit tests; it is proven in game.

- [ ] **Step 1:** Build the frame. It is about 330 px wide, with a themed header, the
  crest and an x button, a tab strip styled like the window's, and a footer reading
  "Changes save at once" with a [Done] button.
- [ ] **Step 2:** Add the controls:
  - **Switch:** a 30x16 track with a sliding knob, `accent2` when on. The knob slides
    0.15 s, or not at all with reduced motion.
  - **Swatch:** a two-colour gradient bar with a label. The selected one has an
    `accent2` border.
  - **Chip:** a rounded label. The selected one has a gold border and text.
  - **Collapsible:** "+ More" / "- More".
  - **Buttons:** reuse `UI.Button`. The red-edged variant is for Destroy greys.
- [ ] **Step 3:** Fill the four tabs exactly as in the spec sketch, each control wired
  to its existing setting and its existing side effect (UI.ApplyTheme, UI.SetLocked,
  UI.SetClickThrough, Sound test, Junk sweep, route change, debug on/off). Read the
  current `src/Settings.lua` for each wiring and keep it.
- [ ] **Step 4:** Persist the last tab in `db.hud.settingsTab`. Repaint on
  `UI.ApplyTheme`, which must call into Settings when it is shown.
- [ ] **Step 5:** Run `luacheck` and `busted` (clean). Add the CHANGELOG line, then
  commit: `feat: settings in four tabs`.
