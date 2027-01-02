local _, ns = ...

-- The window: five tabs (Overview, Loot, Runs, Records, Career) for the session
-- picked in the header's dropdown, or all time (Records and Career always cover
-- all time, so the dropdown dims on them). Overview answers "where did my gold come
-- from" and ends with the gold-per-run graph (src/Chart.lua); Runs holds the kill
-- times and gold per run above the table. Opened from the panel's button,
-- /stackin full or /stackin history; it replaced the old History window. Overview shows a
-- pace row (runs an hour against the cap of 5, average cycle, capped, waited) once
-- the session has two runs; Runs has a Cycle column (start to next start) and an
-- amber "waited" mark (a watch icon and m:ss) after the run number; Records' best session carries runs/hr.
--
-- Everything shown comes from src/View.lua, which is tested; this file only places
-- text and textures, so it is proven in game only. Colours come from the active
-- theme (src/Theme.lua; its tables are shared, so read-only here) and every draw
-- inks its text again, so a repaint is a redraw. Fonts, borders and masks come from
-- src/UI.lua (UI.Kit), so the panel and the window look alike.
--
-- Cost: nothing is worked out while the window is hidden, and only the tab in front
-- is, so Records and Career (every session and run) run only while their tab is open. The
-- session list is cached (see Sessions), and refreshes from the tracker, which
-- come with every item and coin looted, are gathered into one draw per 0.5 s.
-- Career's "Open World" chip turns that tab into open world farming's own page (what
-- every zone made, by source and by zone; a zone opens to its visits); elsewhere a zone
-- entry is a row or a count beside the runs, never a run.
-- Each tab is a scroll frame whose rows come from pools that every draw reuses.
--
-- The session picked is kept in memory only: each opening starts on
-- View.DefaultSession. The tab last opened is saved (db.hud.tab), and the size
-- once the player drags the corner grip (db.hud.winW / winH).

local View, Theme, Anim = ns.View, ns.Theme, ns.Anim
local Kit = ns.UI.Kit
local Text, Solid, Ink, Fill, FillAll, Code = Kit.Text, Kit.Solid, Kit.Ink, Kit.Fill, Kit.FillAll, Kit.Code

-- Amber for "waited": a pause the lockout asked for, not a fault. The Runs mark
-- is a small pocket-watch icon (the game font has no hourglass glyph).
local WAITED = { 1, 0.70, 0.28 }
local WAIT_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local WAIT_ICON_SIZE = 9

local Window = {}
ns.Window = Window

-- The window can be resized from its bottom-right corner (db.hud.winW / winH, saved
-- once the player drags it). Until then it opens at the default size, tall enough
-- for every tab without a scroll bar, and if a tab still needs more room it grows to
-- fit, up to the screen. The minimum width is the old fixed width, which every layout fits
-- across; the minimum height fits Overview with its chart, and a smaller height
-- than another tab needs scrolls.
local MIN_W, MIN_H, DEFAULT_H, PAD = 560, 510, 600, 12
local HEADER, TABS, FOOTER = 30, 24, 30
local TOP, BOTTOM = 10, 6                          -- the panes' margins inside the body
local CHROME = HEADER + TABS + FOOTER + 2 + TOP + BOTTOM -- height that is not a pane's (2: the rules)
local INNER = MIN_W - PAD * 2                      -- a pane's width; follows the window's
local VIEW = MIN_H - CHROME                        -- a pane's visible height; follows the window's
local GRIP = 16
local ROW, SUB_ROW, GAP = 18, 16, 8
local LABEL_W, TIMELINE_H = 70, 56                  -- the kill-times timeline
local CHART_H, CHART_BAR = 48, 44                   -- gold per run: height, widest bar
local BAR_X, BAR_W = 120, 190                       -- a source row's bar
local CELL_H = 50                                   -- a Records cell
local LOOT_ROWS = 15
local WHEEL, FADE, THEME_FADE = 40, 0.25, 0.3
local COALESCE = 0.5 -- seconds a burst of tracker refreshes is gathered into one draw
local ARROW_UP, ARROW_DOWN = Kit.ARROW_UP, Kit.ARROW_DOWN
local WHITE = { 1, 1, 1 }

local TAB_LIST = {
	{ key = "overview", label = "Overview" },
	{ key = "loot", label = "Loot" },
	{ key = "runs", label = "Runs" },
	{ key = "records", label = "Records" },
	{ key = "career", label = "Career" },
}

local frame, theme
local w = {}           -- the frame's fixed regions
local panes = {}       -- built on first view, by tab key
local current          -- the tab in front
local selected         -- the session shown: an id or "all"
local expanded = {}    -- Overview source rows opened, by source key
local Draw = {}        -- each tab's draw, by key: Draw[key](pane, db, now) -> model, height
-- View.SessionInfo goes through every session, so it is kept until a session
-- starts or ends or a run is added (Sessions), not worked out on every refresh.
local sessions, sessionsKey
local pending          -- a coalesced refresh is waiting
local Redraw           -- draws at once; defined with Window.Refresh
local Measure          -- INNER and VIEW from the frame's size; defined with Build

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

local function HideTip()
	GameTooltip:Hide()
end

-- The tooltip of anything with a `tip` function (set per draw) and its `data`.
local function Enter(self)
	if self.tip and self.data then
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if ns.Protect(self.tip, self.data) then
			GameTooltip:Show()
		else
			GameTooltip:Hide()
		end
	end
end

local function TipTitle(text)
	GameTooltip:SetText(text, theme.text[1], theme.text[2], theme.text[3])
end

local function TipLine(text, c)
	c = c or theme.muted
	GameTooltip:AddLine(text, c[1], c[2], c[3], true)
end

local function TipPair(left, right)
	local m = theme.muted
	GameTooltip:AddDoubleLine(left, right, m[1], m[2], m[3], 1, 1, 1)
end

-- A flat button in the theme's colours (Kit.FlatButton) with a themed tooltip;
-- Paint colours its border.
local function FlatButton(parent, label, width, onClick, tip)
	local button = Kit.FlatButton(parent, label, width, onClick)
	if tip then
		button.tip, button.data = function(text)
			TipLine(text, theme.text)
		end, tip
		button:SetScript("OnEnter", Enter)
		button:SetScript("OnLeave", HideTip)
	end
	return button
end

--------------------------------------------------------------------------
-- Panes: a scroll frame each, with pools of reusable regions
--------------------------------------------------------------------------

local Thumb, Begin, Get, Finish = Kit.Thumb, Kit.PoolBegin, Kit.PoolGet, Kit.PoolFinish

local function Wheel(pane, delta)
	Kit.Wheel(pane, delta, WHEEL)
end

local function NewPane(key)
	local scroll = CreateFrame("ScrollFrame", nil, w.body)
	scroll:SetPoint("TOPLEFT", w.body, "TOPLEFT", PAD, -TOP)
	scroll:SetPoint("BOTTOMRIGHT", w.body, "BOTTOMRIGHT", -PAD, BOTTOM)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(INNER, VIEW)
	scroll:SetScrollChild(content)
	local pane = { key = key, scroll = scroll, content = content, pools = {}, height = 0, view = VIEW }
	pane.thumb = Solid(scroll, "OVERLAY")
	pane.thumb:SetWidth(3)
	pane.thumb:Hide()
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		Wheel(pane, delta)
	end)
	scroll:Hide()
	return pane
end

local function Pane(key)
	if not panes[key] then
		panes[key] = NewPane(key)
	end
	return panes[key]
end

-- Puts a region's top left at (x, y) in the pane, y counting down from the top.
local function At(pane, region, x, y)
	region:ClearAllPoints()
	region:SetPoint("TOPLEFT", pane.content, "TOPLEFT", x, -y)
end

-- Pool makers, made once each: a texture on `layer`, a font string at `size`.
local makers = {}

local function Tex(layer)
	local key = "tex" .. layer
	makers[key] = makers[key] or function(pane)
		return Solid(pane.content, layer)
	end
	return makers[key]
end

local function Label(size, justify)
	local key = "label" .. size .. (justify or "")
	makers[key] = makers[key] or function(pane)
		return Text(pane.content, size, justify)
	end
	return makers[key]
end

-- A section header: uppercase accent-2 words and a faint rule to the right.
local function NewSection(pane)
	local section = CreateFrame("Frame", nil, pane.content)
	section:SetSize(INNER, 12)
	section.text = Text(section, 9)
	section.text:SetPoint("LEFT")
	section.line = Solid(section, "ARTWORK")
	section.line:SetHeight(1)
	section.line:SetPoint("LEFT", section.text, "RIGHT", 8, 0)
	section.line:SetPoint("RIGHT")
	return section
end

-- A section at the very top (y = 0) has no margin above it.
local function Section(pane, y, label)
	y = y > 0 and y + 12 or y
	local section = Get(pane, "section", NewSection)
	section:SetWidth(INNER)
	At(pane, section, 0, y)
	section.text:SetText(label:upper())
	Ink(section.text, theme.accent2)
	Fill(section.line, theme.accent2, 0.25)
	return y + 18
end

-- A table row: a button with a faint rule on top, a hover shade and font strings
-- placed per draw by Row. `size` is the font size of its cells.
local function RowMaker(size)
	local key = "row" .. size
	makers[key] = makers[key] or function(pane)
		local row = CreateFrame("Button", nil, pane.content)
		row:SetSize(INNER, ROW)
		row.size = size
		row.line = Solid(row, "BACKGROUND")
		row.line:SetPoint("TOPLEFT")
		row.line:SetPoint("TOPRIGHT")
		row.line:SetHeight(1)
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, 0.04)
		row.cells = {}
		-- Rows take the mouse for tooltips and clicks, so they pass the wheel on.
		row:EnableMouseWheel(true)
		row:SetScript("OnMouseWheel", function(_, delta)
			Wheel(pane, delta)
		end)
		row:SetScript("OnEnter", Enter)
		row:SetScript("OnLeave", HideTip)
		return row
	end
	return makers[key]
end

-- Places a row and lays its cells out by `columns` ({ x, width, justify }), blank
-- and in the text colour. Returns the row; the caller fills the cells.
local function Row(pane, pool, y, height, columns, size)
	local row = Get(pane, pool, RowMaker(size or 11))
	row:SetSize(INNER, height or ROW)
	At(pane, row, 0, y)
	row.tip, row.data = nil, nil
	row:SetScript("OnClick", nil)
	Fill(row.line, WHITE, 0.04)
	for i, col in ipairs(columns) do
		local fs = row.cells[i]
		if not fs then
			fs = Text(row, row.size)
			row.cells[i] = fs
		end
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", row, "LEFT", col[1], 0)
		fs:SetWidth(col[2])
		fs:SetJustifyH(col[3] or "RIGHT")
		fs:SetText("")
		Ink(fs, theme.text)
		fs:Show()
	end
	for i = #columns + 1, #row.cells do
		row.cells[i]:Hide()
	end
	return row
end

-- A header row: the column names, small, muted and uppercase; no mouse.
local function Head(pane, y, columns)
	local row = Row(pane, "head", y, 14, columns, 9)
	row:EnableMouse(false)
	row.line:Hide()
	for i, col in ipairs(columns) do
		row.cells[i]:SetText((col[4] or ""):upper())
		Ink(row.cells[i], theme.muted)
	end
	return y + 14
end

local function Colour(key)
	return theme.bar[key] or theme.bar.other
end

-- A section title for the selected session: "<what>, all time", "<what> this
-- session" for the one being played, else "<what>" alone (a past session).
local function ForSession(db, what)
	if selected == "all" then
		return what .. ", all time"
	elseif db.session and db.session.id == selected then
		return what .. " this session"
	end
	return what
end

--------------------------------------------------------------------------
-- Overview: where the gold came from
--------------------------------------------------------------------------

local function NewArrow(pane)
	local arrow = pane.content:CreateTexture(nil, "OVERLAY")
	arrow:SetSize(12, 12)
	return arrow
end

-- The header line: gold per hour (large) and its change against all time on the
-- left; the session's gold, runs and length on the right.
local function OverviewHeader(pane, db, h)
	local label = Get(pane, "ovLabel", Label(9))
	At(pane, label, 0, 0)
	label:SetText("GOLD PER HOUR")
	Ink(label, theme.muted)
	local rate = Get(pane, "ovRate", Label(20))
	At(pane, rate, 0, 12)
	rate:SetText(h.perHour)
	Ink(rate, theme.text)
	local x = math.floor(rate:GetStringWidth() + 0.5) + 8
	local d = h.delta
	if d then
		local c = d.flat and theme.text or (d.up and theme.pos or theme.neg)
		if not d.flat then
			local arrow = Get(pane, "ovArrow", NewArrow)
			At(pane, arrow, x, 18)
			arrow:SetTexture(d.up and ARROW_UP or ARROW_DOWN)
			arrow:SetVertexColor(c[1], c[2], c[3])
			x = x + 13
		end
		local pct = Get(pane, "ovDelta", Label(11))
		At(pane, pct, x, 19)
		pct:SetText(Code(c) .. d.pct .. "|r vs all-time")
		Ink(pct, theme.muted)
	end

	local right = Get(pane, "ovLabel", Label(9))
	right:ClearAllPoints()
	right:SetPoint("TOPRIGHT", pane.content, "TOPLEFT", INNER, 0)
	right:SetText(ForSession(db, "Gold"):upper())
	Ink(right, theme.muted)
	local session = Get(pane, "ovSession", Label(13, "RIGHT"))
	session:ClearAllPoints()
	session:SetPoint("TOPRIGHT", pane.content, "TOPLEFT", INNER, -17)
	local muted = Code(theme.muted)
	session:SetText(h.gold .. (h.est and (" " .. muted .. "est|r") or "") .. muted .. "  -  |r" .. h.runs
		.. muted .. "  -  |r" .. h.length)
	Ink(session, theme.text)
	return 40
end

-- The pace row under the header: "PACE", runs an hour against the cap of 5, the
-- average cycle and, when there were any, the times capped and the wait. Nothing
-- under two runs (v.pace is nil), so it takes no room then.
local function PaceRow(pane, y, p)
	local label = Get(pane, "ovPaceLabel", Label(9))
	At(pane, label, 0, y + 2)
	label:SetText("PACE")
	Ink(label, theme.accent2)
	local line = Get(pane, "ovPace", Label(11, "LEFT"))
	At(pane, line, 36, y)
	local muted = Code(theme.muted)
	local text = p.perHour .. " runs/hr " .. muted .. "(cap 5)|r" .. muted .. "  -  |ravg cycle " .. p.avgCycle
	if p.capped then
		text = text .. muted .. "  -  |rcapped " .. p.capped
	end
	if p.waited then
		text = text .. muted .. "  -  |r" .. Code(WAITED) .. "waited " .. p.waited .. "|r"
	end
	line:SetText(text)
	Ink(line, theme.text)
	return y + 16
end

-- x, width, justify of a source row's cells: name (after the colour dot), share,
-- gold and gold per hour. The bar sits between the name and the share.
-- Laid out for the minimum width; Extra() is what a wider window adds. The bar
-- takes it, so the figures stay against the right edge.
local function Extra()
	return math.max(0, INNER - (MIN_W - PAD * 2))
end

local function SourceColumns()
	local e = Extra()
	return { { 14, 100, "LEFT" }, { BAR_X + BAR_W + e + 4, 40 }, { 362 + e, 80 }, { 446 + e, 90 } }
end
-- An opened row's lines: name, what it is (kills, corpses, count), gold.
local DETAIL_COLUMNS = { { 22, 160, "LEFT" }, { 186, 170, "LEFT" }, { 362, 80 } }

local function SourceTip(r)
	TipTitle(r.label)
	TipPair("Value", r.gold)
	TipPair("Vendor only", r.vendor)
	TipPair("Share", r.pct)
	if r.perRun then
		TipPair("Per run", r.perRun)
	end
	TipPair("Per hour", r.perHour)
	TipPair("Count", r.count)
	if r.eachLabel then
		TipPair("Each (" .. r.eachLabel .. ")", r.each)
	end
	if r.expand then
		TipLine(expanded[r.key] and "Click to close" or "Click for what is inside")
	end
end

local function ToggleSource(row)
	local r = row.data
	if r and r.expand then
		expanded[r.key] = not expanded[r.key] or nil
		Redraw()
	end
end

-- A source: colour dot, name, a bar as long as its share (the largest share fills
-- the track), then share, gold and gold per hour.
local function SourceRow(pane, y, r, maxShare)
	local row = Row(pane, "source", y, ROW, SourceColumns())
	local barW = BAR_W + Extra()
	if not row.dot then
		row.dot = Solid(row, "ARTWORK")
		row.dot:SetSize(8, 8)
		row.dot:SetPoint("LEFT", row, "LEFT", 0, 0)
		row.track = Solid(row, "BORDER")
		row.track:SetHeight(8)
		row.track:SetPoint("LEFT", row, "LEFT", BAR_X, 0)
		row.bar = Solid(row, "ARTWORK")
		row.bar:SetHeight(8)
		row.bar:SetPoint("LEFT", row.track, "LEFT")
	end
	local c = Colour(r.colourKey)
	Fill(row.dot, c)
	row.track:SetWidth(barW)
	Fill(row.track, WHITE, 0.04)
	row.bar:SetWidth(math.max(1, math.floor(r.share / maxShare * barW + 0.5)))
	Fill(row.bar, c)
	local muted = Code(theme.muted)
	local more = r.expand and ("  " .. muted .. (expanded[r.key] and "-" or "+") .. "|r") or ""
	local cells = row.cells
	cells[1]:SetText(r.label .. more)
	cells[2]:SetText(r.pct)
	Ink(cells[2], theme.muted)
	cells[3]:SetText(r.gold)
	cells[4]:SetText(r.perHour .. muted .. " /hr|r")
	row.tip, row.data = SourceTip, r
	row:SetScript("OnClick", function(self)
		ns.Protect(ToggleSource, self)
	end)
	return row
end

-- One line of what a source holds: a boss, a mob or a material.
local function Detail(pane, y, key, e)
	local row = Row(pane, "detail", y, SUB_ROW, DETAIL_COLUMNS, 10)
	row.line:Hide()
	local cells = row.cells
	for _, fs in ipairs(cells) do
		Ink(fs, theme.muted)
	end
	cells[1]:SetText(e.name)
	if key == "boss" then
		cells[2]:SetText(ns.Count(tonumber(e.kills) or 0, "kill") .. ", best " .. e.bestFight .. ", avg " .. e.avgFight)
	elseif key == "mob" then
		cells[2]:SetText(ns.Count(tonumber(e.count) or 0, "corpse") .. " looted")
	else
		cells[1]:SetTextColor(Kit.QualityColour(e.q or 1))
		cells[2]:SetText("x" .. e.n)
		cells[3]:SetText(e.gold)
		Ink(cells[3], theme.text)
	end
end

local function Sources(pane, y, rows)
	local maxShare = 0
	for _, r in ipairs(rows) do
		maxShare = math.max(maxShare, r.share)
	end
	maxShare = maxShare > 0 and maxShare or 1
	for _, r in ipairs(rows) do
		SourceRow(pane, y, r, maxShare)
		y = y + ROW
		if r.expand and expanded[r.key] then
			if #r.expand == 0 then
				local none = Get(pane, "none", Label(10))
				At(pane, none, 22, y + 2)
				none:SetText("Nothing yet")
				Ink(none, theme.muted)
				y = y + SUB_ROW
			end
			for _, e in ipairs(r.expand) do
				Detail(pane, y, r.key, e)
				y = y + SUB_ROW
			end
			y = y + 4
		end
	end
	return y
end

-- "TOP ITEMS" and one line: each item in its quality colour, its count when more
-- than one, and its gold.
local function TopItems(pane, y, items)
	local rule = Get(pane, "ovRule", Tex("ARTWORK"))
	At(pane, rule, 0, y + 8)
	rule:SetSize(INNER, 1)
	Fill(rule, theme.accent2, 0.25)
	local label = Get(pane, "ovLabel", Label(9))
	At(pane, label, 0, y + 18)
	label:SetText("TOP ITEMS")
	Ink(label, theme.accent2)
	local parts, sep = {}, Code(theme.muted) .. "  -  |r"
	for _, e in ipairs(items) do
		local r, g, b = Kit.QualityColour(e.q)
		parts[#parts + 1] = Code({ r, g, b }) .. e.name .. "|r" .. (e.n ~= "1" and (" x" .. e.n) or "") .. " " .. e.gold
	end
	local line = Get(pane, "ovItems", Label(11))
	At(pane, line, 70, y + 16)
	line:SetWidth(INNER - 70)
	line:SetText(table.concat(parts, sep))
	Ink(line, theme.text)
	return y + 32
end

-- The gold-per-run graph under the sources: a title, best and average on the
-- right, then the chart down to the foot of the view. The chart frame is not
-- pooled, so it is hidden here when there is nothing to draw. It draws in only
-- when what it shows changes (pane.chartKey, cleared when the tab or the session
-- is picked); the 0.5 s redraws from loot just repaint it.
local function RunGraph(pane, db, now, y)
	pane.chart = pane.chart or ns.Chart.New(pane.content, "full")
	local g = View.Graph(db, now, selected, false)
	if g.empty then
		pane.chart:Clear()
		pane.chart.frame:Hide()
		pane.chartKey = nil
		return y
	end
	local title = Get(pane, "ovGraphTitle", Label(9))
	At(pane, title, 0, y)
	title:SetText(g.title)
	Ink(title, theme.accent)
	local stats = Get(pane, "ovGraphStats", Label(9, "RIGHT"))
	At(pane, stats, INNER - 260, y)
	stats:SetWidth(260)
	local text = "best " .. Code(theme.money.gold) .. g.bestText .. "|r"
	if g.avgText then
		text = text .. "  avg " .. g.avgText
	end
	stats:SetText(text)
	Ink(stats, theme.muted)
	-- Down to the foot of the view: the 4 px under the chart here and the 4 under
	-- the pane (Draw.overview) are taken off, so it fits without scrolling.
	local height = math.max(120, VIEW - (y + 14) - 8)
	At(pane, pane.chart.frame, 0, y + 14)
	local key = tostring(selected) .. ":" .. #g.points .. ":" .. tostring(g.unit)
	pane.chart:Draw(g, INNER, height, key ~= pane.chartKey)
	pane.chartKey = key
	return y + 14 + height + 4
end

function Draw.overview(pane, db, now)
	local me = ns.Call(UnitName, "player")
	local v = View.Overview(db, now, selected, me and db.profs[me])
	if v.empty then
		if pane.chart then
			pane.chart:Clear()
			pane.chart.frame:Hide()
			pane.chartKey = nil
		end
		return v, 0
	end
	local y = OverviewHeader(pane, db, v.header)
	if v.pace then
		y = PaceRow(pane, y, v.pace)
	end
	y = Section(pane, y, "Where it came from")
	y = Sources(pane, y, v.sources)
	if #v.topItems > 0 then
		y = TopItems(pane, y, v.topItems)
	end
	y = RunGraph(pane, db, now, y)
	return v, y + 4
end

--------------------------------------------------------------------------
-- Loot
--------------------------------------------------------------------------

local LOOT_COLUMNS = {
	{ 0, 226, "LEFT", "Item" }, { 228, 40, nil, "Count" }, { 270, 76, nil, "Each" }, { 348, 76, nil, "Total" },
	{ 426, 110, nil, "Priced at" },
}
-- The loot and cash columns at the current width: the Item column takes any room
-- a wider window adds, the others keep their widths at the right.
local function LootColumns()
	local extra = Extra()
	local cols = {}
	for i, c in ipairs(LOOT_COLUMNS) do
		cols[i] = { c[1] + (i > 1 and extra or 0), c[2] + (i == 1 and extra or 0), c[3], c[4] }
	end
	return cols
end

local function CashColumns()
	return { { 0, 300, "LEFT" }, { 300, INNER - 300 } }
end

local function ItemTip(e)
	if type(e.id) == "number" and GameTooltip.SetItemByID then
		GameTooltip:SetItemByID(e.id)
	else
		TipTitle(e.name)
	end
end

local function QualityBar(pane, y, quality)
	local x = 0
	for _, q in ipairs(quality) do
		local seg = Get(pane, "qual", Tex("ARTWORK"))
		local width = math.floor(q.share * INNER + 0.5)
		if width > 0 then
			At(pane, seg, x, y)
			seg:SetSize(width, 10)
			seg:SetColorTexture(Kit.QualityColour(q.q))
			x = x + width
		else
			seg:Hide()
		end
	end
	-- The legend: a dot, the quality and its count, spaced by their widths.
	local left = 0
	for _, q in ipairs(quality) do
		local dot = Get(pane, "qualDot", Tex("ARTWORK"))
		At(pane, dot, left, y + 17)
		dot:SetSize(6, 6)
		dot:SetColorTexture(Kit.QualityColour(q.q))
		local text = Get(pane, "qualText", Label(10))
		At(pane, text, left + 9, y + 15)
		text:SetText(q.label .. " " .. q.n)
		Ink(text, theme.muted)
		left = left + 9 + text:GetStringWidth() + 14
	end
	return y + 30
end

function Draw.loot(pane, db, now)
	local v = View.Loot(db, now, selected, LOOT_ROWS)
	if v.empty then
		return v, 0
	end
	local y = Section(pane, 0, ForSession(db, "Most valuable items"))
	local columns = LootColumns()
	y = Head(pane, y, columns)
	for i = 1, math.min(#v.items, LOOT_ROWS) do
		local e = v.items[i]
		local row = Row(pane, "item", y, ROW, columns)
		local cells = row.cells
		cells[1]:SetText("[" .. tostring(e.name) .. "]")
		cells[1]:SetTextColor(Kit.QualityColour(e.q))
		cells[2]:SetText(e.n)
		cells[3]:SetText(e.each)
		cells[4]:SetText(e.total)
		cells[5]:SetText(e.priced)
		Ink(cells[5], theme.muted)
		row.tip, row.data = ItemTip, e
		y = y + ROW
	end
	if v.count == 0 or v.count > LOOT_ROWS then
		local more = Get(pane, "more", Label(10))
		At(pane, more, 0, y + 3)
		more:SetText(v.count == 0 and "Nothing looted yet" or ("and " .. ns.Count(v.count - LOOT_ROWS, "more item")))
		Ink(more, theme.muted)
		y = y + 16
	end

	local count = 0
	for _, q in ipairs(v.quality) do
		count = count + q.count
	end
	if count > 0 then
		y = Section(pane, y, "Quality of everything looted - " .. ns.Count(count, "item"))
		y = QualityBar(pane, y, v.quality)
	end

	y = Section(pane, y, "Cash in hand")
	local cash = {
		{ "Sold to vendors", v.cash.vendored, theme.text },
		{ "Repairs", v.cash.repairs, theme.neg },
		{ "Purchases", v.cash.purchases, theme.neg },
		{ "Junk destroyed", ns.Count(tonumber(v.cash.destroyed) or 0, "item") .. ", " .. v.cash.destroyedValue,
			theme.muted },
	}
	for _, line in ipairs(cash) do
		local row = Row(pane, "cash", y, ROW, CashColumns())
		row.cells[1]:SetText(line[1])
		Ink(row.cells[1], theme.muted)
		row.cells[2]:SetText(line[2])
		Ink(row.cells[2], line[3])
		row:EnableMouse(false)
		y = y + ROW
	end
	return v, y + 4
end

--------------------------------------------------------------------------
-- Runs: kill times, gold per run and the table
--------------------------------------------------------------------------

-- Each boss's name and time under the tracks, centred on its mark (this run's
-- kill, else the fastest clear's) and pushed apart where marks are close (Rotgrip
-- dies beside Gizlock). Bosses with no time on either track are left out.
local function KillNames(pane, y, rows, X)
	local blocks = {}
	for _, row in ipairs(rows) do
		local at = row.thisValue or row.bestValue
		if at then
			local name = Get(pane, "tlName", Label(10))
			name:SetText(row.name)
			Ink(name, theme.muted)
			local time = Get(pane, "tlTime", Label(11))
			if row.thisValue then
				local c = row.ahead and theme.pos or theme.neg
				time:SetText(row.this .. (row.delta and ("  " .. Code(c) .. row.delta .. "|r") or ""))
				Ink(time, theme.text)
			else
				time:SetText("best " .. row.best)
				Ink(time, theme.muted)
			end
			local width = math.ceil(math.max(name:GetStringWidth(), time:GetStringWidth()))
			blocks[#blocks + 1] = { name = name, time = time, width = width, x = X(at) - width / 2 }
		end
	end
	table.sort(blocks, function(a, b)
		return a.x < b.x
	end)
	local edge = LABEL_W
	for _, b in ipairs(blocks) do
		b.x = math.max(b.x, edge)
		edge = b.x + b.width + 8
	end
	edge = INNER
	for i = #blocks, 1, -1 do
		local b = blocks[i]
		b.x = math.min(b.x, edge - b.width)
		edge = b.x - 8
	end
	for _, b in ipairs(blocks) do
		local x = math.floor(b.x + 0.5)
		At(pane, b.name, x, y)
		At(pane, b.time, x, y + 12)
	end
end

-- Two tracks, the fastest clear above this run, each labelled at its left and cut
-- at its route-boss kills, with each boss's name and time (and split against the
-- fastest) underneath.
local function Timeline(pane, y, vs)
	local rows, track = vs.rows, INNER - LABEL_W
	local max = 60
	for _, row in ipairs(rows) do
		max = math.max(max, row.thisValue or 0, row.bestValue or 0)
	end
	max = max * 1.04
	local function X(seconds)
		return LABEL_W + math.floor(seconds / max * track + 0.5)
	end
	local function Track(top, label, field, c, alpha)
		local text = Get(pane, "tlLabel", Label(10))
		At(pane, text, 0, top - 1)
		text:SetText(label)
		Ink(text, theme.muted)
		local bg = Get(pane, "tlTrack", Tex("BORDER"))
		At(pane, bg, LABEL_W, top)
		bg:SetSize(track, 8)
		Fill(bg, WHITE, 0.05)
		local times = {}
		for _, row in ipairs(rows) do
			times[#times + 1] = row[field]
		end
		table.sort(times)
		local prev = 0
		for _, at in ipairs(times) do
			local seg = Get(pane, "tlSeg", Tex("ARTWORK"))
			At(pane, seg, X(prev), top)
			seg:SetSize(math.max(1, X(at) - X(prev) - 2), 8)
			Fill(seg, c, alpha)
			local mark = Get(pane, "tlMark", Tex("OVERLAY"))
			At(pane, mark, X(at) - 1, top - 2)
			mark:SetSize(2, 12)
			Fill(mark, theme.text, 0.8)
			prev = at
		end
	end
	Track(y, vs.bestLabel, "bestValue", theme.money.gold, 0.55)
	Track(y + 14, vs.thisLabel, "thisValue", theme.accent2, 1)
	KillNames(pane, y + 30, rows, X)
	return y + TIMELINE_H
end

local function NewBar(pane)
	local bar = CreateFrame("Button", nil, pane.content)
	bar.fill = bar:CreateTexture(nil, "ARTWORK")
	bar.fill:SetPoint("BOTTOMLEFT")
	bar.fill:SetPoint("BOTTOMRIGHT")
	bar:EnableMouseWheel(true)
	bar:SetScript("OnMouseWheel", function(_, delta)
		Wheel(pane, delta)
	end)
	bar:SetScript("OnEnter", Enter)
	bar:SetScript("OnLeave", HideTip)
	return bar
end

local function BarTip(r)
	TipTitle("Run " .. r.label)
	TipPair("Gold", r.gold)
	if r.best then
		TipLine("Richest run here", theme.money.gold)
	end
	if r.open then
		TipLine("In progress", theme.accent)
	end
end

-- A bar per run: the richest in gold, the open run in the accent colour, each
-- with its gold above it. Where a figure is wider than its bar's slot, only the
-- richest and the open run keep theirs. With more runs than pixels, the latest
-- that fit.
local function Chart(pane, y, runs)
	local n = #runs
	local first = math.max(1, n - INNER + 1)
	local count = n - first + 1
	local gap = count <= 40 and 3 or (count <= 120 and 1 or 0)
	local width = math.max(1, math.min(CHART_BAR, math.floor((INNER - gap * (count - 1)) / count)))
	local top, x = y + 12, 0
	local labels, crowded = {}, false
	for i = first, n do
		local r = runs[i]
		local bar = Get(pane, "bar", NewBar)
		bar:SetSize(width, CHART_H)
		At(pane, bar, x, top)
		bar.fill:SetHeight(math.max(2, math.floor(r.height * CHART_H + 0.5)))
		local c = r.best and theme.money.gold or (r.open and theme.accent or theme.accent2)
		Anim.Gradient(bar.fill, "VERTICAL", { c[1], c[2], c[3], 0.35 }, { c[1], c[2], c[3], 1 })
		bar.tip, bar.data = BarTip, r
		local tag = Get(pane, "tag", Label(9))
		tag:SetText(r.gold)
		Ink(tag, r.best and theme.money.gold or (r.open and theme.accent or theme.muted))
		local tw = tag:GetStringWidth()
		if tw > width + gap - 2 then
			crowded = true
		end
		local bottom = top + CHART_H - math.max(2, math.floor(r.height * CHART_H + 0.5))
		local left = math.min(math.max(0, x + width / 2 - tw / 2), INNER - tw)
		labels[#labels + 1] = { tag = tag, r = r, left = left, right = left + tw, y = bottom - 11 }
		x = x + width + gap
	end
	-- Crowded: only the richest and the open run, the open one dropped if it meets the richest.
	local richest
	for _, l in ipairs(labels) do
		if l.r.best then
			richest = l
		end
	end
	for _, l in ipairs(labels) do
		local keep = not crowded or l.r.best
		if crowded and l.r.open and not l.r.best then
			keep = not richest or l.left >= richest.right + 4 or l.right <= richest.left - 4
		end
		if keep then
			At(pane, l.tag, math.floor(l.left + 0.5), l.y)
		else
			l.tag:Hide()
		end
	end
	local bottom = top + CHART_H + 3
	if n > 0 then
		local left = Get(pane, "axis", Label(9, "LEFT"))
		At(pane, left, 0, bottom)
		left:SetText(runs[first].label)
		Ink(left, theme.muted)
		if n > first then
			local right = Get(pane, "axis", Label(9, "LEFT"))
			right:ClearAllPoints()
			right:SetPoint("TOPRIGHT", pane.content, "TOPLEFT", math.max(x - gap, 24), -bottom)
			right:SetText(runs[n].label)
			Ink(right, theme.muted)
		end
	end
	return bottom + 12
end

-- An open world zone entry's: it has no number, no route and no cycle.
local function ZoneTip(r)
	TipTitle(r.zone)
	TipPair("Character", r.char or "?")
	TipPair("Started", r.started)
	TipPair("Time in the zone", r.time)
	if r.open then
		TipLine("In progress", theme.accent2)
	end
	if r.est then
		TipLine("Gold includes auction prices (est)")
	end
end

local function RunTip(r)
	TipTitle("Run " .. r.number)
	TipPair("Dungeon", r.dungeon or "?")
	TipPair("Character", r.char or "?")
	TipPair("Started", r.started)
	if r.best then
		TipLine("Fastest clear here", theme.money.gold)
	end
	if r.open then
		TipLine("In progress", theme.accent2)
	end
	if not r.cleared and r.routed then
		TipLine("Not cleared: the time runs to the exit")
	elseif not r.routed then
		TipLine("No route: the time runs from entry to exit")
	end
	if r.elsewhere then
		TipLine("Another dungeon: its boss times are not in these columns")
	end
	if r.cycleValue and r.timeValue then
		TipPair("Cycle", r.cycle .. " (run " .. r.time .. " + between "
			.. ns.Duration(math.max(0, r.cycleValue - r.timeValue)) .. ")")
	end
	if r.waited then
		TipLine(r.waited, WAITED)
	end
	if r.est then
		TipLine("Gold includes auction prices (est)")
	end
end

local SPLITS_X, SPLITS_W = 246, 166 -- the boss columns' room, at the minimum width

-- Run, started, time and cycle, a column per route boss, then gold and deaths.
local function RunColumns(names)
	local columns = {
		{ 12, 60, "LEFT", "Run" }, { 74, 78, "LEFT", "Started" }, { 154, 44, nil, "Time" }, { 200, 44, nil, "Cycle" },
	}
	-- The boss columns share what a wider window adds.
	local e = Extra()
	local from, to = SPLITS_X, SPLITS_X + SPLITS_W + e
	local width = (to - from) / math.max(1, #names)
	for i, name in ipairs(names) do
		columns[#columns + 1] = { math.floor(from + (i - 1) * width), math.floor(width) - 4, nil, name }
	end
	columns[#columns + 1] = { 412 + e, 80, nil, "Gold" }
	columns[#columns + 1] = { 492 + e, 44, nil, "Deaths" }
	return columns
end

-- The table is virtual: All time can hold hundreds of runs, so only the rows in
-- view (plus one either side) are laid out and filled, from a pool of at most a
-- screenful, and the content is as tall as every row. The rows have their own
-- pools (pane.runList, which reads everything else from the pane), so the pane's
-- draw leaves them alone; FillRuns fills them again whenever the pane scrolls.
local function FillRuns(pane)
	local list = pane.runList
	local v = list and list.v
	if not v then
		return
	end
	-- The pane clamps its scroll after a draw; until then read it clamped here.
	local at = math.min(pane.scroll:GetVerticalScroll() or 0, math.max(0, list.total - pane.view))
	local first = math.max(0, math.floor((at - list.top) / ROW))
	local last = math.min(v.count - 1, first + math.ceil(pane.view / ROW) + 1)
	if not list.dirty and list.first == first and list.last == last then
		return
	end
	list.dirty, list.first, list.last = false, first, last
	local columns, splits = list.columns, #v.columns
	Begin(list)
	-- Newest first, so the run being played is on top: slot k holds run count - k.
	for k = first, last do
		local r = v.rows[v.count - k]
		local y = list.top + k * ROW
		local row = Row(list, "run", y, ROW, columns)
		if not row.mark then
			row.mark = Solid(row, "ARTWORK")
			row.mark:SetSize(6, 6)
			row.mark:SetPoint("LEFT", row, "LEFT", 2, 0)
			row.badge = Text(row, 9)
			row.zone = Text(row, 11)
			row.waitIcon = row:CreateTexture(nil, "ARTWORK")
			row.waitIcon:SetSize(WAIT_ICON_SIZE, WAIT_ICON_SIZE)
			row.waitIcon:SetTexture(WAIT_ICON)
			row.waitIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trim the icon's border
			row.wait = Text(row, 9)
			row.wait:SetPoint("LEFT", row.waitIcon, "RIGHT", 2, 0)
			-- The wheel scrolls the pane, then fills what came into view.
			row:SetScript("OnMouseWheel", function(_, delta)
				Wheel(list, delta)
				FillRuns(list.pane)
			end)
		end
		local cells = row.cells
		cells[1]:SetText(r.number)
		Fill(row.mark, theme.accent2)
		row.mark:SetShown(r.open)
		-- The badge follows the number; where it would run into Started (a long
		-- run number), the number itself turns gold instead (its tooltip says why).
		local badgeAt = columns[1][1] + cells[1]:GetStringWidth() + 5
		row.badge:ClearAllPoints()
		row.badge:SetPoint("LEFT", row, "LEFT", badgeAt, 0)
		row.badge:SetText(r.best and "FASTEST" or "")
		Ink(row.badge, theme.money.gold)
		if r.best and badgeAt + row.badge:GetStringWidth() > columns[2][1] - 2 then
			row.badge:SetText("")
			Ink(cells[1], theme.money.gold)
		end
		-- The watch icon and m:ss after the number (and the badge); the tooltip has the
		-- full wording. Left off where the two would run into Started.
		local waitAt = badgeAt
		if row.badge:GetText() ~= "" then
			waitAt = waitAt + row.badge:GetStringWidth() + 5
		end
		row.waitIcon:ClearAllPoints()
		row.waitIcon:SetPoint("LEFT", row, "LEFT", waitAt, 0)
		row.wait:SetText(r.waited and (r.waited:gsub("^waited ", "")) or "")
		Ink(row.wait, WAITED)
		local shown = r.waited ~= nil
		if shown and waitAt + WAIT_ICON_SIZE + 2 + row.wait:GetStringWidth() > columns[2][1] - 2 then
			row.wait:SetText("")
			shown = false
		end
		row.waitIcon:SetShown(shown)
		cells[2]:SetText(r.started)
		Ink(cells[2], theme.muted)
		cells[3]:SetText(r.time)
		Ink(cells[3], r.cleared and theme.text or theme.muted)
		cells[4]:SetText(r.cycle)
		Ink(cells[4], theme.muted)
		-- A zone entry has no number and no splits: its name goes where they would be.
		if r.zone then
			cells[1]:SetText("Zone")
			Ink(cells[1], theme.muted)
		end
		row.zone:ClearAllPoints()
		row.zone:SetPoint("LEFT", row, "LEFT", SPLITS_X + 12, 0)
		row.zone:SetWidth(SPLITS_W + Extra() - 12)
		row.zone:SetText(r.zone or "")
		Ink(row.zone, theme.text)
		for j = 1, splits do
			cells[4 + j]:SetText(r.splits[j] or "")
			if r.splits[j] == "-" then
				Ink(cells[4 + j], theme.muted)
			end
		end
		cells[5 + splits]:SetText(r.gold .. (r.est and (" " .. Code(theme.muted) .. "est|r") or ""))
		cells[6 + splits]:SetText(r.deaths)
		Ink(cells[6 + splits], r.deaths ~= "0" and theme.neg or theme.muted)
		row.tip, row.data = r.zone and ZoneTip or RunTip, r
	end
	Finish(list)
end

function Draw.runs(pane, db, now)
	local v = View.Runs(db, now, selected)
	if not pane.runList then
		pane.runList = setmetatable({ pools = {}, pane = pane }, { __index = pane })
		pane.scroll:HookScript("OnVerticalScroll", function()
			FillRuns(pane)
		end)
		pane.scroll:HookScript("OnMouseWheel", function()
			FillRuns(pane)
		end)
	end
	local list = pane.runList
	list.v, list.dirty = nil, true
	if v.empty then
		Begin(list)
		Finish(list)
		return v, 0
	end
	local y = 0
	if v.killTimes and #v.killTimes.rows > 0 then
		y = Section(pane, y, "Kill times")
		y = Timeline(pane, y, v.killTimes)
	end
	if #v.chart.runs > 0 then -- none in a session of farming alone
		y = Section(pane, y, ForSession(db, "Gold per run"))
		y = Chart(pane, y, v.chart.runs)
	end
	y = Section(pane, y, ForSession(db, v.title))
	local columns = RunColumns(v.columns)
	y = Head(pane, y, columns)
	list.v, list.columns, list.top, list.total = v, columns, y, y + v.count * ROW + 4
	FillRuns(pane)
	return v, list.total
end

--------------------------------------------------------------------------
-- Records
--------------------------------------------------------------------------

local function NewRecord(pane)
	local cell = CreateFrame("Frame", nil, pane.content)
	cell.bg = Solid(cell, "BACKGROUND")
	cell.bg:SetAllPoints()
	cell.bg:SetColorTexture(1, 1, 1, 0.035)
	cell.edge = Solid(cell, "BORDER")
	cell.edge:SetPoint("TOPLEFT")
	cell.edge:SetPoint("BOTTOMLEFT")
	cell.edge:SetWidth(2)
	cell.label = Text(cell, 9)
	cell.label:SetPoint("TOPLEFT", 10, -7)
	cell.value = Text(cell, 15)
	cell.value:SetPoint("TOPLEFT", 10, -18)
	cell.sub = Text(cell, 10)
	cell.sub:SetPoint("BOTTOMLEFT", 10, 6)
	return cell
end

local function DrawRecord(cell, r, width)
	Fill(cell.edge, theme.money.gold)
	cell.label:SetText(r.label:upper())
	Ink(cell.label, theme.muted)
	cell.value:SetWidth(width - 20)
	if r.q then
		cell.value:SetText("[" .. r.value .. "]")
		cell.value:SetTextColor(Kit.QualityColour(r.q))
	else
		cell.value:SetText(r.value)
		Ink(cell.value, theme.text)
	end
	cell.sub:SetWidth(width - 20)
	cell.sub:SetText(r.sub or "")
	Ink(cell.sub, theme.muted)
end

function Draw.records(pane, db, now)
	local v = View.Records(db, now)
	if v.empty then
		return v, 0
	end
	local width = (INNER - GAP) / 2
	for i, r in ipairs(v.rows) do
		local cell = Get(pane, "record", NewRecord)
		cell:SetSize(width, CELL_H)
		At(pane, cell, ((i - 1) % 2) * (width + GAP), math.floor((i - 1) / 2) * (CELL_H + GAP))
		DrawRecord(cell, r, width)
	end
	local y = math.ceil(#v.rows / 2) * (CELL_H + GAP) - GAP
	if #v.fights > 0 then
		y = Section(pane, y, "Fastest fight per boss")
		local n = #v.fights
		local fw = (INNER - GAP * (n - 1)) / n
		for i, f in ipairs(v.fights) do
			local cell = Get(pane, "fight", NewRecord)
			cell:SetSize(fw, CELL_H)
			At(pane, cell, (i - 1) * (fw + GAP), y)
			DrawRecord(cell, { label = f.name, value = f.value, sub = f.sub or "fight length" }, fw)
		end
		y = y + CELL_H
	end
	return v, y + 4
end

--------------------------------------------------------------------------
-- Career
--------------------------------------------------------------------------

-- What the Kills list shows: nil for the five most killed, or a dungeon key; or
-- Farm.WORLD for the Open World page. Not saved; the window opens on the top five.
local careerPick
local openZones = {} -- the Open World page's zones opened to their visits, by zone key
local CHIP_H, CHIP_PAD, CHIP_GAP = 18, 8, 4

local function NewChip(pane)
	local chip = Kit.FlatButton(pane.content, "", 10, function(self)
		careerPick = self.key
		Redraw()
	end)
	chip:EnableMouseWheel(true)
	chip:SetScript("OnMouseWheel", function(_, delta)
		Wheel(pane, delta)
	end)
	return chip
end

-- A line of chips, each as wide as its words, wrapping when the pane runs out;
-- the chosen one is edged and tinted.
local function Chips(pane, y, chips)
	local x = 0
	for _, c in ipairs(chips) do
		local chip = Get(pane, "careerChip", NewChip)
		chip.key = c.key
		chip.text:SetText(c.label)
		local width = math.ceil(chip.text:GetStringWidth() or 0) + CHIP_PAD * 2
		if x > 0 and x + width > INNER then
			x, y = 0, y + CHIP_H + CHIP_GAP
		end
		chip:SetSize(width, CHIP_H)
		At(pane, chip, x, y)
		Kit.PaintButton(chip, theme, c.on and theme.accent2 or nil)
		Fill(chip.bg, c.on and theme.accent2 or WHITE, c.on and 0.22 or 0.06)
		Ink(chip.text, c.on and theme.text or theme.muted)
		x = x + width + CHIP_GAP
	end
	return y + CHIP_H + 6
end

local function BossTip(b)
	TipTitle(b.name)
	for _, pair in ipairs(b.tip) do
		TipPair(pair[1], pair[2])
	end
end

-- A thin bar `share` full: a faint track and its fill.
local function Progress(pane, x, y, width, share, colour)
	local track = Get(pane, "careerTrack", Tex("ARTWORK"))
	At(pane, track, x, y)
	track:SetSize(width, 3)
	Fill(track, WHITE, 0.08)
	local fill = Get(pane, "careerFill", Tex("OVERLAY"))
	local filled = math.floor(width * math.min(1, share) + 0.5)
	if filled > 0 then
		At(pane, fill, x, y)
		fill:SetSize(filled, 3)
		Fill(fill, colour)
	else
		fill:Hide()
	end
end

-- A boss a row: its place in the list, name (and dungeon, on the top five), kills,
-- the bar to its next round number and how far that is. Hover for the rest.
local BOSS_BAR, BOSS_SUB, BOSS_KILLS = 110, 64, 36

local function BossRows(pane, y, bosses)
	local subX = INNER - BOSS_SUB
	local barX = subX - 10 - BOSS_BAR
	local killX = barX - 10 - BOSS_KILLS
	local columns = { { 0, 16, "LEFT" }, { 20, killX - 26, "LEFT" }, { killX, BOSS_KILLS }, { subX, BOSS_SUB } }
	local muted = Code(theme.muted)
	for _, b in ipairs(bosses) do
		local row = Row(pane, "careerBossRow", y, ROW, columns)
		row.cells[1]:SetText(b.rank)
		Ink(row.cells[1], theme.muted)
		row.cells[2]:SetText(b.name .. (b.place and ("  " .. muted .. b.place .. "|r") or ""))
		row.cells[3]:SetText(b.value)
		row.cells[4]:SetText(b.sub)
		Ink(row.cells[4], theme.muted)
		row.tip, row.data = BossTip, b
		Progress(pane, barX, y + math.floor(ROW / 2) - 1, BOSS_BAR, b.share, theme.bar.boss)
		y = y + ROW
	end
	return y + 6
end

-- One line of small muted figures, `parts` joined by a spaced dash.
local function Extras(pane, y, parts)
	local text = Get(pane, "careerExtra", Label(10))
	At(pane, text, 0, y)
	text:SetWidth(INNER)
	text:SetText(table.concat(parts, "   -   "))
	Ink(text, theme.muted)
	return y + 16
end

local function CareerHeader(pane, v)
	local label = Get(pane, "careerLabel", Label(9))
	At(pane, label, 0, 0)
	label:SetText(v.title:upper())
	Ink(label, theme.muted)
	local gold = Get(pane, "careerGold", Label(20))
	At(pane, gold, 0, 12)
	gold:SetText(v.gold .. (v.est and (" " .. Code(theme.muted) .. "est|r") or ""))
	Ink(gold, theme.text)
	local since = Get(pane, "careerRight", Label(11, "RIGHT"))
	since:ClearAllPoints()
	since:SetPoint("TOPRIGHT", pane.content, "TOPLEFT", INNER, -6)
	since:SetText(Code(theme.muted) .. "Farming since|r " .. v.since)
	Ink(since, theme.text)
	local sub = Get(pane, "careerRight", Label(11, "RIGHT"))
	sub:ClearAllPoints()
	sub:SetPoint("TOPRIGHT", pane.content, "TOPLEFT", INNER, -22)
	sub:SetText(v.sub)
	Ink(sub, theme.muted)
	return 44
end

local function TimeBar(pane, y, t)
	local colours = {
		clearing = { theme.accent, 1 }, after = { theme.accent, 0.5 }, outside = { theme.muted, 0.35 },
	}
	local x = 0
	for _, seg in ipairs(t.segments) do
		local tex = Get(pane, "careerTime", Tex("ARTWORK"))
		local width = math.floor(seg.share * INNER + 0.5)
		if width > 0 then
			At(pane, tex, x, y)
			tex:SetSize(width, 12)
			Fill(tex, colours[seg.key][1], colours[seg.key][2])
			x = x + width
		else
			tex:Hide()
		end
	end
	local left = 0
	for _, seg in ipairs(t.segments) do
		local dot = Get(pane, "careerTimeDot", Tex("ARTWORK"))
		At(pane, dot, left, y + 19)
		dot:SetSize(6, 6)
		Fill(dot, colours[seg.key][1], colours[seg.key][2])
		local text = Get(pane, "careerTimeText", Label(10))
		At(pane, text, left + 9, y + 17)
		text:SetText(seg.label .. " " .. Code(theme.text) .. seg.value .. "|r")
		Ink(text, theme.muted)
		left = left + 9 + text:GetStringWidth() + 16
	end
	return y + 34
end

local function Milestones(pane, y, list)
	local x = 0
	for _, m in ipairs(list) do
		local text = Get(pane, "careerMile", Label(11))
		At(pane, text, x, y)
		text:SetText(m.label)
		Ink(text, theme.text)
		local tx = x + math.floor(text:GetStringWidth() + 0.5) + 6
		Progress(pane, tx, y + 5, 46, m.share, theme.accent2)
		x = tx + 46 + 20
	end
	return y + 16
end

local function GatheredTip(g)
	TipTitle(g.label)
	for _, item in ipairs(g.items) do
		TipPair(item.name, "x" .. item.n)
	end
end

local function ZoneRowTip(z)
	TipTitle(z.name)
	TipPair("Time in the zone", z.time)
	TipLine(openZones[z.key] and "Click to close" or "Click for each visit")
end

local function ToggleZone(row)
	local z = row.data
	if z then
		openZones[z.key] = not openZones[z.key] or nil
		Redraw()
	end
end

-- The Open World page under the tiles: the chips (where the Kills list has them), the
-- gold by source, what each profession gathered, then a row per zone, which a click
-- opens to one line per visit, newest first.
local function OpenWorldPage(pane, y, v)
	local muted = Code(theme.muted)
	local function Est(e)
		return e.gold .. (e.est and (" " .. muted .. "est|r") or "")
	end
	y = Section(pane, y, "Where it came from")
	y = Chips(pane, y, v.chips)
	y = Sources(pane, y, v.world.sources)

	if #v.world.gathered > 0 then
		y = Section(pane, y, "Gathered")
		local columns = { { 0, 116, "LEFT" }, { BAR_X, INNER - BAR_X - 60, "LEFT" }, { INNER - 56, 56 } }
		for _, g in ipairs(v.world.gathered) do
			local row = Row(pane, "worldGather", y, ROW, columns)
			row.cells[1]:SetText(g.label)
			row.cells[2]:SetText(g.text)
			Ink(row.cells[2], theme.muted)
			row.cells[3]:SetText(g.count)
			row.tip, row.data = GatheredTip, g
			y = y + ROW
		end
	end

	y = Section(pane, y, "Zones")
	local e = Extra()
	local function Columns(indent)
		return { { indent, 250 + e - indent, "LEFT" }, { 254 + e, 60 }, { 318 + e, 100 }, { 422 + e, 114 } }
	end
	local head = Columns(0)
	head[1][4], head[2][4], head[3][4], head[4][4] = "Zone", "Time", "Per hour", "Gold"
	y = Head(pane, y, head)
	for _, z in ipairs(v.world.zones) do
		local row = Row(pane, "worldZone", y, ROW, Columns(0))
		row.cells[1]:SetText(z.name .. "  " .. muted .. (openZones[z.key] and "-" or "+") .. "|r")
		row.cells[2]:SetText(z.time)
		row.cells[3]:SetText(z.perHour)
		row.cells[4]:SetText(Est(z))
		row.tip, row.data = ZoneRowTip, z
		row:SetScript("OnClick", function(self)
			ns.Protect(ToggleZone, self)
		end)
		y = y + ROW
		for _, visit in ipairs(openZones[z.key] and z.entries or {}) do
			local line = Row(pane, "worldVisit", y, SUB_ROW, Columns(22), 10)
			line.line:Hide()
			line.cells[1]:SetText(visit.started .. ", " .. visit.char .. (visit.open and " (now)" or ""))
			line.cells[2]:SetText(visit.time)
			line.cells[3]:SetText(visit.perHour)
			line.cells[4]:SetText(Est(visit))
			for i = 1, 3 do
				Ink(line.cells[i], theme.muted)
			end
			y = y + SUB_ROW
		end
	end
	return y
end

function Draw.career(pane, db, now)
	local me = ns.Call(UnitName, "player")
	local v = View.Career(db, now, careerPick, me and db.profs[me])
	if v.empty then
		return v, 0
	end
	local y = CareerHeader(pane, v)

	local n = #v.tiles
	local tw = (INNER - GAP * (n - 1)) / n
	for i, t in ipairs(v.tiles) do
		local cell = Get(pane, "record", NewRecord)
		cell:SetSize(tw, CELL_H)
		At(pane, cell, (i - 1) * (tw + GAP), y)
		DrawRecord(cell, t, tw)
	end
	y = y + CELL_H

	if v.world then
		return v, OpenWorldPage(pane, y, v) + 4
	end

	if #v.bosses > 0 or #v.chips > 1 then -- with no kill yet, the chips still reach Open World
		y = Section(pane, y, "Kills")
		y = Chips(pane, y, v.chips)
		y = BossRows(pane, y, v.bosses)
	end
	y = Extras(pane, y, v.extras)

	y = Section(pane, y, "Time")
	y = TimeBar(pane, y, v.time)
	y = Extras(pane, y, v.time.extras)

	y = Section(pane, y, "Loot and luck")
	y = QualityBar(pane, y, v.quality)
	local hw = (INNER - GAP) / 2
	local drop = Get(pane, "record", NewRecord)
	drop:SetSize(hw, CELL_H)
	At(pane, drop, 0, y)
	local best = v.bestDrop
	DrawRecord(drop, {
		label = "Best drop", value = best and best.name or "-", q = best and best.q, sub = best and best.value,
	}, hw)
	if v.hunt then
		local hunt = Get(pane, "careerHunt", NewRecord)
		hunt:SetSize(hw, CELL_H)
		At(pane, hunt, hw + GAP, y)
		DrawRecord(hunt, {
			label = v.hunt.found and "The hunt: found!" or "The hunt", value = v.hunt.name, q = v.hunt.q, sub = v.hunt.sub,
		}, hw)
		local r, g, b = Kit.QualityColour(v.hunt.q)
		hunt.edge:SetColorTexture(r, g, b)
		hunt.bg:SetColorTexture(r, g, b, v.hunt.found and 0.22 or 0.06)
	end
	y = y + CELL_H

	y = Section(pane, y, "Next milestones")
	y = Milestones(pane, y, v.milestones)
	return v, y + 4
end

--------------------------------------------------------------------------
-- Drawing the frame
--------------------------------------------------------------------------

local ALL_TIME = { records = true, career = true }

-- The session dropdown and its played line say nothing about an all-time tab.
local function DrawTabs()
	Kit.PaintTabs(w.tabs, current, theme)
	local alpha = ALL_TIME[current] and 0.45 or 1
	w.drop:SetAlpha(alpha)
	w.info:SetAlpha(alpha)
end

-- Until the player sizes the window, a tab taller than the view makes it grow to
-- fit, as far as the screen allows. Returns true when it grew.
local function Grow(needed)
	local hud = ns.db.hud
	if hud.winH then
		return false
	end
	local screen = (UIParent:GetHeight() or 0) - 40
	local want = math.min(needed + CHROME, screen)
	if want <= frame:GetHeight() + 0.5 then
		return false
	end
	frame:SetHeight(want)
	VIEW = want - CHROME
	return true
end

local function DrawPane(db, now)
	local pane = Pane(current)
	pane.view = VIEW
	pane.content:SetWidth(INNER)
	Begin(pane)
	-- Protected so a tab that throws still finishes its pool (no stale rows left
	-- showing) and the window, its header and the other tabs keep working.
	local model, height
	if not ns.Protect(function()
		model, height = Draw[current](pane, db, now)
	end) then
		model, height = {}, 0
	end
	Finish(pane)
	pane.height = height or 0
	if pane.height > VIEW and Grow(pane.height) then
		return DrawPane(db, now) -- laid out again at the new size
	end
	pane.content:SetHeight(math.max(1, pane.height))
	local range = math.max(0, pane.height - VIEW)
	if (pane.scroll:GetVerticalScroll() or 0) > range then
		pane.scroll:SetVerticalScroll(range)
	end
	Thumb(pane)
	Fill(pane.thumb, theme.accent, 0.6)
	w.empty:SetShown(model.empty and true or false)
end

-- The cached View.SessionInfo, worked out again when forced or when the session,
-- the number of runs, the open run, the zone entries (closedRev: one filed or reopened;
-- the open one's id) or the number of cap blocks has changed (each changes the list's
-- labels: a block adds ", capped").
local function Sessions(db, now, force)
	local key = tostring(db.session and db.session.id) .. ":" .. #db.runs .. ":" .. tostring(db.open and db.open.id)
		.. ":" .. #(db.blocks or {}) .. ":" .. tostring(db.closedRev)
		.. ":" .. tostring(db.farm and db.farm.run and db.farm.run.id)
	if force or not sessions or key ~= sessionsKey then
		sessions, sessionsKey = View.SessionInfo(db, now), key
	end
	return sessions
end

-- The session to show, checked against the list (a wipe can remove it), and its label.
local function SessionLabel(db, now)
	local list = Sessions(db, now).list
	for _, entry in ipairs(list) do
		if entry.id == selected then
			return entry.label
		end
	end
	selected = View.DefaultSession(db)
	for _, entry in ipairs(list) do
		if entry.id == selected then
			return entry.label
		end
	end
	return "All time"
end

local function DrawHeader(db, now)
	w.session:SetText(SessionLabel(db, now))
	local h = View.Header(db, now, selected)
	w.info:SetText(h.empty and "" or (h.length .. " played, " .. h.runs))
end

Redraw = function()
	if not frame or not frame:IsShown() then
		return
	end
	local db, now = ns.db, ns.Now()
	DrawHeader(db, now)
	DrawPane(db, now)
end

-- From UI.Refresh, on every tracked change: a burst of them is drawn once,
-- COALESCE seconds after the first. Nothing while the window is hidden.
function Window.Refresh()
	if pending or not frame or not frame:IsShown() then
		return
	end
	pending = true
	ns.After(COALESCE, function()
		pending = false
		Redraw()
	end)
end

-- Brings a tab to the front, fading it in when it changes.
function Window.Select(key)
	local changed = key ~= current
	current = key
	ns.db.hud.tab = key
	for k, pane in pairs(panes) do
		pane.scroll:SetShown(k == key)
	end
	local pane = Pane(key)
	pane.chartKey = nil -- the Overview graph draws in each time its tab is shown
	pane.scroll:Show()
	DrawTabs()
	Redraw()
	if changed then
		Anim.FadeIn(pane.scroll, FADE, 4)
	end
end

local function Choose(id)
	selected = id
	Pane(current).chartKey = nil
	Sessions(ns.db, ns.Now(), true)
	Redraw()
	Anim.FadeIn(Pane(current).scroll, FADE, 4)
end

-- The session menu. MenuUtil is the client's menu (social_diary uses it on this
-- client); without it, a click steps to the next session in the list.
local function OpenSessions(owner)
	local list = Sessions(ns.db, ns.Now(), true).list
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(owner, function(_, root)
			root:CreateTitle("Show")
			for _, entry in ipairs(list) do
				root:CreateRadio(entry.label, function()
					return selected == entry.id
				end, function()
					ns.Protect(Choose, entry.id)
				end)
			end
		end)
		return
	end
	for i, entry in ipairs(list) do
		if entry.id == selected then
			Choose((list[i + 1] or list[1]).id)
			return
		end
	end
	Choose(list[1].id)
end

--------------------------------------------------------------------------
-- Painting (theme colours)
--------------------------------------------------------------------------

local function Paint()
	local key = Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player"))
	theme = Theme.Get(key)
	Anim.Gradient(w.bg, "VERTICAL", Kit.Faded(theme.bg, 0.96), Kit.Faded(theme.panel, 0.96))
	Anim.Gradient(w.header, "VERTICAL", Kit.Faded(theme.hdr2, 1), Kit.Faded(theme.hdr1, 1))
	FillAll(w.edges, theme.accent, 0.55)
	Fill(w.tabLine, theme.accent, 0.35)
	Fill(w.footLine, WHITE, 0.06)

	Kit.PaintCrest(w.crest, key, theme)

	FillAll(w.drop.edges, theme.accent, 0.5)
	w.drop.arrow:SetVertexColor(theme.muted[1], theme.muted[2], theme.muted[3])
	Ink(w.session, theme.text)
	Ink(w.info, theme.muted)
	Ink(w.prices, theme.muted)
	Kit.PaintClose(w.close, theme)
	Ink(w.footer, theme.muted)
	Ink(w.empty, theme.muted)
	for _, button in ipairs(w.buttons) do
		Kit.PaintButton(button, theme)
	end
	DrawTabs()
end

--------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------

local function BuildHeader()
	w.header = Solid(frame, "BORDER")
	w.header:SetPoint("TOPLEFT", 1, -1)
	w.header:SetPoint("TOPRIGHT", -1, -1)
	w.header:SetHeight(HEADER - 1)

	local box = Kit.Crest(frame, 18)
	box:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -6)
	w.crest = box

	-- The session dropdown: the label of what is shown and a down arrow.
	local drop = CreateFrame("Button", nil, frame)
	drop:SetSize(240, 18) -- fits "Dec 22 23:47, Blackrock Spire, 2 runs"; the rest is cut
	drop:SetPoint("LEFT", box, "RIGHT", 8, 0)
	local bg = Solid(drop, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1, 0.06)
	drop.edges = Kit.Border(drop)
	local hover = drop:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, 0.06)
	drop.arrow = drop:CreateTexture(nil, "OVERLAY")
	drop.arrow:SetSize(14, 14)
	drop.arrow:SetPoint("RIGHT", drop, "RIGHT", -3, -1)
	drop.arrow:SetTexture(ARROW_DOWN)
	w.session = Text(drop, 11)
	w.session:SetPoint("LEFT", drop, "LEFT", 6, 0)
	w.session:SetPoint("RIGHT", drop.arrow, "LEFT", -2, 0)
	drop:SetScript("OnClick", function(self)
		ns.Protect(OpenSessions, self)
	end)
	drop.tip, drop.data = function(text)
		TipLine(text, theme.text)
	end, "Pick a session, or all time. Records and Career always cover all time."
	drop:SetScript("OnEnter", Enter)
	drop:SetScript("OnLeave", HideTip)
	w.drop = drop

	w.info = Text(frame, 10)
	w.info:SetPoint("LEFT", drop, "RIGHT", 8, 0)

	local close = Kit.CloseButton(frame, function()
		frame:Hide()
	end)
	close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)
	w.close = close

	w.prices = Text(frame, 9, "RIGHT")
	w.prices:SetPoint("RIGHT", close, "LEFT", -6, 0)
	w.prices:SetText(View.PRICES)
	-- The played line gives way (cut short) before it runs into the prices note.
	w.info:SetPoint("RIGHT", w.prices, "LEFT", -8, 0)
end

local function BuildTabs()
	w.tabLine = Solid(frame, "BORDER")
	w.tabLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(HEADER + TABS))
	w.tabLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -(HEADER + TABS))
	w.tabLine:SetHeight(1)
	w.tabs = Kit.Tabs(frame, w.tabLine, PAD - 4, TABS - 4, TAB_LIST, function(key)
		Window.Select(key)
	end)
end

local function Share()
	local text = View.ShareLine(ns.db, ns.Now(), selected)
	-- Opens the chat box with the line in it; the player sends it, or not.
	if ChatFrame_OpenChat then
		ChatFrame_OpenChat(text)
	else
		ns.Print(text)
	end
end

-- Also the glance panel's flag button.
function Window.NewSession()
	ns.Tracker.NewSession()
	selected = View.DefaultSession(ns.db)
	Sessions(ns.db, ns.Now(), true)
	ns.UI.Refresh()
	Redraw()
end

local function BuildFooter()
	w.footLine = Solid(frame, "BORDER")
	w.footLine:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, FOOTER)
	w.footLine:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, FOOTER)
	w.footLine:SetHeight(1)
	w.footer = Text(frame, 10)
	w.footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 10)
	w.footer:SetText(View.FOOTER)

	local settings = FlatButton(frame, "Settings", 64, function()
		ns.Settings.Toggle()
	end)
	settings:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(GRIP + 6), 6) -- clear of the resize grip
	local new = FlatButton(frame, "End session", 112, Window.NewSession,
		"Wraps up this session and prints its summary. Nothing is deleted.")
	new:SetPoint("RIGHT", settings, "LEFT", -6, 0)
	local share = FlatButton(frame, "Share to chat", 90, Share,
		"Puts a summary of what is shown in the chat box, for you to send or not.")
	share:SetPoint("RIGHT", new, "LEFT", -6, 0)
	w.buttons = { settings, new, share }
end

-- INNER and VIEW from the window's size.
Measure = function()
	INNER = math.floor(frame:GetWidth() + 0.5) - PAD * 2
	VIEW = math.floor(frame:GetHeight() + 0.5) - CHROME
end

-- The corner grip: drag to resize. The panes stretch while dragging and are laid
-- out again on release, when the size is saved. The game's own chat-frame grip
-- art, so it looks like every other resizable window.
local function BuildGrip()
	frame:SetResizable(true)
	if frame.SetResizeBounds then
		frame:SetResizeBounds(MIN_W, MIN_H)
	elseif frame.SetMinResize then
		frame:SetMinResize(MIN_W, MIN_H)
	end
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(GRIP, GRIP)
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
	grip:SetFrameLevel(frame:GetFrameLevel() + 10)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then
			frame:StartSizing("BOTTOMRIGHT")
		end
	end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		local hud = ns.db.hud
		hud.winW = math.floor(frame:GetWidth() + 0.5)
		hud.winH = math.floor(frame:GetHeight() + 0.5)
		Measure()
		ns.Protect(Redraw)
	end)
	grip:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Drag to resize", 1, 1, 1)
		GameTooltip:Show()
	end)
	grip:SetScript("OnLeave", HideTip)
	w.grip = grip
end

local function Build()
	frame = CreateFrame("Frame", "StackinWindow", UIParent)
	local hud = ns.db.hud
	frame:SetSize(math.max(MIN_W, tonumber(hud.winW) or MIN_W), math.max(MIN_H, tonumber(hud.winH) or DEFAULT_H))
	Measure()
	frame:SetPoint("CENTER")
	-- Above the panel; below the settings window (DIALOG), which opens from here.
	frame:SetFrameStrata("HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetScript("OnHide", HideTip)
	frame:Hide()
	tinsert(UISpecialFrames, "StackinWindow") -- Escape closes it

	w.bg = Solid(frame, "BACKGROUND")
	w.bg:SetAllPoints()
	w.edges = Kit.Border(frame)
	BuildHeader()
	BuildTabs()
	BuildFooter()

	local body = CreateFrame("Frame", nil, frame)
	body:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(HEADER + TABS + 1))
	body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, FOOTER + 1)
	w.body = body
	w.empty = Text(body, 12, "CENTER")
	w.empty:SetPoint("CENTER", body, "CENTER", 0, 10)
	w.empty:SetText(View.EMPTY)
	w.empty:Hide()
	BuildGrip()
end

-- The saved tab, or Overview for one no longer there (a save from before the
-- Sources tab was folded into Overview) or anything unknown.
local function ValidTab(key)
	for _, def in ipairs(TAB_LIST) do
		if def.key == key then
			return key
		end
	end
	return TAB_LIST[1].key
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------

-- A build that throws is thrown away, so the next open builds afresh rather than
-- painting a half-made window.
local function TryBuild()
	if ns.Protect(Build) then
		return true
	end
	if frame then
		frame:Hide()
	end
	frame = nil
	w, panes = {}, {}
	return false
end

function Window.Toggle()
	if not frame and not TryBuild() then
		return
	end
	if frame:IsShown() then
		frame:Hide()
		return
	end
	selected = View.DefaultSession(ns.db)
	careerPick, openZones = nil, {}
	ns.Protect(Sessions, ns.db, ns.Now(), true)
	ns.Protect(Paint)
	frame:Show()
	current = nil
	Window.Select(ValidTab(ns.db.hud.tab))
end

-- Repaints in the chosen theme, fading the window in over 0.3 s.
function Window.ApplyTheme()
	if not frame then
		return
	end
	Paint()
	Redraw()
	if frame:IsShown() then
		Anim.FadeIn(frame, THEME_FADE, 0)
	end
end
