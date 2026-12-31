-- The stand-in scenes (scripts/standin/scenes/): each builds its own world, stages
-- the addon and returns the shot the drawer renders.
local Scenes = dofile("scripts/standin/run.lua")
local Draw = dofile("scripts/standin/draw.lua")
local World = dofile("scripts/standin/world.lua")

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

-- Whether obj lies wholly in the crop rect (with a hair of rounding).
local function Inside(obj, crop)
	local left, bottom, width, height = Scenes.Rect(crop)
	local l, b, w, h = obj:Rect()
	return l ~= nil and l >= left - 0.01 and b >= bottom - 0.01
		and l + w <= left + width + 0.01 and b + h <= bottom + height + 0.01
end

-- The alpha of a frame's background fill: its first BACKGROUND colour texture.
local function FillAlpha(frame)
	for _, region in ipairs(frame._regions) do
		if region._color and region._layer == "BACKGROUND" then
			return region._color[4]
		end
	end
end

describe("stand-in scenes", function()
	it("lists the scenes in the shot list's order", function()
		assert.are.same({
			"glance", "glance-alliance", "glance-neutral", "bar-source", "bar-rarity", "bar-type", "bar-sells", "bar-big",
			"overview", "loot", "runs", "records", "career", "lead-ring", "lead-reset", "hourly",
			"idle", "picker", "ribbon", "kit", "junk", "flash",
		}, Scenes.List())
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
		local world, shot = Render("runs")
		assert.are.equal("runs", world.ns.db.hud.tab)
		assert.is_true(Shows(world, "Rotgrip"))
		-- Trimmed under the last run: shorter than the window.
		local _, _, _, height = Scenes.Rect(shot.crop)
		assert.is_true(height < world.env.StackinWindow:GetHeight(), "trimmed: " .. height)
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

	it("glance in the other themes", function()
		assert.are.equal("alliance", Render("glance-alliance").ns.db.hud.theme)
		assert.are.equal("neutral", Render("glance-neutral").ns.db.hud.theme)
		assert.are.equal("horde", Render("glance").ns.db.hud.theme)
	end)

	it("glance", function()
		local world = Render("glance")
		assert.is_true(world.ns.db.hud.trash)
		assert.are.equal("source", world.ns.Flavor.Valid(world.ns.db.hud.flavor))
		assert.is_true(world.ns.db.hud.graph, "the graph strip is unfolded")
		assert.is_true(world.env.StackinHUD:GetHeight() > 150, "with the strip in the panel")
		local ns = world.ns
		local delta = ns.View.Panel(ns.db, ns.Now(), "Coinsworth").delta
		assert.is_true(delta.up, "tonight beats all time")
		local pct = tonumber(delta.pct:match("%d+"))
		assert.is_true(pct >= 5 and pct <= 15, "by a believable margin: " .. delta.pct)
	end)

	-- The panel's gold an hour: the money beside its "/ hr".
	local function PanelRate(world)
		local per = world:FindText("^/ hr$", world.env.StackinHUD)
		local rate = world:Find(function(obj)
			return obj._kind == "FontString" and World.Plain(obj._text):find("^%d+g %d+s$") ~= nil
		end, per:GetParent())
		return World.Plain(rate._text)
	end

	it("shows one gold an hour on the panel and in the window", function()
		local glance = Render("glance")
		local overview = Render("overview")
		local shown = World.Plain(overview:FindText("^%d+g %d+s / hr$", overview.env.StackinWindow)._text)
		assert.are.equal(shown:match("^(.-) / hr$"), PanelRate(glance))
		-- The junk tile shows the whole panel at the same moment.
		assert.are.equal(PanelRate(glance), PanelRate(Render("junk")))
	end)

	for _, flavor in ipairs({ "source", "rarity", "type", "sells", "hitters" }) do
		local name = "bar-" .. (flavor == "hitters" and "big" or flavor)
		it(name, function()
			local world, shot = Scenes.Build(name)
			assert.is_true(#Draw.Page(world, shot) > 0)
			assert.are.equal(flavor, world.ns.Flavor.Valid(world.ns.db.hud.flavor))
			local _, _, width, height = Scenes.Rect(shot.crop)
			local bar = world.ns.Flavor.Bar(world.ns.db.open, flavor)
			for _, seg in ipairs(bar) do
				-- Every segment is named (a long item name is cut short).
				-- The panel shortens some of the names.
				local label = flavor == "source" and ({ herb = "Herbs", coin = "Coin" })[seg.key] or seg.label
				if flavor == "sells" and seg.key == "ah" then
					label = "Auction"
				elseif seg.key == "rest" then
					label = "The rest"
				end
				local pattern = "^" .. label:sub(1, 8):gsub("%p", "%%%0")
				assert.is_not_nil(world:Find(function(obj)
					return obj._kind == "FontString" and World.Plain(obj._text):find(pattern) ~= nil
						and Inside(obj, shot.crop)
				end), "legend in the crop: " .. label)
			end
			-- The bar and one line of legend: wide and low.
			assert.is_true(width >= 250, "crop width: " .. width)
			assert.is_true(height > 7 and height < 40, "crop height: " .. height)
		end)
	end

	-- The lead countdown ring: the button that holds the crown.
	local function Ring(world)
		local crown = world:Find(function(obj)
			return obj._kind == "Texture" and tostring(obj._texture):find("media\\crown$") ~= nil
		end)
		return crown and crown:GetParent():GetParent()
	end

	it("lead-ring", function()
		local world, shot = Render("lead-ring")
		local ring = Ring(world)
		assert.is_not_nil(ring, "the countdown shows")
		assert.is_nil(shot.backdrop, "the slide shows the ring on its own")
		assert.is_true(Inside(ring, shot.crop))
		assert.is_not_nil(world:FindText("^1:00$", ring), "a minute of the two left")
		local cd = world:Find(function(obj)
			return obj._kind == "Cooldown"
		end, ring)
		local done = (world.env.GetTime() - cd._cooldown[1]) / cd._cooldown[2]
		assert.is_true(done > 0.45 and done < 0.55, "half drained: " .. done)
		local _, _, width, height = Scenes.Rect(shot.crop)
		assert.are.equal(width, height)
	end)

	it("lead-reset", function()
		local world, shot = Render("lead-reset")
		local ring = Ring(world)
		assert.is_true(world.env.UnitIsGroupLeader("player"))
		assert.is_not_nil(world:FindText("^RESET$", ring))
		assert.is_nil(shot.backdrop, "the slide shows the ring on its own")
		assert.is_true(Inside(ring, shot.crop))
		assert.are.equal(1, ring:GetScale(), "the pop is over")
	end)

	it("hourly", function()
		local world, shot = Render("hourly")
		local tip = world.env.GameTooltip
		assert.is_true(tip:IsVisible())
		assert.is_not_nil(world:FindText("^Instances this hour: 5 of 5$", tip))
		assert.is_not_nil(world:FindText("^Full .+next run in", tip), "the amber capped line")
		-- Runs 3 and 4 played to the Princess: the header counts the fifth run.
		assert.is_not_nil(world:FindText("^RUN 5$", world.env.StackinHUD))
		local runs = world.ns.db.runs
		assert.is_not_nil(runs[#runs].clearAt, "run 4 cleared")
		assert.is_not_nil(runs[#runs - 1].clearAt, "run 3 cleared")
		assert.is_true(Inside(tip, shot.crop))
		-- The panel under the tooltip must not read through it.
		assert.are.equal(1, FillAlpha(tip))
	end)

	it("picker", function()
		local world, shot = Render("picker")
		local menu = world.menu
		assert.is_true(menu:IsShown())
		assert.is_true(Inside(menu, shot.crop))
		for _, pattern in ipairs({ ", Maraudon, ", ", Blackrock Spire, ", ", 2 dungeons, ", "^All time$" }) do
			assert.is_not_nil(world:FindText(pattern, menu), "listed: " .. pattern)
		end
		-- The header's words are whole: the crop spans the window's width.
		assert.is_true(Inside(world:FindText(" played, "), shot.crop))
		-- No line of the tab is cut through by the picture's foot (the pad shows
		-- the world too).
		local _, foot = Scenes.Rect(shot.crop)
		foot = foot - shot.pad
		assert.is_nil(world:Find(function(obj)
			if obj._kind ~= "FontString" or (obj._text or "") == "" then
				return false
			end
			local _, b, _, h = obj:Rect()
			return b ~= nil and b < foot - 1e-6 and b + h > foot + 1e-6
		end, world.env.StackinWindow))
	end)

	it("kit", function()
		local world, shot = Render("kit")
		assert.is_true(world.env.BankFrame:IsShown())
		local button = world:FindText("^Refill kit$"):GetParent()
		assert.is_true(Inside(button, shot.crop))
		assert.is_true(shot.backdrop)
		local tip = world.env.GameTooltip
		assert.is_true(tip:IsVisible() and Inside(tip, shot.crop))
		assert.is_not_nil(world:FindText("^Take: Superior Healing Potion ×6, ", tip))
		assert.is_not_nil(world:FindText("^Bank: Mageweave Cloth", tip))
		-- The preview's lines are in chat too.
		local said = table.concat(world.prints, "\n")
		assert.is_truthy(said:find("Take: Superior Healing Potion", 1, true))
	end)

	it("junk", function()
		local world, shot = Render("junk")
		local tip = world.env.GameTooltip
		assert.is_true(tip:IsVisible() and Inside(tip, shot.crop))
		assert.is_not_nil(world:FindText("^5 can go, 1 kept by the limit%.$", tip))
		-- The demo noted the greys looted inside: the kept one among them.
		assert.is_true(world.ns.db.junk[13821], "Bulky Maul noted by the demo's loot")
		assert.is_true(Inside(world.env.StackinHUD, shot.crop))
	end)

	it("flash", function()
		local world, shot = Render("flash")
		assert.is_true(shot.backdrop)
		assert.is_true(world.env.StackinHUD:IsVisible())
		-- The screen's top-right corner, shaped like slide 10's tile, round the
		-- panel and the ring.
		local left, bottom, width, height = Scenes.Rect(shot.crop)
		assert.are.equal(1366, left + width)
		assert.are.equal(768, bottom + height)
		assert.is_true(math.abs(width / height - 540 / 260) < 0.01, "tile-shaped: " .. width .. "x" .. height)
		assert.is_true(Inside(world.env.StackinHUD, shot.crop))
		assert.is_true(Inside(Ring(world), shot.crop))
		local glow = world:Find(function(obj)
			return obj._kind == "Frame" and obj:GetFrameStrata() == "FULLSCREEN_DIALOG"
		end)
		assert.is_not_nil(glow, "the edge glow shows")
		assert.is_true(glow:GetAlpha() > 0.5, "at its peak: " .. glow:GetAlpha())
		assert.is_not_nil(world:FindText("^RESET$", Ring(world)))
	end)

	it("ribbon", function()
		local world = Render("ribbon")
		assert.is_true(world.ns.db.session.kicked)
		local text = world:FindText("^SESSION %d+ .+ MARAUDON$")
		assert.is_not_nil(text, "the kickoff ribbon")
		-- Fully open, not mid-animation: opaque up the chain and at its full height.
		local band = text:GetParent()
		assert.are.equal(30, band:GetHeight())
		local obj = band
		while obj do
			local anim = obj._anim or {}
			assert.are.equal(1, anim.alpha or obj._alpha or 1)
			assert.are.equal(1, anim.scaleY or 1)
			obj = obj._parent
		end
		-- The rate line it covers must not read through the band.
		assert.are.equal(1, FillAlpha(band))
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

	it("fails a scene whose page needs a mask file not built", function()
		local path = "missing-mask-test.html"
		local ok, err = pcall(Scenes.Render, { name = "missing-mask-test", setup = function(world)
			local frame = world.env.CreateFrame("Frame", nil, world.env.UIParent)
			frame:SetSize(100, 100)
			frame:SetPoint("CENTER")
			local tex = frame:CreateTexture()
			tex:SetAllPoints()
			tex:SetTexture("Interface\\AddOns\\Stackin\\media\\no-such-file")
			tex:SetVertexColor(1, 0, 0)
			return { crop = frame }
		end }, ".", "")
		local left = io.open(path, "rb")
		if left then
			left:close()
			os.remove(path)
		end
		assert.is_false(ok)
		assert.is_truthy(err:find("file:build/standin/media/no-such-file.png", 1, true), err)
		assert.is_nil(left)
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
