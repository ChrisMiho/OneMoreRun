-- The stand-in game put together: the fake client (frames, runtime, api), the real
-- addon loaded into it from Stackin.toc exactly as the game loads it, and the demo
-- save (demo.lua). Scenes start here; nothing in src/ knows it is not in the game.
--
-- world = World.New({ now = epoch, theme = "horde" }), then world:Load():
--   world.env      the addon's globals;  world.ns  the addon's namespace
--   world.state    what the "game" holds (api.lua's header); fill it field by
--                  field, never replace it (the bank watcher keeps the table)
--   world.prints   every chat line;  world.chat  the chat frame
--   world.missing  globals and "Kind:Method"s asked for that the stand-in lacks
--   world.errors   what threw: a file that failed to load, or a script, timer or
--                  handler the client would have shown a Lua error for
-- Methods: Load, Fire(event, ...), Advance(seconds, step), Slash(msg),
-- Find(pred, root), FindText(pattern), Click(obj, button), Drag(obj, dx, dy),
-- Hover(obj), Leave(obj),
-- ClearChat() (tooltip.lua), Errors(). Every method that runs addon code catches what it throws into
-- world.errors, so one broken handler shows in Errors() instead of ending a scene.
-- opts.theme is the theme the player picked in settings (db.hud.theme), "auto"
-- for none (follow the faction).

local Frames = dofile("scripts/standin/frames.lua")
local Runtime = dofile("scripts/standin/runtime.lua")
local Api = dofile("scripts/standin/api.lua")
local Text = dofile("scripts/standin/text.lua")
local Demo = dofile("scripts/standin/demo.lua")
local ALLOWED = dofile("scripts/standin/missing.lua")

local World = {}
World.__index = World

World.ADDON = "Stackin"
World.TOC = "Stackin.toc"
World.NOW = 1798666200 -- Wednesday Dec 30 2026 21:30 UTC: the demo's evening

-- The text the client would draw, with its escape codes taken out.
function World.Plain(s)
	local parts = {}
	for _, run in ipairs(Text.Parse(tostring(s or ""))) do
		parts[#parts + 1] = run.text
	end
	return table.concat(parts)
end

function World.New(opts)
	opts = opts or {}
	local world = setmetatable({ env = {}, state = {}, ns = {}, opts = opts, errors = {} }, World)
	Frames.New(world)
	Runtime.New(world)
	Api.Install(world)
	world.rt:SetTime(opts.now or World.NOW)
	return world
end

-- Runs fn, keeping what it throws as the client's Lua error would show it.
function World:Guard(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		self.errors[#self.errors + 1] = "Lua error: " .. tostring(err)
	end
	return ok
end

-- The files Stackin.toc lists, in order, as paths from the repo root.
local function TocFiles()
	local files = {}
	for line in io.lines(World.TOC) do
		line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
		if line ~= "" and not line:find("^#") then
			files[#files + 1] = (line:gsub("\\", "/"))
		end
	end
	return files
end

-- Loads the addon and logs in: the game's order of events, with the demo save
-- written between ADDON_LOADED (which installs the saved table) and the login.
function World:Load()
	local env = self.env
	env.StackinDB = nil -- a first login: LoadSaved makes the table
	for _, path in ipairs(TocFiles()) do
		local chunk, err = loadfile(path)
		if chunk then
			setfenv(chunk, env)
			self:Guard(chunk, World.ADDON, self.ns)
		else
			self.errors[#self.errors + 1] = "Lua error: " .. tostring(err)
		end
	end
	self:Fire("ADDON_LOADED", World.ADDON)
	self:Guard(Demo.Fill, self)
	local theme = self.opts.theme or "horde"
	if self.ns.db and self.ns.db.hud then
		self.ns.db.hud.theme = theme ~= "auto" and theme or nil
	end
	self:Fire("PLAYER_LOGIN")
	self:Fire("PLAYER_ENTERING_WORLD", false, false)
	self:Advance(1)
	return self
end

function World:Fire(event, ...)
	return self:Guard(self.rt.Fire, self.rt, event, ...)
end

-- Advance runs every due timer and OnUpdate; one that throws stops this call
-- there, as an error popup would leave the rest of that frame undone.
function World:Advance(seconds, step)
	return self:Guard(self.rt.Advance, self.rt, seconds, step)
end

function World:Slash(msg)
	return self:Guard(function()
		self.env.SlashCmdList.STACKIN(msg or "")
	end)
end

-- Depth-first over what is shown, from root (UIParent by default): a frame, then
-- its regions, then its children. Returns the first object pred is true for.
function World:Find(pred, root)
	local function Visit(obj)
		if not obj:IsVisible() then
			return nil
		end
		if pred(obj) then
			return obj
		end
		for _, region in ipairs(obj._regions or {}) do
			if region:IsVisible() and pred(region) then
				return region
			end
		end
		for _, child in ipairs(obj._children or {}) do
			local found = Visit(child)
			if found then
				return found
			end
		end
		return nil
	end
	return Visit(root or self.env.UIParent)
end

-- The first shown font string whose text, without escape codes, matches pattern.
function World:FindText(pattern, root)
	return self:Find(function(obj)
		return obj._kind == "FontString" and obj._text ~= nil and World.Plain(obj._text):find(pattern) ~= nil
	end, root)
end

local function Run(world, obj, name, ...)
	return world:Guard(world.rt.Script, world.rt, obj, name, ...)
end

-- A click as the client delivers one: mouse down and up, then, on an enabled
-- button, PreClick, OnClick and PostClick.
function World:Click(obj, button)
	button = button or "LeftButton"
	Run(self, obj, "OnMouseDown", button)
	Run(self, obj, "OnMouseUp", button)
	if obj._kind == "Button" or obj._kind == "CheckButton" then
		if obj._enabled ~= false then
			Run(self, obj, "PreClick", button, false)
			Run(self, obj, "OnClick", button, false)
			Run(self, obj, "PostClick", button, false)
		end
	end
end

-- Press on obj, move the pointer dx, dy UIParent units, let go. For grips that
-- move on press (OnMouseDown / OnMouseUp): it runs no OnDragStart or OnDragStop.
function World:Drag(obj, dx, dy)
	self.state.cursorX, self.state.cursorY = 0, 0
	Run(self, obj, "OnMouseDown", "LeftButton")
	self.state.cursorX, self.state.cursorY = dx, dy or 0
	self:Advance(0.2)
	Run(self, obj, "OnMouseUp", "LeftButton")
end

-- The mouse over obj: its OnEnter, and its HIGHLIGHT textures draw until Leave.
function World:Hover(obj)
	obj._mouseOver = true
	Run(self, obj, "OnEnter", true)
end

function World:Leave(obj)
	obj._mouseOver = nil
	Run(self, obj, "OnLeave", true)
end

-- What went wrong: errors caught, chat lines saying "error:" (ns.Protect's), and
-- everything asked for that the stand-in lacks and missing.lua does not excuse.
function World:Errors()
	local out = {}
	for _, err in ipairs(self.errors) do
		out[#out + 1] = err
	end
	for _, line in ipairs(self.prints or {}) do
		local plain = World.Plain(line)
		if plain:find("error:") then
			out[#out + 1] = plain
		end
	end
	local names = {}
	for name in pairs(self.missing) do
		if not ALLOWED[name] then
			names[#names + 1] = "missing: " .. name
		end
	end
	table.sort(names)
	for _, name in ipairs(names) do
		out[#out + 1] = name
	end
	return out
end

return World
