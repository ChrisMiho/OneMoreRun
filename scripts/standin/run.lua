-- The stand-in game's scene runner. A scene (scripts/standin/scenes/<name>.lua)
-- returns { name, now = epoch or nil, theme = a src/Theme.lua key or nil (Horde),
-- setup = function(world) return shot end }:
-- setup stages the loaded addon in a world of its own and says what to photograph
-- (shot: see draw.lua's Draw.Page).
--
-- From the repo root: lua scripts/standin/run.lua <outdir> [scene ...], no names
-- for all. Writes <outdir>/<scene>.html and <outdir>/sizes.txt (a line a scene
-- rendered: name width height, in CSS px). Exits 1 if any scene failed.
--
-- Loaded with dofile it runs nothing and returns Scenes: List(), Build(scene) ->
-- world, shot (raises what went wrong; scene is a name or a scene table),
-- Render(scene, outdir, root) -> width, height (writes the page; a scene that
-- fails leaves none), Rect(crop) -> left, bottom, width, height.

local World = dofile("scripts/standin/world.lua")
local Draw = dofile("scripts/standin/draw.lua")

local DIR = "scripts/standin/scenes/"

local Scenes = {}

-- The scene list's order (docs/marketing/README.md).
local ORDER = {
	"glance", "glance-alliance", "glance-neutral", "bar-source", "bar-rarity", "bar-type", "bar-sells", "bar-big",
	"overview", "loot", "runs", "records", "career", "lead-ring", "lead-reset", "hourly",
	"idle", "picker", "ribbon", "kit", "junk", "flash",
}

function Scenes.List()
	local names = {}
	for i, name in ipairs(ORDER) do
		names[i] = name
	end
	return names
end

function Scenes.Rect(crop)
	if crop.Rect then
		return crop:Rect()
	end
	return crop[1], crop[2], crop[3], crop[4]
end

-- "Mob #<id>" is the addon's name for trash it has no name for (any dungeon but
-- Maraudon): never in a picture.
local function Unnamed(world, shot)
	local left, bottom, width, height = Scenes.Rect(shot.crop)
	return world:Find(function(obj)
		if obj._kind ~= "FontString" or not World.Plain(obj._text):find("Mob #") then
			return false
		end
		local l, b, w, h = obj:Rect()
		return l ~= nil and l < left + width and l + w > left and b < bottom + height and b + h > bottom
	end)
end

function Scenes.Build(scene)
	if type(scene) == "string" then
		scene = dofile(DIR .. scene .. ".lua")
	end
	local world = World.New({ now = scene.now or World.NOW, theme = scene.theme })
	world:Load()
	local shot = scene.setup(world)
	local errors = world:Errors()
	if #errors > 0 then
		error(table.concat(errors, "\n"), 0)
	end
	if Unnamed(world, shot) then
		error("the crop shows \"Mob #\": keep the scene on Maraudon", 0)
	end
	return world, shot
end

local function Write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

function Scenes.Render(scene, outdir, root)
	local name = type(scene) == "string" and scene or scene.name
	local path = outdir .. "/" .. name .. ".html"
	os.remove(path) -- a page from an earlier build must not pass for this one
	local world, shot = Scenes.Build(scene)
	shot.root = root
	local html, width, height = Draw.Page(world, shot)
	-- Drawing can find a gap too (a mask file not built): no page then.
	local errors = world:Errors()
	if #errors > 0 then
		error(table.concat(errors, "\n"), 0)
	end
	Write(path, html)
	return width, height
end

----------------------------------------------------------------------
-- The command line
----------------------------------------------------------------------

local WINDOWS = package.config:sub(1, 1) == "\\"

-- The repo root (where this runs) as a URL, so a page finds the art and font from
-- whatever folder it is written to.
local function Root()
	local pipe = assert(io.popen(WINDOWS and "cd" or "pwd"))
	local dir = pipe:read("*l"):gsub("\\", "/")
	pipe:close()
	return (WINDOWS and "file:///" or "file://") .. dir .. "/"
end

local function MakeDir(path)
	if WINDOWS then
		os.execute("if not exist \"" .. path:gsub("/", "\\") .. "\" mkdir \"" .. path:gsub("/", "\\") .. "\"")
	else
		os.execute("mkdir -p \"" .. path .. "\"")
	end
end

local function Main(args)
	local outdir = args[1]
	if not outdir then
		io.stderr:write("usage: lua scripts/standin/run.lua <outdir> [scene ...]\n")
		os.exit(2)
	end
	local names = {}
	for i = 2, #args do
		names[#names + 1] = args[i]
	end
	if #names == 0 then
		names = Scenes.List()
	end
	MakeDir(outdir)
	local root, sizes, failed = Root(), {}, false
	for _, name in ipairs(names) do
		local ok, width, height = pcall(Scenes.Render, name, outdir, root)
		if ok then
			sizes[#sizes + 1] = name .. " " .. width .. " " .. height .. "\n"
		else
			failed = true
			io.stderr:write("scene " .. name .. " failed: " .. tostring(width) .. "\n")
		end
	end
	Write(outdir .. "/sizes.txt", table.concat(sizes))
	os.exit(failed and 1 or 0)
end

-- Run as a script, not loaded by a test or another module.
if arg and arg[0] and arg[0]:gsub("\\", "/"):find("standin/run%.lua$") then
	Main(arg)
end

return Scenes
