-- What the panel scenes share: the panel mid-run as the demo leaves it (run 3 of
-- the evening, after Rotgrip), with Settings > Loot's trash can on so every header
-- icon shows, the graph strip unfolded and the loot bar on "by source" (both the
-- addon's defaults). Not a scene itself.

local SETTLE = 6 -- seconds: counts, chips, fades and the chart's draw-in are done
local WIDE = 380 -- the bar scenes' panel width

local Panel = {}

function Panel.Stage(world)
	world.ns.UI.SetTrash(true) -- what the settings switch calls
	world:Advance(SETTLE)
	world:ClearChat()
	return world.env.StackinHUD
end

-- The loot bar: the panel's one button as low as a bar.
local function Bar(world)
	return world:Find(function(obj)
		return obj._kind == "Button" and obj:GetHeight() == 7
	end, world.env.StackinHUD)
end

-- The rect round the bar and its legend: the dots and names shown under it.
local function Crop(bar)
	local left, bottom, width, height = bar:Rect()
	local right, top, under = left + width, bottom + height, bottom
	for _, region in ipairs(bar:GetParent()._regions) do
		local l, b, w, h = region:Rect()
		if region:IsVisible() and l and b + h <= under then
			left, right = math.min(left, l), math.max(right, l + w)
			bottom = math.min(bottom, b)
		end
	end
	return { left, bottom, right - left, top - bottom }
end

-- The panel dragged wider by its corner grip (the panel's one 12 px button), so
-- every segment of every flavor gets its name in the legend: at the designed width
-- "by type" and the big hitters leave the last ones out.
local function Widen(world, width)
	local hud = world.env.StackinHUD
	local grip = world:Find(function(obj)
		return obj._kind == "Button" and obj:GetWidth() == 12 and obj:GetHeight() == 12
	end, hud)
	world:Drag(grip, (width - hud:GetWidth()) * hud:GetEffectiveScale())
end

-- A bar scene: the bar clicked until it shows `flavor` (src/Flavor.lua's key),
-- then its shine left to pass.
function Panel.BarScene(name, flavor)
	return {
		name = name,
		setup = function(world)
			Panel.Stage(world)
			Widen(world, WIDE)
			local bar = Bar(world)
			local Flavor = world.ns.Flavor
			local function Shown()
				return Flavor.Valid(world.ns.db.hud.flavor)
			end
			for _ = 1, #Flavor.ORDER do
				if Shown() == flavor then
					break
				end
				world:Click(bar)
			end
			if Shown() ~= flavor then
				error("clicking the bar never showed the flavor " .. flavor, 0)
			end
			world:Advance(SETTLE)
			world:ClearChat()
			return { crop = Crop(bar), pad = 4 }
		end,
	}
end

return Panel
