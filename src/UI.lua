local _, ns = ...

-- The glance panel: four lines and a graph, about 270 px wide, that stay on screen while farming.
--   1. crest, "RUN n" (the crest is the brand), five instance-cap pips, the run timer (a
--      tick once cleared) and four icon buttons. A pip is filled for each instance entered
--      this hour; the oldest drains from the top as its hour runs out, and hovering the pips
--      lists them. Under the header the 2 px rule is a 12:00 rhythm bar while a run is open:
--      it fills over one slot of the cap (Lockout.RHYTHM) up to a tick at its right end.
--      When capped the pips and the rule turn amber, and with no run under way the timer
--      becomes "next m:ss", the wait for the oldest slot to free; when it frees the panel
--      rebuilds, the pips flash (not with reduce motion) and the coin sound plays;
--   2. the session's gold per hour, large, and its change against the all-time rate;
--   3. this run's gold ("est" when auction prices raised it) and the last split;
--   4. a bar of this run's gold by source, with a legend; hovering it lists each source;
--   5. a 46 px strip of gold per run (View.Graph, drawn by src/Chart.lua's "mini" style):
--      the last 12 runs, or the whole session through the small switch at its top-left,
--      and under it a 12 px tab that folds the strip away. Both choices are saved
--      (db.hud.graphAll, db.hud.graph). The strip shows from two points on; the tab is
--      always the last row, and nothing of either shows before the first run.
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

local Run, View, Theme, Anim, Stats, Lockout = ns.Run, ns.View, ns.Theme, ns.Anim, ns.Stats, ns.Lockout

local UI = {}
ns.UI = UI

local WIDTH, PAD, HEADER = 268, 9, 22
local INNER = WIDTH - PAD * 2      -- the bar's width
local ICON, BAR_HEIGHT = 14, 7
local BODY_FULL, BODY_RATE = 86, 38 -- body height with a run open, and with only the rate
local GRAPH, FOLD = 46, 12         -- the graph strip's height and the fold tab's
local PIP, PIP_GAP = 6, 2          -- an instance-cap pip's size and the gap between two
local INNER_RULE = WIDTH - 2       -- the header rule's width (the rhythm bar)
local AMBER = { 1, 0.70, 0.28 }    -- capped: the pips, the rule and the countdown
local BUTTON_HEIGHT = 18
local TWEEN, TOAST_TIME = 0.45, 4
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
local pending                      -- a coalesced rebuild is waiting
local Redraw                       -- rebuilds and draws the panel now (defined with the frame)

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
local function Sweep(band, distance, seconds)
	local ok, ag = pcall(function()
		local g = band:CreateAnimationGroup()
		local move = g:CreateAnimation("Translation")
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

local function DragStart()
	if not ns.db.hud.locked then
		frame:StartMoving()
	end
end

local function DragStop()
	frame:StopMovingOrSizing()
	local right, top = frame:GetRight(), frame:GetTop()
	local px, py = UIParent:GetCenter()
	if right and top and px then
		ns.db.hud.rx = math.floor(right - px + 0.5)
		ns.db.hud.ry = math.floor(top - py + 0.5)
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

function UI.SetLocked(locked)
	ns.db.hud.locked = locked and true or false
	if frame and locked then
		frame:StopMovingOrSizing()
	end
end

function UI.SetClickThrough(on)
	ns.db.hud.clickThrough = on and true or false
	if frame then
		ApplyMouse()
	end
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

-- The instance cap's tooltip, from View.Panel's lockout.tip.
local function PipsTooltip(owner)
	local lockout = model and model.lockout
	if not lockout then
		return
	end
	local tip, m = lockout.tip, theme.muted
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
	GameTooltip:SetText(tip.title, theme.text[1], theme.text[2], theme.text[3])
	for _, line in ipairs(tip.lines) do
		GameTooltip:AddDoubleLine(line.left, line.right, 1, 1, 1, m[1], m[2], m[3])
	end
	if tip.foot then
		local c = lockout.capped and AMBER or m
		GameTooltip:AddLine(tip.foot, c[1], c[2], c[3])
	end
	GameTooltip:Show()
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
	end)
	pips:SetScript("OnLeave", function()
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
	-- The new-session flag, the window's "Start new session": the first click arms it
	-- (lit, and the tooltip says so), a second within ARM_TIME seconds ends the session,
	-- so a stray click mid-farm does nothing.
	local armedUntil = 0
	local function Arm(on)
		local flag = w.newSession
		armedUntil = on and GetTime() + ARM_TIME or 0
		if on then
			flag.icon:SetVertexColor(AMBER[1], AMBER[2], AMBER[3])
		else
			flag.icon:SetVertexColor(1, 1, 1)
		end
		if GameTooltip:IsOwned(flag) then
			flag:GetScript("OnEnter")(flag) -- the tooltip follows
		end
	end
	w.newSession = IconButton(FLAG, "", function()
		if GetTime() < armedUntil then
			Arm(false)
			ns.Window.NewSession()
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
	w.newSession:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		if GetTime() < armedUntil then
			GameTooltip:SetText("Click again to start a new session", 1, 0.82, 0)
		else
			GameTooltip:SetText("Start new session", 1, 1, 1)
			GameTooltip:AddLine("Ends this session; your next run starts a new one. Nothing is deleted."
				.. " Click twice: once to arm, again to confirm.", nil, nil, nil, true)
		end
		GameTooltip:Show()
	end)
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
	w.split = Text(run, 11, "RIGHT")
	w.split:SetPoint("RIGHT", run, "RIGHT", -PAD, 0)
	w.splitFlash = Solid(run, "ARTWORK")
	w.splitFlash:SetPoint("TOPLEFT", w.split, "TOPLEFT", -4, 2)
	w.splitFlash:SetPoint("BOTTOMRIGHT", w.split, "BOTTOMRIGHT", 4, -2)
	w.splitFlash:SetAlpha(0)

	-- Line 4: the source bar, its shine and the legend.
	local bar = CreateFrame("Frame", nil, body)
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
	w.bar = bar
	w.barBg = Solid(bar, "BACKGROUND")
	w.barBg:SetAllPoints()
	w.barBg:SetColorTexture(1, 1, 1, 0.06)
	w.segs = {}
	w.shine = Shine(bar, 50, BAR_HEIGHT, 0.45)
	w.shine:SetPoint("RIGHT", bar, "LEFT")
	w.shineAnim = Sweep(w.shine, INNER + 50, 0.9)
	w.legend = {}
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

	Ink(w.title, theme.muted)
	Ink(w.rate, theme.text)
	Ink(w.per, theme.muted)
	Ink(w.runLabel, theme.muted)
	Ink(w.runGold, theme.text)
	Ink(w.est, theme.muted)
	Ink(w.split, theme.text)
	Fill(w.graphRule, theme.accent, 0.2)
	Fill(w.fold.rule, theme.accent, 0.2)
	Ink(w.graphSwitch.text, theme.muted)
	TintFold(theme.muted)
	for _, chip in ipairs(chips) do
		FillAll(chip.edges, theme.accent2, 0.6)
	end
	Anim.Gradient(w.toast.bg, "VERTICAL", Faded(theme.bg, 0.94), Faded(theme.panel, 0.94))
end

-- Segment widths from the values, rounded so they meet edge to edge.
local function DrawBar(bar)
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
			Fill(tex, theme.bar[seg.colourKey] or theme.bar.other)
			tex:Show()
		else
			tex:Hide()
		end
		x = right
	end
	for i = #bar + 1, #w.segs do
		w.segs[i]:Hide()
	end

	-- The legend: a dot and the source's key, as many as fit on one line.
	local left = 0
	for i, seg in ipairs(bar) do
		local item = w.legend[i]
		if not item then
			item = { dot = Solid(w.body, "ARTWORK"), text = Text(w.body, 9) }
			item.dot:SetSize(6, 6)
			w.legend[i] = item
		end
		item.text:SetText(LEGEND[seg.key] or seg.label or seg.key)
		local width = 6 + 3 + item.text:GetStringWidth() + 8
		local fits = left + width - 8 <= INNER
		item.dot:SetShown(fits)
		item.text:SetShown(fits)
		if fits then
			item.dot:ClearAllPoints()
			item.dot:SetPoint("TOPLEFT", w.bar, "BOTTOMLEFT", left, -6)
			item.text:ClearAllPoints()
			item.text:SetPoint("LEFT", item.dot, "RIGHT", 3, 0)
			Fill(item.dot, theme.bar[seg.colourKey] or theme.bar.other)
			Ink(item.text, theme.muted)
		end
		left = left + width
	end
	for i = #bar + 1, #w.legend do
		w.legend[i].dot:Hide()
		w.legend[i].text:Hide()
	end
end

-- Counts a money figure from what was shown to the new value.
local function CountUp(fs, key, value)
	if value == nil then
		last[key] = nil
		-- Through Anim.Tween so a count still running cannot overwrite the dash.
		Anim.Tween(fs, 0, 0, 0, function()
			return "-"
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
		last.split = nil
		return
	end
	local muted = Code(theme.muted)
	local text = muted .. split.name .. "|r " .. (split.best and (muted .. "best|r ") or "") .. split.at
	if split.delta then
		text = text .. " " .. Code(split.ahead and theme.pos or theme.neg) .. split.delta .. "|r"
	end
	w.split:SetText(text)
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
	local shown = on and g and not g.empty and #g.points >= 2 or false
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
local function DrawPips(lockout, now)
	drainAt = nil
	w.pips:SetShown(lockout ~= nil)
	if not lockout then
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
	w.ruleFill:SetWidth(width)
	Fill(w.ruleFill, rhythm < 1 and theme.accent or theme.muted)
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

-- "next m:ss" in amber in the timer's place, until the oldest slot frees.
local function DrawCountdown(nextAt, now)
	w.timer:SetText("next " .. ns.Duration(math.max(nextAt - now, 0)))
	Ink(w.timer, AMBER)
end

local function Draw(p, now)
	DrawPips(p.lockout, now)
	DrawRule(p)
	if p.empty then
		w.title:SetText("Waiting for a run")
		w.timer:SetText("")
		SetTick(false)
		w.body:Hide()
		w.chart:Clear()
		w.graph:Hide()
		w.fold:Hide()
		frame:SetHeight(HEADER + 4)
		return
	end
	w.body:Show()
	CountUp(w.rate, "rate", p.perHourValue)
	if p.delta and p.delta.flat then
		w.delta:SetText(p.delta.pct .. " vs avg")
		Ink(w.delta, theme.text)
		w.arrow:Hide()
	elseif p.delta then
		local c = p.delta.up and theme.pos or theme.neg
		w.delta:SetText(p.delta.pct .. " vs avg")
		Ink(w.delta, c)
		w.arrow:SetTexture(p.delta.up and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
		w.arrow:SetVertexColor(c[1], c[2], c[3])
		w.arrow:Show()
	else
		w.delta:SetText("")
		w.arrow:Hide()
	end

	if not p.runID then
		w.title:SetText("SESSION")
		if p.countdown then
			DrawCountdown(p.lockout.nextAt, now)
		else
			w.timer:SetText("")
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
	if p.countdown then
		DrawCountdown(p.lockout.nextAt, now)
		SetTick(false)
	else
		w.timer:SetText(p.timer)
		Ink(w.timer, p.cleared and theme.pos or theme.text)
		SetTick(p.cleared)
	end
	CountUp(w.runGold, "run", p.runValue)
	w.est:SetShown(p.est)
	DrawSplit(p)
	DrawBar(p.bar or {})
	w.body:SetHeight(BODY_FULL)
	frame:SetHeight(HEADER + 3 + BODY_FULL + DrawGraph())
end

-- The bar's tooltip: each source's gold and share, then the vendor-only total.
function UI.BarTooltip(owner)
	local p = model
	if not p or not p.runID then
		return
	end
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
	GameTooltip:SetText("This run by source", theme.text[1], theme.text[2], theme.text[3])
	for _, seg in ipairs(p.bar or {}) do
		local c = theme.bar[seg.colourKey] or theme.bar.other
		GameTooltip:AddDoubleLine(seg.label, seg.gold .. "  " .. seg.pct, c[1], c[2], c[3], 1, 1, 1)
	end
	local m = theme.muted
	GameTooltip:AddDoubleLine("Vendor only", p.vendorOnly, m[1], m[2], m[3], 1, 1, 1)
	if p.est then
		GameTooltip:AddLine("Includes auction prices (est)", m[1], m[2], m[3])
	end
	GameTooltip:Show()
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
	Ink(chip.text, theme.bar[shown.key] or theme.bar.other)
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

-- Gold just gained: `key` is the source (a Stats.BUCKETS key), `amount` copper.
-- A burst of fast loot becomes one chip; what is held shows from the ticker.
function UI.Gained(key, amount)
	if not frame or not frame:IsShown() or type(amount) ~= "number" or amount <= 0 then
		return
	end
	local shown = Anim.Merge(chipState, GetTime(), amount, key)
	if shown then
		ShowChip(shown)
	end
end

local function Flush()
	if not frame or not frame:IsShown() then
		return
	end
	local shown = Anim.Flush(chipState, GetTime())
	if shown then
		ShowChip(shown)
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
-- level-up sound when sounds are on. Checked with the panel's slow rebuild.
local function CheckMilestones(now)
	local db = ns.db
	if type(db.runs) ~= "table" then
		return
	end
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

-- Builds the panel's model and the graph's (the slow part: the stats run each time)
-- and draws them.
local function Rebuild(now)
	-- Whichever rebuild first sees the capped wait over says so, once per nextAt;
	-- more than a few seconds late (the panel was hidden) it stays quiet.
	local prev = model and model.lockout and model.lockout.nextAt
	-- With no run open, the cap shown is the logged-in character's.
	model = View.Panel(ns.db, now, ns.Call(UnitName, "player"))
	graph = View.Graph(ns.db, now, nil, true, ns.db.hud.graphAll)
	Draw(model, now)
	if prev and now >= prev and last.freed ~= prev then
		last.freed = prev
		if now - prev >= DING_LATE then
			return
		end
		if not Anim.Reduced() then
			local c = theme.accent2
			Anim.Flash(w.pipFlash, c[1] * 0.6, c[2] * 0.6, c[3] * 0.6)
		end
		if ns.db.sounds.on then
			ns.Sound.Play("coin")
		end
	end
end

-- The once-a-second rewrite: the timer or the countdown, the rhythm bar and
-- the draining pip.
local function Second(now)
	local run, p = ns.db.open, model
	if not p then
		return
	end
	if p.countdown and p.lockout.nextAt then
		DrawCountdown(p.lockout.nextAt, now)
	elseif run and p.runID == run.id then
		w.timer:SetText(ns.Duration(Run.Time(run, now)))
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
	frame = CreateFrame("Frame", "MaraFarmerHUD", UIParent)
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
	C_Timer.NewTicker(Anim.CHIP_GAP, function()
		ns.Protect(Flush)
	end)

	Paint()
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

function UI.Show()
	if not frame then
		Build()
	end
	ns.db.hud.shown = true
	frame:Show()
	ApplyMouse()
	ns.Window.Refresh()
	Redraw()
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
