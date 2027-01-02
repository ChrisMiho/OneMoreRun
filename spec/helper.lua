local ADDON_NAME = "Stackin"

-- Runs an addon file the way the game does: with the addon name and the shared
-- namespace table as its two arguments.
function _G.LoadAddonFile(path, ns)
	ns = ns or {}
	local chunk, err = loadfile(path)
	if not chunk then
		error(err, 2)
	end
	chunk(ADDON_NAME, ns)
	return ns
end

-- The files with no game calls at load time, in .toc order.
function _G.LoadModel()
	local ns = {}
	LoadAddonFile("src/Util.lua", ns)
	LoadAddonFile("src/Data.lua", ns)
	LoadAddonFile("src/Run.lua", ns)
	LoadAddonFile("src/Farm.lua", ns)
	LoadAddonFile("src/Stats.lua", ns)
	LoadAddonFile("src/Flavor.lua", ns)
	LoadAddonFile("src/Career.lua", ns)
	LoadAddonFile("src/Lockout.lua", ns)
	LoadAddonFile("src/Graph.lua", ns)
	LoadAddonFile("src/Landing.lua", ns)
	LoadAddonFile("src/Lead.lua", ns)
	LoadAddonFile("src/Theme.lua", ns)
	LoadAddonFile("src/View.lua", ns)
	LoadAddonFile("src/Farmkit.lua", ns)
	LoadAddonFile("src/Card.lua", ns)
	LoadAddonFile("src/Ribbon.lua", ns)
	return ns
end
