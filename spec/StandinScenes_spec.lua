-- The stand-in scenes (scripts/standin/scenes/): each builds its own world, stages
-- the addon and returns the shot the drawer renders.
local Scenes = dofile("scripts/standin/run.lua")
local Draw = dofile("scripts/standin/draw.lua")

local function Render(name)
	local world, shot = Scenes.Build(name)
	local left, bottom, width, height = Scenes.Rect(shot.crop)
	assert.is_not_nil(left)
	assert.is_not_nil(bottom)
	assert.is_true(width > 50, "crop width: " .. width)
	assert.is_true(height > 50, "crop height: " .. height)
	local html = Draw.Page(world, shot)
	assert.is_true(#html > 0)
	return world, shot, html
end

-- Text on screen, in the crop or not.
local function Shows(world, pattern)
	return world:FindText(pattern) ~= nil
end

describe("stand-in scenes", function()
	it("lists the scenes in the shot list's order", function()
		assert.are.same({ "overview", "loot", "runs", "records", "career", "idle" }, Scenes.List())
	end)

	it("overview", function()
		local world = Render("overview")
		assert.is_true(Shows(world, "GOLD PER HOUR"))
		assert.are.equal("overview", world.ns.db.hud.tab)
	end)

	it("loot", function()
		local world = Render("loot")
		assert.are.equal("loot", world.ns.db.hud.tab)
		assert.is_true(Shows(world, "^%["))
	end)

	it("runs", function()
		local world = Render("runs")
		assert.are.equal("runs", world.ns.db.hud.tab)
		assert.is_true(Shows(world, "Rotgrip"))
	end)

	it("records", function()
		local world = Render("records")
		assert.is_true(Shows(world, "Maraudon"))
		assert.is_true(Shows(world, "^9:11$"), "the fastest clear shows its time")
	end)

	it("career", function()
		local world = Render("career")
		assert.are.equal("career", world.ns.db.hud.tab)
		assert.is_true(Shows(world, "Princess Theradras"), "the Kills list")
	end)

	it("idle", function()
		local world = Render("idle")
		assert.is_nil(world.ns.db.session)
		assert.is_true(Shows(world, "FARM LOG"))
		assert.is_true(world.env.GameTooltip:IsVisible())
		assert.is_true(Shows(world, "Farming gold by character"))
	end)

	it("renders the same page twice", function()
		local _, _, first = Render("overview")
		local _, _, second = Render("overview")
		assert.are.equal(first, second)
	end)

	it("clears the chat for the shot", function()
		local world = Render("idle")
		for _, line in ipairs(world.chat._regions) do
			assert.is_false(line:IsShown())
		end
	end)

	it("fails a scene whose addon code errs inside ns.Protect", function()
		local broken = { name = "broken", setup = function(world)
			world.ns.Protect(function()
				error("boom")
			end)
			return { crop = world.env.StackinHUD }
		end }
		assert.has_error(function()
			Scenes.Build(broken)
		end)
		local ok, err = pcall(Scenes.Build, broken)
		assert.is_false(ok)
		assert.is_truthy(err:find("boom"), err)
	end)

	it("fails a scene that shows an unnamed mob in its crop", function()
		local function Scene(x)
			return { name = "unnamed", setup = function(world)
				local frame = world.env.CreateFrame("Frame", nil, world.env.UIParent)
				frame:SetSize(100, 100)
				frame:SetPoint("BOTTOMLEFT", world.env.UIParent, "BOTTOMLEFT", x, 0)
				local text = frame:CreateFontString()
				text:SetPoint("CENTER")
				text:SetText("Mob #12207")
				return { crop = { 0, 0, 200, 200 } }
			end }
		end
		local ok, err = pcall(Scenes.Build, Scene(0))
		assert.is_false(ok)
		assert.is_truthy(err:find("Mob #"), err)
		-- Outside the crop it is nobody's business.
		assert.has_no.errors(function()
			Scenes.Build(Scene(600))
		end)
	end)

	it("leaves no page behind when a scene fails", function()
		local path = "failing-scene-test.html"
		local file = assert(io.open(path, "wb"))
		file:write("stale")
		file:close()
		local ok = pcall(Scenes.Render, { name = "failing-scene-test", setup = function()
			error("no")
		end }, ".", "")
		local left = io.open(path, "rb")
		if left then
			left:close()
			os.remove(path)
		end
		assert.is_false(ok)
		assert.is_nil(left)
	end)

	it("counts this week apart from today on the idle panel", function()
		local world = Render("idle")
		local idle = world.ns.View.Idle(world.ns.db, world.ns.Now())
		assert.is_true(idle.weekValue > idle.todayValue)
		assert.is_true(idle.allValue > idle.weekValue)
	end)

	it("has cash in hand to show on the Loot tab", function()
		local world = Render("loot")
		local ns = world.ns
		local s = ns.Stats.Compute(ns.db, ns.Now(), ns.db.session.id)
		assert.is_true(s.vendored > 0, "sold")
		assert.is_true(s.repairs > 0, "repairs")
		assert.is_true(s.spent > s.repairs, "purchases")
		assert.is_true(s.destroyed > 0, "junk destroyed")
	end)

	it("lights what is hovered", function()
		local world = Scenes.Build("overview")
		local window = world.env.StackinWindow
		world:Hover(window)
		assert.is_true(window:IsMouseOver())
		world:Leave(window)
		assert.is_false(window:IsMouseOver())
	end)
end)
