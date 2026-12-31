-- WoW's text for the stand-in game: the escape codes the client draws (colour,
-- texture, link, newline, literal bar) and how wide a string comes out. The addon lays
-- its screens out from GetStringWidth, so these widths decide where everything
-- in a rendered image lands. Friz Quadrata is Blizzard's, so the font is a
-- stand-in (font/README.md) and its widths come from font/widths.lua.

local font = dofile("scripts/standin/font/widths.lua")

local Text = {
	FONT_FILE = "scripts/standin/font/Marcellus-Regular.ttf",
	LINE = 1, -- line height over font size: the client's string is as tall as its font
}

-- The bytes of the UTF-8 character at i, and its codepoint. A stray byte is one
-- character of its own, measured as "?".
local function Decode(s, i)
	local lead = s:byte(i)
	local length, code = 1, lead < 128 and lead or 63
	if lead >= 240 and lead < 248 then
		length, code = 4, lead % 8
	elseif lead >= 224 and lead < 240 then
		length, code = 3, lead % 16
	elseif lead >= 192 and lead < 224 then
		length, code = 2, lead % 32
	end
	for j = i + 1, i + length - 1 do
		local byte = s:byte(j)
		if not byte or byte < 128 or byte >= 192 then
			return s:sub(i, i), 63
		end
		code = code * 64 + byte % 64
	end
	return s:sub(i, i + length - 1), code
end

-- One token per character or escape code, so that every reader of a string
-- agrees on what is a code and what is text ("||n" is a bar and an n). raw is
-- the token as written.
local function Tokens(s)
	local tokens = {}
	local i = 1
	local function Add(token, length)
		token.raw = token.raw or s:sub(i, i + length - 1)
		tokens[#tokens + 1] = token
		i = i + length
	end
	while i <= #s do
		local two = s:sub(i, i + 1)
		local hex = two == "|c" and s:match("^%x%x(%x%x%x%x%x%x)", i + 2)
		local texture, stop = nil, nil
		if two == "|T" then
			texture, stop = s:match("^(.-)|t()", i + 2)
		end
		local link = two == "|H" and s:match("^.-|h()", i + 2)
		if link then
			Add({ kind = "link" }, link - i)
		elseif two == "|h" then
			Add({ kind = "link" }, 2)
		elseif hex then
			local color = {}
			for channel = 1, 3 do
				color[channel] = tonumber(hex:sub(channel * 2 - 1, channel * 2), 16) / 255
			end
			Add({ kind = "color", color = color }, 10)
		elseif texture then
			local path, size = texture:match("^([^:]*):?([^:]*)")
			Add({ kind = "texture", path = path, size = tonumber(size) }, stop - i)
		elseif two == "|r" then
			Add({ kind = "reset" }, 2)
		elseif two == "|n" then
			Add({ kind = "newline" }, 2)
		elseif two == "||" then
			Add({ kind = "char", char = "|", code = 124 }, 2)
		elseif s:sub(i, i) == "\n" then
			Add({ kind = "newline" }, 1)
		else
			local raw, code = Decode(s, i)
			Add({ kind = "char", raw = raw, char = raw, code = code }, #raw)
		end
	end
	return tokens
end

-- A token's width in units. A texture with no size (or 0) is as tall as the text.
local function Advance(token, size)
	if token.kind == "char" then
		return (font.adv[token.code] or font.adv[63]) * size / font.unitsPerEm
	elseif token.kind == "texture" then
		return (token.size and token.size > 0) and token.size or size
	end
	return 0
end

-- The string as runs of { text, color, texture, size }: one colour to a run, a
-- texture in a run of its own. color is nil for the region's own colour, which
-- |r returns to.
function Text.Parse(s)
	local runs = {}
	local color, open = nil, nil
	for _, token in ipairs(Tokens(s)) do
		if token.kind == "color" then
			color, open = token.color, nil
		elseif token.kind == "reset" then
			color, open = nil, nil
		elseif token.kind == "texture" then
			runs[#runs + 1] = { text = "", color = color, texture = token.path, size = token.size }
			open = nil
		elseif token.kind ~= "link" then
			if not open then
				open = { text = "", color = color }
				runs[#runs + 1] = open
			end
			open.text = open.text .. (token.char or "\n")
		end
	end
	return runs
end

-- The width of the widest line.
function Text.Width(s, size)
	local widest, width = 0, 0
	for _, token in ipairs(Tokens(s)) do
		width = token.kind == "newline" and 0 or width + Advance(token, size)
		widest = math.max(widest, width)
	end
	return widest
end

-- A string too wide for one line, cut as the client cuts it: what fits of it,
-- codes kept, then "..." within width. A string that fits comes back as it is.
function Text.Truncate(s, size, width)
	if Text.Width(s, size) <= width + 0.5 then
		return s
	end
	local room = width - Text.Width("...", size)
	local out, used = {}, 0
	for _, token in ipairs(Tokens(s)) do
		used = used + Advance(token, size)
		if token.kind == "newline" or used > room + 1e-6 then
			break
		end
		out[#out + 1] = token.raw
	end
	return table.concat(out) .. "..."
end

-- The string as the lines the client would draw, each still carrying its escape
-- codes. A line that starts inside a colour opens it again. With wrap, lines
-- break at spaces to stay within width; a single longer word stays whole.
function Text.Lines(s, size, width, wrap)
	local lines = {}
	local active = nil -- the colour code in force
	local line, lineWidth = {}, 0
	local gap, gapWidth = {}, 0 -- spaces waiting for the next word
	local word, wordWidth = {}, 0

	local function Append(tokens)
		for _, token in ipairs(tokens) do
			-- A line opens with the colour in force, unless it sets its own.
			if #line == 0 and active and token.kind ~= "color" and token.kind ~= "reset" then
				line[1] = active
			end
			line[#line + 1] = token.raw
			if token.kind == "color" then
				active = token.raw
			elseif token.kind == "reset" then
				active = nil
			end
		end
	end
	local function Break()
		lines[#lines + 1] = table.concat(line)
		line, lineWidth = {}, 0
	end
	local function Flush()
		if #word == 0 then
			return
		end
		-- The margin forgives rounding in a width that was itself measured.
		-- A word with no width (a lone "|r") never starts a line.
		if wrap and lineWidth > 0 and wordWidth > 0 and lineWidth + gapWidth + wordWidth > width + 1e-6 then
			Break()
		else
			Append(gap)
			lineWidth = lineWidth + gapWidth
		end
		Append(word)
		lineWidth = lineWidth + wordWidth
		gap, gapWidth, word, wordWidth = {}, 0, {}, 0
	end

	for _, token in ipairs(Tokens(s)) do
		if token.kind == "newline" then
			Flush()
			Append(gap)
			gap, gapWidth = {}, 0
			Break()
		elseif token.char == " " then
			Flush()
			gap[#gap + 1] = token
			gapWidth = gapWidth + Advance(token, size)
		else
			word[#word + 1] = token
			wordWidth = wordWidth + Advance(token, size)
		end
	end
	Flush()
	Append(gap)
	Break()
	return lines
end

return Text
