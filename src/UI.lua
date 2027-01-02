local _, ns = ...

-- The glance panel: four lines and a graph, 268 px wide or wider (the grip in its bottom-right
-- corner, db.hud.width), that stay on screen while farming. No text on a line may run into
-- another: a boss name is cut short before the split's times, the rate's change drops
-- "vs all-time" before it meets the rate.
--   1. crest, "RUN n" (the crest is the brand), five instance-cap pips, the run timer (a
--      tick once cleared) and four icon buttons. A pip is filled for each instance entered
--      this hour; the oldest drains from the top as its hour runs out, and hovering the pips
--      lists them. Under the header the 2 px rule is a 12:00 rhythm bar while a run is open:
--      it fills over one slot of the cap (Lockout.RHYTHM) up to a tick at its right end.
--      When capped the pips and the rule turn amber, and with no run under way the timer
--      becomes "next m:ss", the wait for the oldest slot to free; when it frees the panel
--      rebuilds, the pips flash (not with reduce motion);
--   2. the session's gold per hour, large, and its change against the all-time rate;
--   3. this run's gold ("est" when auction prices raised it) and the last split, or "Same
--      run?" while walking back in alive has not yet said whether it is a new run;
--   4. a bar of this run's gold by source, with a legend; hovering it lists each source, and
--      a click moves to the next view (src/Flavor.lua). The heat view is cells on a fixed
--      value scale, coloured by how many pickups landed there, with the average marked; the
--      by-place view is the session's gold, not the run's;
--   5. a 46 px strip of gold per run (View.Graph, drawn by src/Chart.lua's "mini" style):
--      the last 12 runs, or the whole session through the small switch at its top-left,
--      and under it a 12 px tab that folds the strip away. Both choices are saved
--      (db.hud.graphAll, db.hud.graph). The strip shows from two points on; the tab is
--      always the last row, and nothing of either shows before the first run. While a
--      run is open its tip springs up with sparks and a "+gold" tag on each merged
--      gain (UI.Gained, Chart:Gain); the chart keeps that motion across rebuilds.
-- Under the panel hang the boss cards (UI.BossCard), newest on top, and under them the
-- drop box (UI.Drop) for a mob's or other good drop. A card opens when a boss's corpse is
-- in a loot window and fills as its items and coin arrive (src/Card.lua sorts the rows);
-- a line along its bottom drains over db.hud.cardTime, hovering holds it, then it fades
-- and the stack closes up. Both obey the "Drop cards" switch (db.hud.toasts).
-- A session's first run opens with a kickoff (View.Kickoff) until it lands: a "SESSION n ·
-- DUNGEON" ribbon on walking in (once a session: db.session.kicked), last session's rate,
-- muted, in place of the rate and its percentage, and "Run · waiting for first loot" as an
-- in-progress bar across the whole run line until the first loot. While the run is the
-- session's only one the strip shows last session's graph as a ghost under the live tip
-- (src/Chart.lua), which fades once the session has two points; no ghost and no strip
-- on a first session ever.
-- Between sessions (none live: Run.SESSION_GAP since the last activity, or ended with the
-- flag) the panel is the idle ledger (View.Idle): "FARM LOG", the cap as always, and one
-- line of gold today, this week and all time on every character, hovered for each
-- character and clicked for the window. The player farms on several characters to get
-- around the cap, and the last session's figures greeted every login, stale. The next
-- run starts a session and the panel is the session view again.
-- The panel cheers and never scolds (the player asked for "less loud" when behind):
-- a session behind all time shows View.Panel's cheer, its runs and best run, muted,
-- in place of the change; a slower split shows no delta; the strip's below-average
-- marks are the theme's second colour, not red (src/Chart.lua, mini style only).
-- While an open world farm is on and the player is outdoors the panel shows the entry of
-- the zone they are in (src/Farm.lua) as it shows a run with no route: the zone's name for
-- "RUN n", its time and gold, no split, no rhythm bar and no pips (p.hidePips). Before the
-- first pickup there, only the name, the time since they arrived and the session's rate.
-- The flag starts a farm, with one click, when nothing is running and the player is
-- outdoors; else it is the end-session flag, two clicks (Farm.Flag).
-- Ribbons (UI.Ribbon, queued by src/Ribbon.lua) are a band across the rate and run lines
-- for a rare moment, opened and faded from the once-a-second tick; "Ribbons" switch
-- (db.hud.ribbons).
-- Everything shown comes from View.Panel (src/View.lua), which is tested; this file only
-- places text and textures, so it is proven in game only. Colours come from the active
-- theme (src/Theme.lua) and are read-only there. Motion goes through src/Anim.lua, which
-- honours "reduce motion".
--
-- View.Panel runs the stats twice, so the panel is rebuilt when the tracker reports a
-- change (a burst of loot is gathered into one rebuild, COALESCE s after the first;
-- the chips and toasts answer at once), and every 15 s (the panel alone) for the
-- drifting rate; the once-a-second tick only rewrites the timer, the countdown, the rhythm
-- bar and the draining pip (from the saved free time, so no animation). The graph's model is
-- built beside the panel's on those rebuilds, and it draws in only when its newest point,
-- its point count or the switch changed (last.graphKey); every other draw is instant.

local Run, View, Theme, Anim, Stats, Lockout, Card = ns.Run, ns.View, ns.Theme, ns.Anim, ns.Stats, ns.Lockout, ns.Card
local Ribbon, Farm = ns.Ribbon, ns.Farm

local UI = {}
ns.UI = UI

local WIDTH, PAD, HEADER = View.PANEL_WIDTH, 9, 22
local INNER = WIDTH - PAD * 2      -- the bar's width
local ICON, BAR_HEIGHT = 14, 7
local MARK = 2                     -- px wide: the average's line on the heat bar
local BODY_FULL, BODY_RATE = 86, 38 -- body height with a run open, and with only the rate
local BODY_IDLE = 26               -- body height for the idle ledger's one line
local GRAPH, FOLD = 46, 12         -- the graph strip's height and the fold tab's
local PIP, PIP_GAP = 6, 2          -- an instance-cap pip's size and the gap between two
local INNER_RULE = WIDTH - 2       -- the header rule's width (the rhythm bar)
-- WIDTH, INNER and INNER_RULE follow the panel's width (db.hud.width, View.PanelWidth),
-- dragged from the grip in its bottom-right corner: see ApplyWidth.
local GRIP = 12                    -- the width grip's size
local WIDTH_REDRAW = 0.05          -- seconds between redraws while the grip is dragged
local SPLIT_GAP = 18               -- px from the run's gold to the boss's name, room for "est"
local AMBER = { 1, 0.70, 0.28 }    -- capped: the pips, the rule and the countdown
local BUTTON_HEIGHT = 18
local TWEEN, TOAST_TIME = 0.45, 4
local CARD_GAP, CARD_HEAD, CARD_ROW, CARD_LINE = 6, 22, 16, 2 -- boss card: gap, header, row, drain line
local ROW_SLIDE, ROW_STAGGER, ROW_DX = 0.3, 0.38, 10 -- a row slides in from ROW_DX px right
local RIBBON, RIBBON_IN = 30, 0.25                 -- a ribbon: height, and seconds it takes to open
local KICKOFF_HOLD = 3.2                              -- seconds the session's kickoff ribbon holds
local WAIT_BAND, WAIT_PERIOD = 80, 1.8 -- the waiting bar's gliding band: px wide, seconds a pass
local CARD_FADE = 0.4                                 -- seconds a card takes to fade out
local FULL_REFRESH = 15            -- seconds between rebuilds while nothing happens
local COALESCE = 0.25              -- seconds a burst of tracker changes is gathered into one rebuild
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local TRASH = "Interface\\AddOns\\" .. ns.name .. "\\media\\trash" -- made by scripts/make_icons.py
local FLAG = "Interface\\AddOns\\" .. ns.name .. "\\media\\flag"   -- likewise
local ARM_TIME = 3                 -- seconds the new-session flag waits for its second click
local COLOUR = { colour = true }
-- Legend words: the source labels (Stats.LABELS), shortened where they would crowd the panel.
local LEGEND = setmetatable({ herb = "Herbs", coin = "Coin" }, { __index = ns.Stats.LABELS })
-- The same for the bar's other flavors (src/Flavor.lua), whose segments carry their own label.
local LEGEND_SHORT = { ah = "Auction", ore = "Ore", potion = "Potions", rest = "The rest" }
local LEGEND_MAX = 14              -- characters of an item's name in the legend (the big hitters)
-- Used when the client has no ITEM_QUALITY_COLORS.
local QUALITY = {
	[0] = { 0.62, 0.62, 0.62 }, { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 }, { 1, 0.5, 0 },
}

local frame, theme, themeKey, model
local graph                        -- View.Graph's model for the strip, built beside `model`
local w = {}                       -- the panel's regions
local last = {}                    -- what was last drawn: rate, run, runID, split, graphKey, freed
local drainAt                      -- when the draining pip's slot frees (nil with none)
local chipState = {}               -- Anim.Merge's state
local chips, nextChip = {}, 1
local toastToken = 0
local cards = {}                   -- the boss cards up, newest first
local cardPool, rowPool = {}, {}   -- card and row frames not in use
local PaintCard                    -- colours a boss card (defined with the cards)
local ribbons = {}                 -- the ribbon queue (src/Ribbon.lua)
local pending                      -- a coalesced rebuild is waiting
local Redraw                       -- rebuilds and draws the panel now (defined with the frame)
local SegColour                    -- a bar segment's colour from its colourKey (defined with QualityColour)

--------------------------------------------------------------------------
-- Small builders
--------------------------------------------------------------------------

-- A flat text button. `tip` is shown on hover. Used by the settings window too.
function UI.Button(parent, label, width, onClick, tip)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(width, BUTTON_HEIGHT)
	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1, 0.08)
	local hover = button:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 0.82, 0, 0.25)
	local text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	text:SetPoint("CENTER")
	text:SetText(label)
	button.text = text
	button:SetScript("OnClick", function()
		ns.Protect(onClick)
	end)
	if tip and GameTooltip then
		button:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(tip, 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
	end
	return button
end

-- The standard font at `size` with a 1px shadow, never an outline.
local function Text(parent, size, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFont(FONT, size)
	fs:SetShadowOffset(1, -1)
	fs:SetShadowColor(0, 0, 0, 0.9)
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function Solid(parent, layer)
	local tex = parent:CreateTexture(nil, layer or "ARTWORK")
	tex:SetTexture(WHITE)
	return tex
end

local function Ink(fs, c, alpha)
	fs:SetTextColor(c[1], c[2], c[3], alpha or 1)
end

local function Fill(tex, c, alpha)
	tex:SetColorTexture(c[1], c[2], c[3], alpha or 1)
end

-- A colour code for text built from a theme colour.
local function Code(c)
	return string.format("|cff%02x%02x%02x", c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5)
end

-- Four 1px lines round `parent`; returns them for colouring.
local function Border(parent)
	local edges = {}
	for i, points in ipairs({
		{ "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
		{ "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" },
	}) do
		local tex = Solid(parent, "BORDER")
		tex:SetPoint(points[1])
		tex:SetPoint(points[2])
		if i <= 2 then
			tex:SetHeight(1)
		else
			tex:SetWidth(1)
		end
		edges[i] = tex
	end
	return edges
end

local function FillAll(textures, c, alpha)
	for _, tex in ipairs(textures) do
		Fill(tex, c, alpha)
	end
end

-- Gives a texture a round mask. Quietly does nothing on a client without masks.
local function Round(owner, tex)
	pcall(function()
		local mask = owner:CreateMaskTexture()
		mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(tex)
		tex:AddMaskTexture(mask)
	end)
end

local function Money(copper)
	return ns.Gold(copper, COLOUR)
end

-- A small icon button in the header: dim until hovered, with a tooltip.
local function IconButton(texture, tip, onClick)
	local button = CreateFrame("Button", nil, frame)
	button:SetSize(ICON, ICON)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexture(texture)
	icon:SetAlpha(0.7)
	button.icon = icon
	button:SetScript("OnClick", function()
		ns.Protect(onClick)
	end)
	button:SetScript("OnEnter", function(self)
		icon:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(tip, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		icon:SetAlpha(0.7)
		GameTooltip:Hide()
	end)
	return button
end

-- A soft white band, transparent at both edges, on `parent` (a clipping frame).
-- Returns the frame that carries it; animate that.
local function Shine(parent, width, height, alpha)
	local band = CreateFrame("Frame", nil, parent)
	band:SetSize(width, height)
	local left, right = band:CreateTexture(nil, "OVERLAY"), band:CreateTexture(nil, "OVERLAY")
	left:SetPoint("TOPLEFT")
	left:SetPoint("BOTTOMRIGHT", band, "BOTTOM")
	right:SetPoint("TOPRIGHT")
	right:SetPoint("BOTTOMLEFT", band, "BOTTOM")
	Anim.Gradient(left, "HORIZONTAL", { 1, 1, 1, 0 }, { 1, 1, 1, alpha })
	Anim.Gradient(right, "HORIZONTAL", { 1, 1, 1, alpha }, { 1, 1, 1, 0 })
	band:Hide()
	return band
end

-- A sweep of `band` from just left of its parent to just past its right edge.
-- The group keeps its move (ag.move) so a wider panel can lengthen it.
local function Sweep(band, distance, seconds)
	local ok, ag = pcall(function()
		local g = band:CreateAnimationGroup()
		local move = g:CreateAnimation("Translation")
		g.move = move
		move:SetOffset(distance, 0)
		move:SetDuration(seconds)
		move:SetSmoothing("OUT")
		g:SetScript("OnFinished", function()
			band:Hide()
		end)
		return g
	end)
	return ok and ag or nil
end

local function Play(band, ag)
	if not ag or Anim.Reduced() then
		return
	end
	if ag:IsPlaying() then
		ag:Stop()
	end
	band:Show()
	ag:Play()
end

--------------------------------------------------------------------------
-- Position, lock and click-through
--------------------------------------------------------------------------

local function Place()
	frame:ClearAllPoints()
	frame:SetPoint("TOPRIGHT", UIParent, "CENTER", ns.db.hud.rx, ns.db.hud.ry)
end

-- Where the panel's top-right corner sits from the screen's centre, in the
-- panel's own units (an offset is scaled by the frame it moves). Both go through
-- screen pixels, so a panel that is not at scale 1 saves the right numbers.
local function SaveCorner(rightPx, topPx)
	local es = frame:GetEffectiveScale()
	local px, py = UIParent:GetCenter()
	if rightPx and topPx and px and es and es > 0 then
		local ues = UIParent:GetEffectiveScale()
		ns.db.hud.rx = math.floor((rightPx - px * ues) / es + 0.5)
		ns.db.hud.ry = math.floor((topPx - py * ues) / es + 0.5)
	end
end

local function DragStart()
	if not ns.db.hud.locked then
		frame:StartMoving()
	end
end

local function DragStop()
	frame:StopMovingOrSizing()
	local right, top = frame:GetRight(), frame:GetTop()
	local es = frame:GetEffectiveScale()
	if right and top and es then
		SaveCorner(right * es, top * es)
	end
	Place() -- dragging re-anchors the frame; pin it by its corner again
end

-- Click-through turns off the mouse everywhere but the settings cog, so the panel
-- can be turned back. The reset button goes too: a stray click there cannot be undone.
local function ApplyMouse()
	local on = not ns.db.hud.clickThrough
	frame:EnableMouse(on)
	w.bar:EnableMouse(on)
	w.reset:EnableMouse(on)
	w.newSession:EnableMouse(on)
	w.trash:EnableMouse(on)
	w.window:EnableMouse(on)
	w.pips:EnableMouse(on)
	w.fold:EnableMouse(on)
	w.graphSwitch:EnableMouse(on)
	w.deltaTip:EnableMouse(on)
	w.ledgerHit:EnableMouse(on)
	w.same:EnableMouse(on)
	w.chart:SetMouse(on)
end

-- The trash can shows only when turned on; the timer sits left of whichever of it
-- and the new-session flag is the last icon.
local function PlaceTrash()
	local on = ns.db.hud.trash and true or false
	w.trash:SetShown(on)
	if w.timer then
		w.timer:ClearAllPoints()
		w.timer:SetPoint("RIGHT", on and w.trash or w.newSession, "LEFT", -8, 0)
	end
end

function UI.SetTrash(on)
	ns.db.hud.trash = on and true or false
	if frame then
		PlaceTrash()
	end
end

-- Resizes the panel (80 to 200 %) and keeps its top-left corner where it was on
-- screen, so it grows to the right and down. The new corner is saved like a drag.
function UI.SetScale(scale)
	scale = View.Scale(scale)
	ns.db.hud.scale = scale
	if not frame then
		return
	end
	local left, top = frame:GetLeft(), frame:GetTop()
	local es = frame:GetEffectiveScale()
	frame:SetScale(scale)
	if left and top and es then
		local newEs = frame:GetEffectiveScale()
		SaveCorner(left * es + frame:GetWidth() * newEs, top * es)
	end
	Place()
end

-- Sets the panel's width (View.PanelWidth) and everything built to it. The bar's
-- segments, the legend, the chart and the header rule read it when next drawn.
local function ApplyWidth(width)
	WIDTH = View.PanelWidth(width)
	INNER = WIDTH - PAD * 2
	INNER_RULE = WIDTH - 2
	frame:SetWidth(WIDTH)
	w.bar:SetWidth(INNER)
	if w.shineAnim and w.shineAnim.move then
		w.shineAnim.move:SetOffset(INNER + 50, 0)
	end
	w.graph:SetWidth(WIDTH)
	w.toast:SetWidth(WIDTH)
	for _, card in ipairs(cards) do
		card:SetWidth(WIDTH)
		for _, row in pairs(card.rows) do
			row:SetWidth(INNER)
		end
	end
	w.ruleWidth = nil
end

-- The grip in the bottom-right corner widens the panel: its left edge stays where it
-- is while the right follows the pointer, the panel redraws as it goes (no more than
-- every WIDTH_REDRAW s), and on release the width and the new corner are saved.
local drag -- while dragging: { x, width, at, drawn }
local function GripUpdate()
	local x = GetCursorPosition() / frame:GetEffectiveScale()
	local width = View.PanelWidth(drag.width + x - drag.x)
	if width ~= WIDTH then
		ApplyWidth(width)
	end
	local now = GetTime()
	if drag.drawn ~= WIDTH and now - drag.at >= WIDTH_REDRAW then
		drag.at, drag.drawn = now, WIDTH
		Redraw()
	end
end

local function GripStop()
	if not drag then
		return
	end
	drag = nil
	w.grip:SetScript("OnUpdate", nil)
	ns.db.hud.width = WIDTH
	local right, top = frame:GetRight(), frame:GetTop()
	local es = frame:GetEffectiveScale()
	if right and top and es then
		SaveCorner(right * es, top * es)
	end
	Place()
	Redraw()
end

local function GripStart(_, button)
	if button ~= "LeftButton" or ns.db.hud.locked or drag then
		return
	end
	local left, top = frame:GetLeft(), frame:GetTop()
	if not left or not top then
		return
	end
	-- Pinned by its top-left while dragging, so a wider panel grows to the right.
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	drag = { x = GetCursorPosition() / frame:GetEffectiveScale(), width = WIDTH, at = 0 }
	w.grip:SetScript("OnUpdate", function()
		ns.Protect(GripUpdate)
	end)
end

local function BuildGrip()
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(GRIP, GRIP)
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
	grip:SetFrameLevel(frame:GetFrameLevel() + 10) -- above the fold tab
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetAlpha(0.6)
	grip:SetScript("OnMouseDown", GripStart)
	grip:SetScript("OnMouseUp", GripStop)
	grip:SetScript("OnHide", GripStop)
	grip:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Drag to widen", 1, 1, 1)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", function(self)
		self:SetAlpha(0.6)
		GameTooltip:Hide()
	end)
	w.grip = grip
end

-- The grip shows only while the panel can be moved: not locked, not click-through.
local function ShowGrip()
	if w.grip then
		w.grip:SetShown(not ns.db.hud.locked and not ns.db.hud.clickThrough)
	end
end

function UI.SetLocked(locked)
	ns.db.hud.locked = locked and true or false
	if frame and locked then
		frame:StopMovingOrSizing()
	end
	if frame then
		GripStop()
		ShowGrip()
	end
end

function UI.SetClickThrough(on)
	ns.db.hud.clickThrough = on and true or false
	if frame then
		ApplyMouse()
		GripStop()
		ShowGrip()
	end
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

-- The instance cap's tooltip, rebuilt from View.Lockout so its countdowns are live.
-- Under the title, a summary in green (free now) or amber (full); each row's wait
-- in white with its clock in grey, the next slot to free in gold.
local function PipsTooltip(owner)
	local shown = model and model.lockout
	local lockout = shown and View.Lockout(ns.db, ns.Now(), shown.char)
	if not lockout then
		return
	end
	local tip, m = lockout.tip, theme.muted
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
	GameTooltip:SetText(tip.title, theme.text[1], theme.text[2], theme.text[3])
	local s = tip.tone == "full" and AMBER or theme.pos
	GameTooltip:AddLine(tip.summary, s[1], s[2], s[3])
	local grey = Code(m)
	for _, line in ipairs(tip.lines) do
		local c = line.next and theme.accent2 or theme.text
		GameTooltip:AddDoubleLine(line.left, line.wait .. "  " .. grey .. line.clock .. "|r",
			c[1], c[2], c[3], c[1], c[2], c[3])
	end
	if tip.foot then
		GameTooltip:AddLine(tip.foot, m[1], m[2], m[3])
	end
	GameTooltip:Show()
end

-- While the pips are hovered, the tooltip is redrawn each second.
local function PipsTick(self, elapsed)
	self.tipWait = (self.tipWait or 1) - elapsed
	if self.tipWait > 0 then
		return
	end
	self.tipWait = 1
	if GameTooltip:IsOwned(self) then
		ns.Protect(PipsTooltip, self)
	else
		self:SetScript("OnUpdate", nil)
	end
end

-- One round mask over `owner` for each of the textures. Quietly does nothing on a
-- client without masks.
local function RoundAll(owner, ...)
	local textures = { ... }
	pcall(function()
		local mask = owner:CreateMaskTexture()
		mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(owner)
		for _, tex in ipairs(textures) do
			tex:AddMaskTexture(mask)
		end
	end)
end

-- The five instance-cap pips. Each is a faint disc (`ring`) and a `fill` that
-- rises from the bottom over it. A flash texture behind them marks a slot
-- coming free.
local function BuildPips()
	local pips = CreateFrame("Frame", nil, frame)
	pips:SetSize(PIP * Lockout.LIMIT + PIP_GAP * (Lockout.LIMIT - 1), PIP)
	pips:EnableMouse(true)
	pips:RegisterForDrag("LeftButton")
	pips:SetScript("OnDragStart", DragStart)
	pips:SetScript("OnDragStop", DragStop)
	pips:SetScript("OnEnter", function(self)
		ns.Protect(PipsTooltip, self)
		self.tipWait = 1
		self:SetScript("OnUpdate", PipsTick)
	end)
	pips:SetScript("OnLeave", function(self)
		self:SetScript("OnUpdate", nil)
		GameTooltip:Hide()
	end)
	w.pips = pips
	w.pipFlash = Solid(pips, "BACKGROUND")
	w.pipFlash:SetPoint("TOPLEFT", pips, "TOPLEFT", -3, 3)
	w.pipFlash:SetPoint("BOTTOMRIGHT", pips, "BOTTOMRIGHT", 3, -3)
	w.pipFlash:SetAlpha(0)
	w.pip = {}
	for i = 1, Lockout.LIMIT do
		local pip = CreateFrame("Frame", nil, pips)
		pip:SetSize(PIP, PIP)
		pip:SetPoint("LEFT", pips, "LEFT", (i - 1) * (PIP + PIP_GAP), 0)
		pip.ring = pip:CreateTexture(nil, "ARTWORK", nil, 0)
		pip.ring:SetAllPoints()
		pip.fill = pip:CreateTexture(nil, "ARTWORK", nil, 2)
		pip.fill:SetPoint("BOTTOMLEFT")
		pip.fill:SetPoint("BOTTOMRIGHT")
		pip.fill:Hide()
		RoundAll(pip, pip.ring, pip.fill)
		w.pip[i] = pip
	end
end

local function BuildHeader()
	w.header = Solid(frame, "BORDER")
	w.header:SetPoint("TOPLEFT", 1, -1)
	w.header:SetPoint("TOPRIGHT", -1, -1)
	w.header:SetHeight(HEADER)
	w.rule = Solid(frame, "BORDER")
	w.rule:SetPoint("TOPLEFT", w.header, "BOTTOMLEFT")
	w.rule:SetPoint("TOPRIGHT", w.header, "BOTTOMRIGHT")
	w.rule:SetHeight(2)
	-- The rhythm bar on the rule: a fill from the left and a tick at 12:00 (the right end).
	w.ruleFill = Solid(frame, "ARTWORK")
	w.ruleFill:SetPoint("TOPLEFT", w.rule, "TOPLEFT")
	w.ruleFill:SetHeight(2)
	w.ruleFill:Hide()
	w.ruleTick = Solid(frame, "ARTWORK")
	w.ruleTick:SetSize(1, 6)
	w.ruleTick:SetPoint("TOPRIGHT", w.rule, "TOPRIGHT", 0, 2)
	w.ruleTick:Hide()

	-- The crest: a square texture for the faction emblems, a round-masked one for
	-- the neutral gem.
	local box = CreateFrame("Frame", nil, frame)
	box:SetSize(16, 16)
	box:SetPoint("LEFT", w.header, "LEFT", 6, 0)
	w.box = box
	w.crest = box:CreateTexture(nil, "ARTWORK")
	w.crest:SetAllPoints()
	w.crestRound = box:CreateTexture(nil, "ARTWORK")
	w.crestRound:SetAllPoints()
	Round(box, w.crestRound)

	w.settings = IconButton("Interface\\Buttons\\UI-OptionsButton", "Settings", function()
		ns.Settings.Toggle()
	end)
	w.settings:SetPoint("RIGHT", w.header, "RIGHT", -6, 0)
	w.window = IconButton("Interface\\Buttons\\UI-GuildButton-PublicNote-Up",
		"Open the window: sources, loot, runs, records and career", function()
			ns.Window.Toggle()
		end)
	w.window:SetPoint("RIGHT", w.settings, "LEFT", -4, 0)
	w.reset = IconButton("Interface\\Buttons\\UI-RefreshButton",
		"Reset instance: the same as the portrait menu. You must be outside, and leader if grouped.", function()
			ns.Tracker.ResetInstance()
		end)
	w.reset:SetPoint("RIGHT", w.window, "LEFT", -4, 0)
	-- The flag. With nothing running and outdoors, one click starts an open world farm.
	-- Else it is the window's "End session": the first click arms it (lit, and the
	-- tooltip says so), a second within ARM_TIME seconds ends the session, so a stray
	-- click mid-farm does nothing.
	local armedUntil = 0
	local function FlagDoes()
		return Farm.Flag(ns.db, ns.Now(), ns.Tracker.Outdoors())
	end
	local function FlagTip(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		local does = FlagDoes()
		if GetTime() < armedUntil then
			GameTooltip:SetText("Click again to end the session", AMBER[1], AMBER[2], AMBER[3])
		elseif does == "start" then
			GameTooltip:SetText("Start open world farming", 1, 1, 1)
			GameTooltip:AddLine("Counts what you pick up out here, by zone.", nil, nil, nil, true)
		elseif does == "none" then
			GameTooltip:SetText("End session", 1, 1, 1)
			GameTooltip:AddLine("No session running.", theme.muted[1], theme.muted[2], theme.muted[3])
		else
			GameTooltip:SetText("End session", 1, 1, 1)
			GameTooltip:AddLine("Wraps up this session and prints its summary. Nothing is deleted.",
				nil, nil, nil, true)
			GameTooltip:AddLine("Click twice to confirm.", 1, 0.82, 0)
		end
		GameTooltip:Show()
	end
	local function FollowTip() -- after a click: what the next one does
		if GameTooltip:IsOwned(w.newSession) then
			FlagTip(w.newSession)
		end
	end
	local function Arm(on)
		local flag = w.newSession
		armedUntil = on and GetTime() + ARM_TIME or 0
		if on then
			flag.icon:SetVertexColor(AMBER[1], AMBER[2], AMBER[3])
		else
			flag.icon:SetVertexColor(1, 1, 1)
		end
		FollowTip()
	end
	w.newSession = IconButton(FLAG, "", function()
		if GetTime() < armedUntil then
			Arm(false)
			ns.Window.NewSession()
			FollowTip()
			return
		end
		if FlagDoes() == "start" then
			ns.Tracker.StartFarm()
			FollowTip()
			return
		end
		Arm(true)
		local this = armedUntil
		ns.After(ARM_TIME, function()
			if armedUntil == this then
				Arm(false)
			end
		end)
	end)
	w.newSession:SetPoint("RIGHT", w.reset, "LEFT", -4, 0)
	w.newSession:HookScript("OnEnter", FlagTip)
	-- The trash can, shown only when turned on in settings (db.hud.trash): one click
	-- destroys one grey, under the same rules as the settings' button (src/Junk.lua).
	w.trash = IconButton(TRASH, "", function()
		ns.Junk.DestroyNext()
	end)
	w.trash:SetPoint("RIGHT", w.newSession, "LEFT", -4, 0)
	w.trash:HookScript("OnEnter", function(self)
		local split = ns.Junk.Check()
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Destroy one grey", 1, 1, 1)
		GameTooltip:AddLine("One per click, from the greys you looted in a dungeon worth under the limit."
			.. " It cannot be undone.", nil, nil, nil, true)
		GameTooltip:AddLine(split.can .. " can go, " .. #split.kept .. " kept by the limit.", 1, 0.82, 0)
		GameTooltip:Show()
	end)

	w.timer = Text(frame, 13, "RIGHT")
	PlaceTrash()
	w.tick = frame:CreateTexture(nil, "OVERLAY")
	w.tick:SetSize(12, 12)
	w.tick:SetPoint("RIGHT", w.timer, "LEFT", -2, 0)
	w.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	w.tick:Hide()

	BuildPips()

	w.title = Text(frame, 11)
	w.title:SetPoint("LEFT", box, "RIGHT", 6, 0)
	w.title:SetPoint("RIGHT", w.timer, "LEFT", -4, 0)
end

-- The pips sit left of the tick when it shows, else left of the timer, and the
-- title runs up to the pips (or to what they would sit by when they are hidden).
local function SetTick(shown)
	w.tick:SetShown(shown)
	local right = shown and w.tick or w.timer
	w.pips:ClearAllPoints()
	w.pips:SetPoint("RIGHT", right, "LEFT", -6, 0)
	w.title:ClearAllPoints()
	w.title:SetPoint("LEFT", w.box, "RIGHT", 6, 0)
	w.title:SetPoint("RIGHT", w.pips:IsShown() and w.pips or right, "LEFT", -4, 0)
end

local function BuildRate(body)
	w.rate = Text(body, 22)
	w.rate:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -7)
	w.per = Text(body, 11)
	w.per:SetPoint("BOTTOMLEFT", w.rate, "BOTTOMRIGHT", 4, 2)
	w.per:SetText("/ hr")
	w.delta = Text(body, 11, "RIGHT")
	w.delta:SetPoint("TOPRIGHT", body, "TOPRIGHT", -PAD, -14)
	w.arrow = body:CreateTexture(nil, "OVERLAY")
	w.arrow:SetSize(12, 12)
	w.arrow:SetPoint("RIGHT", w.delta, "LEFT", -1, 0)
	-- A hover area over the rate's change (a text cannot take the mouse): it says what
	-- the change is measured against. Off with click-through (ApplyMouse).
	w.deltaTip = CreateFrame("Frame", nil, body)
	w.deltaTip:SetPoint("TOPLEFT", w.arrow, "TOPLEFT", 0, 2)
	w.deltaTip:SetPoint("BOTTOMRIGHT", w.delta, "BOTTOMRIGHT", 0, -2)
	w.deltaTip:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("This session's gold per hour compared with your all-time gold per hour.", 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	w.deltaTip:HookScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	-- The kickoff's "last session ..." in the rate's place.
	w.kick = Text(body, 12)
	w.kick:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -13)
	w.kick:Hide()
	-- The idle ledger (View.Idle), between sessions: one line, a hover listing each
	-- character, a click opening the window, and a drag moving the panel.
	w.ledger = Text(body, 11)
	w.ledger:SetPoint("LEFT", body, "TOPLEFT", PAD, -BODY_IDLE / 2)
	w.ledger:SetPoint("RIGHT", body, "TOPRIGHT", -PAD, -BODY_IDLE / 2)
	w.ledger:Hide()
	local hit = CreateFrame("Button", nil, body)
	hit:SetPoint("TOPLEFT", body, "TOPLEFT")
	hit:SetPoint("TOPRIGHT", body, "TOPRIGHT")
	hit:SetHeight(BODY_IDLE)
	hit:RegisterForDrag("LeftButton")
	hit:SetScript("OnDragStart", DragStart)
	hit:SetScript("OnDragStop", DragStop)
	hit:SetScript("OnClick", function()
		ns.Window.Toggle()
	end)
	hit:SetScript("OnEnter", function(self)
		UI.LedgerTooltip(self)
	end)
	hit:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	hit:Hide()
	w.ledgerHit = hit
end

-- "Run · waiting for first loot" as an in-progress bar over the whole run line (the
-- "Run" label included: a shine clipped to the words after it never lit "Run"): a
-- faint track in the theme's colour, a line along its bottom, and a brighter band
-- gliding across on a loop under the words. Its width follows the split, so the band
-- is placed each frame by OnUpdate, which runs only while the bar shows. With reduce
-- motion, the track alone.
local function BuildWaiting(run)
	local box = CreateFrame("Frame", nil, run)
	box:SetHeight(16)
	pcall(box.SetClipsChildren, box, true)
	box.track = Solid(box, "BACKGROUND")
	box.track:SetAllPoints()
	box.rule = Solid(box, "BORDER")
	box.rule:SetPoint("BOTTOMLEFT")
	box.rule:SetPoint("BOTTOMRIGHT")
	box.rule:SetHeight(1)
	box.left, box.right = box:CreateTexture(nil, "ARTWORK"), box:CreateTexture(nil, "ARTWORK")
	for _, tex in ipairs({ box.left, box.right }) do
		tex:SetSize(WAIT_BAND / 2, 16)
	end
	box.text = Text(box, 11)
	box.text:SetPoint("LEFT", box, "LEFT", 4, 0)
	box.t = 0
	box:Hide()
	w.waiting = box
end

-- Puts the waiting bar's band with its left edge `x` px into the bar.
local function PlaceBand(box, x)
	box.left:SetPoint("TOPLEFT", box, "TOPLEFT", x, 0)
	box.right:SetPoint("TOPLEFT", box, "TOPLEFT", x + WAIT_BAND / 2, 0)
end

local function GlideBand(box, elapsed)
	box.t = (box.t + elapsed) % WAIT_PERIOD
	local p = box.t / WAIT_PERIOD
	p = 0.5 - 0.5 * math.cos(math.pi * p) -- eased in and out
	PlaceBand(box, p * (box:GetWidth() + WAIT_BAND) - WAIT_BAND)
end

-- The waiting bar's colours, from the theme.
local function PaintWaiting()
	local box, c = w.waiting, theme.accent
	Fill(box.track, c, 0.08)
	Fill(box.rule, c, 0.4)
	Anim.Gradient(box.left, "HORIZONTAL", { c[1], c[2], c[3], 0 }, { c[1], c[2], c[3], 0.32 })
	Anim.Gradient(box.right, "HORIZONTAL", { c[1], c[2], c[3], 0.32 }, { c[1], c[2], c[3], 0 })
	box.text:SetText(Code(theme.muted) .. "Run|r" .. Code(theme.muted) .. " \194\183 |r"
		.. Code(theme.text) .. "waiting for first loot|r")
end

-- Shows or hides the waiting bar, in place of the "Run" label and the run's gold,
-- from the line's left to the split (or the line's end with no split). Call after
-- the split is drawn.
local function ShowWaiting(on)
	local box = w.waiting
	box:SetShown(on)
	w.runLabel:SetShown(not on)
	if not on then
		box:SetScript("OnUpdate", nil)
		return
	end
	box:ClearAllPoints()
	box:SetPoint("LEFT", w.run, "LEFT", PAD - 4, 0)
	local split = w.split:GetText()
	if w.same:IsShown() then
		-- Back in after ending the session: the bar stops short of "Same run?".
		box:SetPoint("RIGHT", w.same, "LEFT", -8, 0)
	elseif split and split ~= "" then
		-- Up to the boss's name, which sits left of the times (the gold is hidden).
		local name = w.splitName:GetText()
		local named = name and name ~= "" and (w.splitName:GetStringWidth() + 4) or 0
		box:SetPoint("RIGHT", w.split, "LEFT", -(8 + named), 0)
	else
		box:SetPoint("RIGHT", w.run, "RIGHT", -(PAD - 4), 0)
	end
	local moving = not Anim.Reduced()
	box.left:SetShown(moving)
	box.right:SetShown(moving)
	if moving and not box:GetScript("OnUpdate") then
		box.t = 0
		PlaceBand(box, -WAIT_BAND)
		box:SetScript("OnUpdate", GlideBand)
	elseif not moving then
		box:SetScript("OnUpdate", nil)
	end
end

local function BuildRun(body)
	-- Line 3: this run's gold and the split.
	local run = CreateFrame("Frame", nil, body)
	run:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -38)
	run:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -38)
	run:SetHeight(16)
	w.run = run
	w.runLabel = Text(run, 11)
	w.runLabel:SetPoint("LEFT", run, "LEFT", PAD, 0)
	w.runLabel:SetText("Run")
	w.runGold = Text(run, 13)
	w.runGold:SetPoint("LEFT", w.runLabel, "RIGHT", 4, 0)
	w.est = Text(run, 8)
	w.est:SetPoint("TOPLEFT", w.runGold, "TOPRIGHT", 2, 1)
	w.est:SetText("est")
	-- The split is two texts: its times, which always show, pinned to the right, and
	-- the boss's name, which runs from the gold (and its "est") to the times and is
	-- cut short with "..." when they would meet. A long name ("Rivendare (UD)") beside
	-- a two-part gold once drew the two over each other.
	w.split = Text(run, 11, "RIGHT")
	w.split:SetPoint("RIGHT", run, "RIGHT", -PAD, 0)
	w.splitName = Text(run, 11, "RIGHT")
	w.splitName:SetPoint("LEFT", w.runGold, "RIGHT", SPLIT_GAP, 0)
	w.splitName:SetPoint("RIGHT", w.split, "LEFT", -4, 0)
	-- "Same run?" in the split's place while the run is a maybe (walked back in
	-- alive, src/Run.lua): a click joins it to the run before (Tracker.SameRun).
	local same = CreateFrame("Button", nil, run)
	same:SetPoint("RIGHT", run, "RIGHT", -PAD, 0)
	same:SetHeight(16)
	same.text = Text(same, 11, "RIGHT")
	same.text:SetPoint("RIGHT")
	same.text:SetText("Same run?")
	same:SetWidth(math.ceil(same.text:GetStringWidth()) + 2)
	same:SetScript("OnClick", function()
		ns.Tracker.SameRun()
	end)
	same:SetScript("OnEnter", function(self)
		Ink(self.text, theme.text)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Same instance?", 1, 1, 1)
		GameTooltip:AddLine("Click if this is the same instance as run #" .. tostring(self.to)
			.. ": it carries on as one run. Your first loot here decides it by itself.", nil, nil, nil, true)
		GameTooltip:Show()
	end)
	same:SetScript("OnLeave", function(self)
		Ink(self.text, theme.accent)
		GameTooltip:Hide()
	end)
	same:Hide()
	w.same = same
	w.splitFlash = Solid(run, "ARTWORK")
	w.splitFlash:SetPoint("TOPLEFT", w.split, "TOPLEFT", -4, 2)
	w.splitFlash:SetPoint("BOTTOMRIGHT", w.split, "BOTTOMRIGHT", 4, -2)
	w.splitFlash:SetAlpha(0)
	BuildWaiting(run)

	-- Line 4: the loot bar, its shine and the legend. A click moves to the next
	-- flavor (src/Flavor.lua); a Button, so a drag of the panel is not a click.
	local bar = CreateFrame("Button", nil, body)
	bar:SetSize(INNER, BAR_HEIGHT)
	bar:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -60)
	pcall(bar.SetClipsChildren, bar, true)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", DragStart)
	bar:SetScript("OnDragStop", DragStop)
	bar:SetScript("OnEnter", function(self)
		ns.Protect(UI.BarTooltip, self)
	end)
	bar:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	bar:SetScript("OnClick", function(self)
		ns.Protect(UI.NextFlavor, self)
	end)
	w.bar = bar
	w.barBg = Solid(bar, "BACKGROUND")
	w.barBg:SetAllPoints()
	w.barBg:SetColorTexture(1, 1, 1, 0.06)
	w.segs, w.cells = {}, {}
	w.mark = Solid(bar, "OVERLAY")
	w.mark:SetSize(MARK, BAR_HEIGHT)
	w.mark:Hide()
	w.shine = Shine(bar, 50, BAR_HEIGHT, 0.45)
	w.shine:SetPoint("RIGHT", bar, "LEFT")
	w.shineAnim = Sweep(w.shine, INNER + 50, 0.9)
	w.legend = {}
	w.scale = { low = Text(body, 9), high = Text(body, 9), average = Text(body, 9) }
end

-- The fold tab's arrow takes `c` (the hover lifts it).
local function TintFold(c)
	w.fold.arrow:SetVertexColor(c[1], c[2], c[3])
end

local function SwitchEnter(self)
	Ink(self.text, theme.text)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText(ns.db.hud.graphAll and "Show the last 12 runs" or "Show the whole session", 1, 1, 1, 1, true)
	GameTooltip:Show()
end

local function FoldEnter(self)
	TintFold(theme.text)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText(ns.db.hud.graph and "Fold the graph away" or "Show the graph", 1, 1, 1, 1, true)
	GameTooltip:Show()
end

-- Line 5: the graph strip under the body, its switch, and the fold tab under both.
-- A click on either saves the choice, redraws at once and refreshes the tooltip
-- while the pointer is still on it.
local function BuildGraph(body)
	local strip = CreateFrame("Frame", nil, frame)
	strip:SetSize(WIDTH, GRAPH)
	strip:SetPoint("TOPLEFT", body, "BOTTOMLEFT")
	strip:Hide()
	w.graph = strip
	w.graphRule = Solid(strip, "BORDER")
	w.graphRule:SetPoint("TOPLEFT", 1, 0)
	w.graphRule:SetPoint("TOPRIGHT", -1, 0)
	w.graphRule:SetHeight(1)
	w.chart = ns.Chart.New(strip, "mini")
	w.chart.frame:SetPoint("TOPLEFT", strip, "TOPLEFT")

	-- The switch names what is shown; its tooltip says what a click shows instead.
	local switch = CreateFrame("Button", nil, strip)
	switch:SetFrameLevel(strip:GetFrameLevel() + 5) -- above the chart's hover columns
	switch:SetPoint("TOPLEFT", strip, "TOPLEFT", PAD, -2)
	switch:SetHeight(12)
	switch.text = Text(switch, 9)
	switch.text:SetPoint("LEFT")
	switch:SetScript("OnClick", function(self)
		ns.Protect(function()
			ns.db.hud.graphAll = not ns.db.hud.graphAll
			Redraw()
			if self:IsMouseOver() then
				SwitchEnter(self)
			end
		end)
	end)
	switch:SetScript("OnEnter", SwitchEnter)
	switch:SetScript("OnLeave", function(self)
		Ink(self.text, theme.muted)
		GameTooltip:Hide()
	end)
	switch:Hide()
	w.graphSwitch = switch

	local fold = CreateFrame("Button", nil, frame)
	fold:SetHeight(FOLD)
	fold:RegisterForDrag("LeftButton")
	fold:SetScript("OnDragStart", DragStart)
	fold:SetScript("OnDragStop", DragStop)
	fold.rule = Solid(fold, "BORDER")
	fold.rule:SetPoint("TOPLEFT", 1, 0)
	fold.rule:SetPoint("TOPRIGHT", -1, 0)
	fold.rule:SetHeight(1)
	local hover = fold:CreateTexture(nil, "HIGHLIGHT")
	hover:SetPoint("TOPLEFT", 1, -1)
	hover:SetPoint("BOTTOMRIGHT", -1, 1)
	hover:SetColorTexture(1, 1, 1, 0.03)
	-- The arrow is a texture: the panel's font has no small triangle glyphs.
	fold.arrow = fold:CreateTexture(nil, "OVERLAY")
	fold.arrow:SetSize(10, 10)
	fold.arrow:SetPoint("CENTER", 0, 0)
	fold:SetScript("OnClick", function(self)
		ns.Protect(function()
			ns.db.hud.graph = not ns.db.hud.graph
			Redraw()
			-- Folding lifts the tab out from under the pointer.
			if self:IsMouseOver() then
				FoldEnter(self)
			else
				TintFold(theme.muted)
				GameTooltip:Hide()
			end
		end)
	end)
	fold:SetScript("OnEnter", FoldEnter)
	fold:SetScript("OnLeave", function()
		TintFold(theme.muted)
		GameTooltip:Hide()
	end)
	fold:Hide()
	w.fold = fold
end

-- One floating "+12g" chip; three are reused in turn.
local function BuildChip()
	local chip = CreateFrame("Frame", nil, frame)
	chip:SetSize(40, 16)
	chip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -(HEADER + 36))
	chip:SetFrameLevel(frame:GetFrameLevel() + 5)
	chip.bg = Solid(chip, "BACKGROUND")
	chip.bg:SetAllPoints()
	chip.bg:SetColorTexture(0, 0, 0, 0.6)
	chip.edges = Border(chip)
	chip.text = Text(chip, 12, "CENTER")
	chip.text:SetPoint("CENTER")
	chip:Hide()
	local ok, ag = pcall(function()
		local g = chip:CreateAnimationGroup()
		local steps = {
			{ 0, 1, 0.2, 4 },   -- fade in, start rising
			{ 1, 1, 0.4, 8 },   -- hold
			{ 1, 0, 0.8, 10 },  -- fade out while still rising (1.4 s in all)
		}
		for order, s in ipairs(steps) do
			local alpha = g:CreateAnimation("Alpha")
			alpha:SetFromAlpha(s[1])
			alpha:SetToAlpha(s[2])
			alpha:SetDuration(s[3])
			alpha:SetOrder(order)
			local move = g:CreateAnimation("Translation")
			move:SetOffset(0, s[4])
			move:SetDuration(s[3])
			move:SetOrder(order)
			move:SetSmoothing(order == 1 and "IN" or "OUT")
		end
		g:SetToFinalAlpha(true)
		g:SetScript("OnFinished", function()
			chip:Hide()
		end)
		return g
	end)
	chip.ag = ok and ag or nil
	return chip
end

local function BuildToast()
	local toast = CreateFrame("Frame", nil, frame)
	toast:SetSize(WIDTH, 40)
	toast:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 0, -6)
	toast.bg = Solid(toast, "BACKGROUND")
	toast.bg:SetAllPoints()
	toast.edges = Border(toast)
	toast.icon = toast:CreateTexture(nil, "ARTWORK")
	toast.icon:SetSize(28, 28)
	toast.icon:SetPoint("LEFT", toast, "LEFT", 7, 0)
	toast.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	Round(toast, toast.icon)
	toast.name = Text(toast, 12)
	toast.name:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 8, -1)
	toast.name:SetPoint("RIGHT", toast, "RIGHT", -8, 0)
	toast.sub = Text(toast, 10)
	toast.sub:SetPoint("BOTTOMLEFT", toast.icon, "BOTTOMRIGHT", 8, 1)
	toast.sub:SetPoint("RIGHT", toast, "RIGHT", -8, 0)
	toast:Hide()
	local ok, ag = pcall(function()
		local g = toast:CreateAnimationGroup()
		local fade = g:CreateAnimation("Alpha")
		fade:SetFromAlpha(1)
		fade:SetToAlpha(0)
		fade:SetDuration(0.5)
		g:SetToFinalAlpha(true)
		g:SetScript("OnFinished", function()
			toast:Hide()
		end)
		return g
	end)
	toast.out = ok and ag or nil
	w.toast = toast
end

-- The ribbon (src/Ribbon.lua queues them): a dark band across the rate and run lines
-- with a rule above and below. It is built on the first one shown.
local function BuildRibbon()
	local band = CreateFrame("Frame", nil, frame)
	band:SetFrameLevel(frame:GetFrameLevel() + 20)
	band:SetHeight(RIBBON)
	band:SetPoint("LEFT", frame, "LEFT", 0, 0)
	band:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
	band:SetPoint("TOP", w.body, "TOP", 0, -12)
	band.bg = Solid(band, "BACKGROUND")
	band.bg:SetAllPoints()
	band.bg:SetColorTexture(0, 0, 0, 1) -- opaque: the lines it covers must not read through
	band.top, band.bottom = Solid(band, "BORDER"), Solid(band, "BORDER")
	band.top:SetPoint("TOPLEFT")
	band.top:SetPoint("TOPRIGHT")
	band.top:SetHeight(1)
	band.bottom:SetPoint("BOTTOMLEFT")
	band.bottom:SetPoint("BOTTOMRIGHT")
	band.bottom:SetHeight(1)
	band.text = Text(band, 13, "CENTER")
	band.text:SetPoint("CENTER")
	band:Hide()
	-- The opening light crosses the header crest: a clipped square over it.
	local clip = CreateFrame("Frame", nil, frame)
	clip:SetAllPoints(w.box)
	clip:SetFrameLevel(frame:GetFrameLevel() + 21)
	pcall(clip.SetClipsChildren, clip, true)
	band.glint = Shine(clip, 16, 18, 0.8)
	band.glint:SetPoint("RIGHT", clip, "LEFT")
	band.glintAnim = Sweep(band.glint, 18 + 16, 0.5)
	pcall(function()
		local g = band:CreateAnimationGroup()
		local fade = g:CreateAnimation("Alpha")
		fade:SetFromAlpha(0)
		fade:SetToAlpha(1)
		fade:SetDuration(RIBBON_IN)
		local grow = g:CreateAnimation("Scale")
		grow:SetScaleFrom(1, 0.01)
		grow:SetScaleTo(1, 1)
		grow:SetDuration(RIBBON_IN)
		grow:SetSmoothing("OUT")
		band.open = g
	end)
	pcall(function()
		local g = band:CreateAnimationGroup()
		local fade = g:CreateAnimation("Alpha")
		fade:SetFromAlpha(1)
		fade:SetToAlpha(0)
		fade:SetDuration(Ribbon.FADE)
		g:SetToFinalAlpha(true)
		g:SetScript("OnFinished", function()
			band:Hide()
		end)
		band.close = g
	end)
	w.ribbon = band
end

local function PaintRibbon()
	local band = w.ribbon
	if not band then
		return
	end
	Fill(band.top, theme.accent)
	Fill(band.bottom, theme.accent)
	Ink(band.text, theme.bar.coin)
end

-- Shows one ribbon: opens, sweeps the shine, and the "big" ones ring the cha-ching.
local function ShowRibbon(r)
	if not w.ribbon then
		BuildRibbon()
		PaintRibbon()
	end
	local band = w.ribbon
	local text = string.upper(r.text or "")
	if r.detail then
		text = text .. Code(theme.muted) .. " \194\183 " .. r.detail .. "|r"
	end
	band.text:SetText(text)
	if band.close and band.close:IsPlaying() then
		band.close:Stop()
	end
	band:SetAlpha(1)
	band:Show()
	if not Anim.Reduced() then
		if band.open then
			if band.open:IsPlaying() then
				band.open:Stop()
			end
			band.open:Play()
		end
		Play(band.glint, band.glintAnim)
	end
	if r.big and ns.db.sounds.on then
		ns.Sound.Play("chaching")
	end
end

-- From the once-a-second tick (and when a ribbon is pushed): fades the showing ribbon
-- once its hold is over, and shows the next one when it has gone.
local function RibbonStep(now)
	local band = w.ribbon
	local cur = ribbons.showing
	if band and band:IsShown() and cur and now >= cur.shownAt + (cur.r.hold or 3) then
		if band.close and not Anim.Reduced() then
			if not band.close:IsPlaying() then
				band.close:Play()
			end
		else
			band:Hide()
		end
	end
	local r = Ribbon.Next(ribbons, now)
	if r then
		ShowRibbon(r)
	end
end

--------------------------------------------------------------------------
-- Painting (theme colours) and drawing (the model)
--------------------------------------------------------------------------

local function Faded(c, alpha)
	return { c[1], c[2], c[3], alpha }
end

-- Sets every colour that comes from the theme and does not depend on the numbers.
local function Paint()
	themeKey = Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player"))
	theme = Theme.Get(themeKey)
	-- Colours the once-a-second path keeps (SetTimer, DrawRhythm) are set again.
	w.timerInk, w.ruleInk = nil, nil
	-- Panel colour at the top fading to the background (SetGradient runs bottom to top).
	Anim.Gradient(w.bg, "VERTICAL", Faded(theme.bg, 0.94), Faded(theme.panel, 0.94))
	Anim.Gradient(w.header, "VERTICAL", Faded(theme.hdr2, 1), Faded(theme.hdr1, 1))
	FillAll(w.edges, theme.accent, 0.55)
	Fill(w.rule, theme.accent2)
	Fill(w.ruleTick, theme.text, 0.6)

	local crest = theme.crest
	local round = themeKey == "neutral"
	local shown, hidden = round and w.crestRound or w.crest, round and w.crest or w.crestRound
	shown:SetTexture(crest.texture)
	shown:SetTexCoord(unpack(crest.coords))
	shown:Show()
	hidden:Hide()

	PaintRibbon()
	Ink(w.title, theme.muted)
	Ink(w.rate, theme.text)
	Ink(w.per, theme.muted)
	Ink(w.runLabel, theme.muted)
	Ink(w.runGold, theme.text)
	Ink(w.est, theme.muted)
	Ink(w.kick, theme.muted)
	PaintWaiting()
	Ink(w.split, theme.text)
	Ink(w.splitName, theme.muted)
	Ink(w.same.text, theme.accent)
	Fill(w.graphRule, theme.accent, 0.2)
	Fill(w.fold.rule, theme.accent, 0.2)
	Ink(w.graphSwitch.text, theme.muted)
	TintFold(theme.muted)
	for _, chip in ipairs(chips) do
		FillAll(chip.edges, theme.accent2, 0.6)
	end
	Anim.Gradient(w.toast.bg, "VERTICAL", Faded(theme.bg, 0.94), Faded(theme.panel, 0.94))
	for _, card in ipairs(cards) do
		PaintCard(card)
	end
end

-- The legend's word for a segment: the short source names on the source bar, else
-- the segment's own label, an item's name cut to fit.
local function LegendText(seg, flavor)
	if flavor == "source" then
		return LEGEND[seg.key] or seg.label or seg.key
	end
	local text = LEGEND_SHORT[seg.key] or seg.label or seg.key
	if #text > LEGEND_MAX then
		text = text:sub(1, LEGEND_MAX - 3) .. "..."
	end
	return text
end

-- The heat view (View.Panel's heat; nil hides it): equal cells from the theme's cool to
-- its hot colour, one nothing landed in left as the empty bar, a line at the average, and
-- under the bar the scale's ends with the average as near its line as they leave room for.
local function DrawHeat(heat)
	local cells = heat and heat.cells or {}
	local cool, hot, left = theme.heatCool, theme.heatHot, 0
	for i, share in ipairs(cells) do
		local tex = w.cells[i]
		if not tex then
			tex = Solid(w.bar, "ARTWORK")
			w.cells[i] = tex
		end
		local right = math.floor(i / #cells * INNER + 0.5)
		tex:SetShown(share > 0)
		if share > 0 then
			tex:ClearAllPoints()
			tex:SetPoint("TOPLEFT", w.bar, "TOPLEFT", left, 0)
			tex:SetSize(right - left, BAR_HEIGHT)
			Fill(tex, {
				cool[1] + (hot[1] - cool[1]) * share, cool[2] + (hot[2] - cool[2]) * share,
				cool[3] + (hot[3] - cool[3]) * share,
			})
		end
		left = right
	end
	for i = #cells + 1, #w.cells do
		w.cells[i]:Hide()
	end

	local at, scale = heat and heat.at, w.scale
	w.mark:SetShown(at ~= nil)
	scale.low:SetShown(heat ~= nil)
	scale.high:SetShown(heat ~= nil)
	scale.average:SetShown(at ~= nil)
	if not heat then
		return
	end
	for key, fs in pairs(scale) do
		fs:SetText(key == "average" and (at and "avg " .. heat.average or "") or heat[key])
		Ink(fs, key == "average" and theme.text or theme.muted)
		fs:ClearAllPoints()
	end
	scale.low:SetPoint("TOPLEFT", w.bar, "BOTTOMLEFT", 0, -4)
	scale.high:SetPoint("TOPRIGHT", w.bar, "BOTTOMRIGHT", 0, -4)
	if at then
		Fill(w.mark, theme.text)
		w.mark:ClearAllPoints()
		w.mark:SetPoint("TOPLEFT", w.bar, "TOPLEFT", math.floor(at * (INNER - MARK) + 0.5), 0)
		local width = scale.average:GetStringWidth()
		local from = scale.low:GetStringWidth() + 8
		local to = INNER - scale.high:GetStringWidth() - 8 - width
		scale.average:SetPoint("TOPLEFT", w.bar, "BOTTOMLEFT", math.max(from, math.min(at * INNER - width / 2, to)), -4)
	end
end

-- Segment widths from the values, rounded so they meet edge to edge. `heat` is the
-- heat view's figures, which has no segments.
local function DrawBar(bar, flavor, heat)
	DrawHeat(heat)
	local total = 0
	for _, seg in ipairs(bar) do
		total = total + seg.value
	end
	local sum, x = 0, 0
	for i, seg in ipairs(bar) do
		local tex = w.segs[i]
		if not tex then
			tex = Solid(w.bar, "ARTWORK")
			w.segs[i] = tex
		end
		sum = sum + seg.value
		local right = total > 0 and math.floor(sum / total * INNER + 0.5) or 0
		if right > x then
			tex:ClearAllPoints()
			tex:SetPoint("TOPLEFT", w.bar, "TOPLEFT", x, 0)
			tex:SetSize(right - x, BAR_HEIGHT)
			Fill(tex, SegColour(seg.colourKey))
			tex:Show()
		else
			tex:Hide()
		end
		x = right
	end
	for i = #bar + 1, #w.segs do
		w.segs[i]:Hide()
	end

	-- The legend: a dot and the segment's name, as many as fit on one line.
	local left = 0
	for i, seg in ipairs(bar) do
		local item = w.legend[i]
		if not item then
			item = { dot = Solid(w.body, "ARTWORK"), text = Text(w.body, 9) }
			item.dot:SetSize(6, 6)
			w.legend[i] = item
		end
		item.text:SetText(LegendText(seg, flavor))
		local width = 6 + 3 + item.text:GetStringWidth() + 8
		local fits = left + width - 8 <= INNER
		item.dot:SetShown(fits)
		item.text:SetShown(fits)
		if fits then
			item.dot:ClearAllPoints()
			item.dot:SetPoint("TOPLEFT", w.bar, "BOTTOMLEFT", left, -6)
			item.text:ClearAllPoints()
			item.text:SetPoint("LEFT", item.dot, "RIGHT", 3, 0)
			Fill(item.dot, SegColour(seg.colourKey))
			Ink(item.text, theme.muted)
		end
		left = left + width
	end
	for i = #bar + 1, #w.legend do
		w.legend[i].dot:Hide()
		w.legend[i].text:Hide()
	end
end

-- The rate's change must not run into the rate: with too little room "vs all-time"
-- goes, and a cheer still too long is cut short with "...". The rate counts up, so
-- its room is measured from the value it is counting to, on a ruler never seen.
local function FitDelta(p, kickoff)
	local left
	if kickoff then
		left = w.kick:GetStringWidth()
	else
		if not w.ruler then
			w.ruler = Text(w.body, 22)
			w.ruler:SetAlpha(0)
		end
		w.ruler:SetText(p.perHourValue and Money(p.perHourValue) or "-")
		left = w.ruler:GetStringWidth() + 4 + w.per:GetStringWidth()
	end
	local room = INNER - left - 8 - (w.arrow:IsShown() and 13 or 0)
	w.delta:SetWidth(0) -- no box: measure the whole text
	if p.delta and w.delta:GetStringWidth() > room then
		w.delta:SetText(p.delta.pct)
	end
	-- No wider than the text, so the arrow (anchored to its left) stays beside it.
	w.delta:SetWidth(math.max(1, math.min(w.delta:GetStringWidth() + 1, room)))
end

-- Counts a money figure from what was shown to the new value; with none, `still` (a
-- dash when nil) is shown as it is.
local function CountUp(fs, key, value, still)
	if value == nil then
		last[key] = nil
		-- Through Anim.Tween so a count still running cannot overwrite it.
		Anim.Tween(fs, 0, 0, 0, function()
			return still or "-"
		end)
		return
	end
	if last[key] ~= value then
		Anim.Tween(fs, last[key] or value, value, TWEEN, Money)
		last[key] = value
	end
end

local function DrawSplit(p)
	local split = p.split
	if not split then
		w.split:SetText("")
		w.splitName:SetText("")
		last.split = nil
		return
	end
	local muted = Code(theme.muted)
	local text = (split.best and (muted .. "best|r ") or "") .. split.at
	if split.delta then
		text = text .. " " .. Code(split.ahead and theme.pos or theme.neg) .. split.delta .. "|r"
	end
	w.split:SetText(text)
	w.splitName:SetText(split.name)
	-- A new kill with a time to beat flashes green or red. Not on the first draw
	-- after a reload, which is not news.
	local key = p.runID .. ":" .. split.name .. ":" .. split.at
	if split.delta and last.split and last.split ~= key then
		local c = split.ahead and theme.pos or theme.neg
		Anim.Flash(w.splitFlash, c[1] * 0.45, c[2] * 0.45, c[3] * 0.45)
	end
	last.split = key
end

-- The fold tab's arrow: up to fold the strip away, down to bring it back.
local function DrawFold(folded)
	w.fold.arrow:SetTexture(folded and UI.Kit.ARROW_DOWN or UI.Kit.ARROW_UP)
end

-- Line 5 under the body: the strip (when unfolded and the graph has two points or
-- more) and then the fold tab. Returns the height the two add to the panel.
local function DrawGraph()
	local g, on = graph, ns.db.hud.graph
	-- A session's first run shows with last session's ghost under it.
	local shown = on and g and not g.empty and (#g.points >= 2 or g.ghost ~= nil) or false
	if shown then
		-- The newest point's key too: in LAST 12 the count stays 12 as runs come in.
		local key = tostring(g.points[#g.points].key) .. ":" .. #g.points .. ":" .. tostring(ns.db.hud.graphAll)
		w.graph:Show()
		w.chart:Draw(g, WIDTH, GRAPH, key ~= last.graphKey)
		last.graphKey = key
		local switch = w.graphSwitch
		switch.text:SetText(ns.db.hud.graphAll and "SESSION" or "LAST 12")
		switch:SetWidth(math.ceil(switch.text:GetStringWidth()) + 2)
		switch:SetShown(g.switchable and true or false)
	else
		w.chart:Clear()
		w.graph:Hide()
	end
	local above = shown and w.graph or w.body
	w.fold:ClearAllPoints()
	w.fold:SetPoint("TOPLEFT", above, "BOTTOMLEFT")
	w.fold:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT")
	w.fold:Show()
	DrawFold(not on)
	return (shown and GRAPH or 0) + FOLD
end

-- A pip's fill rises from the bottom to `fill` (0 to 1) of its height.
local function PipFill(pip, fill)
	local height = PIP * math.min(math.max(fill, 0), 1)
	if height < 0.5 then
		pip.fill:Hide()
		return
	end
	pip.fill:SetHeight(height)
	pip.fill:Show()
end

-- The five pips from View.Panel's lockout: filled for a used slot, a faint disc
-- for a free one, filled to `fill` for the draining one; all amber when capped.
-- Saves when the draining slot frees, so the tick can drain it.
-- `hide` leaves them out (View.Panel's hidePips).
local function DrawPips(lockout, now, hide)
	drainAt = nil
	w.pips:SetShown(lockout ~= nil and not hide)
	if not lockout or hide then
		return
	end
	local c = lockout.capped and AMBER or theme.accent2
	for i, pip in ipairs(w.pip) do
		local state = lockout.pips[i] or { state = "free", fill = 0 }
		Fill(pip.ring, c, 0.25)
		if state.state == "free" then
			pip.fill:Hide()
		else
			Fill(pip.fill, c)
			PipFill(pip, state.state == "drain" and state.fill or 1)
			if state.state == "drain" then
				drainAt = now + state.fill * Lockout.WINDOW
			end
		end
	end
end

-- The rhythm bar's fill: how far the run is through one slot of the cap, in the
-- accent until 12:00 and muted past it.
local function DrawRhythm(rhythm)
	local width = math.floor(INNER_RULE * math.min(math.max(rhythm, 0), 1) + 0.5)
	if width < 1 then
		w.ruleFill:Hide()
		return
	end
	-- Width and colour are kept and set only on a change (this runs every second).
	if w.ruleWidth ~= width then
		w.ruleWidth = width
		w.ruleFill:SetWidth(width)
	end
	local c = rhythm < 1 and theme.accent or theme.muted
	if w.ruleInk ~= c then
		w.ruleInk = c
		Fill(w.ruleFill, c)
	end
	w.ruleFill:Show()
end

-- The header rule: amber when capped, a rhythm bar while a run is open, else
-- solid as it always was.
local function DrawRule(p)
	local capped = p.lockout and p.lockout.capped
	if p.rhythm and not capped then
		Fill(w.rule, theme.accent2, 0.15)
		DrawRhythm(p.rhythm)
		w.ruleTick:Show()
		return
	end
	Fill(w.rule, capped and AMBER or theme.accent2)
	w.ruleFill:Hide()
	w.ruleTick:Hide()
end

-- The timer's text and colour, set only when they change: Second rewrites it every
-- second, and after a clear the time stands still. Paint forgets both.
local function SetTimer(text, c)
	if w.timerText ~= text then
		w.timerText = text
		w.timer:SetText(text)
	end
	if c and w.timerInk ~= c then
		w.timerInk = c
		Ink(w.timer, c)
	end
end

-- "next m:ss" in amber in the timer's place, until the oldest slot frees.
local function DrawCountdown(nextAt, now)
	SetTimer("next " .. ns.Duration(math.max(nextAt - now, 0)), AMBER)
end

-- Between sessions: "FARM LOG", the cap as always, and the one ledger line in
-- place of everything about the last session.
local function DrawIdle(p, now)
	local idle, muted, dot = p.idle, Code(theme.muted), Code(theme.muted) .. " \194\183 |r"
	w.title:SetText("FARM LOG")
	if p.countdown then
		DrawCountdown(p.lockout.nextAt, now)
	else
		SetTimer("")
	end
	SetTick(false)
	w.delta:SetText("")
	for _, part in ipairs({ w.rate, w.per, w.arrow, w.deltaTip, w.kick, w.run, w.bar }) do
		part:Hide()
	end
	DrawBar({})
	last.runID, last.run, last.split, last.rate = nil, nil, nil, 0
	-- "All" can be switched off (db.hud.ledgerAll): the player wanted only today and the week.
	local text = muted .. "Today|r " .. idle.today .. dot .. muted .. "Week|r " .. idle.week
	if ns.db.hud.ledgerAll ~= false then
		text = text .. dot .. muted .. "All|r " .. idle.all
	end
	w.ledger:SetText(text)
	Ink(w.ledger, theme.text)
	w.ledger:Show()
	w.ledgerHit:Show()
	w.chart:Clear()
	w.graph:Hide()
	w.fold:Hide()
	w.body:SetHeight(BODY_IDLE)
	frame:SetHeight(HEADER + 3 + BODY_IDLE)
end

local function Draw(p, now)
	DrawPips(p.lockout, now, p.hidePips)
	DrawRule(p)
	if p.empty then
		w.title:SetText("Waiting for a run")
		SetTimer("")
		SetTick(false)
		w.body:Hide()
		w.chart:Clear()
		w.graph:Hide()
		w.fold:Hide()
		frame:SetHeight(HEADER + 4)
		return
	end
	w.body:Show()
	if p.idle then
		DrawIdle(p, now)
		return
	end
	w.ledger:Hide()
	w.ledgerHit:Hide()
	local k = p.kickoff
	w.rate:SetShown(not k)
	w.per:SetShown(not k)
	w.kick:SetShown(k ~= nil)
	if k then
		w.kick:SetText(k.ghost and ("last session " .. k.last) or k.last)
		-- The live rate counts up from nothing when it takes over.
		last.rate = 0
	else
		CountUp(w.rate, "rate", p.perHourValue, p.rateText)
	end
	if p.delta and p.delta.flat then
		w.delta:SetText(p.delta.pct .. " vs all-time")
		Ink(w.delta, theme.text)
		w.arrow:Hide()
		w.deltaTip:Show()
	elseif p.delta then
		local c = p.delta.up and theme.pos or theme.neg
		w.delta:SetText(p.delta.pct .. " vs all-time")
		w.deltaTip:Show()
		Ink(w.delta, c)
		w.arrow:SetTexture(p.delta.up and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
		w.arrow:SetVertexColor(c[1], c[2], c[3])
		w.arrow:Show()
	elseif p.cheer then
		w.delta:SetText(p.cheer)
		Ink(w.delta, theme.muted)
		w.arrow:Hide()
		w.deltaTip:Hide()
	else
		w.delta:SetText("")
		w.arrow:Hide()
		w.deltaTip:Hide()
	end
	FitDelta(p, k)

	if not p.runID then
		w.title:SetText(p.title or "SESSION") -- a zone with nothing picked up yet has a title and a time
		if p.countdown then
			DrawCountdown(p.lockout.nextAt, now)
		else
			SetTimer(p.timer or "", theme.text)
		end
		SetTick(false)
		w.run:Hide()
		w.bar:Hide()
		DrawBar({})
		last.runID, last.run, last.split = nil, nil, nil
		w.body:SetHeight(BODY_RATE)
		frame:SetHeight(HEADER + 3 + BODY_RATE + DrawGraph())
		return
	end
	if last.runID ~= p.runID then
		last.runID, last.run = p.runID, nil
	end
	w.run:Show()
	w.bar:Show()
	w.title:SetText(p.title)
	w.runLabel:SetText(p.world and "Zone" or "Run")
	if p.countdown then
		DrawCountdown(p.lockout.nextAt, now)
		SetTick(false)
	else
		SetTimer(p.timer, p.cleared and theme.pos or theme.text)
		SetTick(p.cleared)
	end
	CountUp(w.runGold, "run", p.runValue)
	-- The kickoff's first run reads "waiting for first loot" until its first loot.
	local waiting = k ~= nil and not (graph and graph.live and graph.live.started)
	w.runGold:SetShown(not waiting)
	w.est:SetShown(p.est and not waiting)
	DrawSplit(p)
	-- Undecided whether this is the run before carried on: the link in the split's place.
	w.same.to = p.maybe
	w.same:SetShown(p.maybe ~= nil)
	if p.maybe then
		w.split:SetText("")
		w.splitName:SetText("")
	end
	ShowWaiting(waiting)
	DrawBar(p.bar or {}, p.flavor, p.heat)
	w.body:SetHeight(BODY_FULL)
	frame:SetHeight(HEADER + 3 + BODY_FULL + DrawGraph())
end

--------------------------------------------------------------------------
-- The screen-edge flash: party lead came to this character
--------------------------------------------------------------------------

-- A glow from all four edges of the screen in the theme's second colour (the
-- first is red for the Horde, and a red edge reads as the game's low-health
-- warning), pulsing twice over FLASH_TIME; with reduce motion one slow fade.
-- Beside the ping (src/Sound.lua), for when the sound is missed. "Screen flash"
-- switch (db.hud.flash). Its own frame on UIParent: it shows with the panel hidden.
local FLASH_TIME, FLASH_DEPTH, FLASH_ALPHA = 1.5, 110, 0.55
local flash

local function BuildFlash()
	local f = CreateFrame("Frame", nil, UIParent)
	f:SetAllPoints(UIParent)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:EnableMouse(false)
	f.edges = {}
	local sides = {
		{ "TOPLEFT", "TOPRIGHT", "VERTICAL", false },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", "VERTICAL", true },
		{ "TOPLEFT", "BOTTOMLEFT", "HORIZONTAL", true },
		{ "TOPRIGHT", "BOTTOMRIGHT", "HORIZONTAL", false },
	}
	for i, side in ipairs(sides) do
		local tex = f:CreateTexture(nil, "OVERLAY")
		tex:SetPoint(side[1])
		tex:SetPoint(side[2])
		if side[3] == "VERTICAL" then
			tex:SetHeight(FLASH_DEPTH)
		else
			tex:SetWidth(FLASH_DEPTH)
		end
		tex.orientation, tex.edgeFirst = side[3], side[4]
		f.edges[i] = tex
	end
	f:Hide()
	return f
end

function UI.EdgeFlash()
	local db = ns.db
	if type(db) ~= "table" or (db.hud and db.hud.flash == false) then
		return
	end
	flash = flash or BuildFlash()
	local c = (theme or Theme.Get(Theme.Key(db, ns.Call(UnitFactionGroup, "player")))).accent2
	local edge, inner = { c[1], c[2], c[3], 1 }, { c[1], c[2], c[3], 0 }
	for _, tex in ipairs(flash.edges) do
		if tex.edgeFirst then
			Anim.Gradient(tex, tex.orientation, edge, inner)
		else
			Anim.Gradient(tex, tex.orientation, inner, edge)
		end
	end
	local reduced, t = Anim.Reduced(), 0
	flash:SetAlpha(0)
	flash:Show()
	flash:SetScript("OnUpdate", function(self, elapsed)
		t = t + elapsed
		if t >= FLASH_TIME then
			self:SetScript("OnUpdate", nil)
			self:Hide()
			return
		end
		local phase = reduced and t / FLASH_TIME or (t % (FLASH_TIME / 2)) / (FLASH_TIME / 2)
		self:SetAlpha(FLASH_ALPHA * math.sin(math.pi * phase))
	end)
end

-- The idle ledger's tooltip: each character's today / week / all-time gold and runs.
function UI.LedgerTooltip(owner)
	local idle = model and model.idle
	if not idle then
		return
	end
	local m, t = theme.muted, theme.text
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
	GameTooltip:SetText("Farming gold by character", t[1], t[2], t[3])
	for _, c in ipairs(idle.chars) do
		GameTooltip:AddDoubleLine(c.name, c.runs, t[1], t[2], t[3], m[1], m[2], m[3])
		GameTooltip:AddDoubleLine("  Today " .. c.today .. "   Week " .. c.week,
			ns.db.hud.ledgerAll ~= false and ("All " .. c.all) or "", m[1], m[2], m[3], 1, 1, 1)
	end
	GameTooltip:AddLine("Click to open the window", m[1], m[2], m[3])
	GameTooltip:Show()
end

-- The bar's tooltip: each segment's gold and share, then the vendor-only total; on the
-- heat view the average, the count and the scale instead.
function UI.BarTooltip(owner)
	local p = model
	if not p or not p.runID then
		return
	end
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
	GameTooltip:SetText(p.barTitle or "This run", theme.text[1], theme.text[2], theme.text[3])
	for _, seg in ipairs(p.bar or {}) do
		local c = SegColour(seg.colourKey)
		GameTooltip:AddDoubleLine(seg.label, seg.gold .. "  " .. seg.pct, c[1], c[2], c[3], 1, 1, 1)
	end
	local m, heat = theme.muted, p.heat
	if heat then
		local cool, hot = theme.heatCool, theme.heatHot
		GameTooltip:AddDoubleLine("Average pickup", heat.average or "-", m[1], m[2], m[3], 1, 1, 1)
		GameTooltip:AddDoubleLine("Picked up", heat.count, m[1], m[2], m[3], 1, 1, 1)
		GameTooltip:AddDoubleLine("Left end", heat.low .. " or less each", m[1], m[2], m[3], 1, 1, 1)
		GameTooltip:AddDoubleLine("Right end", heat.high .. " or more each", m[1], m[2], m[3], 1, 1, 1)
		GameTooltip:AddDoubleLine("Few pickups", "Most pickups", cool[1], cool[2], cool[3], hot[1], hot[2], hot[3])
	else
		GameTooltip:AddDoubleLine("Vendor only", p.barVendor, m[1], m[2], m[3], 1, 1, 1)
	end
	if p.barEst then
		GameTooltip:AddLine("Includes auction prices (est)", m[1], m[2], m[3])
	end
	GameTooltip:AddLine("Click for the next view", m[1], m[2], m[3])
	GameTooltip:Show()
end

-- A click on the bar: the next flavor, kept in db.hud.flavor. The bar is redrawn
-- now (not on the coalesced refresh) so the tooltip under the mouse can follow.
function UI.NextFlavor(owner)
	ns.db.hud.flavor = ns.Flavor.Next(ns.db.hud.flavor)
	Redraw()
	if w.bar:IsShown() then
		Play(w.shine, w.shineAnim)
	end
	if owner and owner:IsMouseOver() then
		UI.BarTooltip(owner)
	end
end

--------------------------------------------------------------------------
-- Loot feedback: chips, pulse, shine, toast
--------------------------------------------------------------------------

local function ShowChip(shown)
	if Anim.Reduced() then
		return
	end
	local chip = chips[nextChip]
	nextChip = nextChip % #chips + 1
	chip.text:SetText("+" .. ns.Gold(shown.amount))
	Ink(chip.text, SegColour(shown.key))
	chip:SetWidth(chip.text:GetStringWidth() + 12)
	chip:Show()
	if chip.ag then
		if chip.ag:IsPlaying() then
			chip.ag:Stop()
		end
		chip.ag:Play()
	else
		chip:Hide()
	end
	Anim.Pulse(w.edge)
	if w.bar:IsShown() then
		Play(w.shine, w.shineAnim)
	end
end

-- The same merged amount on the graph strip: sparks and a "+gold" tag at the live
-- tip (with reduce motion only the tag, which ShowChip's chip does not cover then). Not
-- for what a farm picks up, its first pickup included: the strip's tip is a dungeon run.
local function GraphGain(amount)
	if Farm.On(ns.db) and ns.Tracker.Outdoors() then
		return
	end
	if w.chart and w.graph and w.graph:IsShown() then
		w.chart:Gain(amount, "+" .. Money(amount))
	end
end

-- What Anim.Merge holds shows from a one-shot timer, queued only while something is
-- held and requeued until it shows, so nothing runs between bursts. While the panel
-- is hidden the held amount waits; UI.Show queues it again.
local flushQueued = false
local Flush

local function QueueFlush()
	if flushQueued or not chipState.held then
		return
	end
	flushQueued = true
	ns.After(Anim.CHIP_GAP, Flush)
end

function Flush()
	flushQueued = false
	if not frame or not frame:IsShown() then
		return
	end
	local shown = Anim.Flush(chipState, GetTime())
	if shown then
		ShowChip(shown)
		GraphGain(shown.amount)
	end
	QueueFlush()
end

-- Gold just gained: `key` is the source (a Stats.BUCKETS key), `amount` copper,
-- `item` what was looted (as given to Run.Loot; nil for coin). The chip takes the
-- colour of the bar segment the gain lands in under the chosen flavor.
-- A burst of fast loot becomes one chip; what is held shows from QueueFlush.
function UI.Gained(key, amount, item)
	if not frame or not frame:IsShown() or type(amount) ~= "number" or amount <= 0 then
		return
	end
	key = ns.Flavor.Token(ns.db.hud.flavor, key, item)
	local shown = Anim.Merge(chipState, GetTime(), amount, key)
	if shown then
		ShowChip(shown)
		GraphGain(shown.amount)
	else
		QueueFlush()
	end
end

local function QualityColour(quality)
	local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	if type(c) == "table" and c.r then
		return c.r, c.g, c.b
	end
	c = QUALITY[quality] or QUALITY[1]
	return c[1], c[2], c[3]
end

-- "q0" .. "q5" is an item quality colour (the rarity and big hitters flavors),
-- anything else a theme.bar key.
function SegColour(token)
	local q = type(token) == "string" and tonumber(token:match("^q(%d)$"))
	if q then
		return { QualityColour(q) }
	end
	return theme.bar[token] or theme.bar.other
end

-- A good drop: `item` as given to Run.Loot, `worth` the value of one.
function UI.Drop(item, worth)
	if not frame or not frame:IsShown() or ns.db.hud.toasts == false then
		return
	end
	local toast, count = w.toast, item.count or 1
	local r, g, b = QualityColour(item.quality or 1)
	toast.name:SetText("[" .. tostring(item.name) .. "]" .. (count > 1 and (" x" .. count) or ""))
	toast.name:SetTextColor(r, g, b)
	FillAll(toast.edges, { r, g, b }, 0.8)
	local key = item.kind or item.source or "other"
	toast.sub:SetText((Stats.LABELS[key] or key) .. " - " .. Money(worth * count)
		.. ((worth > (item.value or 0)) and " est" or ""))
	Ink(toast.sub, theme.muted)
	local icon = item.id and ns.Call(ns.ItemIcon, item.id)
	toast.icon:SetTexture((type(icon) == "number" or type(icon) == "string") and icon or UNKNOWN_ICON)

	if toast.out and toast.out:IsPlaying() then
		toast.out:Stop()
	end
	toast:Show()
	Anim.FadeIn(toast, 0.35, 8)
	toastToken = toastToken + 1
	local mine = toastToken
	ns.After(TOAST_TIME, function()
		if mine ~= toastToken then
			return
		end
		if toast.out then
			toast.out:Play()
		else
			toast:Hide()
		end
	end)
end

--------------------------------------------------------------------------
-- Boss cards
--------------------------------------------------------------------------

-- Hangs the cards under the panel, newest on top, and the drop box under them.
local function Stack()
	local above = frame
	for _, card in ipairs(cards) do
		card:ClearAllPoints()
		card:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -CARD_GAP)
		above = card
	end
	w.toast:ClearAllPoints()
	w.toast:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -CARD_GAP)
end

local function FindCard(npc)
	for _, card in ipairs(cards) do
		if card.npc == npc then
			return card
		end
	end
	return nil
end

-- Seconds a card stays: the setting, kept to the slider's 4 to 30.
local function CardTime()
	local t = tonumber(ns.db.hud.cardTime) or 10
	return math.min(30, math.max(4, t))
end

local function ItemIcon(id)
	local icon = id and ns.ItemIcon(id)
	return (type(icon) == "number" or type(icon) == "string") and icon or UNKNOWN_ICON
end

local function NewRow()
	local row = CreateFrame("Frame")
	row:SetSize(INNER, CARD_ROW)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(CARD_ROW - 2, CARD_ROW - 2)
	row.icon:SetPoint("LEFT", 0, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.value = Text(row, 11, "RIGHT")
	row.value:SetPoint("RIGHT", 0, 0)
	row.tag = Text(row, 9, "RIGHT")
	row.tag:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
	row.tag:SetText("AH")
	row.name = Text(row, 11)
	return row
end

-- Writes one of Card.Rows' rows into a row frame, in the theme's colours.
local function FillRow(row, r)
	local named = r.kind == "item" or r.kind == "valuable"
	row.icon:SetShown(named)
	row.tag:SetShown(r.kind == "valuable" and r.ah == true)
	row.name:ClearAllPoints()
	row.name:SetPoint("LEFT", row, "LEFT", named and CARD_ROW + 3 or 0, 0)
	row.name:SetPoint("RIGHT", row.tag:IsShown() and row.tag or row.value, "LEFT", -4, 0)
	row.value:SetText(Money(r.value))
	Ink(row.tag, theme.accent2)
	if named then
		local item, count = r.item, r.count or 1
		row.icon:SetTexture(ItemIcon(item.id))
		row.name:SetText("[" .. tostring(item.name) .. "]" .. (count > 1 and (" x" .. count) or ""))
		row.name:SetTextColor(QualityColour(item.quality or 1))
	elseif r.kind == "common" then
		row.name:SetText("+ " .. r.n .. " common")
		Ink(row.name, theme.muted)
	else
		row.name:SetText("Coin")
		Ink(row.name, theme.accent)
	end
	row.data = r
end

-- Where a row sits: `dx` px right of its place while it slides in.
local function PlaceRow(row, dx)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", row:GetParent(), "TOPLEFT", PAD + (dx or 0), row.y)
end

function PaintCard(card)
	Anim.Gradient(card.bg, "VERTICAL", Faded(theme.bg, 0.94), Faded(theme.panel, 0.94))
	FillAll(card.edges, theme.accent, 0.55)
	Ink(card.name, theme.accent)
	Ink(card.total, theme.text)
	Fill(card.line, theme.accent2, 0.8)
	for _, row in pairs(card.rows) do
		FillRow(row, row.data)
	end
end

local function ReleaseCard(card)
	for i, c in ipairs(cards) do
		if c == card then
			table.remove(cards, i)
			break
		end
	end
	card:SetScript("OnUpdate", nil)
	card:Hide()
	for _, row in pairs(card.rows) do
		row:Hide()
		row.start, row.data, row.counted = nil, nil, nil
		rowPool[#rowPool + 1] = row
	end
	card.rows, card.model, card.npc = {}, nil, nil
	cardPool[#cardPool + 1] = card
	Stack()
end

-- The header's number as it is on screen now: easing from card.from to card.to
-- over TWEEN from card.t0.
local function CardShown(card, now)
	local p = (now - card.t0) / TWEEN
	if p >= 1 or Anim.Reduced() then
		return card.to
	end
	return card.from + (card.to - card.from) * Anim.EaseOut(p)
end

-- Adds to the header's target each row's value once the player can see the row
-- (it has started sliding in, or never slides), so the total counts up in step
-- with the rows. A new target eases on from the number on screen.
local function CountRows(card, now)
	local target = card.to
	for _, row in pairs(card.rows) do
		local value = row.data and row.data.value or 0
		if (not row.start or now >= row.start) and row.counted ~= value then
			target = target + value - (row.counted or 0)
			row.counted = value
		end
	end
	if target ~= card.to then
		card.from, card.to, card.t0 = CardShown(card, now), target, now
		card.counting = true
	end
	if card.counting then
		local shown = CardShown(card, now)
		card.total:SetText(Money(shown))
		card.counting = shown ~= card.to
	end
end

-- Every frame while the card is up: rows sliding in, the header counting with
-- them, the line draining (held while the mouse is over the card), then the fade out.
local function CardUpdate(card, dt)
	local now = GetTime()
	CountRows(card, now)
	for _, row in pairs(card.rows) do
		if row.start then
			local p = (now - row.start) / ROW_SLIDE
			if p >= 1 then
				row.start = nil
				row:SetAlpha(1)
				PlaceRow(row, 0)
			elseif p < 0 then
				row:SetAlpha(0)
			else
				local e = Anim.EaseOut(p)
				row:SetAlpha(e)
				PlaceRow(row, ROW_DX * (1 - e))
			end
		end
	end
	if card.IsMouseOver and card:IsMouseOver() then
		if card.fade then
			card.fade = nil
			card:SetAlpha(1)
		end
		return
	end
	card.left = card.left - dt
	card.line:SetWidth(math.max(0.01, (WIDTH - 2) * math.max(0, card.left) / card.life))
	if card.left > 0 then
		return
	end
	if Anim.Reduced() then
		ReleaseCard(card)
		return
	end
	card.fade = (card.fade or 0) + dt
	if card.fade >= CARD_FADE then
		ReleaseCard(card)
	else
		card:SetAlpha(1 - card.fade / CARD_FADE)
	end
end

local function NewCard()
	local card = CreateFrame("Frame", nil, frame)
	card:SetWidth(WIDTH)
	card.bg = Solid(card, "BACKGROUND")
	card.bg:SetAllPoints()
	card.edges = Border(card)
	card.name = Text(card, 12)
	card.name:SetPoint("TOPLEFT", card, "TOPLEFT", PAD, -6)
	card.total = Text(card, 12, "RIGHT")
	card.total:SetPoint("TOPRIGHT", card, "TOPRIGHT", -PAD, -6)
	card.name:SetPoint("RIGHT", card.total, "LEFT", -6, 0)
	card.line = Solid(card, "ARTWORK")
	card.line:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
	card.line:SetHeight(CARD_LINE)
	card.rows = {}
	return card
end

-- Lays out the card's rows from Card.Rows, in its order. A row new to the card
-- slides in, ROW_STAGGER after the last one started (or at once if that was
-- longer ago); rows already up move to their new place without a slide.
local function DrawCard(card)
	local now, reduced = GetTime(), Anim.Reduced()
	local list, total = Card.Rows(card.model, ns.db.hud.cardRow)
	local seen = {}
	for i, r in ipairs(list) do
		local key = r.item or r.kind
		seen[key] = true
		local row = card.rows[key]
		local new = row == nil
		if new then
			row = table.remove(rowPool) or NewRow()
			row:SetParent(card)
			card.rows[key] = row
		end
		row:SetWidth(INNER) -- likewise a pooled row
		FillRow(row, r)
		row.y = -(CARD_HEAD + (i - 1) * CARD_ROW)
		if new and not reduced then
			row.start = math.max(now, card.lastStart + ROW_STAGGER)
			card.lastStart = row.start
			row:SetAlpha(0)
			PlaceRow(row, ROW_DX)
		elseif not row.start then
			row:SetAlpha(1)
			PlaceRow(row, 0)
		end
		row:Show()
	end
	for key, row in pairs(card.rows) do
		if not seen[key] then
			-- A row that leaves takes its share off the target.
			local shown = CardShown(card, now)
			card.from, card.to, card.t0 = shown, card.to - (row.counted or 0), now
			card.counting = true
			card.rows[key] = nil
			row:Hide()
			row.start, row.data, row.counted = nil, nil, nil
			rowPool[#rowPool + 1] = row
		end
	end
	card:SetHeight(CARD_HEAD + #list * CARD_ROW + 4 + CARD_LINE)
	-- Rows already in sight count now; the rest as each starts sliding in
	-- (CardUpdate). With reduce motion every row is in sight: the full total at once.
	CountRows(card, now)
	if reduced then
		card.total:SetText(Money(total))
	end
end

-- A boss's loot window opened: a card for `npc` (its creature id) headed `name`.
-- A second window on the same boss keeps its card and starts its time again.
function UI.BossCard(npc, name)
	if not frame or not frame:IsShown() or ns.db.hud.toasts == false or npc == nil then
		return
	end
	local card = FindCard(npc)
	if not card then
		card = table.remove(cardPool) or NewCard()
		card.npc, card.model = npc, Card.New(npc, name)
		card.lastStart = -math.huge
		card.from, card.to, card.t0, card.counting = 0, 0, 0, false
		card.total:SetText("")
		card:SetHeight(CARD_HEAD + 4 + CARD_LINE)
		table.insert(cards, 1, card)
		Stack()
		PaintCard(card)
		card:Show()
		Anim.FadeIn(card, 0.3, 8)
		-- A card whose update throws would throw every frame: it is taken down.
		card:SetScript("OnUpdate", function(self, dt)
			if not ns.Protect(CardUpdate, self, dt) then
				ns.Protect(ReleaseCard, self)
			end
		end)
	end
	card.name:SetText(tostring(name or card.model.name or "?"))
	card.life = CardTime()
	card.left, card.fade = card.life, nil
	card:SetAlpha(1)
	card:SetWidth(WIDTH) -- a pooled card may come from a narrower panel
	card.line:SetWidth(WIDTH - 2)
end

-- A boss item arrived: `item` as given to Run.Loot, `worth` the value of one.
-- Nothing when that boss has no card up.
function UI.CardItem(npc, item, worth, count)
	local card = npc ~= nil and FindCard(npc)
	if not card then
		return
	end
	Card.AddItem(card.model, item, worth or 0, count or item.count or 1)
	DrawCard(card)
end

-- A boss's share of coin just looted, in copper.
function UI.CardCoin(npc, copper)
	local card = npc ~= nil and FindCard(npc)
	if not card or type(copper) ~= "number" or copper <= 0 then
		return
	end
	Card.AddCoin(card.model, copper)
	DrawCard(card)
end

-- A flat bordered button for the window and the settings; PaintButton colours it.
local function FlatButton(parent, label, width, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(width, BUTTON_HEIGHT)
	button.bg = Solid(button, "BACKGROUND")
	button.bg:SetAllPoints()
	button.bg:SetColorTexture(1, 1, 1, 0.06)
	button.edges = Border(button)
	button.hover = button:CreateTexture(nil, "HIGHLIGHT")
	button.hover:SetAllPoints()
	button.text = Text(button, 10, "CENTER")
	button.text:SetPoint("CENTER", 0, 0)
	button.text:SetText(label)
	button:SetScript("OnClick", function(self)
		ns.Protect(onClick, self)
	end)
	return button
end

-- `edge` is the border's colour: the accent unless given (the red-edged button).
local function PaintButton(button, t, edge)
	FillAll(button.edges, edge or t.accent, 0.5)
	Fill(button.hover, t.money.gold, 0.2)
	Ink(button.text, t.text)
end

-- The crest of the window headers: a square texture for the faction emblems and
-- a round-masked one for the neutral gem. PaintCrest shows the theme's.
local function Crest(parent, size)
	local box = CreateFrame("Frame", nil, parent)
	box:SetSize(size, size)
	box.square = box:CreateTexture(nil, "ARTWORK")
	box.square:SetAllPoints()
	box.round = box:CreateTexture(nil, "ARTWORK")
	box.round:SetAllPoints()
	Round(box, box.round)
	return box
end

local function PaintCrest(box, key, t)
	local round = key == "neutral"
	local shown, hidden = round and box.round or box.square, round and box.square or box.round
	shown:SetTexture(t.crest.texture)
	shown:SetTexCoord(unpack(t.crest.coords))
	shown:Show()
	hidden:Hide()
end

-- An "x" in the top right corner; PaintClose gives it the theme's colours.
local function CloseButton(parent, onClick)
	local close = CreateFrame("Button", nil, parent)
	close:SetSize(18, 18)
	close.text = Text(close, 13, "CENTER")
	close.text:SetPoint("CENTER", 0, 1)
	close.text:SetText("x")
	close:SetScript("OnClick", function()
		ns.Protect(onClick)
	end)
	close:SetScript("OnEnter", function(self)
		if self.theme then
			Ink(self.text, self.theme.text)
		end
	end)
	close:SetScript("OnLeave", function(self)
		if self.theme then
			Ink(self.text, self.theme.muted)
		end
	end)
	return close
end

local function PaintClose(close, t)
	close.theme = t
	Ink(close.text, t.muted)
end

-- A strip of tabs standing on `line` (a 1px rule), from `x` along it, each
-- `height` tall. defs: { { key, label } }. PaintTabs marks the one in front.
local function Tabs(parent, line, x, height, defs, onSelect)
	local tabs = {}
	for _, def in ipairs(defs) do
		local tab = CreateFrame("Button", nil, parent)
		tab.key = def.key
		tab.text = Text(tab, 10, "CENTER")
		tab.text:SetPoint("CENTER", 0, 0)
		tab.text:SetText(def.label:upper())
		tab:SetSize(math.floor(tab.text:GetStringWidth() + 0.5) + 24, height)
		tab:SetPoint("BOTTOMLEFT", line, "TOPLEFT", x, 0)
		tab.bg = Solid(tab, "BACKGROUND")
		tab.bg:SetAllPoints()
		tab.line = Solid(tab, "ARTWORK")
		tab.line:SetPoint("BOTTOMLEFT", 8, 0)
		tab.line:SetPoint("BOTTOMRIGHT", -8, 0)
		tab.line:SetHeight(2)
		tab:SetScript("OnClick", function(self)
			ns.Protect(onSelect, self.key)
		end)
		tab:SetScript("OnEnter", function(self)
			if self.theme then
				Ink(self.text, self.theme.text)
			end
		end)
		tab:SetScript("OnLeave", function(self)
			if self.theme then
				Ink(self.text, self.on and self.theme.text or self.theme.muted)
			end
		end)
		tabs[#tabs + 1] = tab
		x = x + tab:GetWidth() + 2
	end
	return tabs
end

local function PaintTabs(tabs, current, t)
	for _, tab in ipairs(tabs) do
		local on = tab.key == current
		tab.on, tab.theme = on, t
		Fill(tab.bg, t.accent, 0.18)
		tab.bg:SetShown(on)
		Fill(tab.line, t.accent2)
		tab.line:SetShown(on)
		Ink(tab.text, on and t.text or t.muted)
	end
end

-- Pools of reusable regions on `owner` (a table with a `pools` field): PoolBegin
-- before a draw, PoolGet for each region the draw needs (made by create(owner)
-- when the pool has none free), PoolFinish to hide the ones not used this time.
-- Everything is hidden up front (PoolGet shows what is used, all within one frame):
-- a draw that throws midway then leaves no stale row showing, whose clicks would
-- act on what it showed last time (an x removing the wrong kit item).
local function PoolBegin(owner)
	for _, pool in pairs(owner.pools) do
		pool.used = 0
		for i = 1, #pool.items do
			pool.items[i]:Hide()
		end
	end
end

local function PoolGet(owner, name, create)
	local pool = owner.pools[name]
	if not pool then
		pool = { items = {}, used = 0 }
		owner.pools[name] = pool
	end
	pool.used = pool.used + 1
	local item = pool.items[pool.used]
	if not item then
		item = create(owner)
		pool.items[pool.used] = item
	end
	item:Show()
	return item
end

local function PoolFinish(owner)
	for _, pool in pairs(owner.pools) do
		for i = pool.used + 1, #pool.items do
			pool.items[i]:Hide()
		end
	end
end

-- A scrolling list's thumb and mouse wheel. `pane` has `scroll` (the ScrollFrame),
-- `thumb` (a texture), `height` (its content's height) and `view` (what shows).
local function Thumb(pane)
	local view = pane.view
	local range = math.max(0, pane.height - view)
	if range <= 0 then
		pane.thumb:Hide()
		return
	end
	local size = math.max(16, view * view / pane.height)
	local at = math.min(pane.scroll:GetVerticalScroll() or 0, range)
	pane.thumb:SetHeight(size)
	pane.thumb:ClearAllPoints()
	pane.thumb:SetPoint("TOPLEFT", pane.scroll, "TOPRIGHT", pane.thumbX or 5, -(view - size) * at / range)
	pane.thumb:Show()
end

local function Wheel(pane, delta, step)
	local range = math.max(0, pane.height - pane.view)
	local at = (pane.scroll:GetVerticalScroll() or 0) - delta * step
	pane.scroll:SetVerticalScroll(math.min(math.max(at, 0), range))
	Thumb(pane)
end

-- The builders src/Window.lua and src/Settings.lua share, so the frames draw alike.
UI.Kit = {
	ARROW_UP = "Interface\\Buttons\\Arrow-Up-Up", ARROW_DOWN = "Interface\\Buttons\\Arrow-Down-Up",
	PoolBegin = PoolBegin, PoolGet = PoolGet, PoolFinish = PoolFinish, Thumb = Thumb, Wheel = Wheel,
	FONT = FONT, Text = Text, Solid = Solid, Ink = Ink, Fill = Fill, FillAll = FillAll, Code = Code,
	Border = Border, Round = Round, Faded = Faded, QualityColour = QualityColour,
	FlatButton = FlatButton, PaintButton = PaintButton, Crest = Crest, PaintCrest = PaintCrest,
	CloseButton = CloseButton, PaintClose = PaintClose, Tabs = Tabs, PaintTabs = PaintTabs,
}

--------------------------------------------------------------------------
-- The frame
--------------------------------------------------------------------------

-- Cheers for each Career milestone passed (src/Career.lua): a chat line, and the
-- level-up sound when sounds are on. Checked with the panel's slow rebuild, but
-- only after a change to the save (db.rev) or while a session is live, whose
-- farming hours move with the clock: idle, nothing can have been passed.
local checkedRev

local function CheckMilestones(now)
	local db = ns.db
	if type(db.runs) ~= "table" then
		return
	end
	local live = db.session ~= nil and db.lastAt ~= nil and now - db.lastAt <= Run.SESSION_GAP
	local rev = db.rev or 0
	if not live and checkedRev == rev then
		return
	end
	checkedRev = rev
	db.career = db.career or {}
	db.career.milestones = db.career.milestones or {}
	local c = ns.Career.Compute(db, now, { quick = true })
	for _, passed in ipairs(ns.Career.Passed(db.career.milestones, c)) do
		local label = View.MilestoneLabel(passed.key, passed.level)
		ns.Debug("milestone", passed.key, passed.level)
		ns.Print("Milestone: " .. label .. "!")
		ns.Sound.Play("milestone")
	end
end

local DING_LATE = 5 -- seconds after nextAt past which a freed slot is not announced

-- The open run's landing moment (src/Landing.lua), or nil. Checked on each rebuild,
-- so it plays only while the panel shows; run.landed keeps it from playing twice.
local function CheckLanding(now)
	local db = ns.db
	if not db.open then
		return nil
	end
	-- The character as Run.Enter keeps it in run.char: never land on the alt.
	local char = ns.Plain(ns.Call(UnitName, "player"))
	local moment = ns.Landing.Check(db, now, ns.Data.Route(db, Run.Dungeon(db.open)), char)
	if moment then
		ns.Debug("run", db.open.id, "landed, tier", moment.tier)
	end
	return moment
end

local LANDING_TEXT = {
	[0] = function(m) return Money(m.value) end,
	[1] = function(m) return "+" .. Money(m.value - (m.avg or 0)) .. " over avg" end,
	[2] = function(m) return "Session best " .. Money(m.value) end,
	[3] = function(m) return "Richest run " .. Money(m.value) end,
}

-- The session's kickoff ribbon, once a session (saved, so a reload never replays it),
-- when the player is in the instance for the session's first run.
local function CheckKickoff(k)
	local db = ns.db
	if not k or not db.session or db.session.kicked or not (db.open and db.open.inside) then
		return
	end
	db.session.kicked = true
	ns.Changed(db)
	ns.Debug("session", db.session.id, "kickoff")
	UI.Ribbon({ text = k.title, hold = KICKOFF_HOLD })
end

-- Plays a landing moment on the graph strip (when it shows).
local function PlayLanding(moment)
	if w.chart and w.graph and w.graph:IsShown() then
		w.chart:Land(moment.tier, LANDING_TEXT[moment.tier](moment))
	end
	if moment.tier == 3 then
		local was = moment.was
		UI.Ribbon({ text = "RICHEST RUN", detail = was and was > 0 and "was " .. Money(was) or nil, hold = 4, big = true })
	end
end

-- Builds the panel's model and the graph's (the slow part: the stats run each time)
-- and draws them.
local function Rebuild(now)
	-- Whichever rebuild first sees the capped wait over says so, once per nextAt;
	-- more than a few seconds late (the panel was hidden) it stays quiet.
	local prev = model and model.lockout and model.lockout.nextAt
	-- Before the graph's model, which stars the landed run (point.best).
	local landing = CheckLanding(now)
	-- With no run open, the cap shown is the logged-in character's.
	model = View.Panel(ns.db, now, ns.Call(UnitName, "player"), ns.Tracker.Outdoors())
	graph = View.Graph(ns.db, now, nil, true, ns.db.hud.graphAll)
	if model.ghost and not graph.empty then
		graph.ghost = model.ghost
	end
	Draw(model, now)
	CheckKickoff(model.kickoff)
	if landing then
		PlayLanding(landing)
	end
	if prev and now >= prev and last.freed ~= prev then
		last.freed = prev
		if now - prev >= DING_LATE then
			return
		end
		if not Anim.Reduced() then
			local c = theme.accent2
			Anim.Flash(w.pipFlash, c[1] * 0.6, c[2] * 0.6, c[3] * 0.6)
		end
	end
end

-- The once-a-second rewrite: the timer or the countdown, the rhythm bar and
-- the draining pip.
local function Second(now)
	local run, p = Farm.Focus(ns.db, ns.Tracker.Outdoors()), model
	if not p then
		return
	end
	if p.countdown and p.lockout.nextAt then
		DrawCountdown(p.lockout.nextAt, now)
	elseif run and p.runID == run.id then
		SetTimer(ns.Duration(Run.Time(run, now)))
	elseif p.zoneAt then
		SetTimer(ns.Duration(now - p.zoneAt))
	end
	if run and p.runID == run.id and p.rhythm and type(run.startAt) == "number"
		and not (p.lockout and p.lockout.capped) then
		DrawRhythm((now - run.startAt) / Lockout.RHYTHM)
	end
	if drainAt then
		PipFill(w.pip[1], (drainAt - now) / Lockout.WINDOW)
	end
end

local function Tick(elapsed)
	local now = ns.Now()
	RibbonStep(now)
	local nextAt = model and model.lockout and model.lockout.nextAt
	if Run.CloseStale(ns.db, now) then
		elapsed.full = 0
		UI.Refresh()
	elseif nextAt and now >= nextAt then
		elapsed.full = 0
		Rebuild(now)
	elseif elapsed.full >= FULL_REFRESH then
		-- Only the panel: the window is refreshed on changes, not on a timer.
		elapsed.full = 0
		Rebuild(now)
		CheckMilestones(now)
	else
		Second(now)
	end
end

local function Build()
	frame = CreateFrame("Frame", "StackinHUD", UIParent)
	frame:SetSize(WIDTH, HEADER + 4)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", DragStart)
	frame:SetScript("OnDragStop", DragStop)

	w.bg = Solid(frame, "BACKGROUND")
	w.bg:SetAllPoints()
	-- The border sits on its own frame so the loot pulse can dim and lift it.
	w.edge = CreateFrame("Frame", nil, frame)
	w.edge:SetAllPoints()
	w.edges = Border(w.edge)
	BuildHeader()

	local body = CreateFrame("Frame", nil, frame)
	body:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(HEADER + 3))
	body:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(HEADER + 3))
	body:SetHeight(BODY_FULL)
	w.body = body
	BuildRate(body)
	BuildRun(body)
	BuildGraph(body)
	for i = 1, 3 do
		chips[i] = BuildChip()
	end
	BuildToast()
	BuildGrip()
	ShowGrip()
	ApplyWidth(ns.db.hud.width)

	-- Once a second: the timer, and now and then a full rebuild.
	local since, elapsed = 0, { full = 0 }
	frame:SetScript("OnUpdate", function(_, dt)
		since = since + dt
		if since >= 1 then
			elapsed.full = elapsed.full + since
			since = 0
			ns.Protect(Tick, elapsed)
		end
	end)

	Paint()
	frame:SetScale(View.Scale(ns.db.hud.scale))
	Place()
end

-- Rebuilds the panel's model (and the graph's) and draws it now.
function Redraw()
	if not frame or not frame:IsShown() then
		return
	end
	Rebuild(ns.Now())
end

-- On every tracked change: the window and the panel each gather a burst of
-- them into one rebuild. Nothing while the panel is hidden.
function UI.Refresh()
	ns.Window.Refresh()
	if pending or not frame or not frame:IsShown() then
		return
	end
	pending = true
	ns.After(COALESCE, function()
		pending = false
		Redraw()
	end)
end

-- Repaints the panel, the window and the settings in the chosen theme, each
-- fading in over 0.3 s.
function UI.ApplyTheme()
	-- Each protected: one surface that fails to repaint must not leave the others
	-- in the old theme.
	ns.Protect(ns.Window.ApplyTheme)
	ns.Protect(ns.Settings.ApplyTheme)
	if not frame then
		return
	end
	ns.Protect(Paint)
	ns.Window.Refresh()
	ns.Protect(Redraw)
	if frame:IsShown() then
		Anim.FadeIn(frame, 0.3, 0)
	end
end

-- Queues a ribbon: { text, detail, hold, big }. Dropped (not kept for later) while
-- "Ribbons" is off or the panel is not showing.
function UI.Ribbon(r)
	if ns.db.hud.ribbons == false or not frame or not frame:IsShown() then
		return
	end
	Ribbon.Push(ribbons, r)
	RibbonStep(ns.Now())
end

function UI.Show()
	if not frame then
		Build()
	end
	ns.db.hud.shown = true
	frame:Show()
	ApplyMouse()
	ns.Window.Refresh()
	Redraw()
	QueueFlush()
end

function UI.Hide()
	ns.db.hud.shown = false
	if frame then
		frame:Hide()
	end
end

function UI.Toggle()
	if frame and frame:IsShown() then
		UI.Hide()
	else
		UI.Show()
	end
end

function UI.ResetPosition()
	ns.db.hud.rx, ns.db.hud.ry = ns.defaults.hud.rx, ns.defaults.hud.ry
	if frame then
		Place()
	end
end
