local _, ns = ...

-- The settings window, opened from the panel's cog, the window's Settings button or
-- /stackin config. Five small tabs (settings mockup v3, approved by the user):
--   Look    a theme list; the panel's lock, click-through, animations and drop
--           cards, with how long a boss card stays and the worth a white or grey
--           needs for its own row on it; under "More" showing the panel on
--           entering, and reset position.
--   Sounds  on / off, and a small table: each boss loot sound, the gold and silver
--           a drop must be worth for it (typed), and a button to hear it.
--   Loot    auction prices; the grey-item limit, the panel's trash can, a check of
--           the bags (how many greys can go, which the limit keeps) and Destroy next grey.
--   Route   the dungeon, its bosses as a scrolling tick list (the last one in
--           kill order in gold), quick picks; under "Troubleshooting" the notes.
--   Kit     this character's farm kit (src/Farmkit.lua): what to wear, carry or stock
--           (a count is the least to carry), and what is never banked; Preview and Refill kit.
-- Every control writes a saved field that existed before; the only ones the window
-- adds are db.hud.settingsTab, the tab last open, and db.hud.trash, the trash can.
--
-- The window has one fixed size, tall enough for the fullest tab with its fold
-- open, so opening a fold moves nothing. A fold is always the last thing on its
-- tab. Folds start closed each time the window opens.
--
-- Drawing: each control registers a drawer that inks it from the theme and shows
-- its saved state, so a repaint (UI.ApplyTheme) and a change are the same Draw.
-- Typed amounts go through ns.ParseAmount, the bag check
-- through Junk.Split (all tested); the rest is proven in game only.

local Data, Theme, Anim = ns.Data, ns.Theme, ns.Anim
local Kit = ns.UI.Kit
local Text, Solid, Ink, Fill, FillAll, Code = Kit.Text, Kit.Solid, Kit.Ink, Kit.Fill, Kit.FillAll, Kit.Code

local Settings = {}
ns.Settings = Settings

local WIDTH, PAD = 330, 12
local INNER = WIDTH - PAD * 2
local HEADER, TABS, FOOTER = 28, 24, 30
local TOP, BOTTOM = 10, 10                -- the body's margins
local ROW, ROW_SUB = 24, 30               -- a row, and one with a line under its label
local SECTION = 20
local SWITCH_W, SWITCH_H, KNOB = 30, 16, 12
local SLIDER_H = 18                   -- a slider row adds this under its label
local SLIDER_WAIT = 0.15              -- the most a drag waits before a full redraw
local DROP_H, LIST_ROW, LIST_MAX = 22, 20, 8 -- a dropdown, its list's rows, the most shown at once
local STRIP_W, STRIP_H = 34, 10           -- a theme's colour strip
local BOX_W, BOX_H = 34, 18               -- a typed amount
local SOUND_COL, PLAY = 92, 18            -- the sound table's amount column, its play buttons
local BAG_H = 54                          -- a bag check box
local BOSS_ROW, BOSS_VIEW = 18, 126       -- the route list: a row, and the height shown
local WHEEL = 36
local SLIDE, FADE, THEME_FADE = 0.15, 0.2, 0.3
local WHITE = { 1, 1, 1 }
local PLAY_TEXTURE = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"

local TAB_LIST = {
	{ key = "look", label = "Look" },
	{ key = "sound", label = "Sounds" },
	{ key = "loot", label = "Loot" },
	{ key = "route", label = "Route" },
	{ key = "kit", label = "Kit" },
}

local frame, theme
local w = {}           -- the frame's fixed regions
local panes = {}       -- by tab key
local folds = {}       -- every collapsible, to close them on opening
local drawers = {}     -- function(t, animate) for every control
local current          -- the tab in front
local dungeonKey       -- the dungeon the Route tab shows; nil for the one you're in (Dungeon())

--------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------

-- Inks every control from the theme and its saved state. `animate` is true after
-- a click, so a switch slides instead of jumping.
local function Draw(animate)
	if not frame then
		return
	end
	-- Each protected: one control that throws must not keep the window from opening.
	for _, fn in ipairs(drawers) do
		ns.Protect(fn, theme, animate)
	end
end

-- After a setting changed: redraw here, and let the panel and window catch up.
local function Changed()
	ns.Changed(ns.db) -- a route or a setting the panel shows
	Draw(true)
	ns.UI.Refresh()
end

local function Tip(owner, text)
	owner:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(text, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	owner:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

--------------------------------------------------------------------------
-- Controls. Each takes the pane (or fold) and the y to place it at, and returns
-- the y below it.
--------------------------------------------------------------------------

-- A small accent-coloured heading with a rule running to the right edge.
local function Section(pane, y, label)
	local text = Text(pane, 9)
	text:SetPoint("TOPLEFT", 0, y)
	text:SetText(label:upper())
	local rule = Solid(pane, "BORDER")
	rule:SetHeight(1)
	rule:SetPoint("LEFT", text, "RIGHT", 8, 0)
	rule:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	drawers[#drawers + 1] = function(t)
		Ink(text, t.accent2)
		Fill(rule, t.accent2, 0.25)
	end
	return y - SECTION
end

-- A row's label, with an optional smaller line under it. `right` is the width kept
-- clear for the row's control. The label never runs under it; a line that does not
-- fit wraps, and the row grows. Returns the row's height.
local function Label(row, label, sub, warn, right)
	local width = INNER - (right or 0)
	local text = Text(row, 12)
	text:SetWidth(width)
	text:SetText(label)
	local note
	local height = ROW
	if sub then
		text:SetPoint("TOPLEFT", 0, -3)
		note = Text(row, 10)
		note:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -2)
		note:SetWidth(width)
		note:SetWordWrap(true)
		note:SetText(sub)
		local lines = note:GetStringHeight() or 0
		height = ROW_SUB + (lines > 16 and math.floor(lines - 10) or 0)
	else
		text:SetPoint("LEFT", 0, 0)
	end
	drawers[#drawers + 1] = function(t)
		Ink(text, t.text)
		if note then
			Ink(note, warn and t.neg or t.muted)
		end
	end
	return height
end

-- The switch: a 30 x 16 track with a knob that slides 0.15 s (or jumps, with
-- reduced motion) and an accent2 track when on.
local function Switch(row)
	local sw = CreateFrame("Frame", nil, row)
	sw:SetSize(SWITCH_W, SWITCH_H)
	sw:SetPoint("RIGHT", 0, 0)
	sw.track = Solid(sw, "BACKGROUND")
	sw.track:SetAllPoints()
	sw.knob = Solid(sw, "ARTWORK")
	sw.knob:SetSize(KNOB, KNOB)
	Kit.Round(sw, sw.knob)
	local OFF, ON = 2, SWITCH_W - KNOB - 2
	local function Place(x)
		sw.x = x
		sw.knob:ClearAllPoints()
		sw.knob:SetPoint("LEFT", sw, "LEFT", x, 0)
	end
	function sw.Set(on, t, animate)
		Fill(sw.track, on and t.accent2 or WHITE, on and 0.7 or 0.12)
		sw.knob:SetVertexColor(on and 1 or 0.8, on and 1 or 0.8, on and 1 or 0.8, 1)
		local to = on and ON or OFF
		if not animate or not sw.x or Anim.Reduced() or sw.x == to then
			ns.OnUpdate(sw, nil)
			Place(to)
			return
		end
		local from, start = sw.x, GetTime()
		ns.OnUpdate(sw, function()
			local p = (GetTime() - start) / SLIDE
			if p >= 1 then
				ns.OnUpdate(sw, nil)
				Place(to)
			else
				Place(from + (to - from) * Anim.EaseOut(p))
			end
		end)
	end
	return sw
end

-- A whole row that flips a setting; the label is part of the click.
local function SwitchRow(pane, y, label, sub, get, set, warn)
	local row = CreateFrame("Button", nil, pane)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	local height = Label(row, label, sub, warn, SWITCH_W + 8)
	row:SetHeight(height)
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, 0.04)
	local sw = Switch(row)
	row:SetScript("OnClick", function()
		ns.Protect(function()
			set(not get())
			Changed()
		end)
	end)
	drawers[#drawers + 1] = function(t, animate)
		sw.Set(get() and true or false, t, animate)
	end
	return y - height
end

-- A label with a value to its right and a slider under it. `get()` gives the saved
-- number, `set(value)` takes a new one while the thumb moves, and `format(value)`
-- is the text shown on the right. min, max and step are in the same units as get.
local function SliderRow(pane, y, label, min, max, step, get, set, format)
	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	local height = ROW + SLIDER_H
	row:SetHeight(height)
	local name = Text(row, 12)
	name:SetPoint("TOPLEFT", 0, -5)
	name:SetText(label)
	local shown = Text(row, 12)
	shown:SetPoint("TOPRIGHT", 0, -5)
	shown:SetJustifyH("RIGHT")
	local slider = CreateFrame("Slider", nil, row)
	slider:SetOrientation("HORIZONTAL")
	slider:SetPoint("TOPLEFT", 0, -ROW - 2)
	slider:SetPoint("TOPRIGHT", 0, -ROW - 2)
	slider:SetHeight(SLIDER_H - 6)
	slider:SetMinMaxValues(min, max)
	slider:SetValueStep(step)
	slider:SetObeyStepOnDrag(true)
	local track = Solid(slider, "BACKGROUND")
	track:SetPoint("LEFT", 0, 0)
	track:SetPoint("RIGHT", 0, 0)
	track:SetHeight(4)
	local fill = Solid(slider, "ARTWORK")
	fill:SetPoint("LEFT", track, "LEFT", 0, 0)
	fill:SetHeight(4)
	local thumb = Solid(slider, "OVERLAY")
	thumb:SetSize(10, 14)
	slider:SetThumbTexture(thumb)
	local painting = false
	local function Show(value)
		shown:SetText(format(value))
		local span = max - min
		local share = span > 0 and (value - min) / span or 0
		fill:SetWidth(math.max(1, (INNER) * share))
	end
	-- A drag moves through many steps: each saves at once and moves this row's own
	-- text, but the full redraw and the panel's catch-up wait SLIDER_WAIT, and run
	-- once more on release, so the last value is always drawn.
	local due = false
	local function Flush()
		if due then
			due = false
			Changed()
		end
	end
	local function Later()
		if not due then
			due = true
			ns.After(SLIDER_WAIT, Flush)
		end
	end
	slider:SetScript("OnValueChanged", function(_, value)
		if painting then
			return
		end
		ns.Protect(function()
			value = math.floor((value - min) / step + 0.5) * step + min
			if value ~= get() then
				set(value)
				Show(value)
				Later()
			end
		end)
	end)
	slider:SetScript("OnMouseUp", function()
		ns.Protect(Flush)
	end)
	drawers[#drawers + 1] = function(t)
		Ink(name, t.text)
		Ink(shown, t.muted)
		Fill(track, WHITE, 0.12)
		Fill(fill, t.accent2, 0.7)
		Fill(thumb, t.accent2, 1)
		painting = true
		slider:SetValue(get())
		painting = false
		Show(get())
	end
	return y - height
end

-- A label on the left and a button on the right. `danger` gives it a red edge.
local function ButtonRow(pane, y, label, text, width, onClick, tip, danger)
	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	row:SetHeight(Label(row, label, nil, nil, width + 8))
	local button = Kit.FlatButton(row, text, width, onClick)
	button:SetPoint("RIGHT", 0, 0)
	if tip then
		Tip(button, tip)
	end
	drawers[#drawers + 1] = function(t)
		Kit.PaintButton(button, t, danger and t.neg or nil)
	end
	return y - ROW
end


-- Muted text over several lines (`lines` of them, 13 px each).
local function Lead(pane, y, text, lines)
	local fs = Text(pane, 11)
	fs:SetPoint("TOPLEFT", 0, y)
	fs:SetWidth(INNER)
	fs:SetWordWrap(true)
	fs:SetText(text)
	drawers[#drawers + 1] = function(t)
		Ink(fs, t.muted)
	end
	return y - lines * 13
end

-- A box to type a whole number in. `commit(box)` runs when Enter is pressed or the
-- box loses focus with its text changed; Escape puts the saved value back. The drawer that owns the box
-- fills it, and leaves it alone while it has focus.
local function AmountBox(parent, letters, commit)
	local box = CreateFrame("EditBox", nil, parent)
	box:SetSize(BOX_W, BOX_H)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(letters)
	box:SetFont(Kit.FONT, 11, "")
	box:SetJustifyH("RIGHT")
	box:SetTextInsets(2, 4, 0, 0)
	box.bg = Solid(box, "BACKGROUND")
	box.bg:SetAllPoints()
	box.bg:SetColorTexture(0, 0, 0, 0.35)
	box.edges = Kit.Border(box)
	local function Edge(focused)
		if theme then
			FillAll(box.edges, focused and theme.accent2 or WHITE, focused and 1 or 0.18)
		end
	end
	box:SetScript("OnEditFocusGained", function(self)
		self.before = self:GetText()
		Edge(true)
		self:HighlightText()
	end)
	box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self.cancel = true
		self:ClearFocus()
	end)
	box:SetScript("OnEditFocusLost", function(self)
		Edge(false)
		-- Escape, or leaving the box untouched, keeps the saved value as it is:
		-- the box shows whole gold and silver, and committing it would drop copper.
		if self.cancel or self:GetText() == self.before then
			self.cancel = nil
			Draw(false)
			return
		end
		ns.Protect(commit, self)
	end)
	function box.Paint(t)
		Ink(box, t.text)
		Edge(box:HasFocus())
	end
	return box
end

-- A small "g" or "s" after an amount, in the coin's colour.
local function CoinLetter(parent, letter)
	local fs = Text(parent, 11)
	fs:SetText(letter)
	drawers[#drawers + 1] = function(t)
		Ink(fs, letter == "g" and t.money.gold or t.money.silver)
	end
	return fs
end

local function Whole(copper)
	return tostring(math.floor(copper / 10000)), tostring(math.floor(copper % 10000 / 100))
end

--------------------------------------------------------------------------
-- The dropdown list: one shared list, opened under whichever dropdown was
-- clicked. A screen-wide catcher behind it closes it on a click anywhere else,
-- and on Escape.
--------------------------------------------------------------------------

local popup -- { catcher, list, scroll, content, thumb, pools, height, view }

local function ClosePopup()
	if popup then
		popup.catcher:Hide()
	end
end

-- The catcher eats keys while it is shown: Escape closes the list, every other key
-- goes on to the game. Out of combat only; in combat the list closes on a click.
local function OnKey(self, key)
	local fighting = ns.Call(InCombatLockdown) == true
	if key == "ESCAPE" then
		if not fighting then
			pcall(self.SetPropagateKeyboardInput, self, false)
		end
		ClosePopup()
	elseif not fighting then
		pcall(self.SetPropagateKeyboardInput, self, true)
	end
end

local function NewListRow(owner)
	local row = CreateFrame("Button", nil, owner.content)
	row:SetHeight(LIST_ROW)
	row.hover = row:CreateTexture(nil, "HIGHLIGHT")
	row.hover:SetAllPoints()
	row.strip = row:CreateTexture(nil, "ARTWORK")
	row.strip:SetSize(STRIP_W, STRIP_H)
	row.strip:SetPoint("LEFT", 8, 0)
	row.text = Text(row, 12)
	row.hint = Text(row, 9, "RIGHT")
	row.hint:SetPoint("RIGHT", -8, 0)
	row:SetScript("OnClick", function(self)
		ClosePopup()
		ns.Protect(self.pick, self.key)
	end)
	return row
end

local function Popup()
	if popup then
		return popup
	end
	local catcher = CreateFrame("Button", nil, frame)
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("FULLSCREEN_DIALOG")
	catcher:EnableMouse(true)
	catcher:RegisterForClicks("AnyUp") -- any button, so a right click closes it too
	catcher:SetScript("OnClick", ClosePopup)
	catcher:SetScript("OnKeyDown", OnKey)
	catcher:Hide()
	local list = CreateFrame("Frame", nil, catcher)
	list:EnableMouse(true) -- a click on the list's edge does not close it
	list.bg = Solid(list, "BACKGROUND")
	list.bg:SetAllPoints()
	list.edges = Kit.Border(list)
	local scroll = CreateFrame("ScrollFrame", nil, list)
	scroll:SetPoint("TOPLEFT", 1, -1)
	scroll:SetPoint("BOTTOMRIGHT", -1, 1)
	local content = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(content)
	popup = { catcher = catcher, list = list, scroll = scroll, content = content, pools = {},
		height = 0, view = 0, thumbX = -4 }
	popup.thumb = Solid(scroll, "OVERLAY")
	popup.thumb:SetWidth(2)
	popup.thumb:Hide()
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		Kit.Wheel(popup, delta, LIST_ROW)
	end)
	return popup
end

-- Fills a strip with a theme's two colours, or hides it.
local function Strip(tex, colours)
	if colours then
		Anim.Gradient(tex, "HORIZONTAL", Kit.Faded(colours[1], 1), Kit.Faded(colours[2], 1))
		tex:Show()
	else
		tex:Hide()
	end
end

-- Opens the list under `dd` with dd.items(): { { key, label, hint, strip, on } }.
local function OpenList(dd)
	local p = Popup()
	local items = dd.items()
	local width = dd:GetWidth()
	Kit.PoolBegin(p)
	for i, item in ipairs(items) do
		local row = Kit.PoolGet(p, "row", NewListRow)
		row.key, row.pick = item.key, dd.pick
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -(i - 1) * LIST_ROW)
		row:SetWidth(width - 2)
		Strip(row.strip, item.strip)
		row.text:ClearAllPoints()
		row.text:SetPoint("LEFT", item.strip and row.strip or row, item.strip and "RIGHT" or "LEFT", 8, 0)
		row.text:SetText(item.label)
		row.hint:SetText(item.hint or "")
		Ink(row.text, item.on and theme.accent2 or theme.text)
		Ink(row.hint, theme.muted)
		Fill(row.hover, theme.accent, 0.22)
	end
	Kit.PoolFinish(p)
	local shown = math.min(#items, LIST_MAX)
	p.height, p.view = #items * LIST_ROW, shown * LIST_ROW
	p.content:SetSize(width - 2, p.height)
	p.list:SetSize(width, p.view + 2)
	p.list:ClearAllPoints()
	p.list:SetPoint("TOPLEFT", dd, "BOTTOMLEFT", 0, -2)
	p.list.bg:SetColorTexture(0.05, 0.04, 0.07, 0.98)
	FillAll(p.list.edges, theme.accent, 0.6)
	Fill(p.thumb, theme.accent2, 0.6)
	p.scroll:SetVerticalScroll(0)
	Kit.Thumb(p)
	local calm = ns.Call(InCombatLockdown) ~= true
	pcall(p.catcher.EnableKeyboard, p.catcher, calm)
	if calm then
		pcall(p.catcher.SetPropagateKeyboardInput, p.catcher, true)
	end
	p.catcher:Show()
	p.catcher:Raise()
end

-- A dropdown: the chosen item's strip, name and hint, and a down arrow. `items`
-- and `pick` are as OpenList takes them.
local function Dropdown(parent, items, pick)
	local dd = CreateFrame("Button", nil, parent)
	dd:SetHeight(DROP_H)
	dd.items, dd.pick = items, pick
	dd.bg = Solid(dd, "BACKGROUND")
	dd.bg:SetAllPoints()
	dd.bg:SetColorTexture(0, 0, 0, 0.25)
	dd.edges = Kit.Border(dd)
	dd.strip = dd:CreateTexture(nil, "ARTWORK")
	dd.strip:SetSize(STRIP_W, STRIP_H)
	dd.strip:SetPoint("LEFT", 8, 0)
	dd.text = Text(dd, 12)
	dd.hint = Text(dd, 9)
	dd.hint:SetPoint("LEFT", dd.text, "RIGHT", 6, 0)
	dd.arrow = dd:CreateTexture(nil, "OVERLAY")
	dd.arrow:SetSize(14, 14)
	dd.arrow:SetPoint("RIGHT", -4, -1)
	dd.arrow:SetTexture(Kit.ARROW_DOWN)
	dd:SetScript("OnEnter", function(self)
		if theme then
			FillAll(self.edges, theme.accent2, 1)
		end
	end)
	dd:SetScript("OnLeave", function(self)
		if theme then
			FillAll(self.edges, WHITE, 0.16)
		end
	end)
	dd:SetScript("OnClick", function(self)
		ns.Protect(OpenList, self)
	end)
	drawers[#drawers + 1] = function(t)
		local chosen
		for _, item in ipairs(items()) do
			if item.on then
				chosen = item
			end
		end
		chosen = chosen or {}
		Strip(dd.strip, chosen.strip)
		dd.text:ClearAllPoints()
		dd.text:SetPoint("LEFT", chosen.strip and dd.strip or dd, chosen.strip and "RIGHT" or "LEFT", 8, 0)
		dd.text:SetText(chosen.label or "")
		dd.hint:SetText(chosen.hint or "")
		Ink(dd.text, t.text)
		Ink(dd.hint, t.muted)
		FillAll(dd.edges, WHITE, 0.16)
		dd.arrow:SetVertexColor(t.muted[1], t.muted[2], t.muted[3])
	end
	return dd
end

--------------------------------------------------------------------------
-- Look
--------------------------------------------------------------------------

-- Auto first (it shows the faction's colours), then every theme in Theme.ORDER.
-- Auto is chosen when no valid theme is saved.
local function ThemeItems()
	local saved = ns.db.hud.theme
	local valid = saved ~= nil and Theme.LABELS[saved] ~= nil
	local auto = Theme.Get(Theme.Key({}, ns.Call(UnitFactionGroup, "player")))
	local list = { { key = "auto", label = "Auto (your faction)", strip = { auto.accent, auto.accent2 }, on = not valid } }
	for _, key in ipairs(Theme.ORDER) do
		local own = Theme.Get(key)
		list[#list + 1] = {
			key = key, label = Theme.LABELS[key] or key, strip = { own.accent, own.accent2 }, on = valid and saved == key,
		}
	end
	return list
end

local function PickTheme(key)
	ns.db.hud.theme = key ~= "auto" and key or nil
	ns.UI.ApplyTheme()
	Changed()
end

--------------------------------------------------------------------------
-- Sounds
--------------------------------------------------------------------------

local function Dot(parent, x)
	local dot = Solid(parent, "ARTWORK")
	dot:SetSize(8, 8)
	dot:SetPoint("LEFT", x, 0)
	Kit.Round(parent, dot)
	return dot
end

-- A play button: the sound `kind`, even when sounds are off.
local function PlayButton(parent, kind)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(PLAY, PLAY)
	button:SetPoint("RIGHT", 0, 0)
	button:SetNormalTexture(PLAY_TEXTURE)
	local hover = button:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, 0.12)
	Tip(button, "Hear it")
	button:SetScript("OnClick", function()
		ns.Protect(ns.Sound.Hear, kind)
	end)
	return button
end

-- A row of the sound table: dot, name, what it plays at, and its play button.
-- `which` is the threshold it edits ("great"), nil for the choir.
local function SoundRow(pane, y, name, colour, kind, which)
	local db = ns.db
	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	row:SetHeight(ROW)
	local dot = Dot(row, 0)
	local label = Text(row, 12)
	label:SetPoint("LEFT", 14, 0)
	label:SetText(name)
	PlayButton(row, kind)
	if not which then
		local any = Text(row, 11)
		any:SetPoint("LEFT", SOUND_COL, 0)
		any:SetText("any epic")
		drawers[#drawers + 1] = function(t)
			dot:SetVertexColor(colour(t))
			Ink(label, t.text)
			Ink(any, t.muted)
		end
		return y - ROW
	end
	local gold, silver
	local function Commit()
		local value = ns.ParseAmount(gold:GetText(), silver:GetText())
		if value then
			db.sounds[which] = value
		end
		Changed()
	end
	gold = AmountBox(row, 3, Commit)
	gold:SetPoint("LEFT", SOUND_COL, 0)
	local g = CoinLetter(row, "g")
	g:SetPoint("LEFT", gold, "RIGHT", 2, 0)
	silver = AmountBox(row, 2, Commit)
	silver:SetWidth(BOX_W - 8)
	silver:SetPoint("LEFT", g, "RIGHT", 4, 0)
	local s = CoinLetter(row, "s")
	s:SetPoint("LEFT", silver, "RIGHT", 2, 0)
	local more = Text(row, 10)
	more:SetPoint("LEFT", s, "RIGHT", 5, 0)
	more:SetText("or more")
	drawers[#drawers + 1] = function(t)
		dot:SetVertexColor(colour(t))
		Ink(label, t.text)
		Ink(more, t.muted)
		gold.Paint(t)
		silver.Paint(t)
		local goldText, silverText = Whole(db.sounds[which])
		if not gold:HasFocus() then
			gold:SetText(goldText)
		end
		if not silver:HasFocus() then
			silver:SetText(silverText)
		end
	end
	return y - ROW
end

-- The boss card's row threshold (db.hud.cardRow, copper): the label, and under it
-- gold and silver boxes like the sound table's, then "or more".
local function CardRowRow(pane, y)
	local db = ns.db
	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	local height = ROW + BOX_H + 4
	row:SetHeight(height)
	local label = Text(row, 12)
	label:SetPoint("TOPLEFT", 0, -5)
	label:SetText("Own row for whites and greys worth")
	local gold, silver
	local function Commit()
		local value = ns.ParseAmount(gold:GetText(), silver:GetText())
		if value then
			db.hud.cardRow = value
		end
		Changed()
	end
	gold = AmountBox(row, 3, Commit)
	gold:SetPoint("TOPLEFT", 0, -ROW)
	local g = CoinLetter(row, "g")
	g:SetPoint("LEFT", gold, "RIGHT", 2, 0)
	silver = AmountBox(row, 2, Commit)
	silver:SetWidth(BOX_W - 8)
	silver:SetPoint("LEFT", g, "RIGHT", 4, 0)
	local s = CoinLetter(row, "s")
	s:SetPoint("LEFT", silver, "RIGHT", 2, 0)
	local more = Text(row, 10)
	more:SetPoint("LEFT", s, "RIGHT", 5, 0)
	more:SetText("or more")
	drawers[#drawers + 1] = function(t)
		Ink(label, t.text)
		Ink(more, t.muted)
		gold.Paint(t)
		silver.Paint(t)
		local goldText, silverText = Whole(tonumber(db.hud.cardRow) or ns.Card.THRESHOLD)
		if not gold:HasFocus() then
			gold:SetText(goldText)
		end
		if not silver:HasFocus() then
			silver:SetText(silverText)
		end
	end
	return y - height
end

local function SoundTable(pane, y)
	local head1, head2 = Text(pane, 9), Text(pane, 9)
	head1:SetPoint("TOPLEFT", 0, y)
	head1:SetText("Sound")
	head2:SetPoint("TOPLEFT", SOUND_COL, y)
	head2:SetText("Plays when a drop is worth")
	drawers[#drawers + 1] = function(t)
		Ink(head1, t.muted)
		Ink(head2, t.muted)
	end
	y = y - 14
	y = SoundRow(pane, y, "Cha-ching", function(t)
		return t.money.gold[1], t.money.gold[2], t.money.gold[3]
	end, "chaching", "great")
	y = SoundRow(pane, y, "Choir", function()
		return Kit.QualityColour(4)
	end, "epic", nil)
	return y
end

--------------------------------------------------------------------------
-- Loot
--------------------------------------------------------------------------

-- The grey-item limit: whole gold, 0 allowed. Saved as copper in db.junkKeep.
local function KeepRow(pane, y)
	local db = ns.db
	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	local height = Label(row, "Never destroy a grey worth over", "at auction", nil, BOX_W + 16)
	row:SetHeight(height)
	local g = CoinLetter(row, "g")
	g:SetPoint("RIGHT", 0, 0)
	local box = AmountBox(row, 3, function(self)
		local value = ns.ParseAmount(self:GetText(), "")
		if value then
			db.junkKeep = value
		end
		Changed()
	end)
	box:SetPoint("RIGHT", g, "LEFT", -2, 0)
	drawers[#drawers + 1] = function(t)
		box.Paint(t)
		if not box:HasFocus() then
			box:SetText(tostring(math.floor((db.junkKeep or 0) / 10000)))
		end
	end
	return y - height
end

-- One box of the bag check: a big number, a word after it, and a line under.
local function CheckBox(pane, x, y, width, word)
	local box = CreateFrame("Frame", nil, pane)
	box:SetSize(width, BAG_H)
	box:SetPoint("TOPLEFT", x, y)
	box.bg = Solid(box, "BACKGROUND")
	box.bg:SetAllPoints()
	box.number = Text(box, 16)
	box.number:SetPoint("TOPLEFT", 8, -6)
	box.word = Text(box, 11)
	box.word:SetPoint("BOTTOMLEFT", box.number, "BOTTOMRIGHT", 4, 1)
	box.word:SetText(word)
	box.sub = Text(box, 9)
	box.sub:SetPoint("TOPLEFT", 8, -26)
	box.sub:SetWidth(width - 16)
	box.sub:SetHeight(22)
	box.sub:SetWordWrap(true)
	box.sub:SetJustifyV("TOP")
	return box
end

-- How many greys can go and which the limit keeps (Junk.Check, the list the
-- button takes from), then the button itself.
local function BagCheck(pane, y)
	local half = math.floor((INNER - 8) / 2)
	local can = CheckBox(pane, 0, y, half, "can be destroyed")
	can.sub:SetText("greys you looted in a dungeon, worth under the limit")
	local kept = CheckBox(pane, half + 8, y, INNER - half - 8, "kept")
	y = y - BAG_H - 8

	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	row:SetHeight(ROW)
	local note = Text(row, 10)
	note:SetPoint("LEFT", 0, 0)
	local button = Kit.FlatButton(row, "Destroy next grey", 112, function()
		ns.Junk.DestroyNext()
		Draw(false)
	end)
	button:SetPoint("RIGHT", 0, 0)
	Tip(button, "Destroys one grey you looted in a dungeon, worth under the limit. It cannot be undone.")

	-- Reading every bag slot is the costliest drawer, so it runs only with the Loot
	-- tab in front; choosing the tab (Select) draws it fresh.
	drawers[#drawers + 1] = function(t)
		if current ~= "loot" then
			return
		end
		local split = ns.Junk.Check()
		Fill(can.bg, WHITE, 0.04)
		Fill(kept.bg, WHITE, 0.04)
		can.number:SetText(tostring(split.can))
		kept.number:SetText(tostring(#split.kept))
		local first = split.kept[1]
		kept.sub:SetText(first and (first.name .. " - worth " .. ns.Gold(first.ah) .. " at auction") or "none")
		Ink(can.number, t.text)
		Ink(kept.number, t.muted)
		for _, box in ipairs({ can, kept }) do
			Ink(box.word, t.text)
			Ink(box.sub, t.muted)
		end
		local any = split.can > 0
		note:SetText(any and "One per click." or "Nothing left to destroy.")
		Ink(note, t.muted)
		if any then
			button:Enable()
		else
			button:Disable()
		end
		button:SetAlpha(any and 1 or 0.4)
		Kit.PaintButton(button, t, t.neg)
	end
	return y - ROW
end

--------------------------------------------------------------------------
-- Route
--------------------------------------------------------------------------

-- The dungeon you're in, unless SM before the map says which wing.
local function Here()
	local key = ns.Tracker.CurrentDungeon()
	return key ~= "sm" and key or nil
end

-- The dungeon the Route tab shows: the one picked, else the one you're in, else
-- the last run's (not Run.Focus, which can be open world: that has no route).
local function Dungeon()
	return Data.Get(dungeonKey or Here() or ns.Run.LastDungeon(ns.db), ns.db)
end

-- The shown dungeon's route (db.routes[key]).
local function Route()
	return Data.Route(ns.db, Dungeon().key)
end

local function DungeonItems()
	local list, here, shown = {}, Here(), Dungeon().key
	for _, d in ipairs(Data.List(ns.db)) do
		list[#list + 1] = { key = d.key, label = d.name, hint = d.key == here and "you're here" or nil, on = d.key == shown }
	end
	return list
end

local function PickDungeon(key)
	dungeonKey = key
	Draw(false)
end

-- The last boss on the route in kill order, or nil for an empty route.
local function LastOnRoute()
	local last
	local route = Route()
	for _, id in ipairs(Dungeon().order) do
		if route[id] then
			last = id
		end
	end
	return last
end

local function NewBossRow(list)
	local row = CreateFrame("Button", nil, list.content)
	row:SetHeight(BOSS_ROW)
	row.n = Text(row, 9, "RIGHT")
	row.n:SetWidth(14)
	row.n:SetPoint("LEFT", 0, 0)
	row.box = Solid(row, "ARTWORK")
	row.box:SetSize(11, 11)
	row.box:SetPoint("LEFT", 22, 0)
	local edge = CreateFrame("Frame", nil, row)
	edge:SetAllPoints(row.box)
	row.edges = Kit.Border(edge)
	row.text = Text(row, 12)
	row.text:SetPoint("LEFT", row.box, "RIGHT", 8, 0)
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, 0.04)
	row:EnableMouseWheel(true)
	row:SetScript("OnMouseWheel", function(_, delta)
		Kit.Wheel(list, delta, WHEEL)
	end)
	row:SetScript("OnClick", function(self)
		ns.Protect(function()
			local route = Route()
			route[self.id] = not route[self.id] or nil
			Changed()
		end)
	end)
	return row
end

-- The dungeon's bosses in kill order, as a scrolling tick list of fixed height.
local function BossList(pane, y)
	local holder = CreateFrame("Frame", nil, pane)
	holder:SetPoint("TOPLEFT", 0, y)
	holder:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	holder:SetHeight(BOSS_VIEW + 8)
	local edges = Kit.Border(holder)
	local scroll = CreateFrame("ScrollFrame", nil, holder)
	scroll:SetPoint("TOPLEFT", 6, -4)
	scroll:SetPoint("BOTTOMRIGHT", -12, 4)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(INNER - 18, BOSS_VIEW)
	scroll:SetScrollChild(content)
	local list = { scroll = scroll, content = content, pools = {}, height = 0, view = BOSS_VIEW }
	list.thumb = Solid(scroll, "OVERLAY")
	list.thumb:SetWidth(2)
	list.thumb:Hide()
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		Kit.Wheel(list, delta, WHEEL)
	end)
	drawers[#drawers + 1] = function(t)
		FillAll(edges, WHITE, 0.06)
		Fill(list.thumb, t.accent2, 0.6)
		local last = LastOnRoute()
		local dungeon, route = Dungeon(), Route()
		Kit.PoolBegin(list)
		for i, id in ipairs(dungeon.order) do
			local row = Kit.PoolGet(list, "boss", NewBossRow)
			row.id = id
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * BOSS_ROW)
			row:SetWidth(INNER - 18)
			row.n:SetText(tostring(i))
			row.text:SetText(dungeon.bosses[id] or ("Boss #" .. tostring(id)))
			local on = route[id] and true or false
			local colour = id == last and t.money.gold or t.accent2
			Fill(row.box, on and colour or WHITE, on and 1 or 0)
			FillAll(row.edges, on and colour or WHITE, on and 1 or 0.3)
			Ink(row.n, t.muted)
			Ink(row.text, id == last and t.money.gold or on and t.text or t.muted)
		end
		Kit.PoolFinish(list)
		list.height = #dungeon.order * BOSS_ROW
		content:SetHeight(math.max(list.height, BOSS_VIEW))
		scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll() or 0, math.max(0, list.height - BOSS_VIEW)))
		Kit.Thumb(list)
	end
	return y - BOSS_VIEW - 8
end

-- "The run is cleared when <boss> dies.", the boss in gold, on one line.
local function ClearLine(pane, y)
	local fs = Text(pane, 11)
	fs:SetPoint("TOPLEFT", 0, y)
	fs:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	drawers[#drawers + 1] = function(t)
		local last, dungeon = LastOnRoute(), Dungeon()
		if last then
			fs:SetText("The run is cleared when " .. Code(t.money.gold) .. (dungeon.bosses[last] or "?")
				.. "|r dies.")
		elseif #dungeon.order == 0 then
			fs:SetText("Its bosses show here once you've fought them.")
		else
			fs:SetText("No route: a run is timed from entry to exit.")
		end
		Ink(fs, t.muted)
	end
	return y - 16
end

local function SetRoute(ids)
	local route = Route()
	for id in pairs(route) do
		route[id] = nil
	end
	for _, id in ipairs(ids) do
		route[id] = true
	end
	Changed()
end

-- "Quick picks:" and its chips.
local function QuickPicks(pane, y)
	local label = Text(pane, 10)
	label:SetPoint("TOPLEFT", 0, y - 3)
	label:SetText("Quick picks:")
	local picks = {
		{ "Full clear", function()
			return Dungeon().order
		end },
		{ "Last boss only", function()
			local order = Dungeon().order
			return { order[#order] }
		end },
		{ "None", function()
			return {}
		end },
	}
	local anchor, chips = label, {}
	for _, pick in ipairs(picks) do
		local chip = CreateFrame("Button", nil, pane)
		chip:SetHeight(16)
		chip.text = Text(chip, 10, "CENTER")
		chip.text:SetPoint("CENTER", 0, 0)
		chip.text:SetText(pick[1])
		chip:SetWidth(math.floor(chip.text:GetStringWidth() + 0.5) + 16)
		chip:SetPoint("LEFT", anchor, "RIGHT", anchor == label and 6 or 5, 0)
		chip.edges = Kit.Border(chip)
		chip:SetScript("OnEnter", function(self)
			if theme then
				FillAll(self.edges, theme.money.gold, 1)
				Ink(self.text, theme.money.gold)
			end
		end)
		chip:SetScript("OnLeave", function(self)
			if theme then
				FillAll(self.edges, WHITE, 0.16)
				Ink(self.text, theme.text)
			end
		end)
		chip:SetScript("OnClick", function()
			ns.Protect(SetRoute, pick[2]())
		end)
		chips[#chips + 1] = chip
		anchor = chip
	end
	drawers[#drawers + 1] = function(t)
		Ink(label, t.muted)
		for _, chip in ipairs(chips) do
			FillAll(chip.edges, WHITE, 0.16)
			Ink(chip.text, t.text)
		end
	end
	return y - 22
end

-- A fold: "+ Label" that shows what follows it. Returns the frame to build its
-- rows on (the pane's size, so its y carries on from the pane's) and the y below
-- its heading. It is always the last thing on its tab.
local function Fold(pane, y, label)
	local rule = Solid(pane, "BORDER")
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", 0, y - 6)
	rule:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	local head = CreateFrame("Button", nil, pane)
	head:SetPoint("TOPLEFT", 0, y - 8)
	head:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	head:SetHeight(18)
	local text = Text(head, 10)
	text:SetPoint("LEFT", 0, 0)
	local body = CreateFrame("Frame", nil, pane)
	body:SetAllPoints(pane)
	body:Hide()
	local fold = { body = body }
	function fold.Set(open)
		body:SetShown(open)
		text:SetText((open and "- " or "+ ") .. label)
	end
	fold.Set(false)
	head:SetScript("OnClick", function()
		ns.Protect(fold.Set, not body:IsShown())
	end)
	head:SetScript("OnEnter", function()
		if theme then
			Ink(text, theme.text)
		end
	end)
	head:SetScript("OnLeave", function()
		if theme then
			Ink(text, theme.muted)
		end
	end)
	drawers[#drawers + 1] = function(t)
		Fill(rule, WHITE, 0.06)
		Ink(text, t.muted)
	end
	folds[#folds + 1] = fold
	return body, y - 8 - 18 - 2
end

--------------------------------------------------------------------------
-- The tabs
--------------------------------------------------------------------------

local Contents = {} -- each tab's contents, by key: Contents[key](pane) -> its full height

function Contents.look(pane)
	local db = ns.db
	local y = Section(pane, 0, "Theme")
	local picker = Dropdown(pane, ThemeItems, PickTheme)
	picker:SetPoint("TOPLEFT", 0, y)
	picker:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	y = y - DROP_H - 10
	y = Section(pane, y, "Panel")
	y = SliderRow(pane, y, "Panel size", 80, 200, 5, function()
		return math.floor(ns.View.Scale(db.hud.scale) * 100 + 0.5)
	end, function(value)
		ns.UI.SetScale(value / 100)
	end, function(value)
		return value .. "%"
	end)
	y = SwitchRow(pane, y, "Lock in place", nil, function()
		return db.hud.locked
	end, function(on)
		ns.UI.SetLocked(on)
	end)
	y = SwitchRow(pane, y, "Click-through", "only the cog stays clickable", function()
		return db.hud.clickThrough
	end, function(on)
		ns.UI.SetClickThrough(on)
	end)
	y = SwitchRow(pane, y, "Animations", 'counting up, fades, floating "+gold"', function()
		return not db.hud.reduceMotion
	end, function(on)
		db.hud.reduceMotion = not on
	end)
	y = SwitchRow(pane, y, "Drop cards", "boss loot cards, and a card for blue, epic or valuable mob drops",
		function()
			return db.hud.toasts ~= false
		end, function(on)
			db.hud.toasts = on
		end)
	y = SwitchRow(pane, y, "Ribbons", "richest run, kill milestones and session start", function()
		return db.hud.ribbons ~= false
	end, function(on)
		db.hud.ribbons = on
	end)
	y = SwitchRow(pane, y, "Screen flash", "the screen's edges glow when party lead comes to you", function()
		return db.hud.flash ~= false
	end, function(on)
		db.hud.flash = on
	end)
	y = SwitchRow(pane, y, "Lead countdown", "a crown ring counts down until party lead comes to you", function()
		return db.hud.leadBar ~= false
	end, function(on)
		db.hud.leadBar = on
		if not on then
			ns.LeadBar.Hide()
		end
	end)
	y = SliderRow(pane, y, "Lead ring size", 75, 300, 5, function()
		return math.floor(ns.LeadBar.Scale() * 100 + 0.5)
	end, function(value)
		ns.LeadBar.SetScale(value / 100)
	end, function(value)
		return value .. "%"
	end)
	y = SwitchRow(pane, y, "Farm log: all time", "between sessions, all time next to today and this week",
		function()
		return db.hud.ledgerAll ~= false
	end, function(on)
		db.hud.ledgerAll = on
	end)
	y = SliderRow(pane, y, "Card stays for", 4, 30, 1, function()
		return math.min(30, math.max(4, tonumber(db.hud.cardTime) or 10))
	end, function(value)
		db.hud.cardTime = value
	end, function(value)
		return value .. " s"
	end)
	y = CardRowRow(pane, y)
	local more
	more, y = Fold(pane, y, "More")
	y = SwitchRow(more, y, "Show the panel when I enter the dungeon", "brings it back if you hid it with /stackin",
		function()
			return db.hud.auto
		end, function(on)
			db.hud.auto = on
		end)
	y = ButtonRow(more, y, "Put the panel back where it started", "Reset position", 96, function()
		ns.UI.ResetPosition()
		ns.UI.Show()
	end)
	return -y
end

function Contents.sound(pane)
	local db = ns.db
	local y = SwitchRow(pane, 0, "Sounds", "for boss loot; one sound per loot window, the best", function()
		return db.sounds.on
	end, function(on)
		db.sounds.on = on
	end)
	y = Section(pane, y - 4, "Boss loot sounds")
	y = SoundTable(pane, y)
	y = Lead(pane, y - 8, "Cheaper drops play nothing.", 1)
	return -y
end

function Contents.loot(pane)
	local db = ns.db
	local y = Section(pane, 0, "Prices")
	y = SwitchRow(pane, y, "Use auction prices", "Auctionator, after the 5% auction house cut", function()
		return db.useAuction
	end, function(on)
		db.useAuction = on
	end)
	y = Section(pane, y - 4, "Grey items")
	y = Lead(pane, y, "The game allows one destroyed item per click, so this clears your dungeon greys"
		.. " one at a time. It cannot be undone.", 3)
	y = KeepRow(pane, y - 2)
	y = SwitchRow(pane, y, "Trash can on the panel", "one click destroys one grey worth under the limit", function()
		return db.hud.trash
	end, function(on)
		ns.UI.SetTrash(on)
	end)
	y = BagCheck(pane, y - 6)
	return -y
end

function Contents.route(pane)
	local db = ns.db
	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, 0)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	row:SetHeight(DROP_H)
	Label(row, "Dungeon", nil, nil, INNER - 60)
	local drop = Dropdown(row, DungeonItems, PickDungeon)
	drop:SetPoint("LEFT", 64, 0)
	drop:SetPoint("RIGHT", 0, 0)
	local y = Section(pane, -DROP_H - 8, "Bosses on your route")
	y = BossList(pane, y)
	y = ClearLine(pane, y - 6)
	y = QuickPicks(pane, y - 4)
	local trouble
	trouble, y = Fold(pane, y, "Troubleshooting")
	y = SwitchRow(trouble, y, "Print tracking notes in chat", nil, function()
		return db.debug
	end, function(on)
		db.debug = on
	end)
	return -y
end

--------------------------------------------------------------------------
-- Kit
--------------------------------------------------------------------------

local KIT_ROW, KIT_VIEW, KEEP_VIEW = 22, 66, 24 -- a kit row, the kit list's height, the keep list's
local ROLE_W = 62
local TIMES = "\195\151"
local ROLES = { { "wear", "Wear" }, { "carry", "Carry" }, { "stock", "Stock" } }

local function KitData()
	return ns.Farmkit.Get(ns.db, ns.Call(UnitName, "player") or "?")
end

local function ItemName(id)
	return (ns.ItemInfo(id)) or ("Item " .. tostring(id))
end

-- An item id from a typed name, a pasted link or an id; nil when the game does not know it.
local function ResolveItem(text)
	local id = text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$")
	if id then
		return tonumber(id)
	end
	local _, link = ns.ItemInfo(text)
	return link and tonumber(link:match("item:(%d+)")) or nil
end

-- True for a weapon or armour (item class 2 or 4): carried once rather than stocked.
local function IsGear(id)
	local class = select(12, ns.ItemInfo(id))
	return class == 2 or class == 4
end

-- A box that takes an item dropped from the cursor, or a typed name or pasted link
-- on Enter, and hands its id to add(id).
local function AddBox(pane, y, hint, add)
	local box = CreateFrame("EditBox", nil, pane)
	box:SetHeight(20)
	box:SetPoint("TOPLEFT", 0, y)
	box:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	box:SetAutoFocus(false)
	box:SetFont(Kit.FONT, 11, "")
	box:SetTextInsets(6, 6, 0, 0)
	box.bg = Solid(box, "BACKGROUND")
	box.bg:SetAllPoints()
	box.bg:SetColorTexture(0, 0, 0, 0.35)
	box.edges = Kit.Border(box)
	box.hint = Text(box, 10)
	box.hint:SetPoint("LEFT", 6, 0)
	box.hint:SetText(hint)
	local function Edge(focused)
		if theme then
			FillAll(box.edges, focused and theme.accent2 or WHITE, focused and 1 or 0.18)
		end
	end
	local function Take()
		local kind, id = GetCursorInfo()
		if kind == "item" and id then
			ClearCursor()
			add(id)
			return true
		end
	end
	box:SetScript("OnReceiveDrag", function()
		ns.Protect(Take)
	end)
	box:SetScript("OnMouseUp", function()
		ns.Protect(Take)
	end)
	box:SetScript("OnTextChanged", function(self)
		self.hint:SetShown(self:GetText() == "")
	end)
	box:SetScript("OnEditFocusGained", function()
		Edge(true)
	end)
	box:SetScript("OnEditFocusLost", function()
		Edge(false)
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:SetText("")
		self:ClearFocus()
	end)
	box:SetScript("OnEnterPressed", function(self)
		local text = self:GetText()
		self:SetText("")
		self:ClearFocus()
		if text:match("%S") then
			ns.Protect(function()
				local id = ResolveItem(text)
				if id then
					add(id)
				else
					ns.Print("Unknown item. Drop it here or carry it once so the game knows it.")
				end
			end)
		end
	end)
	drawers[#drawers + 1] = function(t)
		Ink(box, t.text)
		Ink(box.hint, t.muted)
		Edge(box:HasFocus())
	end
	return y - 24
end

-- A scrolling list of fixed height, like BossList. `entries()` gives the array to show,
-- `create(list)` makes one row, and `fill(row, i, entry, t)` sets it up for entry i.
local function ScrollList(pane, y, view, rowH, create, entries, fill, empty)
	local holder = CreateFrame("Frame", nil, pane)
	holder:SetPoint("TOPLEFT", 0, y)
	holder:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	holder:SetHeight(view + 8)
	local edges = Kit.Border(holder)
	local scroll = CreateFrame("ScrollFrame", nil, holder)
	scroll:SetPoint("TOPLEFT", 6, -4)
	scroll:SetPoint("BOTTOMRIGHT", -12, 4)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(INNER - 18, view)
	scroll:SetScrollChild(content)
	local list = { scroll = scroll, content = content, pools = {}, height = 0, view = view }
	list.thumb = Solid(scroll, "OVERLAY")
	list.thumb:SetWidth(2)
	list.thumb:Hide()
	local none = Text(holder, 10, "CENTER")
	none:SetPoint("CENTER", 0, 0)
	none:SetText(empty)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta)
		Kit.Wheel(list, delta, WHEEL)
	end)
	drawers[#drawers + 1] = function(t)
		FillAll(edges, WHITE, 0.06)
		Fill(list.thumb, t.accent2, 0.6)
		Ink(none, t.muted)
		local shown = entries()
		none:SetShown(#shown == 0)
		Kit.PoolBegin(list)
		for i, entry in ipairs(shown) do
			local row = Kit.PoolGet(list, "row", create)
			row.index = i
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * rowH)
			row:SetWidth(INNER - 18)
			if not ns.Protect(fill, row, i, entry, t) then
				row:Hide() -- half filled: its buttons would act on stale data
			end
		end
		Kit.PoolFinish(list)
		list.height = #shown * rowH
		content:SetHeight(math.max(list.height, view))
		scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll() or 0, math.max(0, list.height - view)))
		Kit.Thumb(list)
	end
	return y - view - 8
end

-- The small x that removes a row; `remove(row)` does it.
local function RemoveButton(row, remove)
	local x = CreateFrame("Button", nil, row)
	x:SetSize(16, KIT_ROW - 4)
	x:SetPoint("RIGHT", 0, 0)
	x.text = Text(x, 12, "CENTER")
	x.text:SetPoint("CENTER", 0, 0)
	x.text:SetText(TIMES)
	x:SetScript("OnClick", function()
		ns.Protect(function()
			remove(row)
			Changed()
		end)
	end)
	x:SetScript("OnEnter", function(self)
		if theme then
			Ink(self.text, theme.neg)
		end
	end)
	x:SetScript("OnLeave", function(self)
		if theme then
			Ink(self.text, theme.muted)
		end
	end)
	Tip(x, "Remove")
	return x
end

-- The icon and name every row starts with; hovering the icon shows the item.
local function IconAndName(row)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(18, 18)
	row.icon:SetPoint("LEFT", 0, 0)
	row.text = Text(row, 11)
	row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	local hover = CreateFrame("Frame", nil, row)
	hover:SetAllPoints(row.icon)
	hover:EnableMouse(true)
	hover:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(row.id))
		GameTooltip:Show()
	end)
	hover:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

local function NewKitRow(list)
	local row = CreateFrame("Frame", nil, list.content)
	row:SetHeight(KIT_ROW)
	IconAndName(row)
	row.remove = RemoveButton(row, function(r)
		ns.Farmkit.Remove(KitData(), r.index)
	end)
	row.count = AmountBox(row, 3, function(self)
		local n = tonumber(self:GetText())
		if n and n > 0 then
			ns.Farmkit.SetCount(KitData(), row.index, n)
		end
		Changed()
	end)
	row.count:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
	Tip(row.count,
		"How many to carry at least. The kit takes from the bank up to this many; extras stay in your bags.")
	row.role = Dropdown(row, function()
		local e = KitData().items[row.index]
		local items = {}
		for _, r in ipairs(ROLES) do
			items[#items + 1] = { key = r[1], label = r[2], on = e and e.role == r[1] or false }
		end
		return items
	end, function(role)
		local kit = KitData()
		local e = kit.items[row.index]
		if not e or e.role == role then
			return
		end
		local slot
		if role == "wear" then
			slot = ns.Farmkit.SLOT_OF[select(9, ns.ItemInfo(e.id)) or ""]
			if not slot then
				ns.Print("That item can't be worn.")
				return
			end
		end
		ns.Farmkit.SetRole(kit, row.index, role, slot)
		Changed()
	end)
	row.role:SetWidth(ROLE_W)
	row.role:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
	row.text:SetPoint("RIGHT", row.role, "LEFT", -4, 0)
	return row
end

local function NewKeepRow(list)
	local row = CreateFrame("Frame", nil, list.content)
	row:SetHeight(KIT_ROW)
	IconAndName(row)
	row.remove = RemoveButton(row, function(r)
		ns.Farmkit.Keep(KitData(), r.id, false)
	end)
	row.text:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
	return row
end

local function KeepIds()
	local ids = {}
	for id in pairs(KitData().keep or {}) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	return ids
end

local function FillItemRow(row, id, t)
	row.id = id
	row.icon:SetTexture(ns.Call(ns.ItemIcon, id) or "Interface\\Icons\\INV_Misc_QuestionMark")
	row.text:SetText(ItemName(id))
	Ink(row.text, t.text)
	Ink(row.remove.text, t.muted)
end

function Contents.kit(pane)
	local y = Lead(pane, 0, "At the bank, one press: wear, carry, restock, and bank the rest.", 2)
	y = ButtonRow(pane, y, "Add what I'm wearing", "Add", 50, function()
		ns.Farmkit.AddWorn(KitData(), ns.FarmkitBank.Snapshot().worn)
		Changed()
	end, "Makes what you wear now the gear to wear: it replaces the kit's old wear list.")
	y = ButtonRow(pane, y, "Add what's in my bags", "Add", 50, function()
		ns.Farmkit.AddBags(KitData(), ns.FarmkitBank.Snapshot().bags, IsGear)
		Changed()
	end, "Adds each item you carry: weapons and armour once, everything else at the amount you carry now.")
	y = AddBox(pane, y - 2, "Drop an item here, or type its name", function(id)
		if ns.Farmkit.Has(KitData(), id) then
			ns.Print("Already in the kit.")
			return
		end
		ns.Farmkit.Add(KitData(), id, "stock", { count = 1 })
		Changed()
	end)
	y = ScrollList(pane, y, KIT_VIEW, KIT_ROW, NewKitRow, function()
		return KitData().items
	end, function(row, _, e, t)
		FillItemRow(row, e.id, t)
		local counted = e.role ~= "wear"
		row.count:SetShown(counted)
		row.count.Paint(t)
		if counted and not row.count:HasFocus() then
			row.count:SetText(tostring(e.count or 1))
		end
	end, "Nothing in the kit yet.")
	y = Section(pane, y - 2, "Never bank")
	y = ScrollList(pane, y, KEEP_VIEW, KIT_ROW, NewKeepRow, KeepIds, function(row, _, id, t)
		FillItemRow(row, id, t)
	end, "Nothing kept.")
	y = AddBox(pane, y, "Drop an item here to keep it in your bags", function(id)
		ns.Farmkit.Keep(KitData(), id, true)
		Changed()
	end)

	local row = CreateFrame("Frame", nil, pane)
	row:SetPoint("TOPLEFT", 0, y - 4)
	row:SetPoint("RIGHT", pane, "RIGHT", 0, 0)
	row:SetHeight(ROW)
	local refill = Kit.FlatButton(row, "Refill kit", 76, function()
		ns.FarmkitBank.Press()
	end)
	refill:SetPoint("RIGHT", 0, 0)
	Tip(refill, "The same as the kit key, at the bank.")
	local preview = Kit.FlatButton(row, "Preview", 66, function()
		ns.FarmkitBank.Preview()
	end)
	preview:SetPoint("RIGHT", refill, "LEFT", -6, 0)
	Tip(preview, "Prints what a press would do, without doing it.")
	drawers[#drawers + 1] = function(t)
		Kit.PaintButton(refill, t)
		Kit.PaintButton(preview, t)
	end
	return -(y - 4 - ROW)
end

--------------------------------------------------------------------------
-- The frame
--------------------------------------------------------------------------

local function Paint()
	local key = Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player"))
	theme = Theme.Get(key)
	Anim.Gradient(w.bg, "VERTICAL", Kit.Faded(theme.bg, 0.96), Kit.Faded(theme.panel, 0.96))
	Anim.Gradient(w.header, "VERTICAL", Kit.Faded(theme.hdr2, 1), Kit.Faded(theme.hdr1, 1))
	Fill(w.rule, theme.accent2)
	FillAll(w.edges, theme.accent, 0.55)
	Fill(w.tabLine, theme.accent, 0.35)
	Fill(w.footLine, WHITE, 0.06)
	Kit.PaintCrest(w.crest, key, theme)
	Kit.PaintClose(w.close, theme)
	w.title:SetText(Code(theme.muted) .. "STACKIN'|r " .. Code(theme.text) .. "- SETTINGS|r")
	Ink(w.footer, theme.muted)
	Kit.PaintButton(w.done, theme)
	Kit.PaintTabs(w.tabs, current, theme)
end

local function ValidTab(key)
	for _, def in ipairs(TAB_LIST) do
		if def.key == key then
			return key
		end
	end
	return TAB_LIST[1].key
end

-- Brings a tab to the front and remembers it (db.hud.settingsTab).
local function Select(key)
	key = ValidTab(key)
	local changed = key ~= current
	current = key
	ns.db.hud.settingsTab = key
	for k, pane in pairs(panes) do
		pane:SetShown(k == key)
	end
	Kit.PaintTabs(w.tabs, current, theme)
	if changed and frame:IsShown() then
		Draw(false) -- the bag check may be out of date
		Anim.FadeIn(panes[key], FADE, 3)
	end
end

local function Build()
	frame = CreateFrame("Frame", "StackinSettings", UIParent)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	-- Always takes the mouse: click-through is for the panel, never this window.
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetScript("OnHide", ClosePopup)
	frame:Hide()
	if UISpecialFrames then
		tinsert(UISpecialFrames, "StackinSettings") -- Escape closes it
	end

	w.bg = Solid(frame, "BACKGROUND")
	w.bg:SetAllPoints()
	w.edges = Kit.Border(frame)

	-- Header: crest, title, x, and an accent2 rule under it.
	w.header = Solid(frame, "BORDER")
	w.header:SetPoint("TOPLEFT", 1, -1)
	w.header:SetPoint("TOPRIGHT", -1, -1)
	w.header:SetHeight(HEADER - 3)
	w.rule = Solid(frame, "BORDER")
	w.rule:SetPoint("TOPLEFT", w.header, "BOTTOMLEFT")
	w.rule:SetPoint("TOPRIGHT", w.header, "BOTTOMRIGHT")
	w.rule:SetHeight(2)
	w.crest = Kit.Crest(frame, 16)
	w.crest:SetPoint("LEFT", w.header, "LEFT", 8, 0)
	w.title = Text(frame, 11)
	w.title:SetPoint("LEFT", w.crest, "RIGHT", 7, 0)
	w.close = Kit.CloseButton(frame, function()
		frame:Hide()
	end)
	w.close:SetPoint("RIGHT", w.header, "RIGHT", -4, 0)

	-- The tab strip, as in the window.
	w.tabLine = Solid(frame, "BORDER")
	w.tabLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(HEADER + TABS))
	w.tabLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -(HEADER + TABS))
	w.tabLine:SetHeight(1)
	w.tabs = Kit.Tabs(frame, w.tabLine, PAD - 4, TABS - 4, TAB_LIST, Select)

	-- Footer.
	w.footLine = Solid(frame, "BORDER")
	w.footLine:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, FOOTER)
	w.footLine:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, FOOTER)
	w.footLine:SetHeight(1)
	w.footer = Text(frame, 10)
	w.footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 10)
	w.footer:SetText("Changes save at once")
	w.done = Kit.FlatButton(frame, "Done", 50, function()
		frame:Hide()
	end)
	w.done:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, 6)

	-- The panes, then the one size that fits the fullest of them.
	local tallest = 0
	for _, def in ipairs(TAB_LIST) do
		local pane = CreateFrame("Frame", nil, frame)
		pane:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(HEADER + TABS + 1 + TOP))
		pane:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -(HEADER + TABS + 1 + TOP))
		local height = Contents[def.key](pane)
		pane:SetHeight(height)
		pane:Hide()
		panes[def.key] = pane
		tallest = math.max(tallest, height)
	end
	frame:SetSize(WIDTH, HEADER + TABS + 1 + TOP + tallest + BOTTOM + FOOTER + 1)

	-- Loot moving in or out of the bags updates the bag check while it is in front.
	ns.On("BAG_UPDATE_DELAYED", function()
		if frame:IsShown() and current == "loot" then
			Draw(false)
		end
	end)
	-- Item names and icons arrive late; the Kit tab fills them in.
	ns.On("GET_ITEM_INFO_RECEIVED", function()
		if frame:IsShown() and current == "kit" then
			Draw(false)
		end
	end)
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------

-- A build that throws is thrown away, so the next open builds afresh rather than
-- painting a half-made window (which failed on every click until a reload).
local function TryBuild()
	if ns.Protect(Build) then
		return true
	end
	if frame then
		frame:Hide()
	end
	frame = nil
	w, panes, folds, drawers = {}, {}, {}, {}
	return false
end

function Settings.Toggle()
	if not frame and not TryBuild() then
		return
	end
	if frame:IsShown() then
		frame:Hide()
		return
	end
	for _, fold in ipairs(folds) do
		ns.Protect(fold.Set, false)
	end
	ns.Protect(Paint)
	current = nil
	dungeonKey = nil -- the Route tab opens on the dungeon you're in
	ns.Protect(Select, ns.db.hud.settingsTab) -- the frame is hidden, so this does not draw
	Draw(false)
	frame:Show()
end

-- Redraws while open: after a grey is destroyed (src/Junk.lua).
function Settings.Refresh()
	if frame and frame:IsShown() then
		Draw(false)
	end
end

-- Repaints in the chosen theme while open (called by UI.ApplyTheme), staying on
-- the tab in front.
function Settings.ApplyTheme()
	if not frame or not frame:IsShown() then
		return
	end
	Paint()
	Draw(false)
	Anim.FadeIn(frame, THEME_FADE, 0)
end
