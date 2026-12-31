# Stand-in Game Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One command loads the unchanged addon into a fake WoW, stages every marketing
shot, and renders all ten CurseForge slides with no game running.

**Architecture:** Pure Lua 5.1 modules under `scripts/standin/` fake the client: frames
and anchor layout, a controllable clock, events, tooltips and game state. A world loads
`Stackin.toc` into its own global environment, fills a demo `StackinDB` through the real
model API, and scene files drive the UI like a player. A drawer writes each scene as an
HTML page. Chrome headless turns the pages into the PNGs `docs/marketing/src/slides.html`
already expects, and the existing `render.sh` makes the slides.

**Tech Stack:** Lua 5.1 (busted 2.3, luacheck 1.2; LuaJIT or lua5.1 to run), pure-Python
art scripts (no pip packages), Chrome headless, Git Bash.

**Spec:** `docs/superpowers/specs/2026-12-30-stand-in-game-design.md`

## Global Constraints

- `src/` is never changed to suit the stand-in. Fake the game around it, never the addon.
- No Blizzard assets in the repo: no Friz Quadrata, no `Interface\` textures, no item
  icons. Stand-ins only (spec, "Constraints").
- The font is OFL-licensed, committed with its license under `scripts/standin/font/`.
- Pure Lua 5.1: CI runs busted on `lua 5.1`, not LuaJIT. No `ffi`, no `bit`, no `goto`.
- No pip packages: art scripts are pure Python like `scripts/make_icons.py`.
- Nothing ships: everything lives under `scripts/`, `spec/` or `docs/` (packager-ignored).
- No real player, guild or character names in any image. Demo names are made up.
- Deterministic: same checkout gives the same PNGs on any machine (fixed seed, fixed clock,
  timezone-independent `date`).
- Tabs for Lua indentation; every file `local` only, no new globals outside the world env.
- Work on branch `feat/stand-in-game`; commits `feat:` / `test:` / `docs:` / `chore:`,
  author `9488173+ChrisMiho@users.noreply.github.com`, footer
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- `luacheck .` and `busted` pass at the end of every task.

## Decisions this plan adds to the spec

- **Units and resolution.** UIParent is 1366 x 768 units at scale 1, as the client is at
  1080p with UI scale 1. The drawer writes units as CSS px; Chrome screenshots at device
  scale factor 3, so crops are sharp without the spec's "panel size around 200%". Scenes
  keep the addon's default panel scale.
- **Unknown API.** Reading a global nobody faked returns `nil` (the addon feature-detects
  with `if C_Item and ...`, exactly as on a client that lacks it), and the name is
  recorded in `world.missing`. A test compares that list with a committed allowlist.
- **Theme.** Horde, as the spec says; the panel stays at the addon's default scale (above).
- **Errors.** `ns.Protect` swallows errors and prints `Stackin' error: ...`. The world
  captures `print`; any line containing `error:` fails the scene and the tests.

## Review Focus

1. A scene that errors inside `ns.Protect` leaves a blank or half-built frame, and the PNG
   still renders. Expected: the scene fails loudly. Test in Task 5 and Task 7.
2. `date()` follows the machine's timezone, so the same checkout gives different session
   names and "Dec 19 01:47" labels in CI and on the user's PC. Expected: identical text.
   Test in Task 3.
3. WoW escape codes (`|cffRRGGBB`, `|r`, `|T...|t`, `|n`, `||`) drawn as literal text, or
   counted in `GetStringWidth`. Expected: colours and icons render, widths ignore codes.
   Test in Task 1.
4. Chrome wraps or measures text differently from Lua, so labels overflow or clip.
   Expected: wrapping is decided in Lua and emitted as explicit lines, one per `<div>`,
   `white-space:pre`. Test in Task 6.
5. A missing PNG renders as a "Screenshot needed" box and the slide ships unfinished.
   Expected: the build refuses to make slides while any expected PNG is missing. Test in
   Task 10.

---

### Task 1: Font, glyph widths and WoW text

**Files:**
- Create: `scripts/standin/font/<Font>.ttf`, `scripts/standin/font/OFL.txt`
- Create: `scripts/make_standin_font.py` (reads the TTF's `cmap` format 4 and `hmtx`,
  writes the width table; pure Python)
- Create: `scripts/standin/font/widths.lua` (generated, committed)
- Create: `scripts/standin/text.lua`
- Test: `spec/StandinText_spec.lua`

**Interfaces:**
- Produces: `Text = dofile("scripts/standin/text.lua")` with
  - `Text.Parse(s) -> runs` where each run is `{ text = string, color = {r,g,b}|nil, texture = path|nil, size = n|nil }`; handles `|cAARRGGBB`, `|r` (pops to the region's colour), `|Tpath:h:w...|t`, `|n` (newline), `||` (literal bar).
  - `Text.Width(s, size) -> number` in units; escape codes add nothing, `|T` adds its size.
  - `Text.Lines(s, size, width, wrap) -> { string }` splitting on `|n`/`\n` and, if `wrap`, at spaces so no line exceeds `width` (a single long word stays whole). Colour state carries across lines (each line re-opens the active `|c`).
  - `Text.FONT_FILE` (path to the TTF, relative to repo root), `Text.LINE = 1.15` (line height factor).

**Font choice:** an OFL font close to Friz Quadrata at 9–14 px (flared or semi-serif
sans). The builder picks it, notes why in `OFL.txt`'s header line, and the user sees it in
Task 10.

- [ ] **Step 1: Write the failing tests** — `spec/StandinText_spec.lua`:
  - `Text.Width("", 12) == 0`; `Text.Width("W", 12) > Text.Width("i", 12)`; width scales linearly (`Width("abc", 24) == 2 * Width("abc", 12)` within 0.01).
  - `Text.Width("|cffff0000Red|r", 12) == Text.Width("Red", 12)`.
  - `Text.Width("a||b", 12) == Text.Width("a|b", 12)`.
  - `Text.Parse("|cffffd100Stackin'|r hi")` gives two runs: `"Stackin'"` with color `{1, 209/255, 0}`, then `" hi"` with color nil.
  - `Text.Parse("|TInterface\\X:14|t 3")` has a texture run with `texture == "Interface\\X"`, `size == 14`.
  - `#Text.Lines("one two three", 12, Text.Width("one two", 12), true) == 2`; `Text.Lines("a|nb", 12, 999, false)` is `{ "a", "b" }`.
- [ ] **Step 2: Run `busted spec/StandinText_spec.lua`** — expected FAIL (module missing).
- [ ] **Step 3: Add the font, write `make_standin_font.py`, run it to produce `widths.lua`** (a table `{ unitsPerEm = n, ascent = n, descent = n, adv = { [codepoint] = units } }`; codepoints 32–255 plus `·` U+00B7, `…` U+2026, `–` U+2013). Run: `python scripts/make_standin_font.py`.
- [ ] **Step 4: Implement `scripts/standin/text.lua`** to the interface above. Strings are UTF-8; decode codepoints for width lookups (missing glyph = width of `?`).
- [ ] **Step 5: Run `busted spec/StandinText_spec.lua` and `luacheck .`** — expected PASS, 0 warnings.
- [ ] **Step 6: Commit** — `feat: stand-in font and WoW text measuring`

### Task 2: Frames, regions and anchor layout

**Files:**
- Create: `scripts/standin/frames.lua`
- Test: `spec/StandinFrames_spec.lua`

**Interfaces:**
- Consumes: `Text.Width`, `Text.Lines`.
- Produces: `Frames = dofile("scripts/standin/frames.lua")`, `Frames.New(world) -> api` where `api.CreateFrame(kind, name, parent, template) -> frame`, `api.UIParent`, and every object supports:
  - All widget methods `src/` calls (the list from `grep -ohE ':(Set|Get|Create|Enable|Hook|Register)[A-Za-z]+\(' src/*.lua`, plus `Show/Hide/IsShown/IsVisible/GetName/GetObjectType/IsObjectType/ClearAllPoints/GetPoint/GetNumPoints/GetChildren/GetRegions/SetBackdrop` as used). Kinds: Frame, Button, CheckButton, Slider, EditBox, ScrollFrame, Cooldown (`CooldownFrameTemplate` is accepted and makes a Cooldown), and regions Texture, MaskTexture, FontString, Line.
  - `obj:Rect() -> left, bottom, width, height` in UIParent units (nil when it cannot be resolved), cached per layout pass, invalidated by any point/size/scale/parent/text change.
  - Named frames are set as globals in the world env (`_G["StackinHUD"]` works).
  - FontString: `SetText` stores text; `GetStringWidth` = widest of `Text.Lines`; `GetStringHeight` = lines × size × `Text.LINE`; `GetText` returns what was set. Default font `STANDARD_TEXT_FONT`; a FontString with no `SetFont` and a template name like `GameFontHighlightSmall` gets size 10, white.
- Layout rule (the client's): a region's horizontal extent comes from anchored LEFT/RIGHT edges when both exist, else from one anchored edge or centre plus its width; same vertically. Offsets are in the region's own effective scale. Effective scale = product of `SetScale` up the parent chain. Unsized, unanchored FontStrings size to their text.

- [ ] **Step 1: Write the failing tests** — `spec/StandinFrames_spec.lua` builds a `world = { env = {} }` stub and checks:
  - `f:SetSize(100, 50); f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 10, -20)` → `Rect() == 10, 768-20-50, 100, 50`.
  - Child with `SetPoint("TOPLEFT", 5, -5); SetPoint("BOTTOMRIGHT", -5, 5)` on that parent → width 90, height 40.
  - Parent `SetScale(2)`: a child at `("TOPLEFT", 10, -10)` sized 10x10 has Rect width 20 and left = parent left + 20.
  - `CreateFrame("Frame", "StackinTest")` → `world.env.StackinTest` is that frame.
  - A FontString's `GetStringWidth()` after `SetText("|cffff0000Hi|r")` equals `Text.Width("Hi", size)`.
  - `SetPoint` to a frame that is later moved: the dependent Rect follows (cache invalidation).
  - `IsVisible()` false when an ancestor is hidden.
- [ ] **Step 2: Run `busted spec/StandinFrames_spec.lua`** — expected FAIL.
- [ ] **Step 3: Implement `scripts/standin/frames.lua`.** Methods that only affect drawing (`SetTexCoord`, `SetVertexColor`, `SetDrawLayer`, `SetFrameStrata`, `SetFrameLevel`, gradients, masks, line endpoints/thickness, shadows) store their values for the drawer; behaviour-only ones (`SetMovable`, `RegisterForDrag`, `SetClampedToScreen`, `EnableMouseWheel`, ...) store and do nothing.
- [ ] **Step 4: Run tests and `luacheck .`** — expected PASS.
- [ ] **Step 5: Commit** — `feat: stand-in frames and anchor layout`

### Task 3: Clock, timers, scripts, events and animations

**Files:**
- Create: `scripts/standin/runtime.lua`
- Test: `spec/StandinRuntime_spec.lua`

**Interfaces:**
- Consumes: frame objects from Task 2 (scripts stored on them by `SetScript`/`HookScript`).
- Produces: `Runtime = dofile("scripts/standin/runtime.lua")`, `Runtime.New(world) -> rt`:
  - `rt:SetTime(epoch)`; `rt:Now() -> epoch`; `rt:Advance(seconds, step)` (default step 1/30): moves the clock, fires due `C_Timer` callbacks, calls `OnUpdate(frame, dt)` on every visible frame that has one, advances animation groups.
  - Globals it supplies: `GetTime` (seconds since world start), `time()` / `GetServerTime()` (epoch), `date(fmt, t)` = `os.date("!" .. fmt, t)` with a leading `!` in `fmt` tolerated (so output never depends on the machine's timezone), `C_Timer.After`, `C_Timer.NewTimer`, `C_Timer.NewTicker` (with `:Cancel()`).
  - `rt:Fire(event, ...)`: calls `OnEvent(frame, event, ...)` on every frame that registered it, in registration order. `RegisterEvent` of any name succeeds (the stand-in knows every event), `RegisterUnitEvent` filters by unit.
  - `rt:Script(frame, name, ...)`: runs a frame's script and its hooks (`OnShow`/`OnHide` fire on visibility changes; `OnEnter`, `OnLeave`, `OnClick`, `OnMouseDown`, `OnMouseUp` only when a scene calls them).
  - Animation groups: `CreateAnimationGroup` and Alpha / Scale / Translation animations with `SetDuration`, `SetOrder`, `SetStartDelay`, `SetSmoothing`, `SetFromAlpha/SetToAlpha`, `SetScaleFrom/To`, `SetOffset`, `SetLooping`, `SetToFinalAlpha`, `Play/Stop/IsPlaying`, `OnFinished`. While playing, they set a drawing-only alpha/scale/offset on the target the drawer reads; on finish, `SetToFinalAlpha(true)` keeps the end alpha.

- [ ] **Step 1: Write the failing tests:**
  - `rt:SetTime(1798700000)`: `time() == 1798700000`; `date("%H:%M", 1798700000)` equals `os.date("!%H:%M", 1798700000)`; same with `date("!%H:%M", ...)`.
  - `C_Timer.After(2, f)`: `rt:Advance(1.9)` → not called; `rt:Advance(0.2)` → called once.
  - A visible frame with `OnUpdate` gets dt values summing to the advanced time (±1e-9); a hidden one gets none.
  - `RegisterEvent("ANY_EVENT")` then `rt:Fire("ANY_EVENT", 1, 2)` → handler got `(frame, "ANY_EVENT", 1, 2)`.
  - Alpha animation 0→1 over 1 s: after `Advance(0.5)` the target's draw alpha is 0.5 (linear) and `OnFinished` fires after 1 s.
  - Ticker `:Cancel()` stops further calls.
- [ ] **Step 2: Run** `busted spec/StandinRuntime_spec.lua` — expected FAIL.
- [ ] **Step 3: Implement `scripts/standin/runtime.lua`.**
- [ ] **Step 4: Run tests and `luacheck .`** — expected PASS.
- [ ] **Step 5: Commit** — `feat: stand-in clock, events and animations`

### Task 4: Game API, tooltip and menu

**Files:**
- Create: `scripts/standin/api.lua`
- Test: `spec/StandinApi_spec.lua`

**Interfaces:**
- Consumes: `Frames.New`, `Runtime.New`.
- Produces: `Api = dofile("scripts/standin/api.lua")`, `Api.Install(world)` which fills `world.env` with every name in `.luacheckrc` `read_globals` that the addon calls, backed by `world.state`:
  - `world.state = { money, player = { name, realm, faction, dead, leader, inGroup }, instance = { name, type, mapID, difficulty }, bags = { [bag] = { [slot] = { id, count, quality } } }, bank = {...}, bankOpen = bool, items = { [id] = { name, quality, level, class, subclass, stack, equip, price, bind, icon } }, auction = { [id] = copper }, loot = { ... }, quests = { ... } }`. Scenes and the demo fill it; unset parts read as empty.
  - `GetItemInfo` / `C_Item.GetItemInfo` return the client's 14+ values from `state.items`; item links are `|cffRRGGBB|Hitem:ID::::::::|h[Name]|h|r` with the quality colour.
  - `ITEM_QUALITY_COLORS` (0–5, the client's colours), `STANDARD_TEXT_FONT = Text.FONT_FILE`, `Enum` entries the addon reads, the string constants (`LOOT_ITEM_SELF`, `INSTANCE_RESET_SUCCESS`, ... with the client's English text), `issecretvalue` (always false), `hooksecurefunc`, `PlaySound`/`PlaySoundFile` (recorded in `world.sounds`), `UISpecialFrames = {}`, `SlashCmdList = {}`.
  - `Auctionator`: the API table and functions the addon calls (see `src/Tracker.lua` around line 319), answering from `state.auction`.
  - `GameTooltip`: a Frame named `GameTooltip` with `SetOwner(owner, anchor)`, `SetText(t, r, g, b, a, wrap)`, `AddLine(t, r, g, b, wrap)`, `AddDoubleLine(l, r, lr, lg, lb, rr, rg, rb)`, `SetItemByID`, `IsOwned`, `Show/Hide`, `NumLines`. On `Show` it lays out its lines (wrap width 300 units for wrapping lines, padding 10, 2 px gap) and anchors itself to the owner by the anchor name (`ANCHOR_TOP`, `ANCHOR_BOTTOM`, `ANCHOR_RIGHT`, `ANCHOR_LEFT`, `ANCHOR_CURSOR` = owner centre). Its drawn style is the client's dark box: near-black fill at 0.9 alpha, 1 px grey-blue border.
  - `MenuUtil.CreateContextMenu(owner, generator)` (and whatever else `src/` calls on it): runs the generator against a description object that records buttons, radios, titles and dividers, then shows a stand-in menu frame under the owner listing them in the same dark style.
  - `BankFrame`: a plain dark 386 x 420 frame on UIParent at `TOPLEFT 16, -104` (the client's bank spot), shown only while `state.bankOpen`.
  - Chat: `print(...)` appends to `world.prints` and to a `world.chat` frame at `BOTTOMLEFT 32, 120` that shows the last 6 lines as shadowed 13-unit text with no background (`DEFAULT_CHAT_FRAME` points at it if the addon reads it).
  - Unknown names: `world.env`'s metatable returns Lua's standard library names and otherwise `nil`, recording the name in `world.missing[name] = true`.

- [ ] **Step 1: Write the failing tests:**
  - With `state.items[6948] = { name = "Hearthstone", quality = 1, price = 0, ... }`, `GetItemInfo(6948)` first value `"Hearthstone"`, third value `1`, and the link contains `"[Hearthstone]"`.
  - `GameTooltip:SetOwner(f, "ANCHOR_TOP"); GameTooltip:SetText("Title"); GameTooltip:AddLine("x"); GameTooltip:Show()` → `GameTooltip:IsShown()`, its Rect bottom is at or above `f`'s top, and `NumLines() == 2`.
  - `print("a")` → `world.prints[1] == "a"`.
  - Reading `world.env.SomeUnknownApi` gives `nil` and sets `world.missing.SomeUnknownApi`.
  - `MenuUtil.CreateContextMenu(owner, function(_, root) root:CreateButton("One"); root:CreateButton("Two") end)` shows a frame with two FontStrings reading "One" and "Two".
- [ ] **Step 2: Run** `busted spec/StandinApi_spec.lua` — expected FAIL.
- [ ] **Step 3: Implement `scripts/standin/api.lua`.** Grep each `read_globals` name in `src/` for the exact call shapes and return values used, and for MenuUtil's description methods.
- [ ] **Step 4: Run tests and `luacheck .`** — expected PASS.
- [ ] **Step 5: Commit** — `feat: stand-in game API, tooltip and menu`

### Task 5: World, loader and demo save

**Files:**
- Create: `scripts/standin/world.lua`, `scripts/standin/demo.lua`, `scripts/standin/missing.lua` (allowlist)
- Modify: `.luacheckrc` (a `files["scripts/standin/"]` block: these files build the fake env, so they may read and set globals through `world.env` only; keep `globals` empty there, and allow `setfenv`)
- Test: `spec/StandinWorld_spec.lua`

**Interfaces:**
- Consumes: Tasks 1–4.
- Produces:
  - `World = dofile("scripts/standin/world.lua")`; `World.New(opts) -> world` with `opts = { now = epoch, theme = "horde" }`, fields `world.env`, `world.state`, `world.ns`, `world.prints`, `world.missing`, `world.chat`, and methods `world:Load()` (below), `world:Fire(event, ...)`, `world:Advance(s, step)`, `world:Slash(msg)` (calls `SlashCmdList.STACKIN(msg)`), `world:Find(pred, root) -> frame|nil` (depth-first over visible frames and regions), `world:FindText(pattern) -> fontString|nil` (Lua pattern on text with escape codes stripped), `world:Click(obj, button)`, `world:Hover(obj)` (runs `OnEnter`), `world:Leave(obj)`, `world:Errors() -> { string }` (print lines containing `error:`, plus `missing` names not in the allowlist).
  - `world:Load()`: reads `Stackin.toc`, loads each listed file with `loadfile`, `setfenv(chunk, world.env)`, calls `chunk("Stackin", world.ns)`; sets `env.StackinDB = nil`; fires `ADDON_LOADED("Stackin")`; calls `Demo.Fill(world)`; fires `PLAYER_LOGIN`, then `PLAYER_ENTERING_WORLD(false, false)`; then `world:Advance(1)`.
  - `Demo = dofile("scripts/standin/demo.lua")`; `Demo.Fill(world)`: writes demo data into `world.ns.db` (the table `LoadSaved` installed) using only the model API the specs use (`Run.Enter`, `Run.BossStart`, `Run.BossKill`, `Run.Loot`, `Run.Money`, `Run.Gathered`, `Run.Picked`, `Run.Boxed`, `Run.Corpses`, `Run.Leave`, `Run.Reset`, `Run.Finish`, `Run.EndSession`, ...), with a seeded generator (seed 1337, own LCG, not `math.random`). Also fills `world.state.items` and `world.state.auction` for every item it loots, and `world.state.player = { name = "Coinsworth", realm = "Forever", faction = "Horde" }`, money about 1,200g.
  - Demo content: 6 sessions between Dec 16 and Dec 30 2026; 40–50 Maraudon clears on the route `src/Data.lua` defines for Maraudon, clear times 9:30–14:00 with one record near 9:10, a few Blackrock Spire and Dire Maul runs, gold per hour around 18–26g, loot from every source with real Maraudon drop ids from `src/Data.lua` where it lists them, grey trash, one epic drop, two alts named "Tillwell" and "Pennyroyal". The latest session is still open at `opts.now` (Wednesday Dec 30 2026 21:30 UTC, epoch `1798666200`), with the player inside run 3 of it after the first boss.
  - `missing.lua`: returns the set of globals the addon probes for that the stand-in deliberately leaves out (start empty; add a name only with a comment saying the client lacks it too).

- [ ] **Step 1: Write the failing tests:**
  - `World.New{ now = 1798666200 }:Load()` gives `#world:Errors() == 0` (print the list on failure).
  - After load, `world.env.StackinHUD:IsVisible()` and `world:FindText("g")` finds the gold line.
  - `world.ns.db.runs` holds 40 to 70 runs and every run's `dungeon` is a `Data` key.
  - Two worlds built the same way give identical `Stats.Compute(db, now)` gold totals (determinism).
  - `world:Slash("full")` shows `StackinWindow`, still with no errors.
  - A deliberately broken handler (`world.ns.On("STANDIN_TEST", function() error("boom") end); world:Fire("STANDIN_TEST")`) makes `world:Errors()` non-empty (proves the error capture works).
- [ ] **Step 2: Run** `busted spec/StandinWorld_spec.lua` — expected FAIL.
- [ ] **Step 3: Implement `world.lua`, `demo.lua`, `missing.lua`; update `.luacheckrc`.** Fix gaps found by loading in the stand-in (Tasks 2–4 files), never in `src/`.
- [ ] **Step 4: Run** `busted` (whole suite) and `luacheck .` — expected PASS.
- [ ] **Step 5: Commit** — `feat: load the addon into the stand-in with a demo save`

### Task 6: Art and the HTML drawer

**Files:**
- Create: `scripts/make_standin_art.py` (pure Python; may import `write_png` and drawing helpers from `scripts/make_icons.py`)
- Create (generated, committed): `scripts/standin/art/*.png` — stand-in glyphs for each `Interface\...` texture `src/` uses (the list in the spec: arrows up/down, option gear, refresh, public note, next page, size grabber up/down/highlight, ready check, Horde and Alliance crests, raid target 1, a gem for the neutral crest, a question mark), plus `item.png` (dark tile) and `backdrop.png` (1366 x 768 dim cave in Maraudon purples and greens)
- Create: `scripts/standin/draw.lua`
- Test: `spec/StandinDraw_spec.lua`

**Interfaces:**
- Consumes: world (Task 5), `Text.Parse/Lines`.
- Produces:
  - `Draw = dofile("scripts/standin/draw.lua")`; `Draw.Page(world, shot) -> html, width, height`, where `shot = { crop = obj | { left, bottom, width, height }, pad = 8, backdrop = bool }` (the value a scene returns).
  - Texture paths map: `Interface\Buttons\WHITE8X8` → solid colour box; `Interface\CharacterFrame\TempPortraitAlphaMask` → circular clip; `Interface\AddOns\Stackin\media\X` → `build/standin/media/X.png`; any other `Interface\...` → `scripts/standin/art/<basename lowercased>.png`; `Interface\Icons\...` and numeric file ids → `item.png` with a 1-unit border in the item's quality colour when the texture belongs to an item row (else grey).
  - Order: strata (`BACKGROUND` < `LOW` < `MEDIUM` < `HIGH` < `DIALOG` < `FULLSCREEN` < `FULLSCREEN_DIALOG` < `TOOLTIP`), then frame level, then parent before child, then draw layer (`BACKGROUND`, `BORDER`, `ARTWORK`, `OVERLAY`, `HIGHLIGHT` skipped unless hovered) and sublevel, then creation order.
  - Each visible region becomes one absolutely positioned element with top/left converted from UIParent bottom-left units, effective alpha (product up the chain, times animation alpha), vertex colour, tex coords (CSS background-size/position), gradients, masks, rotation for Lines. Text: one `<div>` per line from `Text.Lines`, `white-space:pre`, `font-family` from an `@font-face` on `Text.FONT_FILE`, justification by the region's rect, shadow from `SetShadowColor/Offset` (default 1,-1 black for templates).
  - The page is exactly the crop (plus pad) in size; `backdrop = true` draws `backdrop.png` behind it, positioned as if full screen.
- Also: `build.sh` (Task 10) converts `media/*.tga` to `build/standin/media/*.png`; for tests, `Draw.Page` only needs the paths.

- [ ] **Step 1: Write the failing tests:**
  - A frame with a `WHITE8X8` texture coloured `(1, 0, 0, 0.5)` → html contains one element with `rgba(255,0,0,0.5)` (or equivalent) at the expected left/top.
  - A hidden child produces no element; a tooltip-strata frame appears after (above) a `MEDIUM` one in the html.
  - A FontString `"|cff00ff00Go|r team"` → html contains `Go` in `#00ff00` and no `|c` sequence.
  - A FontString with wrap on and a width that fits two words per line → html holds that many line `<div>`s, matching `#Text.Lines(...)`.
  - `Draw.Page` returns width/height equal to crop size + 2 × pad.
- [ ] **Step 2: Run** `busted spec/StandinDraw_spec.lua` — expected FAIL.
- [ ] **Step 3: Write `make_standin_art.py`, run it** (`python scripts/make_standin_art.py`), check `md5sum media/*.tga` is unchanged (the existing textures stay byte-identical).
- [ ] **Step 4: Implement `scripts/standin/draw.lua`.**
- [ ] **Step 5: Run** `busted` and `luacheck .` — expected PASS.
- [ ] **Step 6: Commit** — `feat: stand-in art and HTML drawer`

### Task 7: Scene runner and the window scenes

**Files:**
- Create: `scripts/standin/run.lua` (CLI: `lua scripts/standin/run.lua <outdir> [scene ...]`; no names = all)
- Create: `scripts/standin/scenes/overview.lua`, `loot.lua`, `runs.lua`, `records.lua`, `career.lua`, `idle.lua`
- Test: `spec/StandinScenes_spec.lua`

**Interfaces:**
- Consumes: `World.New`, `Draw.Page`.
- Produces:
  - A scene file returns `{ name = "overview", now = epoch|nil, setup = function(world) ... return shot end }` (`shot` as in Task 6). The runner makes a fresh world per scene (`World.New{ now = scene.now or 1798666200 }:Load()`), runs `setup`, fails the scene if `world:Errors()` is non-empty, writes `<outdir>/<name>.html` and appends `name width height` to `<outdir>/sizes.txt`. Exit code non-zero if any scene failed.
  - `Scenes.List() -> { name }` from `scripts/standin/scenes/` in a fixed order (an explicit list in `run.lua`, in the README shot-list order).
- Scenes (window ones open with `world:Slash("full")` and `ns.Window.Select(key)`; crop = `StackinWindow`):
  - `overview`, `loot`, `runs`, `records`, `career`: the latest session selected; `records` with Maraudon as focus so Fastest clear shows a time; `career` with the Kills list visible.
  - `idle`: the session ended (`world:Slash("end")` then `Run.EndSession`), the panel's between-sessions view, with the ledger tooltip shown by hovering the panel (`UI.LedgerTooltip`); crop = panel plus tooltip.

- [ ] **Step 1: Write the failing test** — `spec/StandinScenes_spec.lua`: for each name in `Scenes.List()`, building the world and running `setup` gives no errors, returns a shot whose crop resolves to a rect with width and height > 50, and `Draw.Page` returns a non-empty html. (One `it` per scene, so a failure names it.)
- [ ] **Step 2: Run** `busted spec/StandinScenes_spec.lua` — expected FAIL.
- [ ] **Step 3: Implement `run.lua` and the six scenes.**
- [ ] **Step 4: Run** `busted` and `luacheck .` — expected PASS. Then `lua scripts/standin/run.lua build/standin` and open one html in Chrome to eyeball it.
- [ ] **Step 5: Commit** — `feat: stand-in scenes for the window`

### Task 8: Panel scenes

**Files:**
- Create: `scripts/standin/scenes/glance.lua`, `bar-source.lua`, `bar-rarity.lua`, `bar-type.lua`, `bar-sells.lua`, `bar-big.lua`, `ribbon.lua`
- Modify: `scripts/standin/run.lua` (add them to the list)

**Interfaces:**
- Consumes: the scene format from Task 7.
- Scenes (README shot list, slides 2, 3 and 10):
  - `glance`: inside run 3 after a boss, trash can on (`db` setting the Settings > Loot switch writes), graph strip unfolded, loot bar on "by source". Crop = `StackinHUD`.
  - `bar-*`: same state; click the loot bar `n` times with `UI.NextFlavor` through `world:Click` on the bar frame until its flavour is source / rarity / type / sells / big. Crop = the bar and its legend only (the union of their rects).
  - `ribbon`: start a new session the way the gold flag does (two clicks on the flag button) and `world:Advance` to the moment the kickoff ribbon is fully shown. Crop = `StackinHUD`.

- [ ] **Step 1:** Add the seven names to the list — `busted spec/StandinScenes_spec.lua` now FAILS for them.
- [ ] **Step 2: Implement the scenes.**
- [ ] **Step 3: Run** `busted` and `luacheck .` — expected PASS.
- [ ] **Step 4: Commit** — `feat: stand-in scenes for the panel`

### Task 9: Lead, hourly, picker, kit, junk and flash scenes

**Files:**
- Create: `scripts/standin/scenes/lead-ring.lua`, `lead-reset.lua`, `hourly.lua`, `picker.lua`, `kit.lua`, `junk.lua`, `flash.lua`
- Modify: `scripts/standin/run.lua`

**Interfaces:**
- Consumes: the scene format from Task 7; `world.state` from Task 4.
- Scenes (README shot list, slides 9 and 10):
  - `lead-ring`: outside the instance, in a group, not leader; start the lead countdown the way `src/Lead.lua`/`LeadBar` do when the leader goes offline (fire the group/roster events with `state.player.leader = false` and the leader disconnected), advance 60 s so the ring is half drained. Crop = the ring frame + its time label, square, `backdrop = true`.
  - `lead-reset`: same, advance past 120 s and make the player leader so it says RESET. Same crop.
  - `hourly`: 5 instances entered this hour (demo plus `Run.Enter`/`Run.Leave` at the right times), hover the pips. Crop = the tooltip and the pips.
  - `picker`: window open, click the session dropdown. Sessions include two dungeons and one "2 dungeons". Crop = dropdown + open menu.
  - `kit`: `state.bankOpen = true`, fire `BANKFRAME_OPENED`, farm kit configured with three consumables, `world:Slash("kit preview")`. Crop = the Refill kit button with part of the bank window and the chat summary lines.
  - `junk`: greys in `state.bags` that the run looted, trash can on, hover it. Crop = icon + tooltip.
  - `flash`: `UI.EdgeFlash()` and advance to the glow's peak. Crop = whole screen (1366 x 768), `backdrop = true`, panel visible.

- [ ] **Step 1:** Add the seven names — scene tests FAIL for them.
- [ ] **Step 2: Implement the scenes.** Any game behaviour a scene needs is faked in Tasks 2–4 files.
- [ ] **Step 3: Run** `busted` and `luacheck .` — expected PASS.
- [ ] **Step 4: Commit** — `feat: stand-in scenes for reset, picker, kit, junk and flash`

### Task 10: Build command, docs and the user's look

**Files:**
- Create: `scripts/standin/build.sh`
- Modify: `docs/marketing/src/render.sh` (nothing, unless the slide list changes), `docs/marketing/src/slides.html` (header comment: pictures come from the stand-in), `docs/marketing/README.md`, `CLAUDE.md`, `.gitignore` (`build/`)
- Modify (generated): `docs/marketing/src/*.png` (20), `docs/marketing/0*.png` / `10-more.png`

**Interfaces:**
- Consumes: `run.lua` output (`<name>.html`, `sizes.txt`).
- `build.sh` (Git Bash, from repo root: `sh scripts/standin/build.sh`):
  1. `python scripts/make_standin_art.py --tga-only build/standin/media` (converts `media/*.tga` to PNG; add the flag in this task).
  2. `${LUA:-luajit} scripts/standin/run.lua build/standin` — stop on failure.
  3. For each `name w h` in `sizes.txt`: Chrome headless `--force-device-scale-factor=3 --window-size=w,h --screenshot=docs/marketing/src/<name>.png build/standin/<name>.html`.
  4. Check every `src="X.png"` in `slides.html` exists in `docs/marketing/src/`; if any is missing, print the names and exit 1 before rendering.
  5. `cd docs/marketing/src && sh render.sh`.
- Docs:
  - README: replace "Real screenshots only" with "Every addon picture is drawn by the stand-in game from `src/`; run `sh scripts/standin/build.sh`". The shot list becomes the scene list (name, what it stages, file). Keep the slide plan table; mark all Finished.
  - CLAUDE.md: Commands table row `Marketing images | sh scripts/standin/build.sh`; one gotcha: "Marketing images come from the stand-in game (`scripts/standin/`), which loads `src/` unchanged. Never redraw the addon's UI by hand; fix the stand-in instead. Its font and Blizzard textures are stand-ins; no Blizzard asset goes in the repo."

- [ ] **Step 1: Write `build.sh`, test its missing-image check:** temporarily move `docs/marketing/src/glance.png` away, run `sh scripts/standin/build.sh` with step 3 skipped (`SKIP_SHOTS=1`), expect exit 1 naming `glance.png`; put it back.
- [ ] **Step 2: Run the full build** — `sh scripts/standin/build.sh`; expected: 20 PNGs in `docs/marketing/src/`, ten slides rebuilt, exit 0.
- [ ] **Step 3: Look at all ten slides** (Read each PNG). Check: no "Screenshot needed", no clipped text, no literal `|c`, no real names, crowns/glyphs readable, numbers consistent across slides.
- [ ] **Step 4: Update the docs and `.gitignore`.**
- [ ] **Step 5: Run** `luacheck .` and `busted` — expected PASS.
- [ ] **Step 6: Commit** — `feat: build every marketing image from the stand-in game`
- [ ] **Step 7: Show the user the ten slides** (SendUserFile) and the font choice; apply their changes before opening the PR.
