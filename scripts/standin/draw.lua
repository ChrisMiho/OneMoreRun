-- The stand-in game's drawer: the shown frame tree as one HTML page, which the build
-- screenshots with Chrome. Nothing here knows the addon's screens; it draws what the
-- frames hold (frames.lua's header lists every field it reads), so the image follows
-- src/ wherever src/ goes.
--
-- html, width, height = Draw.Page(world, shot), where shot (what a scene returns) is
--   crop      a frame or region (its rect), or { left, bottom, width, height } in
--             UIParent units: the part of the screen the page shows
--   pad       units of margin round the crop (default 0): the world there shows too
--   backdrop  true draws art/backdrop.png behind, placed as if full screen
--   root      prefix of every file URL: the repo root as the page will see it
--             (default Draw.ROOT, "": a page written at the repo root)
-- width and height are the page's size in CSS px, one px to a unit, rounded up.
--
-- Order, as the client draws: strata, then a frame raised with Raise() (and what is
-- under it) above the rest of its strata, then frame level, then parent before child
-- (the tree walk), then draw layer (HIGHLIGHT only where a scene set _mouseOver) and
-- sublevel, then creation. A Cooldown's sweep and an EditBox's text come after the
-- frame's own regions. A frame that clips (SetClipsChildren, every ScrollFrame)
-- clips its regions and everything under it.
--
-- Texture paths:
--   Interface\Buttons\WHITE8X8                    a box of the colour
--   Interface\CharacterFrame\TempPortraitAlphaMask a white disc; as a mask, a circle
--   Interface\AddOns\<addon>\media\X              build/standin/media/X.png (the
--                                                 build converts media/*.tga)
--   Interface\Icons\X with a glyph (ICON_GLYPHS)  art/<x>.png
--   other Interface\Icons\X, and file ids         an item tile: art/item.png, its 1 px border
--                                                 the quality colour (ItemColour)
--   any other Interface\...\X                     art/<x lowercased>.png
-- Any other path is a gap in the stand-in and throws, so it is found, not drawn wrong.
-- The faction crests' art fills the part of its 64 x 64 that src/Theme.lua's tex
-- coords show, so tex coords apply to every image as they would in the client.
--
-- Alpha is the product up the parent chain, an animation's alpha in place of the
-- object's own (runtime.lua); animation scale and offset move a frame and all under
-- it. A colour texture's colour times its vertex colour (or gradient) is the box's
-- colour; an image is tinted by multiplying, desaturated by luminosity, both kept to
-- the image's own alpha with a CSS mask (mask images are written into the page as
-- data: URLs: Chrome refuses a file:// one; a mask file not there goes in
-- world.missing). Text is one <div class="l"> a line, cut
-- by Text.Lines exactly as layout measured it, in the stand-in font with kerning and
-- ligatures off so widths match font/widths.lua. A line too wide for an unwrapped
-- string's box, or for a box one line tall, ends in "..." (Text.Truncate); a single
-- word too long for a wrapping box is clipped at the box's sides.

local Text = dofile("scripts/standin/text.lua")

local Draw = { ROOT = "" }

local SCREEN_W, SCREEN_H = 1366, 768
local ART = "scripts/standin/art/"
local MEDIA = "build/standin/media/"

local STRATA = {
	BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
	FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
local AFTER_REGIONS = 6 -- a Cooldown's sweep, an EditBox's text

-- Item icons the addon uses as art, not as an item's picture, drawn as a glyph.
local ICON_GLYPHS = {
	inv_misc_gem_amethyst_02 = true, -- the neutral theme's crest
	inv_misc_pocketwatch_01 = true,  -- the Runs tab's waiting mark
}

-- Where each point sits across and up a rect (frames.lua's, for line ends).
local FX = {
	TOPLEFT = 0, LEFT = 0, BOTTOMLEFT = 0, TOP = 0.5, CENTER = 0.5, BOTTOM = 0.5,
	TOPRIGHT = 1, RIGHT = 1, BOTTOMRIGHT = 1,
}
local FY = {
	BOTTOMLEFT = 0, BOTTOM = 0, BOTTOMRIGHT = 0, LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5,
	TOPLEFT = 1, TOP = 1, TOPRIGHT = 1,
}

local GREY = { 0.62, 0.62, 0.62 } -- an item tile's border when the item is unknown
local SWIPE = { 0, 0, 0, 0.8 }    -- the client's default cooldown sweep colour

----------------------------------------------------------------------
-- Formatting
----------------------------------------------------------------------

local function N(x)
	local s = string.format("%.3f", x):gsub("0+$", ""):gsub("%.$", "")
	return s == "-0" and "0" or s
end

local function Px(x)
	return N(x) .. "px"
end

local function Byte(c)
	return math.max(0, math.min(255, math.floor(c * 255 + 0.5)))
end

local function Rgba(c, alpha)
	return string.format("rgba(%d,%d,%d,%s)", Byte(c[1]), Byte(c[2]), Byte(c[3]), N((c[4] or 1) * (alpha or 1)))
end

local function Hex(c)
	return string.format("#%02x%02x%02x", Byte(c[1]), Byte(c[2]), Byte(c[3]))
end

local function Times(a, b)
	return { a[1] * b[1], a[2] * b[2], a[3] * b[3], (a[4] or 1) * (b[4] or 1) }
end

local function White(c)
	return c[1] == 1 and c[2] == 1 and c[3] == 1
end

local ESCAPES = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }
local function Escape(s)
	return (s:gsub('[&<>"]', ESCAPES))
end

-- A CSS url() with the path quoted, so a root with spaces or ")" works. CssUrl is
-- for the <style> block; Url, inside a style="" attribute, is HTML-escaped too.
local function CssUrl(path)
	return "url('" .. path:gsub("\\", "\\\\"):gsub("'", "\\'") .. "')"
end

local function Url(path)
	return Escape(CssUrl(path))
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function Base64(data)
	local out = {}
	for i = 1, #data, 3 do
		local a, b, c = data:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local d1, d2 = math.floor(n / 262144), math.floor(n / 4096) % 64
		local d3, d4 = math.floor(n / 64) % 64, n % 64
		out[#out + 1] = B64:sub(d1 + 1, d1 + 1) .. B64:sub(d2 + 1, d2 + 1)
			.. (b and B64:sub(d3 + 1, d3 + 1) or "=") .. (c and B64:sub(d4 + 1, d4 + 1) or "=")
	end
	return table.concat(out)
end

-- A mask image as a data: URL. Chrome loads mask images in CORS mode, so one from a
-- file:// URL is refused and the masked box draws nothing; the image itself is
-- written into the page instead. A file not there (media not built yet) is put in
-- world.missing as "file:<path>", so Errors() names it and the scene fails rather
-- than draw the box empty.
local inline = {}
local function MaskUrl(ctx, url, file)
	if inline[file] == nil then
		local handle = io.open(file, "rb")
		inline[file] = handle and ("data:image/png;base64," .. Base64(handle:read("*a"))) or false
		if handle then
			handle:close()
		end
	end
	if not inline[file] then
		ctx.world.missing["file:" .. file] = true
		return Url(url)
	end
	return Url(inline[file])
end

----------------------------------------------------------------------
-- What an object looks like after its ancestors
----------------------------------------------------------------------

-- Alpha up the chain; an animation's alpha replaces the object's own.
local function Alpha(obj)
	local alpha = 1
	while obj do
		local own = obj._anim and obj._anim.alpha
		if own == nil then
			own = obj._alpha or 1
		end
		alpha = alpha * own
		obj = obj._parent
	end
	return alpha
end

-- The animations on obj and its ancestors as one map of UIParent units,
-- x' = sx * x + tx, y' = sy * y + ty: each scales about its target's centre and
-- moves by its offset, the target's inner animations first.
local function Net(obj)
	local sx, sy, tx, ty = 1, 1, 0, 0
	while obj do
		local anim = obj._anim
		if anim then
			local l, b, w, h = obj:Rect()
			if l then
				local kx, ky = anim.scaleX or 1, anim.scaleY or 1
				local cx, cy = l + w / 2, b + h / 2
				local scale = obj:GetEffectiveScale()
				local ax = cx - cx * kx + (anim.dx or 0) * scale
				local ay = cy - cy * ky + (anim.dy or 0) * scale
				sx, tx = kx * sx, kx * tx + ax
				sy, ty = ky * sy, ky * ty + ay
			end
		end
		obj = obj._parent
	end
	return sx, sy, tx, ty
end

----------------------------------------------------------------------
-- Texture sources
----------------------------------------------------------------------

-- What a texture path draws: "solid", "disc", "item", or "image", its URL and
-- its file (from the repo root).
local function Source(root, path)
	if type(path) == "number" then
		return "item"
	end
	local lower = tostring(path):gsub("/", "\\"):lower()
	if lower == "interface\\buttons\\white8x8" then
		return "solid"
	elseif lower == "interface\\characterframe\\tempportraitalphamask" then
		return "disc"
	end
	local file
	local media = lower:match("^interface\\addons\\[^\\]+\\media\\(.+)$")
	local icon = lower:match("^interface\\icons\\(.+)$")
	local name = lower:match("^interface\\.-([^\\]+)$")
	if media then
		file = MEDIA .. media:gsub("%.%a+$", "") .. ".png"
	elseif icon then
		if not ICON_GLYPHS[icon] then
			return "item"
		end
		file = ART .. icon .. ".png"
	elseif name then
		file = ART .. name:gsub("%.%a+$", "") .. ".png"
	end
	if file then
		return "image", root .. file, file
	end
	error("standin: no stand-in for texture " .. tostring(path), 0)
end

-- An item tile's border: the quality colour of the item name ("[Name]") written
-- beside it in the same frame, as every item row and toast in src/ does; grey
-- when there is none.
local function ItemColour(tex)
	for _, region in ipairs(tex._parent and tex._parent._regions or {}) do
		if region._kind == "FontString" and region._shown and region._text then
			local runs = Text.Parse(region._text)
			local first = runs[1]
			if first and first.text:sub(1, 1) == "[" then
				return first.color or region._textColor
			end
		end
	end
	return GREY
end

----------------------------------------------------------------------
-- The page
----------------------------------------------------------------------

-- Turns UIParent units into page px and tracks clipping. ctx.left/top are the
-- crop's top-left on screen, ctx.pad its margin.
local function PageX(ctx, x)
	return x - ctx.left + ctx.pad
end

local function PageY(ctx, y)
	return ctx.top - y + ctx.pad
end

local function Outside(ctx, x, y, w, h)
	return x + w <= 0 or y + h <= 0 or x >= ctx.width or y >= ctx.height
end

-- The box style for a rect in UIParent units, moved by obj's animations, relative
-- to (ox, oy) on the page; plus the scale transform it needs. Returns nil when
-- the box lands off the page.
local function Place(ctx, obj, l, b, w, h, ox, oy)
	local sx, sy, tx, ty = Net(obj)
	local x = PageX(ctx, sx * l + tx)
	local y = PageY(ctx, sy * (b + h) + ty)
	if Outside(ctx, x, y, w * sx, h * sy) then
		return nil
	end
	local style = "left:" .. Px(x - ox) .. ";top:" .. Px(y - oy) .. ";width:" .. Px(w) .. ";height:" .. Px(h) .. ";"
	if sx ~= 1 or sy ~= 1 then
		style = style .. "transform-origin:0 0;transform:scale(" .. N(sx) .. "," .. N(sy) .. ");"
	end
	return style
end

local function Opacity(alpha)
	return alpha < 1 and ("opacity:" .. N(alpha) .. ";") or ""
end

-- A mask layer for each MaskTexture on tex, placed relative to tex's own box.
local function MaskLayers(ctx, tex, l, b, h, layers)
	for _, mask in ipairs(tex._masks or {}) do
		local ml, mb, mw, mh = mask:Rect()
		if ml and mask._texture then
			local kind, url, file = Source(ctx.root, mask._texture)
			local image
			if kind == "disc" then
				image = "radial-gradient(closest-side,#000 97%,transparent 100%)"
			elseif kind == "image" then
				image = MaskUrl(ctx, url, file)
			end
			if image then
				layers[#layers + 1] = {
					image = image, size = Px(mw) .. " " .. Px(mh),
					pos = Px(ml - l) .. " " .. Px((b + h) - (mb + mh)),
				}
			end
		end
	end
end

local function MaskStyle(layers)
	if #layers == 0 then
		return ""
	end
	local images, sizes, positions = {}, {}, {}
	for i, layer in ipairs(layers) do
		images[i], sizes[i], positions[i] = layer.image, layer.size, layer.pos
	end
	return "mask-image:" .. table.concat(images, ",") .. ";mask-size:" .. table.concat(sizes, ",")
		.. ";mask-position:" .. table.concat(positions, ",") .. ";mask-repeat:no-repeat;"
		.. (#layers > 1 and "mask-composite:intersect;" or "")
end

local function GradientCss(gradient, base)
	local direction = gradient[1] == "HORIZONTAL" and "to right" or "to top"
	return "linear-gradient(" .. direction .. "," .. Rgba(Times(base, gradient[2])) .. ","
		.. Rgba(Times(base, gradient[3])) .. ")"
end

-- Whether a portrait-mask disc rounds tex.
local function Round(ctx, tex)
	for _, mask in ipairs(tex._masks or {}) do
		if mask._texture and Source(ctx.root, mask._texture) == "disc" then
			return true
		end
	end
	return false
end

local function TextureHtml(ctx, tex, ox, oy)
	local l, b, w, h = tex:Rect()
	if not l or w <= 0 or h <= 0 then
		return nil
	end
	local kind, url, file
	if tex._color then
		kind = "solid"
	elseif tex._texture then
		kind, url, file = Source(ctx.root, tex._texture)
	else
		return nil -- no texture set: the client draws nothing
	end
	local place = Place(ctx, tex, l, b, w, h, ox, oy)
	if not place then
		return nil
	end
	local alpha = Alpha(tex)
	local vertex = tex._vertex or { 1, 1, 1, 1 }
	local gradient = tex._gradient
	local masks = {}
	local style
	if kind == "solid" or kind == "disc" then
		local base = tex._color or { 1, 1, 1, 1 }
		if gradient then
			style = "background:" .. GradientCss(gradient, base) .. ";"
		else
			style = "background:" .. Rgba(Times(base, vertex)) .. ";"
		end
		if kind == "disc" then
			masks[1] = { image = "radial-gradient(closest-side,#000 97%,transparent 100%)", size = "100% 100%", pos = "0 0" }
		end
	elseif kind == "item" then
		alpha = alpha * (vertex[4] or 1)
		style = "background:" .. Url(ctx.root .. ART .. "item.png") .. " 0 0/100% 100%;"
		-- A round (disc-masked) tile gets no square border: src draws its own ring there.
		if not Round(ctx, tex) then
			style = style .. "box-shadow:inset 0 0 0 1px " .. Hex(ItemColour(tex)) .. ";"
		end
	else
		-- Tex coords: the image grows so the chosen part fills the box.
		local c = tex._texCoord or { 0, 1, 0, 1 }
		local left, right, top, bottom = c[1], c[2], c[3], c[4]
		if #c == 8 then
			left, top, right, bottom = c[1], c[2], c[5], c[4]
		end
		local bw, bh = w / (right - left), h / (bottom - top)
		local size, pos = Px(bw) .. " " .. Px(bh), Px(-left * bw) .. " " .. Px(-top * bh)
		-- The vertex colour's alpha goes to opacity; the tint layer is opaque.
		local solid = Rgba({ vertex[1], vertex[2], vertex[3], 1 })
		local tint = gradient and GradientCss(gradient, { 1, 1, 1, 1 })
			or (not White(vertex) and "linear-gradient(" .. solid .. "," .. solid .. ")")
		if not gradient then
			alpha = alpha * (vertex[4] or 1)
		end
		if tint or tex._desaturated then
			local images, sizes, positions, blends = {}, {}, {}, {}
			local function Layer(image, layerSize, layerPos, blend)
				images[#images + 1], sizes[#sizes + 1] = image, layerSize
				positions[#positions + 1], blends[#blends + 1] = layerPos, blend
			end
			if tint then
				Layer(tint, "100% 100%", "0 0", "multiply")
			end
			Layer(Url(url), size, pos, tex._desaturated and "luminosity" or "normal")
			if tex._desaturated then
				Layer("linear-gradient(#808080,#808080)", "100% 100%", "0 0", "normal")
			end
			style = "background-image:" .. table.concat(images, ",") .. ";background-size:"
				.. table.concat(sizes, ",") .. ";background-position:" .. table.concat(positions, ",")
				.. ";background-repeat:no-repeat;background-blend-mode:" .. table.concat(blends, ",") .. ";"
			masks[1] = { image = MaskUrl(ctx, url, file), size = size, pos = pos }
		else
			style = "background:" .. Url(url) .. " " .. pos .. "/" .. size .. " no-repeat;"
		end
	end
	MaskLayers(ctx, tex, l, b, h, masks)
	return "<div style=\"" .. place .. style .. MaskStyle(masks) .. Opacity(alpha) .. "\"></div>"
end

-- A line's end in UIParent units.
local function End(line, anchor)
	local l, b, w, h = anchor.rel:Rect()
	if not l then
		return nil
	end
	local scale = line:GetEffectiveScale()
	return l + w * FX[anchor.relPoint] + anchor.x * scale, b + h * FY[anchor.relPoint] + anchor.y * scale
end

local function LineHtml(ctx, line, ox, oy)
	if not line._start or not line._end then
		return nil
	end
	local ax, ay = End(line, line._start)
	local bx, by = End(line, line._end)
	if not ax or not bx then
		return nil
	end
	local colour
	if line._color then
		colour = line._color
	elseif line._texture and Source(ctx.root, line._texture) == "solid" then
		colour = { 1, 1, 1, 1 }
	else
		return nil
	end
	colour = Times(colour, line._vertex or { 1, 1, 1, 1 })
	local sx, sy, tx, ty = Net(line)
	ax, ay, bx, by = PageX(ctx, sx * ax + tx), PageY(ctx, sy * ay + ty), PageX(ctx, sx * bx + tx), PageY(ctx, sy * by + ty)
	local thick = (line._thickness or 1) * line:GetEffectiveScale()
	local length = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
	if Outside(ctx, math.min(ax, bx) - thick, math.min(ay, by) - thick,
		math.abs(bx - ax) + 2 * thick, math.abs(by - ay) + 2 * thick) then
		return nil
	end
	local angle = math.deg(math.atan2(by - ay, bx - ax))
	local cx, cy = (ax + bx) / 2, (ay + by) / 2
	return "<div style=\"left:" .. Px(cx - length / 2 - ox) .. ";top:" .. Px(cy - thick / 2 - oy) .. ";width:"
		.. Px(length) .. ";height:" .. Px(thick) .. ";transform:rotate(" .. N(angle) .. "deg);background:"
		.. Rgba(colour) .. ";" .. Opacity(Alpha(line)) .. "\"></div>"
end

-- The width that holds a string's text, in its own units (frames.lua's BoxWidth).
local function BoxWidth(fs, w)
	if fs._width then
		return fs._width
	end
	local left, right
	for _, anchor in ipairs(fs._points or {}) do
		left = left or FX[anchor.point] == 0
		right = right or FX[anchor.point] == 1
	end
	if left and right then
		return w / fs:GetEffectiveScale()
	end
end

local ALIGN = { LEFT = "left", CENTER = "center", RIGHT = "right" }

-- One run of a line: coloured text, or an inline texture as tall as asked.
local function RunHtml(ctx, run, size)
	if run.texture then
		local px = (run.size and run.size > 0) and run.size * size.scale or size.font
		local kind, url = Source(ctx.root, run.texture)
		local image = kind == "image" and Url(url)
			or kind == "item" and Url(ctx.root .. ART .. "item.png") or "none"
		local fill = (kind == "solid" or kind == "disc") and "background-color:#fff;" or ""
		return "<span style=\"display:inline-block;vertical-align:middle;width:" .. Px(px) .. ";height:" .. Px(px)
			.. ";" .. fill .. "background-image:" .. image .. ";background-size:100% 100%\"></span>"
	end
	if run.text == "" then
		return ""
	end
	if run.color then
		return "<span style=\"color:" .. Hex(run.color) .. "\">" .. Escape(run.text) .. "</span>"
	end
	return Escape(run.text)
end

-- A string's text in the rect (l, b, w, h): fs holds the text and its look.
local function TextHtml(ctx, fs, l, b, w, h, ox, oy, opts)
	local text = fs._text
	if not text or text == "" or not fs._fontSize then
		return nil
	end
	local place = Place(ctx, fs, l, b, w, h, ox, oy)
	if not place then
		return nil
	end
	local scale = fs:GetEffectiveScale()
	local size = { scale = scale, font = fs._fontSize * scale }
	local box = opts.box
	local lines = Text.Lines(text, fs._fontSize, box or 0, box ~= nil and opts.wrap)
	local lineHeight = size.font * Text.LINE
	if box then
		if not opts.wrap then
			for i, line in ipairs(lines) do
				lines[i] = Text.Truncate(line, fs._fontSize, box)
			end
		elseif #lines > 1 and fs._height and fs._height < 2 * fs._fontSize * Text.LINE then
			-- Wrapping, in a box with room for one line only.
			lines = { Text.Truncate(text, fs._fontSize, box) }
		end
	end
	local block = #lines * lineHeight
	local justifyV = opts.justifyV or fs._justifyV
	local y0 = justifyV == "TOP" and 0 or justifyV == "BOTTOM" and (h - block) or (h - block) / 2
	local widest = 0
	local out = {}
	for i, line in ipairs(lines) do
		widest = math.max(widest, Text.Width(line, fs._fontSize) * scale)
		local parts = {}
		for _, run in ipairs(Text.Parse(line)) do
			parts[#parts + 1] = RunHtml(ctx, run, size)
		end
		out[#out + 1] = "<div class=\"l\" style=\"top:" .. Px(y0 + (i - 1) * lineHeight) .. ";width:" .. Px(w)
			.. ";height:" .. Px(lineHeight) .. ";line-height:" .. Px(lineHeight) .. ";text-align:"
			.. (ALIGN[opts.justifyH or fs._justifyH] or "center") .. "\">" .. table.concat(parts) .. "</div>"
	end
	local colour = fs._textColor or { 1, 1, 1, 1 }
	local style = "font-size:" .. Px(size.font) .. ";color:" .. Hex(colour) .. ";"
	local shadow, offset = fs._shadowColor, fs._shadowOffset
	if shadow and offset and (shadow[4] or 1) > 0 and (offset[1] ~= 0 or offset[2] ~= 0) then
		style = style .. "text-shadow:" .. Px(offset[1] * scale) .. " " .. Px(-offset[2] * scale) .. " 0 "
			.. Rgba(shadow) .. ";"
	end
	if widest > w + 0.5 then
		style = style .. "clip-path:inset(-50% 0 -50% 0);"
	end
	return "<div class=\"t\" style=\"" .. place .. style .. Opacity(Alpha(fs) * (colour[4] or 1)) .. "\">"
		.. table.concat(out) .. "</div>"
end

local function FontStringHtml(ctx, fs, ox, oy)
	local l, b, w, h = fs:Rect()
	if not l then
		return nil
	end
	return TextHtml(ctx, fs, l, b, w, h, ox, oy, { box = BoxWidth(fs, w), wrap = fs._wordWrap })
end

local function EditBoxHtml(ctx, edit, ox, oy)
	local l, b, w, h = edit:Rect()
	if not l then
		return nil
	end
	local scale = edit:GetEffectiveScale()
	local inset = type(edit._textInsets) == "table" and edit._textInsets or { 0, 0, 0, 0 }
	l, w = l + inset[1] * scale, w - (inset[1] + inset[2]) * scale
	b, h = b + inset[4] * scale, h - (inset[3] + inset[4]) * scale
	return TextHtml(ctx, edit, l, b, w, h, ox, oy, { wrap = false, justifyV = "MIDDLE" })
end

-- A Cooldown's sweep: the swipe colour over what is left of the turn, clockwise
-- from the top, through the swipe texture's alpha when it has one.
local function SwipeHtml(ctx, cd, ox, oy)
	local timing = cd._cooldown
	if type(timing) ~= "table" or not timing[2] or timing[2] <= 0 then
		return nil
	end
	local now = ctx.world.env.GetTime()
	local done = (now - timing[1]) / timing[2]
	if done < 0 or done >= 1 then
		return nil
	end
	local l, b, w, h = cd:Rect()
	if not l then
		return nil
	end
	local place = Place(ctx, cd, l, b, w, h, ox, oy)
	if not place then
		return nil
	end
	local degrees = N(done * 360) .. "deg"
	local sweep = cd._reverse and ("conic-gradient(#000 " .. degrees .. ",transparent " .. degrees .. ")")
		or ("conic-gradient(transparent " .. degrees .. ",#000 " .. degrees .. ")")
	local masks = { { image = sweep, size = "100% 100%", pos = "0 0" } }
	if cd._swipeTexture then
		local kind, url, file = Source(ctx.root, cd._swipeTexture)
		if kind == "image" then
			masks[2] = { image = MaskUrl(ctx, url, file), size = "100% 100%", pos = "0 0" }
		end
	end
	local colour = type(cd._swipeColor) == "table" and cd._swipeColor or SWIPE
	return "<div style=\"" .. place .. "background:" .. Rgba(colour) .. ";" .. MaskStyle(masks)
		.. Opacity(Alpha(cd)) .. "\"></div>"
end

local RENDER = {
	Texture = TextureHtml, Line = LineHtml, FontString = FontStringHtml,
	EditBox = EditBoxHtml, Cooldown = SwipeHtml,
}

----------------------------------------------------------------------
-- Walking the tree
----------------------------------------------------------------------

-- Every drawable thing, in the order the client draws them.
local function Collect(world)
	local items = {}
	local walked = 0
	local function Walk(frame, raised, clips)
		if not frame._shown then
			return
		end
		walked = walked + 1
		local order = walked
		raised = frame._raised or raised
		local key = {
			STRATA[frame:GetFrameStrata()] or STRATA.MEDIUM, raised, frame:GetFrameLevel(), order,
		}
		-- A clipping frame clips its own regions too, not only its children's.
		local inner = clips
		if frame._clips then
			inner = { frame = frame, outer = clips }
		end
		local function Add(obj, layer, sublevel)
			items[#items + 1] = {
				obj = obj, clips = inner,
				key = { key[1], key[2], key[3], key[4], layer, sublevel, obj._id },
			}
		end
		for _, region in ipairs(frame._regions) do
			if region._shown and region._kind ~= "MaskTexture"
				and (region._layer ~= "HIGHLIGHT" or frame._mouseOver) then
				Add(region, LAYERS[region._layer] or LAYERS.ARTWORK, region._sublevel or 0)
			end
		end
		if frame._kind == "Cooldown" or frame._kind == "EditBox" then
			Add(frame, AFTER_REGIONS, 0)
		end
		for _, child in ipairs(frame._children) do
			Walk(child, raised, inner)
		end
	end
	-- Frames with no parent show too, as in the client; UIParent is one of them.
	for _, obj in ipairs(world.frames.objects) do
		if obj._parent == nil and obj._children then
			Walk(obj, 0, nil)
		end
	end
	table.sort(items, function(a, b)
		for i = 1, 7 do
			if a.key[i] ~= b.key[i] then
				return a.key[i] < b.key[i]
			end
		end
		return false
	end)
	return items
end

-- The page box of what a clip chain leaves visible, or nil if it leaves nothing.
local function ClipBox(ctx, clips)
	local x0, y0, x1, y1 = -math.huge, -math.huge, math.huge, math.huge
	while clips do
		local frame = clips.frame
		local l, b, w, h = frame:Rect()
		if not l then
			return nil
		end
		local sx, sy, tx, ty = Net(frame)
		local left, top = PageX(ctx, sx * l + tx), PageY(ctx, sy * (b + h) + ty)
		x0, y0 = math.max(x0, left), math.max(y0, top)
		x1, y1 = math.min(x1, left + w * sx), math.min(y1, top + h * sy)
		clips = clips.outer
	end
	if x1 <= x0 or y1 <= y0 then
		return nil
	end
	return x0, y0, x1 - x0, y1 - y0
end

function Draw.Page(world, shot)
	local crop = shot.crop
	local left, bottom, width, height
	if type(crop) == "table" and crop.Rect then
		left, bottom, width, height = crop:Rect()
		assert(left, "standin: the crop has no rect")
	else
		left, bottom, width, height = crop[1], crop[2], crop[3], crop[4]
	end
	local pad = shot.pad or 0
	local ctx = {
		world = world, root = shot.root or Draw.ROOT, pad = pad, left = left, top = bottom + height,
		width = math.ceil(width + 2 * pad - 1e-6), height = math.ceil(height + 2 * pad - 1e-6),
	}
	local out = {}
	if shot.backdrop then
		out[#out + 1] = "<div style=\"left:" .. Px(PageX(ctx, 0)) .. ";top:" .. Px(PageY(ctx, SCREEN_H))
			.. ";width:" .. Px(SCREEN_W) .. ";height:" .. Px(SCREEN_H) .. ";background:" .. Url(ctx.root .. ART
			.. "backdrop.png") .. " 0 0/100% 100%\"></div>"
	end
	for _, item in ipairs(Collect(world)) do
		local render = RENDER[item.obj._kind]
		if render then
			if item.clips then
				local x, y, w, h = ClipBox(ctx, item.clips)
				if x then
					local inner = render(ctx, item.obj, x, y)
					if inner then
						out[#out + 1] = "<div style=\"left:" .. Px(x) .. ";top:" .. Px(y) .. ";width:" .. Px(w)
							.. ";height:" .. Px(h) .. ";overflow:hidden\">" .. inner .. "</div>"
					end
				end
			else
				out[#out + 1] = render(ctx, item.obj, 0, 0)
			end
		end
	end
	local html = table.concat({
		"<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><style>\n",
		"@font-face{font-family:Standin;src:", CssUrl(ctx.root .. Text.FONT_FILE), "}\n",
		"html,body{margin:0;padding:0;background:transparent}\n",
		"#page{position:relative;overflow:hidden}\n",
		"#page div{position:absolute;box-sizing:border-box}\n",
		".t{font-family:Standin;white-space:pre;font-kerning:none;font-variant-ligatures:none}\n",
		".l{left:0;overflow:visible}\n",
		"</style></head><body><div id=\"page\" style=\"width:", Px(ctx.width), ";height:", Px(ctx.height), "\">\n",
		table.concat(out, "\n"),
		"\n</div></body></html>\n",
	})
	return html, ctx.width, ctx.height
end

return Draw
