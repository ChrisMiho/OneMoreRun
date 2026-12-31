# Stand-in game for the marketing images

## Why

The CurseForge listing needs ten slides. The description covers every feature, but four
slides (2 glance panel, 3 loot bar, 9 reset, 10 more) still wait on in-game screenshots
that are hard to stage: a half-drained lead ring, a capped hour, a kickoff ribbon, the
bank open. Nothing ships with unfinished images. Every UI change also makes the shots
stale, and retaking them costs an evening.

The user chose to **run the real addon in a stand-in game**: `src/` loads unchanged into
a fake WoW, a scripted scene puts the UI in the state a shot needs, and the frames are
drawn to PNG. The images then always match the code: change the UI, rerun one command,
and every slide rebuilds.

## Goals

- One command rebuilds all ten slides from scratch, with no game running.
- Every addon picture in the slides comes from `src/` running in the stand-in. Layout,
  sizes, colours, text and numbers are the addon's own.
- Every scene in the shot list (`docs/marketing/README.md`) can be staged, including
  timed states (ring half drained, ribbon showing, hour capped).
- The six real screenshots used today are replaced too, so all slides share one look.
- A busted test builds every scene, so a UI file that errors at load or on show fails
  `busted` (and the Stop hook) instead of failing in game.

## Non-goals

- Not a game emulator: no combat, no world, no other addons, no secure frames.
- Not pixel-identical to the client. Blizzard's own art and font cannot be used (below).
- No change to `src/` to suit the stand-in. If a scene needs something `src/` cannot
  do, the stand-in fakes the game around it, never the addon.
- Not shipped: nothing of it goes in the addon zip or the install.

## Anti-goals

- A picture that shows something the addon cannot show (a figure it never computes, a
  screen it has no code for). That would make the listing false.
- Hand-drawn copies of addon frames in HTML. That is the approach the user rejected.
- Real player names, guild names or the user's own characters in any image.

## Constraints

- Lua 5.1 / LuaJIT, the same as the tests. Runs on the user's Windows machine and in CI
  (Linux) without the game.
- Chrome headless does the final render, as `render.sh` does today.
- **No Blizzard assets in the repo.** The client's font (Friz Quadrata) is not on disk as
  a TTF (the `Fonts` folder holds `.slug` files) and is Blizzard's anyway; textures under
  `Interface\` (about 15 used: `WHITE8X8`, the portrait mask, arrow and option buttons,
  the size grabber, ready check, faction and raid-target icons) and item icons are in
  the game archive. The stand-in uses:
  - `WHITE8X8` and the portrait mask: exact equivalents (a white square, a circle).
  - The other UI textures: small stand-in glyphs drawn by a script, like
    `scripts/make_icons.py` does today.
  - Item icons: a dark tile with the item's quality colour as border. No Blizzard icons.
  - Font: an OFL-licensed font close to Friz Quadrata, committed under the stand-in's
    folder. Its glyph widths drive `GetStringWidth`, so text layout matches the render.
- The addon's own media (`media/*.tga`) are used as is, converted to PNG at build time.
- `docs`, `scripts` and `spec` are already ignored by the packager (`.pkgmeta`); the
  stand-in lives under them.

## Approaches considered

- **A. Hand-drawn HTML copies** of each frame with demo numbers. Fastest; drifts with
  every UI change. Rejected by the user.
- **C. Real numbers, hand-drawn look.** Stats code runs on demo data; HTML templates
  draw the frames. Numbers stay true, the look still drifts.
- **B. Run the real addon in a stand-in game.** Chosen. Largest job (the UI is about 10k
  lines of frame code), but the only one where the images follow the code.

Recon that makes B practical: the UI draws itself almost entirely from plain frames,
colour textures and font strings. The only Blizzard template used is
`CooldownFrameTemplate`. The widget surface is about 90 methods (`SetPoint` 315 uses,
`SetText` 194, `SetScript` 148, ...), plus `GameTooltip`, `MenuUtil` (session picker),
`C_Timer`, animation groups, sliders, edit boxes, scroll frames and lines.

## Design

### Pieces

1. **Fake WoW (`scripts/standin/wow.lua` and friends).** Implements the globals listed
   in `.luacheckrc` `read_globals` and the widget methods `src/` calls:
   - Frame tree: `CreateFrame` (Frame, Button, Slider, EditBox, ScrollFrame, Cooldown,
     CheckButton as used), regions (Texture, MaskTexture, FontString, Line), strata,
     levels, draw layers, shown/hidden, alpha, scale, parent chain.
   - Layout: `SetPoint` / `SetAllPoints` / `SetSize` resolved to absolute rectangles the
     way the client does (anchor points, relative frames, offsets, scale), including
     `GetLeft/GetTop/GetWidth/GetCenter` and `GetStringWidth/GetStringHeight` from the
     font's metrics, word wrap and justification.
   - Scripts and events: `SetScript` / `HookScript`, `OnShow`, `OnUpdate` per tick,
     `OnEnter`/`OnLeave`/`OnClick` triggerable by a scene, `RegisterEvent` and a way for
     a scene to fire events. `ns.On`'s unknown-event path must work.
   - Time: a fake clock behind `GetTime`, `time`, `GetServerTime`, `date` and `C_Timer`.
     A scene sets the clock and advances it; timers and `OnUpdate` fire as it moves.
   - Animation groups: alpha, scale, translation, ordered, looping, smoothing, finishing
     at the right moment for the fake clock.
   - `GameTooltip`: `SetOwner` with anchors, `SetText`, `AddLine`, `AddDoubleLine`
     (with wrap), drawn as a tooltip box in the client's dark style.
   - `MenuUtil` enough for the session picker to open and list its entries.
   - Game state the addon reads (money, bags, instance info, group, units, items, loot,
     quest log, Auctionator prices): a table each scene fills in.
   - Unknown API: a call to something not faked errors with its name, so gaps are found,
     not drawn wrong.
2. **Loader.** Reads `Stackin.toc` and loads every listed file in order with the addon
   name and a shared `ns`, then fires the login events the way the client does, with a
   demo `StackinDB` in place.
3. **Demo save (`scripts/standin/demo.lua`).** Builds a `StackinDB` by calling the real
   model (`Run.*`, the same API the specs use) with a fixed seed: several sessions over a
   couple of weeks, mostly Maraudon clears with a few other dungeons, realistic times and
   gold per hour, boss splits, loot across every source (bosses, mobs, pickpocket,
   boxes, skinning, herbs), auction prices for some items, and a record run. Made-up
   character names. Because it goes through the model, it keeps working when the saved
   shape changes.
4. **Scenes (`scripts/standin/scenes/*.lua`).** One file per picture, named after the
   PNG it makes (`glance.lua` → `glance.png`). Each sets the clock and game state, does
   what a player would (open the window, click the loot bar, hover the pips, open the
   bank, start the lead countdown and advance 60 s), then names the frame or rectangle
   to crop. The list is the shot list in `docs/marketing/README.md` plus the six that
   are real screenshots today (`overview`, `loot`, `runs`, `records`, `career`, `idle`).
5. **Drawer.** Walks the visible frame tree in strata / level / layer order and writes
   one HTML page per scene: absolutely positioned boxes for colour textures (with
   vertex colour, alpha, tex coords, masks and lines), `<img>` for file textures, text
   in the committed font at the resolved size, colour, shadow and justification, and the
   tooltip. Behind the crop, a backdrop for the shots that show "a little of the game
   world" (`lead-ring`, `lead-reset`, `flash`): a dim cave scene in Maraudon's purples
   and greens, drawn by a script and committed, so a clean checkout builds the same
   images. No real screenshot is used as a backdrop.
6. **Build command (`scripts/standin/build.sh` or `.ps1`).** Converts `media/*.tga` and
   the stand-in glyphs to PNG, runs every scene with LuaJIT, screenshots each page with
   Chrome headless into `docs/marketing/src/<name>.png`, then runs the existing
   `render.sh` for the ten slides. `slides.html` keeps the layout and words; it only
   gains no more "Screenshot needed" boxes.
7. **Test (`spec/Standin_spec.lua`).** Loads the addon into the stand-in and runs every
   scene's setup (no Chrome), failing on any Lua error or unknown API.

### What changes elsewhere

- `docs/marketing/README.md`: the "Real screenshots only" rule becomes "Every addon
  picture is drawn by the stand-in from `src/`"; the shot list becomes the scene list
  and how to add one.
- `.luacheckrc`: the stand-in defines the WoW globals, so its files get their own
  `globals` entry.
- `CLAUDE.md`: one line under Commands for the build, one gotcha (images come from the
  stand-in; never draw the UI by hand; the font and Blizzard textures are stand-ins).
- CI: the spec runs with the rest. Rendering PNGs stays local (needs Chrome).

## Decided by the user

- Approach B: the real addon in a stand-in game, `src/` unchanged, images always match
  the code.
- No slide ships unfinished; no posting until all ten are done.

## Calls made here (the user can overrule)

- Theme: Horde at a panel size of about 200%, matching the screenshots used today (the
  theme the user streams with). Its crest is a Blizzard texture, so it gets a stand-in
  glyph. A scene can set another theme.
- Backdrop: a generated, committed cave scene (above), so every slide builds from a clean
  checkout and no screenshot of the user's can leak a name.
- `kit.png`: the stand-in provides a plain dark bank window that the addon's own
  `BankFrame` lookup finds, so the Refill kit button sits where it does in game, and a
  chat area that draws `print` output as shadowed lines with no frame, like the
  default chat. These are the game around the addon, kept plain; the addon's frames are
  never redrawn.

- The real screenshots are replaced too, so every slide shares one font and look.
- The demo save is built through the model API with a fixed seed, not copied from the
  user's save, so it is reproducible and holds no real names.
- A substitute OFL font and stand-in glyphs, because Blizzard's are neither available nor
  allowed in the repo.
- PNG renders stay local; CI only checks that every scene builds.

## Left to the builder

- The exact font (closest OFL match to Friz Quadrata at small sizes), and how its glyph
  widths are read (a committed width table generated once is fine).
- File split inside `scripts/standin/`, and Lua vs shell for the build command, as long
  as it runs from Git Bash on Windows with LuaJIT and Chrome.
- How faithfully each animation is staged, as long as each scene shows its moment.
- Which tooltip border style reads best at slide size.
