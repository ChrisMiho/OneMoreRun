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
-- without `animate` shows everything at once and builds nothing new. With
-- `animate` (the window opening, switching to Overview or to another session, a new
-- point, the panel's switch flipped; not the panel strip unfolding) and motion
-- allowed, an OnUpdate reveals segments, columns and points left to right over
-- DRAW_IN seconds. A draw without `animate` during it carries the reveal on from
-- where it was; a new animated draw starts it over.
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
	mini = { L = 9, R = 42, T = 8, B = 6, line = 2, glow = 6 },
}
local STEPS = 8          -- curve samples per span between points
local COLUMN = 2         -- fill column width, px
local DASH, GAP = 3, 4   -- the average line
local MINI_DOTS = 12     -- the mini style leaves plain dots out past this many points
local DRAW_IN = 1.1      -- seconds
local MONEY_ROOM = 38    -- px between points below which ordinary gold labels go (full)
local AXIS_GAP = 6       -- px kept clear between two x-axis labels (full)
local WHITE = { 1, 1, 1 }
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"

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
-- curve and the average (green above it, red below).
function Chart:Areas(curve, from, to, base, ay, theme)
	local top = base
	for _, c in ipairs(curve) do
		top = math.min(top, c[2])
	end
	local depth = math.max(base - top, 1)
	local a = theme.accent
	local x = from
	while x < to do
		local w = math.min(COLUMN, to - x)
		local cy = Graph.YAt(curve, x + w / 2)
		if base - cy > 0.5 then
			local col = self:Box(self:Get("fill"), x, cy, w, base - cy)
			Anim.Gradient(col, "VERTICAL", { a[1], a[2], a[3], 0 }, { a[1], a[2], a[3], 0.5 * (base - cy) / depth })
			self:Reveal(x, col)
		end
		if ay and math.abs(ay - cy) > 0.5 then
			local above = cy < ay
			local band = self:Box(self:Get("band"), x, math.min(cy, ay), w, math.abs(ay - cy))
			band:SetDrawLayer("BORDER", 1)
			Kit().Fill(band, above and theme.pos or theme.neg, 0.2)
			self:Reveal(x, band)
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
	local tone = p.above == nil and theme.text or (p.above and theme.pos or theme.neg)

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
		if label then
			self:Reveal(x, label)
		end
		if p.over then -- drawn at the top edge: an arrow left of its gold says so
			self:Reveal(x, self:Icon(Kit().ARROW_UP, x - label:GetStringWidth() / 2 - 7, my, 10, marker))
		end
		if axis then
			self:Label(p.axis or p.label, x, self.height - 6, 9, theme.muted)
		end
	else
		if p.epic then
			self:Reveal(x, self:Icon(STAR, x, y - 7, 9, epic))
		end
		if p.over then
			self:Reveal(x, self:Icon(Kit().ARROW_UP, x, y - 5, 8, marker))
		end
		if last then
			self:Reveal(x, self:Label(p.money, self.width - 5, y, 10, tone, "RIGHT"))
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
	local s, full, theme = self.s, self.style == "full", CurrentTheme()
	self.g, self.theme, self.width, self.height = g, theme, width, height
	self.frame:SetSize(width, height)
	Kit().PoolBegin(self)
	self.reveal, self.hits, self.money = {}, {}, {}

	local points, n = g.points, #g.points
	local plotW, base = width - s.L - s.R, height - s.B
	local span = g.hi - g.lo
	if span <= 0 then span = 1 end
	local function y(value)
		local at = s.T + (base - s.T) * (1 - (value - g.lo) / span)
		return math.max(s.T, math.min(base, at))
	end
	local xy = {}
	for i, p in ipairs(points) do
		local x = n == 1 and s.L + plotW / 2 or s.L + (i - 1) * plotW / (n - 1)
		xy[i] = { x, p.over and s.T or y(p.value) }
	end
	self.xy = xy
	local ay = g.avg and y(g.avg)

	if full then
		self:Grid(g, y, width, base, xy, theme)
	end
	local curve = Graph.Smooth(xy, STEPS)
	self:Areas(curve, xy[1][1], xy[n][1], base, ay, theme)
	for i = 1, #curve - 1 do
		self:Segment(curve[i], curve[i + 1], s.glow, theme.accent, 0.35, 1)
		self:Segment(curve[i], curve[i + 1], s.line, theme.accent, 1, 2)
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
	for i, p in ipairs(points) do
		self.money[i] = self:Point(p, xy[i][1], xy[i][2], theme, n, i == n, roomy, (n - i) % stride == 0)
	end
	self:Hits(xy, width, height, plotW)

	Kit().PoolFinish(self)
	self:StopPulses((self.pools.pulse and self.pools.pulse.used or 0) + 1)
	self.frame:Show()

	if not Anim.Reduced() then
		if animate then
			self:StartReveal(0)
		elseif carry then
			self:StartReveal(carry)
		end
	end
	if hovered and self.mouse and self.hits[hovered] and self.hits[hovered]:IsMouseOver() then
		self:Hover(hovered)
	else
		self:DropTip()
	end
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
-- Hover
--------------------------------------------------------------------------

function Chart:Tooltip(hit, p, theme)
	local tip = p.tip
	if not tip then
		return
	end
	local full, m, t = self.style == "full", theme.muted, theme.text
	GameTooltip:SetOwner(hit, full and "ANCHOR_RIGHT" or "ANCHOR_BOTTOM")
	GameTooltip:SetText(tip.title, t[1], t[2], t[3])
	for i, pair in ipairs(tip.pairs) do
		if full or i == 1 or pair[3] ~= nil then
			local c = pair[3] == nil and WHITE or (pair[3] and theme.pos or theme.neg)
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
	local tone = p.above == nil and theme.accent or (p.above and theme.pos or theme.neg)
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
	return chart
end
