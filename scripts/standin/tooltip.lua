-- The client's own screens the addon leans on: GameTooltip, the MenuUtil context
-- menu, the bank window and the chat frame, built from the stand-in's frames so
-- the drawer needs nothing special for them.
--
-- Tooltip.Install(world), from Api.Install. It puts GameTooltip, MenuUtil,
-- BankFrame, ChatFrame_OpenChat and print in world.env, and sets:
--   world.prints   every line printed;  world.chat  the frame showing the last 6
--   world:ClearChat()  empties the frame for a picture; prints keeps every line
--   world.menu     the last context menu opened, nil before one

local Text = dofile("scripts/standin/text.lua")

local Tooltip = {}

local PAD, GAP, WRAP = 10, 2, 300
local COLUMNS = 20 -- the least space between a double line's two sides
local TITLE_SIZE, LINE_SIZE = 14, 12
local FILL = { 0.03, 0.03, 0.05, 1 } -- opaque: what is behind a tooltip or menu must not read through
local EDGE = { 0.37, 0.4, 0.52, 1 }
local GOLD = { 1, 0.82, 0 }
local CHAT_LINES, CHAT_WIDTH, CHAT_SIZE = 6, 430, 13

-- Which point of the box goes to which point of its owner.
local ANCHORS = {
	ANCHOR_TOP = { "BOTTOM", "TOP" },
	ANCHOR_BOTTOM = { "TOP", "BOTTOM" },
	ANCHOR_RIGHT = { "BOTTOMLEFT", "TOPRIGHT" },
	ANCHOR_LEFT = { "BOTTOMRIGHT", "TOPLEFT" },
	ANCHOR_CURSOR = { "BOTTOM", "CENTER" },
}

local function Fill(frame, colour, layer)
	local texture = frame:CreateTexture(nil, layer)
	texture:SetColorTexture(unpack(colour))
	return texture
end

-- The client's dark box: a near-black fill with a 1 px grey-blue border.
local function Box(frame)
	Fill(frame, FILL, "BACKGROUND"):SetAllPoints()
	for _, edge in ipairs({
		{ "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
		{ "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" },
	}) do
		local line = Fill(frame, EDGE, "BORDER")
		line:SetPoint(edge[1], frame, edge[1], 0, 0)
		line:SetPoint(edge[2], frame, edge[2], 0, 0)
		line:SetSize(1, 1)
	end
end

local function String(frame, size, colour)
	local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetFont(Text.FONT_FILE, size, "")
	fs:SetJustifyH("LEFT")
	fs:SetTextColor(unpack(colour))
	return fs
end

local function GameTooltip(world)
	local api, env = world.frames, world.env
	local tip = api.CreateFrame("Frame", "GameTooltip", api.UIParent)
	tip:SetFrameStrata("TOOLTIP")
	Box(tip)
	tip:Hide()

	local rows, used = {}, 0 -- the pool of line strings, and how many are in use
	local owner, anchor

	local function Clear()
		for i = 1, used do
			rows[i].left:Hide()
			rows[i].right:Hide()
		end
		used = 0
	end

	-- r, g, b default to the client's gold.
	local function Put(fs, text, r, g, b)
		fs:SetText(text or "")
		if r then
			fs:SetTextColor(r, g, b)
		else
			fs:SetTextColor(unpack(GOLD))
		end
		fs:Show()
	end

	local function Add(left, r, g, b, wrap)
		used = used + 1
		local row = rows[used]
		if not row then
			local size = used == 1 and TITLE_SIZE or LINE_SIZE
			row = { left = String(tip, size, GOLD), right = String(tip, size, GOLD) }
			rows[used] = row
		end
		Put(row.left, left, r, g, b)
		row.wrap, row.double = wrap, false
		row.right:Hide()
		return row
	end

	function tip.SetOwner(_, frame, name)
		tip:Hide()
		Clear()
		owner, anchor = frame, name
	end

	function tip.IsOwned(_, frame)
		return owner == frame
	end

	function tip.SetText(_, text, r, g, b, _, wrap)
		Clear()
		Add(text, r, g, b, wrap)
	end

	function tip.AddLine(_, text, r, g, b, wrap)
		Add(text, r, g, b, wrap)
	end

	function tip.AddDoubleLine(_, left, right, lr, lg, lb, rr, rg, rb)
		local row = Add(left, lr, lg, lb)
		row.double = true
		Put(row.right, right, rr, rg, rb)
	end

	function tip.NumLines()
		return used
	end

	function tip.SetItemByID(_, id)
		Clear()
		local name, _, quality, _, _, _, _, _, _, _, price = env.GetItemInfo(id)
		if not name then
			return
		end
		local c = env.ITEM_QUALITY_COLORS[quality] or env.ITEM_QUALITY_COLORS[1]
		Add(name, c.r, c.g, c.b)
		if price > 0 then
			local g, s = math.floor(price / 10000), math.floor(price / 100) % 100
			Add("Sell Price: " .. (g > 0 and g .. "g " or "") .. (price >= 100 and s .. "s " or "")
				.. price % 100 .. "c", 1, 1, 1)
		end
	end

	function tip.SetHyperlink(_, link)
		tip:SetItemByID(tonumber(link:match("item:(%d+)")))
	end

	local function Layout()
		local width = 0
		for i = 1, used do
			local row = rows[i]
			row.left:SetWidth(0)
			local w = row.left:GetStringWidth()
			if row.double then
				w = w + COLUMNS + row.right:GetStringWidth()
			elseif row.wrap then
				w = math.min(w, WRAP)
			end
			width = math.max(width, w)
		end
		local y = PAD
		for i = 1, used do
			local row = rows[i]
			row.left:ClearAllPoints()
			row.left:SetPoint("TOPLEFT", tip, "TOPLEFT", PAD, -y)
			if row.wrap and not row.double then
				row.left:SetWidth(width)
			end
			if row.double then
				row.right:ClearAllPoints()
				row.right:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -PAD, -y)
			end
			y = y + row.left:GetStringHeight() + GAP
		end
		tip:SetSize(width + 2 * PAD, y - GAP + PAD)
	end

	-- Beside the owner, and pushed back onto the screen as the client does.
	local function Place()
		local points = ANCHORS[anchor]
		if not (owner and points) then
			return
		end
		tip:ClearAllPoints()
		tip:SetPoint(points[1], owner, points[2], 0, 0)
		local x, y, w, h = tip:Rect()
		if not x then
			return
		end
		local screenW, screenH = api.UIParent:GetSize()
		local inX = math.max(0, math.min(x, screenW - w))
		local inY = math.max(0, math.min(y, screenH - h))
		if inX ~= x or inY ~= y then
			tip:ClearAllPoints()
			tip:SetPoint("BOTTOMLEFT", api.UIParent, "BOTTOMLEFT", inX, inY)
		end
	end

	function tip.Show()
		Layout()
		Place()
		api.classes.Frame.Show(tip)
	end

	function tip.Hide()
		owner = nil
		api.classes.Frame.Hide(tip)
	end

	env.GameTooltip = tip
end

-- What a menu's generator writes into: the entries, in order.
local function Description(entries)
	local function Add(entry)
		entries[#entries + 1] = entry
		return entry
	end
	return {
		CreateTitle = function(_, text)
			return Add({ kind = "title", text = text })
		end,
		CreateButton = function(_, text, onClick)
			return Add({ kind = "button", text = text, onClick = onClick })
		end,
		CreateRadio = function(_, text, isSelected, onSelect, data)
			return Add({ kind = "radio", text = text, isSelected = isSelected, onClick = onSelect, data = data })
		end,
		CreateDivider = function()
			return Add({ kind = "divider" })
		end,
	}
end

local function Menu(world)
	local api = world.frames
	local ROW, MARK = 18, 16 -- a row's height, and the space a radio's mark takes

	local function Open(owner, generator)
		local entries = {}
		generator(owner, Description(entries))
		if world.menu then
			world.menu:Hide()
		end
		local menu = api.CreateFrame("Frame", nil, api.UIParent)
		menu:SetFrameStrata("FULLSCREEN_DIALOG")
		menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, 0)
		Box(menu)
		local width, y = 100, PAD
		for _, entry in ipairs(entries) do
			if entry.kind == "divider" then
				local line = Fill(menu, EDGE, "ARTWORK")
				line:SetPoint("TOPLEFT", menu, "TOPLEFT", PAD, -y - 4)
				line:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -PAD, -y - 4)
				line:SetHeight(1)
				y = y + 9
			else
				local x = PAD
				if entry.kind == "radio" then
					local on = entry.isSelected and entry.isSelected(entry.data)
					local mark = Fill(menu, on and { 1, 0.82, 0, 1 } or EDGE, "ARTWORK")
					mark:SetSize(8, 8)
					mark:SetPoint("TOPLEFT", menu, "TOPLEFT", x, -y - 5)
					x = x + MARK
				end
				local fs = String(menu, LINE_SIZE, entry.kind == "title" and GOLD or { 1, 1, 1 })
				fs:SetText(entry.text)
				fs:SetPoint("LEFT", menu, "TOPLEFT", x, -y - ROW / 2)
				width = math.max(width, x + fs:GetStringWidth() + PAD)
				y = y + ROW
			end
		end
		menu:SetSize(width, y + PAD)
		world.menu = menu
		return menu
	end

	world.env.MenuUtil = { CreateContextMenu = Open }
end

-- The client's bank spot, shown while state.bankOpen: the field is watched, so
-- setting it is all a scene does.
local function Bank(world)
	local api, state = world.frames, world.state
	local bank = api.CreateFrame("Frame", "BankFrame", api.UIParent)
	bank:SetSize(386, 420)
	bank:SetPoint("TOPLEFT", api.UIParent, "TOPLEFT", 16, -104)
	Box(bank)
	local open = state.bankOpen and true or false
	bank:SetShown(open)
	state.bankOpen = nil
	setmetatable(state, {
		__index = function(_, key)
			if key == "bankOpen" then
				return open
			end
		end,
		__newindex = function(t, key, value)
			if key == "bankOpen" then
				open = value and true or false
				bank:SetShown(open)
			else
				rawset(t, key, value)
			end
		end,
	})
end

local function Chat(world)
	local api, env = world.frames, world.env
	world.prints = {}
	local chat = api.CreateFrame("Frame", nil, api.UIParent)
	chat:SetSize(CHAT_WIDTH, CHAT_LINES * CHAT_SIZE * Text.LINE)
	chat:SetPoint("BOTTOMLEFT", api.UIParent, "BOTTOMLEFT", 32, 120)
	-- Top to bottom: the newest line is the last, and sits on the frame's bottom.
	local lines = {}
	for i = 1, CHAT_LINES do
		lines[i] = String(chat, CHAT_SIZE, { 1, 1, 1 })
		lines[i]:SetWidth(CHAT_WIDTH)
		lines[i]:Hide()
	end
	lines[CHAT_LINES]:SetPoint("BOTTOMLEFT", chat, "BOTTOMLEFT", 0, 0)
	for i = CHAT_LINES - 1, 1, -1 do
		lines[i]:SetPoint("BOTTOMLEFT", lines[i + 1], "TOPLEFT", 0, 0)
	end
	world.chat = chat

	local cleared = 0 -- how many of world.prints the frame no longer shows

	function world.ClearChat()
		cleared = #world.prints
		for i = 1, CHAT_LINES do
			lines[i]:Hide()
		end
	end

	function env.print(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[i] = tostring((select(i, ...)))
		end
		world.prints[#world.prints + 1] = table.concat(parts, " ")
		for i = 1, CHAT_LINES do
			local at = #world.prints - CHAT_LINES + i
			local text = at > cleared and world.prints[at] or nil
			lines[i]:SetText(text)
			lines[i]:SetShown(text ~= nil)
		end
	end

	-- The chat box the player would send from; kept, not drawn.
	function env.ChatFrame_OpenChat(text)
		world.chatInput = text
	end
end

function Tooltip.Install(world)
	GameTooltip(world)
	Menu(world)
	Bank(world)
	Chat(world)
end

return Tooltip
