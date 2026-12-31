-- The stand-in world: the real addon loaded from Stackin.toc into the fake client,
-- with the demo save (scripts/standin/world.lua, demo.lua, missing.lua).
local World = dofile("scripts/standin/world.lua")

local NOW = 1798493400 -- Dec 28 2026 21:30 UTC

local function Loaded()
	local world = World.New({ now = NOW })
	world:Load()
	return world
end

local function NoErrors(world)
	local errors = world:Errors()
	assert.are.equal(0, #errors, "errors:\n" .. table.concat(errors, "\n"))
end

describe("stand-in world", function()
	it("loads the addon with no errors", function()
		NoErrors(Loaded())
	end)

	it("shows the panel with its gold line", function()
		local world = Loaded()
		assert.is_true(world.env.StackinHUD:IsVisible())
		local gold = world:FindText("%dg")
		assert.is_not_nil(gold)
		assert.is_true(gold:IsVisible())
	end)

	it("fills a demo save with 40 to 70 runs of known dungeons", function()
		local world = Loaded()
		local db = world.ns.db
		assert.is_true(#db.runs >= 40 and #db.runs <= 70, "runs: " .. #db.runs)
		for _, run in ipairs(db.runs) do
			assert.is_not_nil(world.ns.Data.byKey[run.dungeon], tostring(run.dungeon))
		end
		assert.is_not_nil(db.open)
		assert.is_true(db.open.inside)
		assert.are.equal("maraudon", db.open.dungeon)
		assert.are.equal("Coinsworth", db.open.char)
	end)

	it("keeps the demo gold per hour believable", function()
		local world = Loaded()
		local s = world.ns.Stats.Compute(world.ns.db, NOW)
		local perHour = s.marketPerHour / 10000
		assert.is_true(perHour >= 18 and perHour <= 26, "market per hour: " .. perHour)
		assert.is_true(s.bestClear >= 540 and s.bestClear <= 560, "best clear: " .. s.bestClear)
	end)

	it("builds the same save every time", function()
		local a, b = Loaded(), Loaded()
		local sa = a.ns.Stats.Compute(a.ns.db, NOW)
		local sb = b.ns.Stats.Compute(b.ns.db, NOW)
		assert.are.equal(sa.gold, sb.gold)
		assert.are.equal(sa.market, sb.market)
		assert.are.equal(#a.ns.db.runs, #b.ns.db.runs)
	end)

	it("opens the window from the slash command", function()
		local world = Loaded()
		world:Slash("full")
		assert.is_true(world.env.StackinWindow:IsVisible())
		NoErrors(world)
	end)

	it("catches an error thrown by a handler", function()
		local world = Loaded()
		world.ns.On("STANDIN_TEST", function()
			error("boom")
		end)
		world:Fire("STANDIN_TEST")
		local errors = world:Errors()
		assert.is_true(#errors > 0)
		assert.is_truthy(table.concat(errors, "\n"):find("boom"))
	end)

	it("clicks, hovers and leaves as the client does", function()
		local world = Loaded()
		local button = world.env.CreateFrame("Button", nil, world.env.UIParent)
		local seen = {}
		for _, name in ipairs({ "OnMouseDown", "OnMouseUp", "OnClick", "OnEnter", "OnLeave" }) do
			button:SetScript(name, function(_, arg)
				seen[#seen + 1] = name .. ":" .. tostring(arg)
			end)
		end
		world:Click(button, "RightButton")
		world:Hover(button)
		world:Leave(button)
		assert.are.same({
			"OnMouseDown:RightButton", "OnMouseUp:RightButton", "OnClick:RightButton", "OnEnter:true", "OnLeave:true",
		}, seen)
		button:Disable()
		seen = {}
		world:Click(button)
		assert.are.same({ "OnMouseDown:LeftButton", "OnMouseUp:LeftButton" }, seen)
		NoErrors(world)
	end)

	it("reports a global the stand-in lacks", function()
		local world = Loaded()
		local _ = world.env.NoSuchGlobalAnywhere
		assert.is_truthy(table.concat(world:Errors(), "\n"):find("NoSuchGlobalAnywhere"))
	end)
end)
