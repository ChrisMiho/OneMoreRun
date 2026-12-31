-- The client's frames and regions for the stand-in game: the widget methods the
-- addon calls and the client's anchor layout, so a rendered image puts everything
-- where the game would. Nothing is drawn here; the drawer reads what is stored.
--
-- api = Frames.New(world) gives:
--   api.CreateFrame(kind, name, parent, template), api.UIParent (1366 x 768)
--   api.objects   every frame and region, in creation order
--   api.events    event name -> frames registered for it, in order (frame._events
--                 holds true, or the units of RegisterUnitEvent)
--   api.classes   method tables by kind, for the other modules to add methods to
-- A widget method nobody wrote reads as nil, as on a client that lacks it, and is
-- recorded in world.missing["Kind:Method"].
-- It sets world.frames = api. Named objects become globals of world.env. When
-- world.rt exists, world.rt:Script(obj, name, ...) is called for what the client
-- runs by itself: OnShow, OnHide, OnVerticalScroll, OnValueChanged, OnTextChanged.
--
-- What the drawer reads (nil where unset):
--   every object  _kind, _id (creation order), _parent, _shown, _alpha, _scale,
--                 _anim (the runtime's); Rect(), IsVisible()
--   frames        _children, _regions, GetFrameStrata(), GetFrameLevel(), _raised,
--                 _clips (SetClipsChildren; a ScrollFrame always clips)
--   regions       _layer, _sublevel
--   Texture       _texture, _wrapH, _wrapV, _filter (SetTexture), _color {r,g,b,a}
--                 (SetColorTexture), _vertex {r,g,b,a}, _texCoord {4 or 8},
--                 _gradient {orientation, {r,g,b,a} from, {r,g,b,a} to},
--                 _desaturated, _masks {MaskTexture}
--   MaskTexture   _texture, _wrapH, _wrapV
--   FontString    _text, _font, _fontSize, _fontFlags, _textColor, _justifyH,
--                 _justifyV, _wordWrap, _shadowColor, _shadowOffset {x,y}
--   EditBox       as FontString for its text, plus _textInsets {l,r,t,b}
--   Line          _start and _end {point, rel, x, y}, _thickness, plus Texture's
--   Button        _normalTexture, _highlightTexture, _pushedTexture, _enabled
--   Cooldown      _cooldown {start, duration}, _swipeTexture, _swipeColor,
--                 _drawEdge, _drawBling, _hideNumbers, _reverse
-- Anchoring offsets are in the region's own effective scale, and so are the
-- numbers GetLeft, GetWidth and friends return; Rect() is in UIParent units.

local Text = dofile("scripts/standin/text.lua")

local Frames = {}

local SCREEN_W, SCREEN_H = 1366, 768
local FONT_SIZE = 10 -- GameFontHighlightSmall, the only template the addon names

-- Where each point sits across and up a rect, as fractions.
local FX = {
	TOPLEFT = 0, LEFT = 0, BOTTOMLEFT = 0, TOP = 0.5, CENTER = 0.5, BOTTOM = 0.5,
	TOPRIGHT = 1, RIGHT = 1, BOTTOMRIGHT = 1,
}
local FY = {
	BOTTOMLEFT = 0, BOTTOM = 0, BOTTOMRIGHT = 0, LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5,
	TOPLEFT = 1, TOP = 1, TOPRIGHT = 1,
}

-- How widget method names begin. A missing key that looks like one is a method the
-- stand-in lacks, worth recording; any other is just a field the addon has not set.
local VERBS = {}
for verb in ([[Add Can Clear Click Create Disable Enable Get Has Hide Highlight Hook Is
	Lock Lower Num Play Raise Register Remove Set Show Start Stop Unlock Unregister]]):gmatch("%a+") do
	VERBS[verb] = true
end

local function Colour(r, g, b, a)
	return { r, g, b, a or 1 }
end

function Frames.New(world)
	local api = { objects = {}, events = {}, classes = {} }
	local classes = api.classes
	local metas = {}
	world.missing = world.missing or {}
	local generation = 0 -- bumped by any change that can move something
	local raised = 0
	local UIParent

	local function Changed()
		generation = generation + 1
	end

	local function Run(obj, name, ...)
		if world.rt then
			world.rt:Script(obj, name, ...)
		end
	end

	local function Class(kind, base)
		local class = setmetatable({}, { __index = base })
		classes[kind] = class
		metas[kind] = {
			__index = function(_, key)
				local method = class[key]
				if method ~= nil then
					return method
				end
				if type(key) == "string" and VERBS[key:match("^%u%l*") or ""] then
					world.missing[kind .. ":" .. key] = true
				end
			end,
		}
		return class
	end

	local Region = Class("Region")
	local Texture = Class("Texture", Region)
	local Mask = Class("MaskTexture", Region)
	local FontString = Class("FontString", Region)
	local Line = Class("Line", Region)
	local Frame = Class("Frame", Region)
	local Button = Class("Button", Frame)
	local CheckButton = Class("CheckButton", Button)
	local Slider = Class("Slider", Frame)
	local EditBox = Class("EditBox", Frame)
	local ScrollFrame = Class("ScrollFrame", Frame)
	local Cooldown = Class("Cooldown", Frame)

	local frameKinds = {
		Frame = Frame, Button = Button, CheckButton = CheckButton, Slider = Slider,
		EditBox = EditBox, ScrollFrame = ScrollFrame, Cooldown = Cooldown,
	}

	----------------------------------------------------------------------
	-- The tree
	----------------------------------------------------------------------

	local function ListOf(parent, obj)
		return frameKinds[obj._kind] and parent._children or parent._regions
	end

	local function New(kind, name, parent)
		local obj = setmetatable({
			_kind = kind, _shown = true, _alpha = 1, _scale = 1, _points = {},
		}, metas[kind])
		api.objects[#api.objects + 1] = obj
		obj._id = #api.objects
		if frameKinds[kind] then
			obj._children, obj._regions, obj._scripts, obj._hooks, obj._events = {}, {}, {}, {}, {}
		end
		if parent then
			obj._parent = parent
			local list = ListOf(parent, obj)
			list[#list + 1] = obj
		end
		if name then
			obj._name = name
			world.env[name] = obj
		end
		Changed()
		return obj
	end

	local function Visible(obj)
		while obj do
			if not obj._shown then
				return false
			end
			obj = obj._parent
		end
		return true
	end

	-- Makes a change that may show or hide obj, then tells every frame at or under
	-- it whose visibility the change turned over.
	local function Toggle(obj, change)
		if not world.rt or not obj._children then
			change()
			return
		end
		local frames, before = {}, {}
		local function Gather(frame)
			frames[#frames + 1] = frame
			before[#frames] = Visible(frame)
			for _, child in ipairs(frame._children) do
				Gather(child)
			end
		end
		Gather(obj)
		change()
		for i, frame in ipairs(frames) do
			local now = Visible(frame)
			if now ~= before[i] then
				Run(frame, now and "OnShow" or "OnHide")
			end
		end
	end

	----------------------------------------------------------------------
	-- Layout
	----------------------------------------------------------------------

	local Resolve

	-- The lines of a string's text in a box of this width (nil: as wide as it likes).
	local function TextLines(fs, width)
		return Text.Lines(fs._text or "", fs._fontSize, width or 0, width ~= nil and fs._wordWrap)
	end

	local function TextWidth(fs, width)
		local widest = 0
		for _, line in ipairs(TextLines(fs, width)) do
			widest = math.max(widest, Text.Width(line, fs._fontSize))
		end
		return widest
	end

	local function TextHeight(fs, width)
		return #TextLines(fs, width) * fs._fontSize * Text.LINE
	end

	-- A point on another object's rect, moved by the offsets; nil if it has no rect.
	local function Anchor(anchor, scale)
		local rect = Resolve(anchor.rel)
		if not rect then
			return nil
		end
		return rect[1] + rect[3] * FX[anchor.relPoint] + anchor.x * scale,
			rect[2] + rect[4] * FY[anchor.relPoint] + anchor.y * scale
	end

	-- The low edge and the length along one axis, from the anchored edges or centre.
	local function Span(low, mid, high, size)
		if low and high then
			return low, math.max(0, high - low)
		elseif low then
			return low, size
		elseif high then
			return high - size, size
		elseif mid then
			return mid - size / 2, size
		end
	end

	local function FromPoints(obj, scale)
		if #obj._points == 0 then
			return nil
		end
		local left, centreX, right, bottom, centreY, top
		for _, anchor in ipairs(obj._points) do
			local x, y = Anchor(anchor, scale)
			if not x then
				return nil
			end
			local fx, fy = FX[anchor.point], FY[anchor.point]
			if fx == 0 then
				left = x
			elseif fx == 1 then
				right = x
			else
				centreX = x
			end
			if fy == 0 then
				bottom = y
			elseif fy == 1 then
				top = y
			else
				centreY = y
			end
		end
		local text = obj._kind == "FontString"
		-- A string's box is as wide as its edges or its set width make it; with
		-- neither it is as wide as the text.
		local box = left and right and math.max(0, right - left) / scale or obj._width
		local width = (obj._width or (text and TextWidth(obj, box)) or 0) * scale
		local x, w = Span(left, centreX, right, width)
		local height = (obj._height or (text and TextHeight(obj, box)) or 0) * scale
		local y, h = Span(bottom, centreY, top, height)
		if x and y then
			return { x, y, w, h }
		end
	end

	-- A scroll frame's child hangs from its top-left, lifted by the scroll.
	local function ScrollRect(obj, scale)
		local host = obj._parent
		local rect = Resolve(host)
		if not rect then
			return nil
		end
		local w, h = (obj._width or 0) * scale, (obj._height or 0) * scale
		local top = rect[2] + rect[4] + host._scroll * host:GetEffectiveScale()
		return { rect[1], top - h, w, h }
	end

	-- A slider's thumb sits along it at the slider's value.
	local function ThumbRect(obj, scale)
		local slider = obj._parent
		local rect = Resolve(slider)
		if not rect then
			return nil
		end
		local w, h = (obj._width or 0) * scale, (obj._height or 0) * scale
		local span = slider._max - slider._min
		local share = span > 0 and (slider._value - slider._min) / span or 0
		return { rect[1] + (rect[3] - w) * share, rect[2] + (rect[4] - h) / 2, w, h }
	end

	-- A line's rect is the box its two ends span.
	local function LineRect(line, scale)
		if not line._start or not line._end then
			return nil
		end
		local ax, ay = Anchor(line._start, scale)
		local bx, by = Anchor(line._end, scale)
		if ax and bx then
			return { math.min(ax, bx), math.min(ay, by), math.abs(bx - ax), math.abs(by - ay) }
		end
	end

	-- { left, bottom, width, height } in UIParent units, or nil. Kept until the next
	-- change to the layout.
	function Resolve(obj)
		if obj == UIParent then
			return { 0, 0, SCREEN_W, SCREEN_H }
		end
		if obj._rectAt == generation then
			return obj._rect
		end
		if obj._resolving then
			return nil -- anchored in a loop
		end
		obj._resolving = true
		local scale = obj:GetEffectiveScale()
		local host = obj._parent
		local rect
		if obj._kind == "Line" then
			rect = LineRect(obj, scale)
		elseif host and host._scrollChild == obj then
			rect = ScrollRect(obj, scale)
		elseif host and host._thumb == obj then
			rect = ThumbRect(obj, scale)
		else
			rect = FromPoints(obj, scale)
		end
		obj._resolving = nil
		obj._rect, obj._rectAt = rect, generation
		return rect
	end

	-- The width that holds a string's text, in its own units, or nil if nothing does.
	local function BoxWidth(fs)
		local left, right
		for _, anchor in ipairs(fs._points) do
			left = left or FX[anchor.point] == 0
			right = right or FX[anchor.point] == 1
		end
		if left and right then
			local rect = Resolve(fs)
			return rect and rect[3] / fs:GetEffectiveScale()
		end
		return fs._width
	end

	----------------------------------------------------------------------
	-- Every object
	----------------------------------------------------------------------

	function Region:GetName()
		return self._name
	end

	function Region:GetObjectType()
		return self._kind
	end

	function Region:IsObjectType(kind)
		local class = classes[self._kind]
		while class do
			if class == classes[kind] then
				return true
			end
			class = getmetatable(class).__index
		end
		return false
	end

	function Region:GetParent()
		return self._parent
	end

	function Region:SetParent(parent)
		Toggle(self, function()
			local old = self._parent
			if old then
				local list = ListOf(old, self)
				for i, child in ipairs(list) do
					if child == self then
						table.remove(list, i)
						break
					end
				end
			end
			self._parent = parent
			if parent then
				local list = ListOf(parent, self)
				list[#list + 1] = self
			end
			Changed()
		end)
	end

	function Region:SetShown(shown)
		shown = not not shown
		if shown ~= self._shown then
			Toggle(self, function()
				self._shown = shown
			end)
		end
	end

	function Region:Show()
		self:SetShown(true)
	end

	function Region:Hide()
		self:SetShown(false)
	end

	function Region:IsShown()
		return self._shown
	end

	function Region:IsVisible()
		return Visible(self)
	end

	function Region:SetAlpha(alpha)
		self._alpha = alpha
	end

	function Region:GetAlpha()
		return self._alpha
	end

	function Region:SetScale(scale)
		self._scale = scale
		Changed()
	end

	function Region:GetScale()
		return self._scale
	end

	function Region:GetEffectiveScale()
		local scale, obj = 1, self
		while obj do
			scale = scale * obj._scale
			obj = obj._parent
		end
		return scale
	end

	-- A size of 0 is no size: a string then takes its text's.
	function Region:SetWidth(width)
		self._width = width ~= 0 and width or nil
		Changed()
	end

	function Region:SetHeight(height)
		self._height = height ~= 0 and height or nil
		Changed()
	end

	function Region:SetSize(width, height)
		self:SetWidth(width)
		self:SetHeight(height or width)
	end

	function Region:GetWidth()
		local rect = Resolve(self)
		if rect then
			return rect[3] / self:GetEffectiveScale()
		end
		return self._width or (self._kind == "FontString" and self:GetStringWidth()) or 0
	end

	function Region:GetHeight()
		local rect = Resolve(self)
		if rect then
			return rect[4] / self:GetEffectiveScale()
		end
		return self._height or (self._kind == "FontString" and self:GetStringHeight()) or 0
	end

	function Region:GetSize()
		return self:GetWidth(), self:GetHeight()
	end

	-- SetPoint(point [, relativeTo [, relativePoint]] [, x, y])
	local function MakeAnchor(obj, point, rel, relPoint, x, y)
		if type(rel) == "number" then
			rel, relPoint, x, y = nil, nil, rel, relPoint
		elseif type(relPoint) == "number" then
			relPoint, x, y = nil, relPoint, x
		end
		if type(rel) == "string" then
			rel = assert(world.env[rel], "standin: no frame named " .. rel)
		end
		assert(FX[point] and FX[relPoint or point], "standin: bad anchor point")
		return {
			point = point, rel = rel or obj._parent or UIParent,
			relPoint = relPoint or point, x = x or 0, y = y or 0,
		}
	end

	function Region:SetPoint(point, rel, relPoint, x, y)
		local anchor = MakeAnchor(self, point, rel, relPoint, x, y)
		local at = #self._points + 1
		for i, old in ipairs(self._points) do
			if old.point == point then
				at = i
			end
		end
		self._points[at] = anchor
		Changed()
	end

	function Region:ClearAllPoints()
		self._points = {}
		Changed()
	end

	function Region:SetAllPoints(rel)
		self._points = {}
		self:SetPoint("TOPLEFT", rel, "TOPLEFT", 0, 0)
		self:SetPoint("BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0)
	end

	function Region:GetPoint(index)
		local anchor = self._points[index or 1]
		if anchor then
			return anchor.point, anchor.rel, anchor.relPoint, anchor.x, anchor.y
		end
	end

	function Region:GetNumPoints()
		return #self._points
	end

	function Region:Rect()
		local rect = Resolve(self)
		if rect then
			return rect[1], rect[2], rect[3], rect[4]
		end
	end

	-- A coordinate in the object's own units: fx, fy are fractions across the rect.
	local function Coordinate(obj, fx, fy)
		local rect = Resolve(obj)
		if rect then
			local scale = obj:GetEffectiveScale()
			return (rect[1] + rect[3] * fx) / scale, (rect[2] + rect[4] * fy) / scale
		end
	end

	function Region:GetLeft()
		return (Coordinate(self, 0, 0))
	end

	function Region:GetRight()
		return (Coordinate(self, 1, 0))
	end

	function Region:GetBottom()
		local _, y = Coordinate(self, 0, 0)
		return y
	end

	function Region:GetTop()
		local _, y = Coordinate(self, 0, 1)
		return y
	end

	function Region:GetCenter()
		return Coordinate(self, 0.5, 0.5)
	end

	-- There is no mouse: a scene sets _mouseOver on what it hovers.
	function Region:IsMouseOver()
		return self._mouseOver == true
	end

	function Region:SetDrawLayer(layer, sublevel)
		self._layer, self._sublevel = layer, sublevel or 0
	end

	----------------------------------------------------------------------
	-- Textures and lines
	----------------------------------------------------------------------

	function Texture:SetTexture(texture, wrapH, wrapV, filter)
		self._texture, self._wrapH, self._wrapV, self._filter = texture, wrapH, wrapV, filter
		self._color = nil
	end

	function Texture:SetColorTexture(r, g, b, a)
		self._color = Colour(r, g, b, a)
		self._texture = nil
	end

	-- Both set the vertex colours, so a flat one drops a gradient.
	function Texture:SetVertexColor(r, g, b, a)
		self._vertex = Colour(r, g, b, a)
		self._gradient = nil
	end

	function Texture:SetGradient(orientation, from, to)
		self._gradient = {
			orientation,
			Colour(from.r, from.g, from.b, from.a),
			Colour(to.r, to.g, to.b, to.a),
		}
	end

	function Texture:SetTexCoord(...)
		self._texCoord = { ... }
	end

	function Texture:SetDesaturated(desaturated)
		self._desaturated = not not desaturated
	end

	function Texture:AddMaskTexture(mask)
		self._masks = self._masks or {}
		self._masks[#self._masks + 1] = mask
	end

	Mask.SetTexture = Texture.SetTexture

	Line.SetTexture = Texture.SetTexture
	Line.SetColorTexture = Texture.SetColorTexture
	Line.SetVertexColor = Texture.SetVertexColor

	function Line:SetStartPoint(point, rel, x, y)
		self._start = MakeAnchor(self, point, rel, x, y)
		Changed()
	end

	function Line:SetEndPoint(point, rel, x, y)
		self._end = MakeAnchor(self, point, rel, x, y)
		Changed()
	end

	function Line:SetThickness(thickness)
		self._thickness = thickness
	end

	----------------------------------------------------------------------
	-- Strings (an edit box holds its text the same way)
	----------------------------------------------------------------------

	local function InitText(obj)
		obj._font, obj._fontSize, obj._fontFlags = Text.FONT_FILE, FONT_SIZE, ""
		obj._textColor = Colour(1, 1, 1)
		obj._justifyH, obj._justifyV, obj._wordWrap = "CENTER", "MIDDLE", true
	end

	function FontString:SetText(text)
		self._text = text ~= nil and tostring(text) or nil
		Changed()
	end

	function FontString:GetText()
		return self._text
	end

	function FontString:SetFont(font, size, flags)
		self._font, self._fontSize, self._fontFlags = font, size, flags or ""
		Changed()
		return true
	end

	function FontString:GetFont()
		return self._font, self._fontSize, self._fontFlags
	end

	function FontString:SetTextColor(r, g, b, a)
		self._textColor = Colour(r, g, b, a)
	end

	function FontString:SetJustifyH(justify)
		self._justifyH = justify
	end

	function FontString:SetJustifyV(justify)
		self._justifyV = justify
	end

	function FontString:SetWordWrap(wrap)
		self._wordWrap = not not wrap
		Changed()
	end

	function FontString:SetShadowColor(r, g, b, a)
		self._shadowColor = Colour(r, g, b, a)
	end

	function FontString:SetShadowOffset(x, y)
		self._shadowOffset = { x, y }
	end

	-- Never wider than a set width, as in the client: SetWidth(0) measures the
	-- whole text.
	function FontString:GetStringWidth()
		local width = TextWidth(self, BoxWidth(self))
		return self._width and math.min(width, self._width) or width
	end

	function FontString:GetStringHeight()
		return TextHeight(self, BoxWidth(self))
	end

	----------------------------------------------------------------------
	-- Frames
	----------------------------------------------------------------------

	local function NewRegion(kind, parent, name, layer, sublevel)
		local region = New(kind, name, parent)
		region._layer, region._sublevel = layer or "ARTWORK", sublevel or 0
		return region
	end

	function Frame:CreateTexture(name, layer, _, sublevel)
		return NewRegion("Texture", self, name, layer, sublevel)
	end

	function Frame:CreateMaskTexture(name, layer, _, sublevel)
		return NewRegion("MaskTexture", self, name, layer, sublevel)
	end

	function Frame:CreateLine(name, layer, _, sublevel)
		return NewRegion("Line", self, name, layer, sublevel)
	end

	function Frame:CreateFontString(name, layer, template)
		local fs = NewRegion("FontString", self, name, layer)
		InitText(fs)
		if template then
			fs._shadowColor, fs._shadowOffset = Colour(0, 0, 0), { 1, -1 }
		end
		return fs
	end

	function Frame:GetChildren()
		return unpack(self._children)
	end

	function Frame:GetRegions()
		return unpack(self._regions)
	end

	-- As in the client, setting a script drops the hooks on the old one.
	function Frame:SetScript(name, script)
		self._scripts[name], self._hooks[name] = script, nil
	end

	function Frame:GetScript(name)
		return self._scripts[name]
	end

	function Frame:HookScript(name, hook)
		self._hooks[name] = self._hooks[name] or {}
		table.insert(self._hooks[name], hook)
	end

	local function Register(frame, event, filter)
		if not frame._events[event] then
			api.events[event] = api.events[event] or {}
			table.insert(api.events[event], frame)
		end
		frame._events[event] = filter
	end

	function Frame:RegisterEvent(event)
		Register(self, event, true)
	end

	function Frame:RegisterUnitEvent(event, ...)
		Register(self, event, { ... })
	end

	function Frame:UnregisterEvent(event)
		if self._events[event] then
			self._events[event] = nil
			for i, frame in ipairs(api.events[event]) do
				if frame == self then
					table.remove(api.events[event], i)
					break
				end
			end
		end
	end

	function Frame:SetFrameStrata(strata)
		self._strata = strata
	end

	function Frame:GetFrameStrata()
		return self._strata or (self._parent and self._parent:GetFrameStrata()) or "MEDIUM"
	end

	function Frame:SetFrameLevel(level)
		self._level = level
	end

	function Frame:GetFrameLevel()
		return self._level or (self._parent and self._parent:GetFrameLevel() + 1) or 0
	end

	function Frame:Raise()
		raised = raised + 1
		self._raised = raised
	end

	function Frame:SetClipsChildren(clips)
		self._clips = not not clips
	end

	-- Input and dragging: kept, and nothing happens.
	local function Keeps(class, method, field)
		class[method] = function(self, ...)
			local first, second = ...
			if second ~= nil then
				self[field] = { ... }
			else
				self[field] = first
			end
		end
	end
	Keeps(Frame, "EnableMouse", "_mouse")
	Keeps(Frame, "EnableMouseWheel", "_wheel")
	Keeps(Frame, "EnableKeyboard", "_keyboard")
	Keeps(Frame, "SetPropagateKeyboardInput", "_propagates")
	Keeps(Frame, "RegisterForDrag", "_drag")
	Keeps(Frame, "SetMovable", "_movable")
	Keeps(Frame, "SetResizable", "_resizable")
	Keeps(Frame, "SetClampedToScreen", "_clamped")
	Keeps(Frame, "SetResizeBounds", "_resizeBounds")
	Keeps(Frame, "SetMinResize", "_resizeBounds")

	function Frame.StartMoving() end
	function Frame.StartSizing() end
	function Frame.StopMovingOrSizing() end

	----------------------------------------------------------------------
	-- The other widgets
	----------------------------------------------------------------------

	Keeps(Button, "RegisterForClicks", "_clicks")

	function Button:Enable()
		self._enabled = true
	end

	function Button:Disable()
		self._enabled = false
	end

	-- A button's texture: a path or file id to fill one of its own with, or a
	-- texture already made.
	local function ButtonTexture(button, field, layer, asset)
		local texture = button[field]
		if type(asset) == "table" then
			texture = asset
		else
			if not texture then
				texture = button:CreateTexture(nil, layer)
				texture:SetAllPoints()
			end
			texture:SetTexture(asset)
		end
		button[field] = texture
		return texture
	end

	function Button:SetNormalTexture(asset)
		ButtonTexture(self, "_normalTexture", "ARTWORK", asset)
	end

	function Button:SetHighlightTexture(asset)
		ButtonTexture(self, "_highlightTexture", "HIGHLIGHT", asset)
	end

	function Button:SetPushedTexture(asset)
		ButtonTexture(self, "_pushedTexture", "ARTWORK", asset):Hide()
	end

	Keeps(Slider, "SetOrientation", "_orientation")
	Keeps(Slider, "SetValueStep", "_step")
	Keeps(Slider, "SetObeyStepOnDrag", "_obeyStep")

	function Slider:SetMinMaxValues(min, max)
		self._min, self._max = min, max
		Changed()
		self:SetValue(self._value) -- into the new range
	end

	function Slider:SetValue(value)
		value = math.max(self._min, math.min(self._max, value))
		if value ~= self._value then
			self._value = value
			Changed()
			Run(self, "OnValueChanged", value, false)
		end
	end

	function Slider:GetValue()
		return self._value
	end

	function Slider:SetThumbTexture(asset)
		self._thumb = ButtonTexture(self, "_thumb", "OVERLAY", asset)
		self._thumb._points = {}
		Changed()
	end

	for _, name in ipairs({
		"SetFont", "GetFont", "SetTextColor", "SetJustifyH", "SetJustifyV", "SetShadowColor", "SetShadowOffset",
	}) do
		EditBox[name] = FontString[name]
	end

	Keeps(EditBox, "SetAutoFocus", "_autoFocus")
	Keeps(EditBox, "SetNumeric", "_numeric")
	Keeps(EditBox, "SetMaxLetters", "_maxLetters")
	Keeps(EditBox, "SetTextInsets", "_textInsets")

	function EditBox:SetText(text)
		self._text = tostring(text or "")
		Run(self, "OnTextChanged", false)
	end

	function EditBox:GetText()
		return self._text or ""
	end

	-- Nothing is ever typed, so no box has the focus.
	function EditBox.HasFocus()
		return false
	end
	function EditBox.ClearFocus() end
	function EditBox.HighlightText() end

	function ScrollFrame:SetScrollChild(child)
		child:SetParent(self)
		self._scrollChild = child
		Changed()
	end

	function ScrollFrame:GetScrollChild()
		return self._scrollChild
	end

	function ScrollFrame:SetVerticalScroll(offset)
		if offset ~= self._scroll then
			self._scroll = offset
			Changed()
			Run(self, "OnVerticalScroll", offset)
		end
	end

	function ScrollFrame:GetVerticalScroll()
		return self._scroll
	end

	Keeps(Cooldown, "SetSwipeTexture", "_swipeTexture")
	Keeps(Cooldown, "SetSwipeColor", "_swipeColor")
	Keeps(Cooldown, "SetDrawEdge", "_drawEdge")
	Keeps(Cooldown, "SetDrawBling", "_drawBling")
	Keeps(Cooldown, "SetHideCountdownNumbers", "_hideNumbers")
	Keeps(Cooldown, "SetReverse", "_reverse")
	Keeps(Cooldown, "SetCooldown", "_cooldown")

	-- The sweep stops and draws nothing until the next SetCooldown.
	function Cooldown:Clear()
		self._cooldown = nil
		Changed()
	end

	----------------------------------------------------------------------
	-- Creating
	----------------------------------------------------------------------

	function api.CreateFrame(kind, name, parent, template)
		if template == "CooldownFrameTemplate" then
			kind = "Cooldown"
		end
		assert(frameKinds[kind], "standin: no frame kind " .. tostring(kind))
		local frame = New(kind, name, parent)
		if kind == "Slider" then
			frame._min, frame._max, frame._value = 0, 0, 0
		elseif kind == "ScrollFrame" then
			frame._scroll, frame._clips = 0, true
		elseif kind == "EditBox" then
			InitText(frame)
			frame._justifyH = "LEFT"
		elseif kind == "Button" or kind == "CheckButton" then
			frame._enabled = true
		end
		return frame
	end

	UIParent = New("Frame", "UIParent", nil)
	UIParent._width, UIParent._height = SCREEN_W, SCREEN_H
	api.UIParent = UIParent
	world.frames = api
	return api
end

return Frames
