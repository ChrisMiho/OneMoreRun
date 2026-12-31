local _, ns = ...

-- The gold-per-run graph, drawn from View.Graph's model: a smooth glowing curve, a
-- gradient fill under it, a green / red band between it and the dashed average,
-- point markers, hover and a draw-in. Two styles: "full" (the window's Overview)
-- and "mini" (the panel's strip). Game calls only, so it is proven in game only.
--
-- The client has no paths or gradients along a shape, so the curve is short line
-- segments (Graph.Smooth samples it) and every area is thin columns, each as tall as
-- the curve above it (Graph.YAt). A second, wider, faint pass of segments behind the
-- line stands in for the glow.
--
-- Every region comes from pools (UI.Kit's) that each draw reuses; the ones a draw
-- does not use are hidden. A redraw happens every 0.5 s while looting, so a draw
-- without `animate` shows everything at once and builds nothing new, and one that
-- would draw what is already there (Chart:Signature) skips the layout. With
-- `animate` (the window opening, switching to Overview or to another session, a new
-- point, the panel's switch flipped; not the panel strip unfolding) and motion
-- allowed, an OnUpdate reveals segments, columns and points left to right over
-- DRAW_IN seconds. A draw without `animate` during it carries the reveal on from
-- where it was; a new animated draw starts it over.
--
-- The mini style draws a live run (View.Graph's g.live) apart from the base draw:
-- the base stops at the last closed point and a second set of pools (self.layer)
-- holds the open span and tip, so each frame of the tip's spring re-lays only those.
-- The tip springs to each new value and the plot's range eases to a new top; both
-- persist across the panel's redraws (see "The live run" below). Gains throw sparks
-- and a "+gold" tag (Chart:Gain), and reaching the average once per run turns the tip
-- green with a glint along the average line. A separate ticker frame runs these and
-- drops its OnUpdate as soon as nothing moves. A reveal snaps them and shows the live
-- layer when it reaches the last closed point. The full style has no live layer.
--
-- A session's first run has no point before it, so on its own it would show no strip.
-- Then the panel passes the previous session's graph as g.ghost: the mini style draws
-- it as a faint dashed line labelled "last session" (self.ghost, a third set of pools
-- on the same frame, under the curve), widens the plot's range to cover both, and
-- puts the open run's tip at the right edge, its span climbing from the bottom-left
-- corner. When a draw comes without a ghost the ticker fades the old one out over
-- GHOST_FADE seconds (with reduce motion it goes at once).
--
-- When the open run lands (src/Landing.lua) the same ticker plays its moment at the
-- tip (Chart:Land): a gold ring for over average, a star burst with rays for session
-- best and richest run, and a tag for every tier. The session's richest run keeps a
-- gold four-point sparkle (point.best), drawn from lines so it never reads as the
-- epic STAR icon; on a point with both the epic star moves up above the sparkle.
--
-- The full style thins its labels when points crowd: an x-axis label on every k-th
-- point counted back from the last, so the widest fits, and the gold over ordinary
-- points only when there is MONEY_ROOM between points (spikes, epics, capped points
-- and the last keep theirs; the tooltip has the rest).

local Graph, Theme, Anim = ns.Graph, ns.Theme, ns.Anim

local Chart = {}
Chart.__index = Chart
ns.Chart = Chart

local STYLE = {
	full = { L = 30, R = 18, T = 26, B = 16, line = 2, glow = 6 },
	-- R = the label's right gutter (LABEL_EDGE) + the widest label ("999g 99s" at 10 pt,
	-- about 52 px) + a gap of 6 + the sparkle's arm (BEST_ARM, 7): the last gold label
	-- never touches the marker, the live tip or the strip's edge.
	mini = { L = 9, R = 72, T = 8, B = 6, line = 2, glow = 6 },
}
local LABEL_EDGE = 6         -- px between the mini strip's right edge and the last gold label
local STEPS = 8          -- curve samples per span between points
local COLUMN = 2         -- fill column width, px
local DASH, GAP = 3, 4   -- the average line
local SLIVER = 1e-6       -- px: a dash or a piece shorter than this is done
local MINI_DOTS = 12     -- the mini style leaves plain dots out past this many points
local DRAW_IN = 1.1      -- seconds
local RELAYOUT_HZ = 20   -- most whole-strip layouts a second while the mini plot rescales
local MONEY_ROOM = 38    -- px between points below which ordinary gold labels go (full)
local AXIS_GAP = 6       -- px kept clear between two x-axis labels (full)
local WHITE = { 1, 1, 1 }
local COLOUR = { colour = true } -- ns.Gold: coloured g / s / c, as View's money
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local BEST_ARM = 7       -- px, the session-best sparkle's long arm (mini)
local GHOST_ALPHA = 0.35 -- the "last session" ghost line (mini)
local GHOST_FADE = 0.8   -- seconds the ghost takes to fade once the session has its own graph

local function Kit()
	return ns.UI.Kit -- UI.lua loads after this file
end

local function CurrentTheme()
	return Theme.Get(Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player")))
end

-- The accent washed towards white, for plain dots and the curve's highlights.
local function Light(c)
	return { c[1] + (1 - c[1]) * 0.7, c[2] + (1 - c[2]) * 0.7, c[3] + (1 - c[3]) * 0.7 }
end

local function Epic()
	return { Kit().QualityColour(Graph.EPIC) }
end

--------------------------------------------------------------------------
-- Pools
--------------------------------------------------------------------------

local function Maker(layer, round)
	return function(chart)
		local tex = Kit().Solid(chart.frame, layer)
		if round then
			Kit().Round(chart.frame, tex)
		end
		return tex
	end
end

local NEW = {
	grid = Maker("BACKGROUND"),
	fill = Maker("BORDER"),
	band = Maker("BORDER"),
	dash = Maker("ARTWORK"),
	disc = Maker("OVERLAY", true),
	pulse = Maker("OVERLAY", true),
	icon = function(chart)
		return chart.frame:CreateTexture(nil, "OVERLAY")
	end,
	line = function(chart)
		return chart.frame:CreateLine(nil, "ARTWORK")
	end,
	text = function(chart)
		return Kit().Text(chart.frame, 9, "CENTER")
	end,
	hit = function(chart)
		local hit = CreateFrame("Frame", nil, chart.frame)
		hit.chart = chart
		hit:EnableMouse(chart.mouse)
		-- Only the window's pane scrolls; over the panel strip the wheel stays the camera's.
		hit:EnableMouseWheel(chart.style == "full" and chart.mouse)
		hit:SetScript("OnEnter", function(self)
			ns.Protect(self.chart.Hover, self.chart, self.index)
		end)
		hit:SetScript("OnLeave", function(self)
			self.chart:Unhover()
			if GameTooltip:IsOwned(self) then
				GameTooltip:Hide()
			end
		end)
		-- Pass the wheel on to the first ancestor that scrolls (the window's pane).
		hit:SetScript("OnMouseWheel", function(self, delta)
			local f = self.chart.frame:GetParent()
			while f do
				local wheel = f:GetScript("OnMouseWheel")
				if wheel then
					wheel(f, delta)
					return
				end
				f = f:GetParent()
			end
		end)
		return hit
	end,
}

function Chart:Get(pool)
	return Kit().PoolGet(self, pool, NEW[pool])
end

-- Remembers `region` for the draw-in, shown once the reveal passes x.
function Chart:Reveal(x, region)
	self.reveal[#self.reveal + 1] = { x = x, region = region }
	return region
end

-- `region` with its top-left at (x, y), y counted down from the frame's top.
function Chart:Box(region, x, y, w, h)
	region:ClearAllPoints()
	region:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -y)
	region:SetSize(math.max(w, 0.1), math.max(h, 0.1))
	return region
end

-- A square of `size` centred on (x, y).
function Chart:Centre(region, x, y, size)
	region:ClearAllPoints()
	region:SetPoint("CENTER", self.frame, "TOPLEFT", x, -y)
	region:SetSize(size, size)
	return region
end

function Chart:Disc(x, y, size, c, alpha, sub, pool)
	local disc = self:Centre(self:Get(pool or "disc"), x, y, size)
	disc:SetDrawLayer("OVERLAY", sub)
	Kit().Fill(disc, c, alpha)
	return disc
end

-- `text` at `size`, anchored by `anchor` at (x, y).
function Chart:Label(text, x, y, size, c, anchor, alpha)
	local fs = self:Get("text")
	fs:SetFont(Kit().FONT, size)
	fs:SetJustifyH("CENTER")
	fs:ClearAllPoints()
	fs:SetPoint(anchor or "CENTER", self.frame, "TOPLEFT", x, -y)
	fs:SetText(text)
	Kit().Ink(fs, c, alpha)
	fs:SetAlpha(1)
	return fs
end

function Chart:Icon(path, x, y, size, c)
	local icon = self:Centre(self:Get("icon"), x, y, size)
	icon:SetTexture(path)
	icon:SetDesaturated(path == STAR)
	icon:SetVertexColor(c[1], c[2], c[3])
	return icon
end

function Chart:Segment(a, b, thickness, c, alpha, sub)
	local line = self:Get("line")
	line:SetDrawLayer("ARTWORK", sub)
	line:SetThickness(thickness)
	line:SetColorTexture(c[1], c[2], c[3], alpha)
	line:SetStartPoint("TOPLEFT", a[1], -a[2])
	line:SetEndPoint("TOPLEFT", b[1], -b[2])
	return self:Reveal(a[1], line)
end

-- The session-best sparkle: a long + and a short x, `size` the long arm, turned by
-- `rot` radians. Each entry is { dx, dy, thickness }: a line through the centre.
local function Arms(size, rot)
	local list = {}
	for k = 0, 1 do
		local a = rot + k * math.pi / 2
		list[#list + 1] = { math.cos(a) * size, math.sin(a) * size, 1.5 }
	end
	for k = 0, 1 do
		local a = rot + math.pi / 4 + k * math.pi / 2
		list[#list + 1] = { math.cos(a) * size * 0.45, math.sin(a) * size * 0.45, 1 }
	end
	return list
end

-- Puts a line from (x - dx, y - dy) to (x + dx, y + dy).
local function Across(line, x, y, dx, dy, thickness, c, alpha)
	line:SetThickness(thickness)
	line:SetColorTexture(c[1], c[2], c[3], alpha)
	line:SetStartPoint("TOPLEFT", x - dx, -(y - dy))
	line:SetEndPoint("TOPLEFT", x + dx, -(y + dy))
end

-- The star that stays on the session's richest run: a soft gold glow and the
-- sparkle over it, under the point's dot.
function Chart:Best(x, y, coin)
	self:Reveal(x, self:Disc(x, y, 11, coin, 0.3, 0))
	for _, arm in ipairs(Arms(BEST_ARM, 0)) do
		local line = self:Get("line")
		line:SetDrawLayer("OVERLAY", 2)
		Across(line, x, y, arm[1], arm[2], arm[3], coin, 1)
		self:Reveal(x, line)
	end
end

-- The open point's ring breathes on a loop; nothing else pulses, so a pooled ring
-- that is not used this draw is stopped.
local function Breathe(tex)
	local ag = tex.mfPulse
	if Anim.Reduced() then
		if ag then ag:Stop() end
		return
	end
	if ag and ag:IsPlaying() then
		return
	end
	Anim.Pulse(tex)
	if tex.mfPulse then
		tex.mfPulse:SetLooping("REPEAT")
	end
end

function Chart:StopPulses(from)
	local pool = self.pools.pulse
	for i = from, pool and #pool.items or 0 do
		local ag = pool.items[i].mfPulse
		if ag then ag:Stop() end
	end
end

--------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------

-- Two faint gridlines with their gold, and a faint line up from each point (full).
function Chart:Grid(g, y, width, base, xy, theme)
	local s = self.s
	local pad = (g.hi - g.lo) * Graph.PAD / (1 + 2 * Graph.PAD)
	for _, value in ipairs({ g.lo + pad * 0.5, g.hi - pad * 0.5 }) do
		local gy = y(value)
		Kit().Fill(self:Box(self:Get("grid"), s.L, gy, width - s.L - s.R, 1), WHITE, 0.05)
		local text = value >= 10000 and (math.floor(value / 10000 + 0.5) .. "g")
			or (math.floor(value / 100 + 0.5) .. "s")
		self:Label(text, s.L - 5, gy, 9, theme.muted, "RIGHT")
	end
	for _, p in ipairs(xy) do
		Kit().Fill(self:Box(self:Get("grid"), p[1], s.T - 6, 1, base - s.T + 6), WHITE, 0.03)
	end
end

-- Columns from the curve down to the baseline (accent fading out), and between the
-- curve and the average (green above it, red below). `depth` (px over which the fill
-- fades) defaults to the curve's own height; the live run passes one for both halves.
function Chart:Areas(curve, from, to, base, ay, theme, depth)
	if not depth then
		local top = base
		for _, c in ipairs(curve) do
			top = math.min(top, c[2])
		end
		depth = math.max(base - top, 1)
	end
	local a = theme.accent
	-- Gradient reads its colours at once, so every column shares these two.
	local clear, solid = { a[1], a[2], a[3], 0 }, { a[1], a[2], a[3], 0 }
	local x, at = from, 1
	while x < to do
		local w = math.min(COLUMN, to - x)
		local cy, i = Graph.YAtFrom(curve, x + w / 2, at)
		at = i or at
		if base - cy > 0.5 then
			local col = self:Box(self:Get("fill"), x, cy, w, base - cy)
			solid[4] = 0.5 * (base - cy) / depth
			Anim.Gradient(col, "VERTICAL", clear, solid)
			self:Reveal(x, col)
		end
		if ay and math.abs(ay - cy) > 0.5 then
			local above = cy < ay
			if above or self.style ~= "mini" then
				local band = self:Box(self:Get("band"), x, math.min(cy, ay), w, math.abs(ay - cy))
				band:SetDrawLayer("BORDER", 1)
				Kit().Fill(band, above and theme.pos or theme.neg, 0.2)
				self:Reveal(x, band)
			end
		end
		x = x + COLUMN
	end
end

function Chart:Average(ay, from, to, full, theme)
	local x = from
	while x < to do
		local dash = self:Box(self:Get("dash"), x, ay - 0.5, math.min(DASH, to - x), 1)
		dash:SetDrawLayer("ARTWORK", 3)
		Kit().Fill(dash, theme.text, 0.45)
		x = x + DASH + GAP
	end
	if full then
		self:Label("avg", to + 3, ay, 8, theme.muted, "LEFT")
	end
end

-- A point's marker and labels. `money` and `axis` say whether the full style draws
-- an ordinary point's gold and its x-axis label (Draw thins both when crowded).
-- Returns the money label to fade on hover (full).
function Chart:Point(p, x, y, theme, n, last, money, axis)
	local full, light = self.style == "full", Light(theme.accent)
	local coin, epic = theme.bar.coin, Epic()
	local marker = p.epic and epic or (p.spike and coin or light)
	local tone = p.above == nil and theme.text or (p.above and theme.pos or self:Below(theme))

	if p.spike then
		self:Reveal(x, self:Disc(x, y, full and 22 or 16, coin, 0.3, 0))
	end
	if p.open then
		local ring = self:Disc(x, y, full and 16 or 12, theme.accent, 0.35, 1, "pulse")
		Breathe(ring)
		self:Reveal(x, ring)
	end
	if full then
		local big = p.spike or p.epic
		local size = big and 10 or 8
		self:Reveal(x, self:Disc(x, y, size + 3, p.spike and WHITE or theme.accent, p.spike and 0.2 or 1, 2))
		local fill = p.open and theme.bg or (p.spike and coin or (p.epic and epic or light))
		self:Reveal(x, self:Disc(x, y, size, fill, 1, 3))
	elseif p.spike or p.epic then
		self:Reveal(x, self:Disc(x, y, 6, p.spike and coin or epic, 1, 3))
	elseif p.open then
		self:Reveal(x, self:Disc(x, y, 5, light, 1, 3))
	elseif n <= MINI_DOTS then
		self:Reveal(x, self:Disc(x, y, 4, light, 0.85, 3))
	end

	local label
	if full then
		local my
		if p.epic then
			self:Reveal(x, self:Icon(STAR, x, y - 25, 14, epic))
			my = y - 13
			label = self:Label(p.money, x, my, 10, epic)
		elseif p.spike then
			my = y - 14
			label = self:Label(p.money, x, my, 11, coin)
		elseif money or last or p.over then
			my = (y > self.s.T + 14 or p.above) and y - 11 or y + 11
			label = self:Label(p.money, x, my, 9, tone)
		end
		local lx = x
		if label then
			-- Kept right of the y-axis gold (s.L - 5, right-aligned) and inside the frame;
			-- the "over" arrow takes 12 px left of the label.
			local w = label:GetStringWidth()
			lx = Graph.Fit(x, w, self.s.L + 2 + (p.over and 12 or 0), self.width - 2)
			if lx ~= x then
				label:ClearAllPoints()
				label:SetPoint("CENTER", self.frame, "TOPLEFT", lx, -my)
			end
			self:Reveal(x, label)
		end
		if p.over then -- drawn at the top edge: an arrow left of its gold says so
			self:Reveal(x, self:Icon(Kit().ARROW_UP, lx - label:GetStringWidth() / 2 - 7, my, 10, marker))
		end
		if axis then
			self:Label(p.axis or p.label, x, self.height - 6, 9, theme.muted)
		end
	else
		if p.best then
			self:Best(x, y, coin)
		end
		if p.epic then
			self:Reveal(x, self:Icon(STAR, x, y - (p.best and 13 or 7), 9, epic))
		end
		if p.over then
			self:Reveal(x, self:Icon(Kit().ARROW_UP, x, y - 5, 8, marker))
		end
		if last then
			self:Reveal(x, self:Label(p.money, self.width - LABEL_EDGE, y, 10, tone, "RIGHT"))
		end
	end
	return label
end

-- The width of `text` in the axis font, from a ruler string that is never seen.
function Chart:Measure(text)
	if not self.ruler then
		self.ruler = Kit().Text(self.frame, 9, "CENTER")
		self.ruler:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, 0)
		self.ruler:SetAlpha(0)
	end
	self.ruler:SetFont(Kit().FONT, 9)
	self.ruler:SetText(text)
	return self.ruler:GetStringWidth() or 0
end

-- Hides GameTooltip when one of this chart's hit frames owns it.
function Chart:DropTip()
	local pool = self.pools.hit
	for _, hit in ipairs(pool and pool.items or {}) do
		if GameTooltip:IsOwned(hit) then
			GameTooltip:Hide()
			return
		end
	end
end

function Chart:Hits(xy, width, height, plotW)
	local n = #xy
	local span = n > 1 and plotW / (n - 1) or plotW
	for i, p in ipairs(xy) do
		local left = math.max(0, p[1] - span / 2)
		local right = math.min(width, p[1] + span / 2)
		local hit = self:Box(self:Get("hit"), left, 0, right - left, height)
		hit.index = i
		self.hits[i] = hit
	end
end

-- Draws `g` (View.Graph) into width x height from the frame's top-left. `animate`
-- draws the curve in from the left, unless motion is reduced.
function Chart:Draw(g, width, height, animate)
	local hovered, carry = self.hover, self.revealT
	self:StopReveal()
	self:Unhover()
	if not g or g.empty or not g.points or #g.points == 0 then
		self:Clear()
		return
	end
	self.g, self.theme, self.width, self.height = g, CurrentTheme(), width, height
	self.frame:SetSize(width, height)
	if self.style == "mini" and g.ghost then
		-- One scale for the ghost and the session's own points (idempotent: a redraw of
		-- the same model widens nothing further).
		g.lo, g.hi = math.min(g.lo, g.ghost.lo), math.max(g.hi, g.ghost.hi)
		self.ghostOn, self.ghostFade = true, nil
	elseif self.ghostOn and not self.ghostFade then
		if Anim.Reduced() then
			self:ClearGhost()
		else
			self.ghostFade = 0
		end
	end
	local reveal = not Anim.Reduced() and (animate or carry)
	self:Track(g, reveal)
	-- The panel redraws every 0.5 s while looting, mostly with nothing new to show:
	-- then the regions from the last Layout stay as they are and only the live layer
	-- (cheap, and its tip may have moved) is redrawn. A reveal, starting or carried
	-- on, always lays out, since it hides and re-shows the regions.
	if reveal or carry or self:Signature() ~= self.drawn then
		self:Layout()
	else
		self:DrawLive()
	end
	self.frame:Show()

	if reveal then
		self:StartReveal(animate and 0 or carry)
	elseif self:CheckCross() then
		self:DrawLive()
	end
	self:Wake()
	if hovered and self.mouse and self.hits[hovered] and self.hits[hovered]:IsMouseOver() then
		self:Hover(hovered)
	else
		self:DropTip()
	end
end

-- Everything Layout's base draw reads, as one string: two equal signatures draw the
-- same regions. The live tip is left out (DrawLive draws it), so is the hover and
-- tooltip text (read from self.g when shown). Themes are cached, so a theme's table
-- stands for its colours.
local sig = {}
local function Put(v)
	sig[#sig + 1] = tostring(v)
end

function Chart:Signature()
	local g = self.g
	for i = #sig, 1, -1 do
		sig[i] = nil
	end
	Put(self.style); Put(self.width); Put(self.height); Put(self.theme); Put(Anim.Reduced())
	Put(self.live ~= nil)
	if self.live then
		Put(self.lo); Put(self.hi)
	else
		Put(g.lo); Put(g.hi)
	end
	Put(g.avg); Put(#g.points)
	for _, p in ipairs(g.points) do
		Put(p.value); Put(p.over); Put(p.spike); Put(p.epic); Put(p.open); Put(p.best); Put(p.above)
		Put(p.money); Put(p.axis or p.label)
	end
	local ghost = self.style == "mini" and g.ghost
	Put(ghost and #ghost.points or -1)
	if ghost then
		for _, p in ipairs(ghost.points) do
			Put(p.value)
		end
	end
	return table.concat(sig, "\1")
end

-- Lays out the whole graph from self.g. With a live run (mini) the plot's lo / hi
-- are the displayed ones (self.lo / self.hi), the open point sits at the displayed
-- tip, and its span is left to DrawLive. Called by Draw, and by the live ticker
-- during an eased rescale (at most RELAYOUT_HZ): it reuses the pools, so it builds
-- nothing new.
function Chart:Layout()
	local g, s, theme, width, height = self.g, self.s, self.theme, self.width, self.height
	local full, live = self.style == "full", self.live
	Kit().PoolBegin(self)
	self.reveal, self.hits, self.money = {}, {}, {}

	local points, n = g.points, #g.points
	local lo, hi = g.lo, g.hi
	if live then
		lo, hi = self.lo, self.hi
	end
	local plotW, base = width - s.L - s.R, height - s.B
	local span = hi - lo
	if span <= 0 then span = 1 end
	local function y(value)
		local at = s.T + (base - s.T) * (1 - (value - lo) / span)
		return math.max(s.T, math.min(base, at))
	end
	local xy = {}
	for i, p in ipairs(points) do
		-- A lone live tip (the kickoff) sits where the newest point always does.
		local x = n == 1 and s.L + plotW * (live and 1 or 0.5) or s.L + (i - 1) * plotW / (n - 1)
		xy[i] = { x, p.over and s.T or y(p.value) }
	end
	if live then
		xy[n][2] = y(self.tip)
	end
	self.xy = xy
	local ay = g.avg and y(g.avg)
	-- With a live run the curve and its areas stop at the last closed point.
	local closed, depth = n, nil
	if live then
		closed, depth = n - 1, base - s.T
	end
	local pts = {}
	for i = 1, closed do
		pts[i] = xy[i]
	end

	if full then
		self:Grid(g, y, width, base, xy, theme)
	end
	if not full and g.ghost then
		self:DrawGhost(g.ghost, y, plotW)
	end
	if closed >= 1 then
		local curve = Graph.Smooth(pts, STEPS)
		self:Areas(curve, xy[1][1], xy[closed][1], base, ay, theme, depth)
		for i = 1, #curve - 1 do
			self:Segment(curve[i], curve[i + 1], s.glow, theme.accent, 0.35, 1)
			self:Segment(curve[i], curve[i + 1], s.line, theme.accent, 1, 2)
		end
	end
	if ay then
		self:Average(ay, s.L, full and width - s.R or xy[n][1], full, theme)
	end
	local stride, roomy = 1, true
	if full and n > 1 then
		local spacing, widest = plotW / (n - 1), 0
		for _, p in ipairs(points) do
			widest = math.max(widest, self:Measure(p.axis or p.label))
		end
		stride = math.max(1, math.ceil((widest + AXIS_GAP) / spacing))
		roomy = spacing >= MONEY_ROOM
	end
	for i = 1, closed do
		self.money[i] = self:Point(points[i], xy[i][1], xy[i][2], theme, n, i == n, roomy, (n - i) % stride == 0)
	end
	self:Hits(xy, width, height, plotW)

	Kit().PoolFinish(self)
	self:StopPulses((self.pools.pulse and self.pools.pulse.used or 0) + 1)
	if live then
		self.plot = { y = y, base = base, ay = ay, depth = depth }
	else
		self.plot = nil
	end
	self:DrawLive(true)
	self.drawn = self:Signature()
end

-- Reveals the draw left to right, `from` seconds already in (self.revealT counts
-- them while it runs).
function Chart:StartReveal(from)
	local list = self.reveal
	table.sort(list, function(a, b) return a.x < b.x end)
	for _, item in ipairs(list) do
		item.region:Hide()
	end
	local width, next_ = self.width, 1
	self.revealT = from or 0
	local function Step(frame)
		local t = self.revealT / DRAW_IN
		local edge = t >= 1 and math.huge or width * Anim.EaseOut(t)
		while list[next_] and list[next_].x <= edge do
			list[next_].region:Show()
			next_ = next_ + 1
		end
		if not list[next_] then
			ns.OnUpdate(frame, nil)
			self.revealT = nil
			-- The live tip waited for the reveal: it may cross the average only now.
			if self:CheckCross() then
				self:DrawLive()
			end
			self:Wake()
		end
	end
	ns.OnUpdate(self.frame, function(frame, dt)
		self.revealT = self.revealT + dt
		Step(frame)
	end)
	Step(self.frame)
end

function Chart:StopReveal()
	ns.OnUpdate(self.frame, nil)
	self.revealT = nil
end

--------------------------------------------------------------------------
-- The live run (mini style)
--------------------------------------------------------------------------

-- While a run is open (g.live) its tip is drawn apart from the base: dashed and
-- hollow until the first loot, then a spring up to each new value. The displayed
-- tip (self.tip, self.vel) and plot range (self.lo, self.hi) live on the chart and
-- survive the panel's redraws, which only move their targets (g.live.value, g.lo,
-- g.hi); a new runID starts them over. Both are copper, as Anim.Spring and
-- Anim.Approach expect.

local SPARK_LIFE, TAG_LIFE, GLINT_TIME = 0.6, 1.4, 1 -- seconds (a spark lives up to +0.25)
local TAG_RISE = 12                                  -- px a gain tag floats up
local LAND_RING, LAND_BURST, LAND_TAG = 0.6, 0.9, 2.2 -- seconds: tier 1 ring, tier 2-3 burst, tag
local RAYS, RAY_REACH, RAY_REACH_RICHEST = 8, 18, 26  -- a burst's rays and how far out they fade (px)

-- Sets self.live and the displayed values for `g`. `snap` (a reveal is about to
-- run) puts them straight on their targets, as does reduce motion.
function Chart:Track(g, snap)
	local n, live = #g.points, self.style == "mini" and g.live or nil
	if live and ((n < 2 and not g.ghost) or not g.points[n].open) then
		live = nil
	end
	self.live = live
	if not live then
		self.liveRun, self.tip, self.vel, self.lo, self.hi = nil, nil, nil, nil, nil
		return
	end
	if live.runID ~= self.liveRun then
		self.liveRun, self.tip = live.runID, nil
		-- Already over the average when first seen (a reload mid-run): green, no glint.
		self.crossed = g.avg ~= nil and live.value >= g.avg
		self.glintT = nil
		self:StopLand()
	end
	if snap or not self.tip or Anim.Reduced() then
		self.tip, self.vel, self.lo, self.hi = live.value, 0, g.lo, g.hi
	end
end

-- The first time a run's displayed tip reaches the average: the tip turns green
-- and (motion allowed) a glint runs along the average line. Returns true then.
function Chart:CheckCross()
	local live, g = self.live, self.g
	if not live or not g or not g.avg or self.crossed or self.revealT or self.tip < g.avg then
		return false
	end
	self.crossed = true
	if not Anim.Reduced() then
		self.glintT = 0
	end
	return true
end

-- The colour for below average: red in the window's chart, the theme's second
-- colour in the panel's strip, which never scolds (src/UI.lua).
function Chart:Below(theme)
	return self.style == "mini" and theme.accent2 or theme.neg
end

-- A dashed straight line from a to b (the faint start). `sub` defaults to 2.
function Chart:Dashed(a, b, thickness, c, alpha, sub)
	local dx, dy = b[1] - a[1], b[2] - a[2]
	local length = math.sqrt(dx * dx + dy * dy)
	if not (length >= 0.5 and length < math.huge) then
		return
	end
	local ux, uy = dx / length, dy / length
	local d = 0
	while d < length do
		local e = math.min(d + DASH, length)
		self:Segment({ a[1] + ux * d, a[2] + uy * d }, { a[1] + ux * e, a[2] + uy * e }, thickness, c, alpha, sub or 2)
		d = e + GAP
	end
end

-- Dashes along a polyline (a smoothed curve), the pattern running on across its
-- vertices so short pieces still read as one dashed line.
function Chart:DashedPath(pts, thickness, c, alpha, sub)
	local on, left = true, DASH -- drawing or not, and px left of this dash or gap
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local dx, dy = b[1] - a[1], b[2] - a[2]
		local length = math.sqrt(dx * dx + dy * dy)
		if length ~= length or length == math.huge then
			length = 0
		end
		local ux, uy = length > 0 and dx / length or 0, length > 0 and dy / length or 0
		local d = 0
		while length - d > SLIVER do
			local e = math.min(d + left, length)
			if on then
				self:Segment({ a[1] + ux * d, a[2] + uy * d }, { a[1] + ux * e, a[2] + uy * e }, thickness, c, alpha, sub)
			end
			left = left - (e - d)
			d = e
			if left <= SLIVER then
				on = not on
				left = on and DASH or GAP
			end
		end
	end
end

--------------------------------------------------------------------------
-- The ghost (mini style, a session's first run)
--------------------------------------------------------------------------

-- The previous session's runs as a faint dashed line across the plot, on y (the
-- plot's scale), under the curve, labelled "last session". A lone run is a level line.
function Chart:DrawGhost(ghost, y, plotW)
	local gh, s, theme = self.ghost, self.s, self.theme
	Kit().PoolBegin(gh)
	gh.reveal = {}
	local pts, m = {}, #ghost.points
	for i, p in ipairs(ghost.points) do
		pts[i] = { m == 1 and s.L or s.L + (i - 1) * plotW / (m - 1), y(p.value) }
	end
	if m == 1 then
		pts[2] = { s.L + plotW, pts[1][2] }
	end
	gh:DashedPath(m == 1 and pts or Graph.Smooth(pts, STEPS), s.line, Light(theme.accent), GHOST_ALPHA, 0)
	gh:Label("last session", s.L, 1, 8, theme.muted, "TOPLEFT")
	Kit().PoolFinish(gh)
	self:GhostAlpha(1)
end

-- Every region of the ghost at `alpha` (its own colours' alpha times this).
function Chart:GhostAlpha(alpha)
	for _, pool in pairs(self.ghost.pools) do
		for i = 1, pool.used do
			pool.items[i]:SetAlpha(alpha)
		end
	end
end

function Chart:ClearGhost()
	Kit().PoolBegin(self.ghost)
	Kit().PoolFinish(self.ghost)
	self.ghostOn, self.ghostFade = nil, nil
end

-- One frame of the ghost's fade-out; gone at GHOST_FADE.
function Chart:StepGhost(dt)
	if not self.ghostFade then
		return
	end
	self.ghostFade = self.ghostFade + dt
	local alpha = 1 - self.ghostFade / GHOST_FADE
	if alpha <= 0 then
		self:ClearGhost()
	else
		self:GhostAlpha(alpha)
	end
end

-- Draws the live span and tip on self.layer at the displayed tip. `register` (from
-- Layout) adds them to the reveal list at the last closed point, so a reveal shows
-- them once it gets there. Without a live run it hides the layer.
function Chart:DrawLive(register)
	local layer, live, P = self.layer, self.live, self.plot
	Kit().PoolBegin(layer)
	layer.reveal = {}
	self.liveArrow = nil
	if live and P and self.xy then
		local g, s, theme = self.g, self.s, self.theme
		local n = #self.xy
		-- A lone tip (the kickoff) climbs from the plot's bottom-left corner.
		local p, a = g.points[n], self.xy[n - 1] or { s.L, P.base }
		local b = { self.xy[n][1], P.y(self.tip) }
		self.xy[n] = b
		if live.started then
			local span = Graph.Smooth({ a, b }, STEPS)
			layer:Areas(span, a[1], b[1], P.base, P.ay, theme, P.depth)
			for i = 1, #span - 1 do
				layer:Segment(span[i], span[i + 1], s.glow, theme.accent, 0.35, 1)
				layer:Segment(span[i], span[i + 1], s.line, theme.accent, 1, 2)
			end
			local tone = self.crossed and theme.pos or theme.accent
			Breathe(layer:Disc(b[1], b[2], 12, tone, 0.35, 1, "pulse"))
			if p.spike or p.epic then
				layer:Disc(b[1], b[2], 6, p.spike and theme.bar.coin or Epic(), 1, 3)
			else
				layer:Disc(b[1], b[2], 5, self.crossed and theme.pos or Light(theme.accent), 1, 3)
			end
			if p.best then
				layer:Best(b[1], b[2], theme.bar.coin)
			end
			if p.epic then
				layer:Icon(STAR, b[1], b[2] - (p.best and 13 or 7), 9, Epic())
			end
		else
			layer:Dashed(a, b, s.line, theme.accent, 0.35)
			layer:Disc(b[1], b[2], 6, theme.muted, 1, 3)
			layer:Disc(b[1], b[2], 3.5, theme.bg, 1, 4)
		end
		if p.over then
			local marker = p.epic and Epic() or (p.spike and theme.bar.coin or Light(theme.accent))
			self.liveArrow = layer:Icon(Kit().ARROW_UP, b[1], b[2] - 5, 8, marker)
		end
		-- The gold counts up with the tip (never past the value, through the overshoot).
		local tone = p.above == nil and theme.text or (p.above and theme.pos or self:Below(theme))
		local money = live.started and ns.Gold(math.min(self.tip, live.value), COLOUR) or p.money
		layer:Label(money, self.width - LABEL_EDGE, b[2], 10, live.started and tone or theme.muted, "RIGHT")
		if register then
			for _, pool in pairs(layer.pools) do
				for i = 1, pool.used do
					self:Reveal(a[1] + 0.5, pool.items[i])
				end
			end
		end
	end
	Kit().PoolFinish(layer)
	layer:StopPulses((layer.pools.pulse and layer.pools.pulse.used or 0) + 1)
end

--------------------------------------------------------------------------
-- Sparks, gain tags and the glint
--------------------------------------------------------------------------

-- A free spark (or a new one, only until the pool is warm), round and gold.
function Chart:FreeSpark()
	for _, spark in ipairs(self.sparks) do
		if not spark.t then
			return spark
		end
	end
	local tex = Kit().Solid(self.frame, "OVERLAY")
	tex:SetDrawLayer("OVERLAY", 7)
	Kit().Round(self.frame, tex)
	local spark = { tex = tex }
	self.sparks[#self.sparks + 1] = spark
	return spark
end

function Chart:FreeTag()
	for _, tag in ipairs(self.tags) do
		if not tag.t then
			return tag
		end
	end
	local bg = Kit().Solid(self.frame, "OVERLAY")
	bg:SetDrawLayer("OVERLAY", 6)
	local fs = Kit().Text(self.frame, 9, "CENTER")
	fs:SetDrawLayer("OVERLAY", 7)
	local tag = { bg = bg, fs = fs }
	self.tags[#self.tags + 1] = tag
	return tag
end

-- Places a tag `rise` px above where it started, at `alpha`.
local function PlaceTag(chart, tag, rise, alpha)
	local y = tag.y - rise
	tag.fs:ClearAllPoints()
	tag.fs:SetPoint("RIGHT", chart.frame, "TOPLEFT", tag.x, -y)
	tag.fs:SetAlpha(alpha)
	local w = (tag.fs:GetStringWidth() or 0) + 6
	chart:Box(tag.bg, tag.x - w + 3, y - 6, w, 12)
	Kit().Fill(tag.bg, chart.theme.bg, 0.75 * alpha)
end

-- Advances the glint, sparks and tags by dt; hides the ones that are done.
function Chart:StepFx(dt)
	if self.glintT then
		self.glintT = self.glintT + dt
		local t, P, tip = self.glintT / GLINT_TIME, self.plot, self.xy and self.xy[#self.xy]
		if t >= 1 or not P or not P.ay or not tip or Anim.Reduced() then
			self.glintT = nil
			if self.glint then
				self.glint:Hide()
				self.halo:Hide()
			end
		else
			if not self.glint then
				self.halo = Maker("OVERLAY", true)(self)
				self.halo:SetDrawLayer("OVERLAY", 4)
				self.glint = Maker("OVERLAY", true)(self)
				self.glint:SetDrawLayer("OVERLAY", 5)
			end
			local x = self.s.L + (tip[1] - self.s.L) * Anim.EaseOut(t)
			local alpha = math.sin(math.pi * t)
			Kit().Fill(self:Centre(self.halo, x, P.ay, 9), self.theme.pos, 0.35 * alpha)
			self.halo:SetSize(22, 7)
			Kit().Fill(self:Centre(self.glint, x, P.ay, 3), WHITE, alpha)
			self.glint:SetSize(12, 3)
			self.halo:Show()
			self.glint:Show()
		end
	end
	for _, spark in ipairs(self.sparks) do
		if spark.t then
			spark.t = spark.t + dt
			local p = spark.t / spark.life
			if p >= 1 then
				spark.t = nil
				spark.tex:Hide()
			else
				local eased = Anim.EaseOut(p)
				local x = spark.x + spark.vx * spark.life * eased
				local y = spark.y + spark.vy * spark.life * eased
				self:Centre(spark.tex, x, y, spark.size * (1 - 0.5 * p))
				spark.tex:SetAlpha(1 - p * p)
			end
		end
	end
	for _, tag in ipairs(self.tags) do
		if tag.t then
			tag.t = tag.t + dt
			local p = tag.t / (tag.life or TAG_LIFE)
			if p >= 1 then
				tag.t = nil
				tag.fs:Hide()
				tag.bg:Hide()
			else
				local alpha = math.min(1, p / 0.1, (1 - p) / 0.3)
				PlaceTag(self, tag, tag.still and 0 or TAG_RISE * Anim.EaseOut(p), alpha)
			end
		end
	end
	self:StepLand(dt)
end

function Chart:StopFx()
	self.glintT = nil
	if self.glint then
		self.glint:Hide()
		self.halo:Hide()
	end
	for _, spark in ipairs(self.sparks) do
		spark.t = nil
		spark.tex:Hide()
	end
	for _, tag in ipairs(self.tags) do
		tag.t = nil
		tag.fs:Hide()
		tag.bg:Hide()
	end
	self:StopLand()
end

-- Gold just gained in the open run: `amount` copper, `text` the tag ("+9g").
-- Plays at the displayed tip only and never touches the model: a held (merged)
-- amount is already in the value a rebuild brought, so adding it would count it
-- twice. The rebuild moves the target and the spring follows. Sparks and a pulse of
-- the over-the-top marker need motion; the tag shows either way (still with reduce
-- motion).
function Chart:Gain(amount, text)
	if not self.live or type(amount) ~= "number" or amount <= 0 or not self.xy or not self.frame:IsShown() then
		return
	end
	local reduced = Anim.Reduced()
	local tip = self.xy[#self.xy]
	if not reduced then
		local coin = self.theme.bar.coin
		for _ = 1, math.random(5, 7) do
			local spark = self:FreeSpark()
			spark.t, spark.life = 0, SPARK_LIFE + math.random() * 0.25
			spark.x, spark.y = tip[1], tip[2]
			spark.vx, spark.vy = (math.random() * 2 - 1) * 22, -(18 + math.random() * 22)
			spark.size = 2 + math.random() * 1.5
			Kit().Fill(spark.tex, coin, 1)
			self:Centre(spark.tex, tip[1], tip[2], spark.size)
			spark.tex:Show()
		end
		if self.liveArrow then
			Anim.Pulse(self.liveArrow)
		end
	end
	-- A landing tag says more than "+gold": the gain keeps its sparks but not its tag.
	if not self:Landing() then
		local tag = self:FreeTag()
		tag.t, tag.still, tag.life, tag.land = 0, reduced, nil, nil
		tag.x, tag.y = tip[1] - 8, math.max(tip[2], self.s.T + TAG_RISE)
		tag.fs:SetFont(Kit().FONT, 9)
		tag.fs:SetText(text)
		Kit().Ink(tag.fs, self.theme.text)
		PlaceTag(self, tag, 0, reduced and 1 or 0)
		tag.fs:Show()
		tag.bg:Show()
	end
	self:Wake()
end

--------------------------------------------------------------------------
-- A run landing
--------------------------------------------------------------------------

-- Whether a landing tag is still up.
function Chart:Landing()
	for _, tag in ipairs(self.tags) do
		if tag.t and tag.land then
			return true
		end
	end
	return false
end

-- The i-th line of the landing burst, made only until the pool is warm.
function Chart:FxLine(i)
	local line = self.fx[i]
	if not line then
		line = self.frame:CreateLine(nil, "OVERLAY")
		line:SetDrawLayer("OVERLAY", 6)
		self.fx[i] = line
	end
	line:Show()
	return line
end

-- Lays the burst out at (x, y), `p` of the way through; returns the lines used.
function Chart:DrawLand(tier, p, x, y)
	local coin, n = self.theme.bar.coin, 0
	local e = Anim.EaseOut(p)
	if tier == 1 then
		-- A gold ring grows from the point and fades.
		local r, sides, alpha = 3 + 13 * e, 16, 0.9 * (1 - p)
		for k = 0, sides - 1 do
			local a1, a2 = k * 2 * math.pi / sides, (k + 1) * 2 * math.pi / sides
			local cx, cy = x + r * (math.cos(a1) + math.cos(a2)) / 2, y + r * (math.sin(a1) + math.sin(a2)) / 2
			n = n + 1
			Across(self:FxLine(n), cx, cy, r * (math.cos(a2) - math.cos(a1)) / 2,
				r * (math.sin(a2) - math.sin(a1)) / 2, 1.5, coin, alpha)
		end
		return n
	end
	-- Tier 2 and 3: the star scales in past its size, turns a little into place and
	-- settles on the sparkle that stays; 8 rays shoot out between its arms and fade.
	local richest = tier >= 3
	local peak = richest and 1.9 or 1.35
	local scale
	if p < 0.4 then
		scale = peak * Anim.EaseOut(p / 0.4)
	else
		scale = peak - (peak - 1) * Anim.EaseOut((p - 0.4) / 0.6)
	end
	local rot = 0.6 * (1 - e)
	local alpha = p < 0.75 and 1 or (1 - p) / 0.25
	local light = Light(coin)
	for _, arm in ipairs(Arms(BEST_ARM * scale, rot)) do
		n = n + 1
		Across(self:FxLine(n), x, y, arm[1], arm[2], arm[3] + (richest and 0.5 or 0), coin, alpha)
	end
	local reach = richest and RAY_REACH_RICHEST or RAY_REACH
	local inner, outer = 4 + 6 * e, 8 + (reach - 8) * e
	local fade = (1 - p) * (1 - p)
	for k = 0, RAYS - 1 do
		local a = k * 2 * math.pi / RAYS + math.pi / RAYS
		local mid, half = (inner + outer) / 2, (outer - inner) / 2
		n = n + 1
		Across(self:FxLine(n), x + math.cos(a) * mid, y + math.sin(a) * mid, math.cos(a) * half,
			math.sin(a) * half, richest and 2 or 1.5, light, fade)
	end
	return n
end

-- Advances the burst by dt at the displayed tip; hides the lines it does not use.
function Chart:StepLand(dt)
	local land, used = self.land, 0
	if land then
		land.t = land.t + dt
		local tip = self.xy and self.xy[#self.xy]
		local p = land.t / (land.tier >= 2 and LAND_BURST or LAND_RING)
		if p >= 1 or not tip or Anim.Reduced() then
			self.land = nil
		else
			used = self:DrawLand(land.tier, p, tip[1], tip[2])
		end
	end
	for i = used + 1, #self.fx do
		self.fx[i]:Hide()
	end
end

function Chart:StopLand()
	self.land = nil
	for _, line in ipairs(self.fx or {}) do
		line:Hide()
	end
end

local LAND_INK = { [0] = "text", [1] = "pos" }

-- The open run landed (src/Landing.lua): `tier` 0 to 3, `text` its tag. Plays at the
-- displayed tip: tier 1 a ring, tier 2 and 3 a star burst (3 bigger), every tier a
-- tag on a dark backing for LAND_TAG seconds. With reduce motion only the tag, still;
-- the star that stays comes from the point (point.best).
function Chart:Land(tier, text)
	if not self.live or type(tier) ~= "number" or not self.xy or not self.frame:IsShown() then
		return
	end
	local reduced = Anim.Reduced()
	local tip = self.xy[#self.xy]
	self:StopLand()
	if not reduced and tier >= 1 then
		self.land = { t = 0, tier = tier }
	end
	-- The moment's tag replaces any gain tag still up.
	for _, tag in ipairs(self.tags) do
		if tag.t then
			tag.t = nil
			tag.fs:Hide()
			tag.bg:Hide()
		end
	end
	local tag = self:FreeTag()
	tag.t, tag.still, tag.life, tag.land = 0, reduced, LAND_TAG, true
	tag.x, tag.y = tip[1] - 8, math.max(tip[2], self.s.T + TAG_RISE)
	tag.fs:SetFont(Kit().FONT, tier >= 2 and 10 or 9)
	tag.fs:SetText(text)
	local ink = LAND_INK[tier]
	Kit().Ink(tag.fs, ink and self.theme[ink] or self.theme.bar.coin)
	PlaceTag(self, tag, 0, reduced and 1 or 0)
	tag.fs:Show()
	tag.bg:Show()
	self:Wake()
end

--------------------------------------------------------------------------
-- The ticker
--------------------------------------------------------------------------

-- True while the tip or the range is off its target, or a glint, spark or tag lives.
function Chart:Busy()
	local live, g = self.live, self.g
	if live and g and not self.revealT and self.tip
		and (self.tip ~= live.value or self.vel ~= 0 or self.lo ~= g.lo or self.hi ~= g.hi) then
		return true
	end
	if self.glintT or self.land or self.ghostFade then
		return true
	end
	for _, spark in ipairs(self.sparks) do
		if spark.t then return true end
	end
	for _, tag in ipairs(self.tags) do
		if tag.t then return true end
	end
	return false
end

-- One frame: the spring and the rescale (not while a reveal runs), then the effects.
function Chart:Tick(dt)
	local live, g = self.live, self.g
	if live and g and self.plot and not self.revealT and self.tip then
		local tip, vel, lo, hi = live.value, 0, g.lo, g.hi
		if not Anim.Reduced() then
			tip, vel = Anim.Spring(self.tip, self.vel, live.value, dt)
			lo = Anim.Approach(self.lo, g.lo, dt, Anim.SCALE_RATE)
			hi = Anim.Approach(self.hi, g.hi, dt, Anim.SCALE_RATE)
		end
		local rescale, moved = lo ~= self.lo or hi ~= self.hi, tip ~= self.tip
		self.tip, self.vel, self.lo, self.hi = tip, vel, lo, hi
		local crossed = self:CheckCross()
		-- A rescale re-lays the whole strip, so while it eases that runs at most
		-- RELAYOUT_HZ; the frame it lands on the target always lays out, so it ends exact.
		local landed = lo == g.lo and hi == g.hi
		self.sinceLayout = (self.sinceLayout or 0) + dt
		if rescale and (landed or self.sinceLayout >= 1 / RELAYOUT_HZ) then
			self.sinceLayout = 0
			self:Layout()
		elseif moved or crossed then
			self:DrawLive()
		end
	end
	self:StepFx(dt)
	self:StepGhost(dt)
	if not self:Busy() then
		self:Sleep()
	end
end

function Chart:Wake()
	if not self:Busy() then
		self:Sleep()
		return
	end
	if not self.ticking then
		self.ticking = true
		self.ticker:SetScript("OnUpdate", function(_, dt)
			if not ns.Protect(self.Tick, self, dt) then
				self:Sleep()
			end
		end)
	end
end

function Chart:Sleep()
	self.ticking = false
	self.ticker:SetScript("OnUpdate", nil)
end

--------------------------------------------------------------------------
-- Hover
--------------------------------------------------------------------------

function Chart:Tooltip(hit, p, theme)
	-- View.Graph builds the tip only now, on hover (g.Tip); p.tip if one was given.
	local model = self.g
	local tip = p.tip or (model and model.Tip and model.Tip(model, p))
	if not tip then
		return
	end
	local full, m, t = self.style == "full", theme.muted, theme.text
	GameTooltip:SetOwner(hit, full and "ANCHOR_RIGHT" or "ANCHOR_BOTTOM")
	GameTooltip:SetText(tip.title, t[1], t[2], t[3])
	for i, pair in ipairs(tip.pairs) do
		if full or i == 1 or pair[3] ~= nil then
			local c = pair[3] == nil and WHITE or (pair[3] and theme.pos or (full and theme.neg or WHITE))
			GameTooltip:AddDoubleLine(pair[1], pair[2], m[1], m[2], m[3], c[1], c[2], c[3])
		end
	end
	local drops = tip.drops or {}
	if full and #drops > 0 then
		GameTooltip:AddLine("Best drops", m[1], m[2], m[3])
	end
	for i, d in ipairs(drops) do
		if not full and i > 1 then
			break
		end
		local r, g, b = Kit().QualityColour(d.q or 1)
		GameTooltip:AddLine(tostring(d.name) .. ((d.n or 1) > 1 and (" x" .. d.n) or ""), r, g, b)
	end
	GameTooltip:Show()
end

function Chart:Hover(i)
	local p, at, theme = self.g and self.g.points[i], self.xy and self.xy[i], self.theme
	if not p or not at then
		return
	end
	self:Unhover()
	self.hover = i
	local full, s = self.style == "full", self.s
	local x, y = at[1], at[2]
	self.guide = self.guide or {}
	local top, base, k = full and s.T - 8 or 2, self.height - s.B, 0
	local step = full and 5 or 4
	for gy = top, base - 2, step do
		k = k + 1
		local piece = self.guide[k]
		if not piece then
			piece = Kit().Solid(self.frame, "OVERLAY")
			piece:SetDrawLayer("OVERLAY", 5)
			self.guide[k] = piece
		end
		Kit().Fill(self:Box(piece, x - 0.5, gy, 1, 2), theme.text, 0.35)
		piece:Show()
	end
	local tone = p.above == nil and theme.accent or (p.above and theme.pos or self:Below(theme))
	if not self.ring then
		self.ring = Maker("OVERLAY", true)(self)
		self.ring:SetDrawLayer("OVERLAY", 6)
		self.core = Maker("OVERLAY", true)(self)
		self.core:SetDrawLayer("OVERLAY", 7)
	end
	Kit().Fill(self:Centre(self.ring, x, y, full and 20 or 13), tone, 0.6)
	Kit().Fill(self:Centre(self.core, x, y, full and 11 or 6), WHITE, 1)
	self.ring:Show()
	self.core:Show()
	if full then
		for j, fs in pairs(self.money) do
			fs:SetAlpha(j == i and 1 or 0.25)
		end
	end
	self:Tooltip(self.hits[i], p, theme)
end

function Chart:Unhover()
	self.hover = nil
	for _, piece in ipairs(self.guide or {}) do
		piece:Hide()
	end
	if self.ring then
		self.ring:Hide()
		self.core:Hide()
	end
	for _, fs in pairs(self.money or {}) do
		fs:SetAlpha(1)
	end
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------

-- Hides everything (an empty graph, a folded panel strip).
function Chart:Clear()
	self:DropTip()
	self:StopReveal()
	self:Unhover()
	self:StopPulses(1)
	Kit().PoolBegin(self)
	Kit().PoolFinish(self)
	self.g, self.xy, self.money, self.hits = nil, nil, {}, {}
	self.live, self.plot, self.liveRun, self.glintT = nil, nil, nil, nil
	self.drawn = nil
	self:ClearGhost()
	self:DrawLive()
	self:StopFx()
	self:Sleep()
end

-- The panel's click-through turns the hover off with the rest of its mouse.
function Chart:SetMouse(on)
	self.mouse = on and true or false
	local pool = self.pools.hit
	for _, hit in ipairs(pool and pool.items or {}) do
		hit:EnableMouse(self.mouse)
		hit:EnableMouseWheel(self.style == "full" and self.mouse)
	end
end

-- style: "full" (the window's Overview) or "mini" (the panel strip).
function Chart.New(parent, style)
	local chart = setmetatable({ style = style, s = STYLE[style] or STYLE.full, pools = {}, mouse = true,
		reveal = {}, hits = {}, money = {} }, Chart)
	chart.frame = CreateFrame("Frame", nil, parent)
	-- The live run's regions, pooled apart from the base draw so a frame of the
	-- spring re-lays only them. It shares the frame and the Chart methods.
	chart.layer = setmetatable({ style = style, s = chart.s, pools = {}, reveal = {}, frame = chart.frame }, Chart)
	-- The ghost of the previous session (mini), likewise apart so it can fade alone.
	chart.ghost = setmetatable({ style = style, s = chart.s, pools = {}, reveal = {}, frame = chart.frame }, Chart)
	-- Drives the live tip, the rescale, the glint, sparks and tags; its OnUpdate is
	-- set only while one of them moves (Wake / Sleep).
	chart.ticker = CreateFrame("Frame", nil, chart.frame)
	chart.sparks, chart.tags, chart.fx = {}, {}, {}
	return chart
end
