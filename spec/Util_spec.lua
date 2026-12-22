describe("Util", function()
	local ns

	before_each(function()
		ns = LoadModel()
	end)

	it("formats durations", function()
		assert.equal("0:05", ns.Duration(5))
		assert.equal("4:32", ns.Duration(272))
		assert.equal("1:02:03", ns.Duration(3723))
		assert.equal("-", ns.Duration(nil))
	end)

	it("formats money", function()
		assert.equal("56c", ns.Coins(56))
		assert.equal("34s 56c", ns.Coins(3456))
		assert.equal("12g 34s", ns.Coins(123456))
		assert.equal("-1g 00s", ns.Coins(-10000))
		assert.equal("-", ns.Coins(nil))
	end)

	it("colours money without breaking the colour codes", function()
		assert.equal("|cffffd10012g|r |cffc7c7cf34s|r", ns.Money(123456))
		assert.equal("|cffc7c7cf34s|r |cffeda55f56c|r", ns.Money(3456))
		assert.equal("|cffeda55f7c|r", ns.Money(7))
	end)

	it("reads the player's own loot lines", function()
		local multiple, single = "You receive loot: %sx%d.", "You receive loot: %s."
		local link = "|cff0070dd|Hitem:17717::::::::60:::::|h[Megashot Rifle]|h|r"
		local got, count = ns.ParseLoot("You receive loot: " .. link .. ".", multiple, single)
		assert.equal(link, got)
		assert.equal(1, count)
		got, count = ns.ParseLoot("You receive loot: " .. link .. "x3.", multiple, single)
		assert.equal(link, got)
		assert.equal(3, count)
		assert.equal(17717, ns.ItemID(link))
	end)

	it("ignores other players' loot lines", function()
		local multiple, single = "You receive loot: %sx%d.", "You receive loot: %s."
		assert.is_nil(ns.ParseLoot("Alt receives loot: [Thing].", multiple, single))
	end)

	it("reads the creature id out of a GUID", function()
		assert.equal(13596, ns.NpcID("Creature-0-4372-349-1234-13596-00004A2B3C"))
		assert.is_nil(ns.NpcID("Player-4372-00ABCDEF"))
		assert.is_nil(ns.NpcID(nil))
		assert.equal("1234", ns.CopyID("Creature-0-4372-349-1234-13596-00004A2B3C"))
		assert.is_nil(ns.CopyID("Item-4372-0-400000001"))
		assert.is_nil(ns.CopyID("GameObject-0-4372-349-1234-178553-0000"))
		assert.is_nil(ns.CopyID(nil))
	end)

	it("finds bosses by encounter id, name and fragment", function()
		assert.equal(13596, ns.Data.Boss(428))
		assert.equal(12237, ns.Data.Boss(nil, "Meshlok the Harvester"))
		assert.is_nil(ns.Data.Boss(9999, "Nobody"))
		assert.equal(12203, ns.Data.Find("land"))
	end)

	it("formats gold the way the panel shows it", function()
		assert.equal("142g", ns.Gold(1425000))
		assert.equal("36g 60s", ns.Gold(366000))
		assert.equal("45s 20c", ns.Gold(4520))
		assert.equal("0c", ns.Gold(0))
		assert.equal("142|cffffd100g|r", ns.Gold(1425000, { colour = true }))
		assert.equal("36|cffffd100g|r 60|cffc7c7cfs|r", ns.Gold(366000, { colour = true }))
		assert.equal("-5g 00s", ns.Gold(-50000))
	end)

	it("signs deltas", function()
		assert.equal("-0:12", ns.Signed(-12))
		assert.equal("+1:03", ns.Signed(63))
		assert.equal("+6%", ns.Pct(0.06))
		assert.equal("-12%", ns.Pct(-0.124))
	end)

	it("reads a typed gold and silver amount as copper", function()
		assert.equal(15000, ns.ParseAmount("1", "50"))
		assert.equal(500, ns.ParseAmount("", "5"))
		assert.equal(20000, ns.ParseAmount("2", ""))
		assert.equal(20000, ns.ParseAmount(" 2 ", nil))
		assert.equal(0, ns.ParseAmount("0", "0"))
		assert.equal(25000, ns.ParseAmount("0", "250"))
	end)

	it("refuses a typed amount that is not whole numbers", function()
		assert.is_nil(ns.ParseAmount("", ""))
		assert.is_nil(ns.ParseAmount(nil, nil))
		assert.is_nil(ns.ParseAmount("abc", "0"))
		assert.is_nil(ns.ParseAmount("1", "x"))
		assert.is_nil(ns.ParseAmount("-1", "0"))
		assert.is_nil(ns.ParseAmount("1.5", ""))
		assert.is_nil(ns.ParseAmount("1e3", ""))
	end)

	it("clamps a typed amount to 999g 99s", function()
		assert.equal(9999900, ns.ParseAmount("5000", "0"))
		assert.equal(9999900, ns.ParseAmount("999", "99999"))
		assert.equal(9999900, ns.ParseAmount("99999999999999999999", ""))
	end)

	describe("OnUnit", function()
		-- A stand-in for the game's frame; `unitEvents` false drops RegisterUnitEvent,
		-- "throws" makes it refuse.
		local frames, saved
		local function FakeFrames(unitEvents)
			frames = {}
			saved = rawget(_G, "CreateFrame")
			_G.CreateFrame = function()
				local f = { events = {}, unit = {} }
				function f:RegisterEvent(event)
					self.events[event] = true
				end
				if unitEvents == "throws" then
					function f.RegisterUnitEvent()
						error("unknown")
					end
				elseif unitEvents then
					function f:RegisterUnitEvent(event, unit)
						self.unit[event] = unit
					end
				end
				function f:SetScript(_, fn)
					self.onEvent = fn
				end
				frames[#frames + 1] = f
				return f
			end
		end
		after_each(function()
			_G.CreateFrame = saved
		end)

		it("registers the event for that unit only", function()
			FakeFrames(true)
			local seen = {}
			assert.is_true(ns.OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit, _, spell)
				seen[#seen + 1] = unit .. ":" .. spell
			end))
			local f = frames[1]
			assert.equal("player", f.unit.UNIT_SPELLCAST_SUCCEEDED)
			assert.is_nil(f.events.UNIT_SPELLCAST_SUCCEEDED)
			f.onEvent(f, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 921)
			assert.same({ "player:921" }, seen)
		end)

		for _, case in ipairs({ { "is missing", false }, { "throws", "throws" } }) do
			it("listens to every unit and filters when RegisterUnitEvent " .. case[1], function()
				FakeFrames(case[2])
				local seen = {}
				assert.is_true(ns.OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit)
					seen[#seen + 1] = unit
				end))
				local f = frames[1]
				assert.is_true(f.events.UNIT_SPELLCAST_SUCCEEDED)
				f.onEvent(f, "UNIT_SPELLCAST_SUCCEEDED", "party1", "cast", 1)
				f.onEvent(f, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2)
				assert.same({ "player" }, seen)
			end)
		end
	end)

	describe("item lookups", function()
		local saved

		before_each(function()
			saved = { C_Item = _G.C_Item, GetItemInfo = _G.GetItemInfo, GetItemIcon = _G.GetItemIcon }
			_G.C_Item, _G.GetItemInfo, _G.GetItemIcon = nil, nil, nil
		end)

		after_each(function()
			_G.C_Item, _G.GetItemInfo, _G.GetItemIcon = saved.C_Item, saved.GetItemInfo, saved.GetItemIcon
		end)

		-- Forever has C_Item.GetItemIconByID but no global GetItemIcon: calling the
		-- global threw "attempt to call a nil value" in the Kit tab.
		it("uses C_Item when the old globals are gone", function()
			_G.C_Item = {
				GetItemIconByID = function(id)
					return "icon" .. id
				end,
				GetItemInfo = function(id)
					return "Name" .. id, "link", 1, 60, 0, "Armor", "Cloth", 1, "INVTYPE_HEAD", 1, 5, 4, 1, 0, 1
				end,
			}
			assert.equal("icon7", ns.ItemIcon(7))
			assert.equal("Name7", (ns.ItemInfo(7)))
			assert.equal("INVTYPE_HEAD", select(9, ns.ItemInfo(7)))
			assert.equal(4, select(12, ns.ItemInfo(7)))
		end)

		it("falls back to the old globals", function()
			_G.GetItemIcon = function()
				return "old"
			end
			_G.GetItemInfo = function()
				return "Old"
			end
			assert.equal("old", ns.ItemIcon(7))
			assert.equal("Old", (ns.ItemInfo(7)))
		end)

		it("returns nothing when the lookup throws, and keeps every value", function()
			_G.C_Item = {
				GetItemInfo = function()
					error("bad item", 0)
				end,
				GetItemIconByID = function()
					error("bad icon", 0)
				end,
			}
			assert.is_nil((ns.ItemInfo(7)))
			assert.is_nil(ns.ItemIcon(7))
			_G.C_Item.GetItemInfo = function()
				return "A", nil, 3
			end
			local a, b, c = ns.ItemInfo(7)
			assert.same({ "A", nil, 3 }, { a, b, c })
		end)

		it("returns nothing rather than throwing when neither exists", function()
			assert.is_nil(ns.ItemIcon(7))
			assert.is_nil((ns.ItemInfo(7)))
		end)
	end)

	describe("guards", function()
		local printed

		before_each(function()
			printed = {}
			ns.Print = function(text)
				printed[#printed + 1] = text
			end
			ns.db = { log = {} }
			_G.date = os.date -- the game's alias
		end)

		after_each(function()
			_G.date = nil
		end)

		it("keeps an error in the log and tells it once", function()
			local boom = function()
				error("boom", 0)
			end
			assert.is_false(ns.Protect(boom))
			assert.is_false(ns.Protect(boom))
			assert.equal(1, #printed)
			assert.equal(1, #ns.db.log)
			assert.truthy(ns.db.log[1]:find("boom", 1, true))
			assert.is_true(ns.Protect(function() end))
		end)

		-- A per-frame script that throws would throw again every frame: it stops instead.
		it("stops a frame script after it throws", function()
			local frame = { scripts = {} }
			function frame:SetScript(name, fn)
				self.scripts[name] = fn
			end
			local calls = 0
			ns.OnUpdate(frame, function(_, dt)
				calls = calls + 1
				if dt > 1 then
					error("bad frame", 0)
				end
			end)
			frame.scripts.OnUpdate(frame, 0.1)
			assert.is_function(frame.scripts.OnUpdate)
			frame.scripts.OnUpdate(frame, 2)
			assert.is_nil(frame.scripts.OnUpdate)
			assert.equal(2, calls)
			ns.OnUpdate(frame, nil)
			assert.is_nil(frame.scripts.OnUpdate)
		end)
	end)
end)
