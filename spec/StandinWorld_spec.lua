-- The stand-in world: the real addon loaded from Stackin.toc into the fake client,
-- with the demo save (scripts/standin/world.lua, demo.lua, missing.lua).
local World = dofile("scripts/standin/world.lua")

local NOW = World.NOW -- Wednesday Dec 30 2026 21:30 UTC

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

	it("makes about what the real farm makes a Maraudon clear", function()
		local world = Loaded()
		local ns = world.ns
		local gold, clears = 0, 0
		for _, run in ipairs(ns.db.runs) do
			if run.dungeon == "maraudon" and run.clearAt then
				gold, clears = gold + ns.Run.Gold(run), clears + 1
			end
		end
		local each = gold / clears / 10000
		assert.is_true(clears >= 40 and clears <= 50, "clears: " .. clears)
		assert.is_true(each >= 9 and each <= 12, "vendor gold a clear: " .. each)
		local s = ns.Stats.Compute(ns.db, NOW)
		assert.is_true(s.bestClear >= 540 and s.bestClear <= 560, "best clear: " .. s.bestClear)
	end)

	it("counts tonight in today and this week", function()
		local world = Loaded()
		local idle = world.ns.View.Idle(world.ns.db, NOW)
		assert.is_true(idle.todayValue > 0, "today")
		assert.is_true(idle.weekValue >= idle.todayValue, "week")
		assert.is_true(idle.weekValue < idle.allValue, "the week leaves out the earlier weeks")
	end)

	it("names the trash of every dungeon", function()
		local world = Loaded()
		local ns = world.ns
		for _, run in ipairs(ns.db.runs) do
			for npc in pairs(run.trash) do
				assert.is_not_nil(ns.db.npcNames[npc] or ns.Data.mobs[npc], "no name for " .. npc)
			end
		end
	end)

	it("applies the theme picked", function()
		local world = World.New({ now = NOW, theme = "alliance" })
		world:Load()
		assert.are.equal("alliance", world.ns.db.hud.theme)
		assert.are.equal("alliance", world.ns.Theme.Key(world.ns.db, "Horde"))
		NoErrors(world)
	end)

	it("catches what a script or a timer throws", function()
		local world = Loaded()
		local frame = world.env.CreateFrame("Frame", nil, world.env.UIParent)
		frame:SetScript("OnUpdate", function()
			error("script boom")
		end)
		world:Advance(0.1)
		assert.is_truthy(table.concat(world:Errors(), "\n"):find("script boom"))
		frame:SetScript("OnUpdate", nil)
		world.errors = {}
		world.env.C_Timer.After(0.5, function()
			error("timer boom")
		end)
		world:Advance(1)
		assert.is_truthy(table.concat(world:Errors(), "\n"):find("timer boom"))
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

	it("starts a farm with one click of the flag, and ends it with two", function()
		local world = Loaded()
		local ns = world.ns
		local flag = dofile("scripts/standin/scenes/panel.lua").Flag(world)
		world.state.instance, world.state.zone = nil, "Un'Goro Crater"
		world:Fire("PLAYER_ENTERING_WORLD", false, false)
		world:Advance(5)
		world:Click(flag)
		assert.is_false(ns.Farm.On(ns.db)) -- a session is running: the click only arms the end
		world:Click(flag)
		world:Advance(1)
		assert.is_true(flag:IsVisible())
		world:Hover(flag)
		assert.is_not_nil(world:FindText("^Start open world farming$", world.env.GameTooltip))
		world:Click(flag)
		assert.is_true(ns.Farm.On(ns.db))
		assert.is_not_nil(world:FindText("^End session$", world.env.GameTooltip))
		world:Advance(1)
		assert.is_not_nil(world:FindText("^UN'GORO CRATER$"))
		assert.is_not_nil(world:FindText("^0:0%d$", world.env.StackinHUD)) -- since the start
		ns.Farm.Do(ns.db, ns.Now(), ns.Run.Loot, {
			id = 8846, name = "Gromsblood", quality = 1, count = 2, value = 250, source = "herb", kind = "herb",
		})
		ns.UI.Refresh()
		world:Advance(1)
		assert.is_not_nil(world:FindText("^UN'GORO CRATER$"))
		assert.is_not_nil(world:FindText("^Zone$", world.env.StackinHUD))
		-- Every tab draws with it, and Career's chip opens the Open World page.
		world:Slash("full")
		local window = world.env.StackinWindow
		for _, tab in ipairs({ "overview", "loot", "runs", "records", "career" }) do
			ns.Window.Select(tab)
			world:Advance(1)
		end
		world:Click(world:FindText("^Open World$", window):GetParent())
		assert.is_not_nil(world:FindText("^Gromsblood x2$", window))
		world:Click(world:FindText("^Un'Goro Crater", window):GetParent())
		assert.is_not_nil(world:FindText("Coinsworth %(now%)$", window))
		world:Click(flag)
		assert.is_true(ns.Farm.On(ns.db))
		world:Click(flag)
		assert.is_false(ns.Farm.On(ns.db))
		NoErrors(world)
	end)

	it("clicks the loot bar through every view, in a dungeon run and in a zone", function()
		local world = Loaded()
		local ns, hud = world.ns, world.env.StackinHUD
		local bar = world:Find(function(obj)
			return obj._kind == "Button" and obj:GetHeight() == 7
		end, hud)
		-- What the bar has on show: the average's line, and every fill (cells or segments).
		local function Drawn()
			local mark, fills = false, {}
			for _, region in ipairs(bar._regions) do
				if region:IsVisible() and region._layer == "OVERLAY" and region:GetWidth() == 2 then
					mark = true
				elseif region:IsVisible() and region._layer == "ARTWORK" then
					fills[#fills + 1] = region
				end
			end
			return mark, fills
		end
		local cells = {} -- the fills seen on the heat view
		local function Round(place)
			ns.db.hud.flavor = nil
			ns.UI.Refresh()
			world:Advance(1)
			world:Hover(bar)
			for _ = 1, #ns.Flavor.ORDER do
				world:Click(bar)
				world:Advance(1)
				local flavor = ns.db.hud.flavor
				local heat = flavor == "heat"
				-- The scale and the average show on the heat view and go with it.
				assert.are.equal(heat, world:FindText("^1s$", hud) ~= nil, flavor)
				assert.are.equal(heat, world:FindText("^avg %d", hud) ~= nil, flavor)
				assert.are.equal(heat, world:FindText("^10g or more each$", world.env.GameTooltip) ~= nil, flavor)
				-- Its line and cells too, and no segment is left showing under them.
				local mark, fills = Drawn()
				assert.are.equal(heat, mark, flavor)
				assert.is_true(#fills > 0, flavor)
				if heat then
					local heated = 0
					for _, share in ipairs(ns.Flavor.Heat(ns.Farm.Focus(ns.db, ns.Tracker.Outdoors())).cells) do
						heated = heated + (share > 0 and 1 or 0)
					end
					assert.are.equal(heated, #fills)
				end
				for _, fill in ipairs(fills) do
					if heat then
						cells[fill] = true
					end
					assert.are.equal(heat, cells[fill] == true, flavor)
				end
				-- The places are in the legend and the tooltip, by place only.
				local zones = flavor == "zones"
				assert.are.equal(zones, world:FindText("^" .. place, world.env.GameTooltip) ~= nil, flavor)
				assert.are.equal(zones, world:FindText("^" .. place, hud) ~= nil, flavor)
			end
			assert.are.equal("source", ns.db.hud.flavor)
		end
		Round("Maraudon")
		world.state.instance, world.state.zone = nil, "Un'Goro Crater"
		world:Fire("PLAYER_ENTERING_WORLD", false, false)
		world:Advance(5)
		ns.Farm.Start(ns.db, ns.Now(), ns.db.open.char, "zone:1449", "Un'Goro Crater")
		ns.Farm.Do(ns.db, ns.Now(), ns.Run.Loot, {
			id = 8846, name = "Gromsblood", quality = 1, count = 2, value = 250, source = "herb", kind = "herb",
		})
		Round("Un'Goro")
		assert.is_not_nil(world:FindText("^Zone$", hud))
		-- A run with no items: the scale alone.
		ns.db.farm.run.loot = {}
		ns.db.hud.flavor = "heat"
		ns.UI.Refresh()
		world:Advance(1)
		assert.is_not_nil(world:FindText("^10g$", hud))
		assert.is_nil(world:FindText("^avg", hud))
		local mark, fills = Drawn()
		assert.is_false(mark)
		assert.are.equal(0, #fills)
		NoErrors(world)
	end)

	it("reports a global the stand-in lacks", function()
		local world = Loaded()
		local _ = world.env.NoSuchGlobalAnywhere
		assert.is_truthy(table.concat(world:Errors(), "\n"):find("NoSuchGlobalAnywhere"))
	end)
end)
