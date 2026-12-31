-- The stand-in's game API, tooltip and menu (scripts/standin/api.lua, tooltip.lua).
local Frames = dofile("scripts/standin/frames.lua")
local Runtime = dofile("scripts/standin/runtime.lua")
local Text = dofile("scripts/standin/text.lua")
local Api = dofile("scripts/standin/api.lua")

describe("stand-in game API", function()
	local world, env

	before_each(function()
		world = { env = {}, state = {} }
		Frames.New(world)
		Runtime.New(world)
		Api.Install(world)
		env = world.env
	end)

	local function Owner(x, y)
		local f = env.CreateFrame("Frame", nil, env.UIParent)
		f:SetSize(40, 20)
		f:SetPoint("BOTTOMLEFT", env.UIParent, "BOTTOMLEFT", x or 600, y or 300)
		return f
	end

	local function Texts(frame)
		local out = {}
		for _, region in ipairs({ frame:GetRegions() }) do
			if region:GetObjectType() == "FontString" and region:IsShown() then
				out[#out + 1] = region:GetText()
			end
		end
		return out
	end

	local function Hearthstone()
		world.state.items = {
			[6948] = { name = "Hearthstone", quality = 1, price = 0, level = 1, class = 15, subclass = 0 },
		}
	end

	describe("items", function()
		it("answers GetItemInfo in the client's order, by id, link or name", function()
			Hearthstone()
			local name, link, quality = env.GetItemInfo(6948)
			assert.are.equal("Hearthstone", name)
			assert.are.equal(1, quality)
			assert.are.equal("|cffffffff|Hitem:6948::::::::|h[Hearthstone]|h|r", link)
			assert.are.equal("Hearthstone", (env.C_Item.GetItemInfo(link)))
			assert.are.equal("Hearthstone", (env.GetItemInfo("Hearthstone")))
			assert.are.equal(15, select(12, env.GetItemInfo(6948)))
			assert.is_nil(env.GetItemInfo(1))
		end)

		it("reads bags, the bank and worn items from the state", function()
			Hearthstone()
			world.state.bags = { [0] = { [2] = { id = 6948, count = 3 } } }
			assert.are.equal(16, env.C_Container.GetContainerNumSlots(0))
			assert.are.equal(0, env.C_Container.GetContainerNumSlots(1))
			local info = env.C_Container.GetContainerItemInfo(0, 2)
			assert.are.same({ 6948, 3, 1 }, { info.itemID, info.stackCount, info.quality })
			assert.is_nil(env.C_Container.GetContainerItemInfo(0, 1))
			assert.are.equal(15, (env.C_Container.GetContainerNumFreeSlots(0)))
			world.state.bank = { [7] = {}, [6] = {} }
			assert.are.same({ 6, 7 }, env.C_Bank.FetchPurchasedBankTabIDs(env.Enum.BankType.Character))
		end)

		it("prices from the state's auction table", function()
			world.state.auction = { [6948] = 500 }
			local api = env.Auctionator.API.v1
			assert.are.equal(500, api.GetAuctionPriceByItemLink("Stackin", "item:6948"))
			assert.is_nil(api.GetAuctionPriceByItemLink("Stackin", "item:1"))
		end)
	end)

	describe("group", function()
		it("reads the player and the party", function()
			world.state.player = { name = "Coinsworth", realm = "Forever", inGroup = true }
			world.state.party = { { name = "Lead", leader = true, connected = false } }
			assert.are.same({ "Coinsworth", "Forever" }, { env.UnitName("player") })
			assert.are.equal("Lead", (env.UnitName("party1")))
			assert.is_true(env.IsInGroup())
			assert.is_false(env.UnitIsGroupLeader("player"))
			assert.is_true(env.UnitIsGroupLeader("party1"))
			assert.is_false(env.UnitIsGroupLeader("party2"))
			assert.is_false(env.UnitIsConnected("party1"))
			assert.is_true(env.UnitIsConnected("player"))
		end)
	end)

	describe("tooltip", function()
		it("sits above its owner with one row to a line", function()
			local f, tip = Owner(), env.GameTooltip
			tip:SetOwner(f, "ANCHOR_TOP")
			tip:SetText("Title")
			tip:AddLine("x")
			tip:Show()
			assert.is_true(tip:IsShown())
			assert.is_true(tip:IsOwned(f))
			assert.are.equal(2, tip:NumLines())
			local _, bottom = tip:Rect()
			assert.is_true(bottom >= 320 - 1e-6)
			assert.are.same({ "Title", "x" }, Texts(tip))
			tip:Hide()
			assert.is_false(tip:IsOwned(f))
		end)

		it("wraps long lines at 300 and stays on the screen", function()
			local tip = env.GameTooltip
			tip:SetOwner(Owner(1320, 740), "ANCHOR_RIGHT")
			tip:SetText("Title", 1, 1, 1)
			tip:AddDoubleLine("left", "right")
			tip:AddLine(string.rep("word ", 100), 1, 1, 1, true)
			tip:Show()
			local x, y, w, h = tip:Rect()
			assert.are.equal(320, w)
			assert.is_true(h > 60)
			assert.is_true(x + w <= 1366 + 1e-6 and y + h <= 768 + 1e-6)
		end)

		it("is emptied by SetOwner and shows an item by id", function()
			Hearthstone()
			local tip = env.GameTooltip
			tip:SetOwner(Owner(), "ANCHOR_BOTTOM")
			tip:SetItemByID(6948)
			tip:Show()
			assert.are.same({ "Hearthstone" }, Texts(tip))
			tip:SetOwner(Owner(), "ANCHOR_TOP")
			assert.are.equal(0, tip:NumLines())
			assert.is_false(tip:IsShown())
		end)
	end)

	it("lists a context menu's entries under its owner", function()
		local owner = Owner()
		env.MenuUtil.CreateContextMenu(owner, function(_, root)
			root:CreateButton("One")
			root:CreateButton("Two")
		end)
		assert.is_true(world.menu:IsShown())
		assert.are.same({ "One", "Two" }, Texts(world.menu))
		local _, y, _, h = world.menu:Rect()
		assert.is_true(y + h <= 300 + 1e-6)
		env.MenuUtil.CreateContextMenu(owner, function(_, root)
			root:CreateTitle("Show")
			root:CreateDivider()
			root:CreateRadio("Now", function() return true end, function() end)
		end)
		assert.are.same({ "Show", "Now" }, Texts(world.menu))
	end)

	it("prints to the list and the last six lines to the chat frame", function()
		env.print("a")
		assert.are.equal("a", world.prints[1])
		for i = 1, 7 do
			env.print("line", i)
		end
		assert.are.equal(8, #world.prints)
		local shown = Texts(world.chat)
		assert.are.equal(6, #shown)
		assert.are.equal("line 2", shown[1])
		assert.are.equal("line 7", shown[6])
	end)

	it("shows the bank only while it is open", function()
		assert.is_false(env.BankFrame:IsShown())
		world.state.bankOpen = true
		assert.is_true(env.BankFrame:IsShown())
		assert.is_true(world.state.bankOpen)
		assert.are.same({ 16, 244, 386, 420 }, { env.BankFrame:Rect() })
		world.state.bankOpen = false
		assert.is_false(env.BankFrame:IsShown())
	end)

	it("runs a secure hook after the function", function()
		local seen
		env.hooksecurefunc("RepairAllItems", function(guild) seen = guild end)
		env.RepairAllItems(true)
		assert.is_true(seen)
	end)

	it("has the standard library and records any other unknown name", function()
		assert.are.equal(string, env.string)
		assert.are.equal(env, env._G)
		assert.is_nil(env.os)
		assert.is_nil(env.SomeUnknownApi)
		assert.is_true(world.missing.SomeUnknownApi)
		assert.is_nil(world.missing.string)
		assert.are.equal(Text.FONT_FILE, env.STANDARD_TEXT_FONT)
	end)

	it("defines every read global the addon can reach", function()
		local file = assert(io.open(".luacheckrc"))
		local list = file:read("*a"):match("\nread_globals = (%b{})")
		file:close()
		-- Old names, only read on a client without the C_ version the stand-in has.
		local left = { GetItemIcon = true, GetAddOnMetadata = true, GetSpellInfo = true }
		local absent = {}
		for name in list:gmatch('"([%w_]+)"') do
			if not left[name] and env[name] == nil then
				absent[#absent + 1] = name
			end
		end
		assert.are.same({}, absent)
	end)
end)
