-- The game functions the addon reads (.luacheckrc read_globals), answered from
-- world.state, so a scene decides what the "game" holds. Call shapes follow how
-- src/ reads them. GameTooltip, the menu, the bank and chat are in tooltip.lua.
--
-- Api.Install(world), after Frames.New(world) and Runtime.New(world). Scenes and
-- the demo fill world.state; anything unset reads as empty:
--   money, repairCost, combat, version, cursorX, cursorY
--   player    { name, realm, faction, dead, leader, inGroup }
--   party     { { name, leader, connected } } -> party1..4 (connected unless false)
--   instance  nil outside; { name, type, mapID, difficulty, uiMapID }. mapID is
--             the instance's (GetInstanceInfo), uiMapID the map C_Map reports
--   zone      the zone's name (GetRealZoneText), "" when unset
--   bags      [bag] = { size, family, [slot] = { id, count, quality, bound, locked } }
--   bank      as bags, by bank tab id;  bankOpen  shows BankFrame
--   worn      [inventory slot] = item id
--   items     [id] = { name, quality, level, minLevel, class, subclass, type,
--             subtype, stack, equip, price, bind, icon, conjured }
--   auction   [id] = copper (Auctionator's price)
--   loot      { { id or link, sources = { guid, quantity, ... } } }, money has no item
--   rolls     [rollID] = item link;  spells  [spellID] = name
--   quests    { { title, header, complete, objectives = { { text, kind } } } }
--   cursor    { kind, id } while something is held
-- Item moves (pickup, use, split, delete) move nothing: no scene stages one.
--
-- What it records: world.sounds, world.chatInput, and in world.missing every
-- global asked for that neither the stand-in nor Lua has.

local Text = dofile("scripts/standin/text.lua")
local Tooltip = dofile("scripts/standin/tooltip.lua")

local Api = {}

local STD = {}
for name in ([[assert error getmetatable ipairs math next pairs pcall rawequal rawget rawset
	select setmetatable string table tonumber tostring type unpack xpcall]]):gmatch("%a+") do
	STD[name] = _G[name]
end

local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }
local TYPES = { [0] = "Consumable", [2] = "Weapon", [4] = "Armor", [7] = "Trade Goods", [12] = "Quest" }
local TRADE = { [5] = "Cloth", [6] = "Leather", [7] = "Metal & Stone", [8] = "Meat", [9] = "Herb" }
local QUESTION_MARK = 134400

function Api.Install(world)
	local env = world.env
	world.state = world.state or {}
	world.missing = world.missing or {}
	world.sounds = {}

	setmetatable(env, {
		__index = function(_, name)
			if STD[name] ~= nil then
				return STD[name]
			end
			world.missing[name] = true
		end,
	})
	env._G = env

	local function State(key)
		return world.state[key] or {}
	end

	----------------------------------------------------------------------
	-- Constants
	----------------------------------------------------------------------

	env.UIParent = world.frames.UIParent
	env.CreateFrame = world.frames.CreateFrame
	env.STANDARD_TEXT_FONT = Text.FONT_FILE
	env.SlashCmdList = {}
	env.UISpecialFrames = {}
	env.tinsert = table.insert

	env.ITEM_CONJURED = "Conjured Item"
	env.INSTANCE_RESET_SUCCESS = "%s has been reset."
	env.LOOT_ITEM_SELF = "You receive loot: %s."
	env.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
	env.TRANSFER_ABORT_TOO_MANY_INSTANCES = "You have entered too many instances recently."

	-- On Forever -1 is the keyring and the bank is tabs.
	env.BANK_CONTAINER, env.KEYRING_CONTAINER = -1, -1
	env.NUM_BAG_SLOTS, env.NUM_TOTAL_EQUIPPED_BAG_SLOTS, env.NUM_BANKBAGSLOTS = 4, 4, 7
	env.Enum = { BagIndex = { Keyring = -1 }, BankType = { Character = 0 } }

	local Color = {}
	Color.__index = Color
	function Color:SetRGBA(r, g, b, a)
		self.r, self.g, self.b, self.a = r, g, b, a or 1
	end
	function Color:GetRGBA()
		return self.r, self.g, self.b, self.a
	end
	function env.CreateColor(r, g, b, a)
		return setmetatable({ r = r, g = g, b = b, a = a or 1 }, Color)
	end

	env.ITEM_QUALITY_COLORS = {}
	for quality, hex in pairs(QUALITY) do
		local r = tonumber(hex:sub(1, 2), 16) / 255
		local g = tonumber(hex:sub(3, 4), 16) / 255
		local b = tonumber(hex:sub(5, 6), 16) / 255
		env.ITEM_QUALITY_COLORS[quality] = {
			r = r, g = g, b = b, hex = "ff" .. hex, color = env.CreateColor(r, g, b),
		}
	end

	----------------------------------------------------------------------
	-- Items
	----------------------------------------------------------------------

	-- An item by id, "item:123", link or name: its id and facts, or nothing.
	local function Item(what)
		local items = State("items")
		local id = tonumber(what) or (type(what) == "string" and tonumber(what:match("item:(%d+)")))
		if not id then
			for key, item in pairs(items) do
				if item.name == what then
					return key, item
				end
			end
		elseif items[id] then
			return id, items[id]
		end
	end

	local function Link(id)
		local key, item = Item(id)
		if key then
			return "|cff" .. (QUALITY[item.quality] or QUALITY[1]) .. "|Hitem:" .. key .. "::::::::|h["
				.. item.name .. "]|h|r"
		end
	end

	local function ItemInfo(what)
		local id, item = Item(what)
		if not id then
			return
		end
		local class, subclass = item.class or 15, item.subclass or 0
		return item.name, Link(id), item.quality or 1, item.level or 1, item.minLevel or 0,
			item.type or TYPES[class] or "Miscellaneous",
			item.subtype or (class == 7 and TRADE[subclass]) or "",
			item.stack or 1, item.equip or "", item.icon or QUESTION_MARK, item.price or 0,
			class, subclass, item.bind or 0, 0, nil, false
	end

	env.GetItemInfo = ItemInfo
	env.C_Item = {
		GetItemInfo = ItemInfo,
		GetItemIconByID = function(what)
			local id, item = Item(what)
			if id then
				return item.icon or QUESTION_MARK
			end
		end,
	}

	env.Auctionator = { API = { v1 = {
		GetAuctionPriceByItemLink = function(_, link)
			local id = tonumber(type(link) == "string" and link:match("item:(%d+)"))
			return id and State("auction")[id] or nil
		end,
	} } }

	----------------------------------------------------------------------
	-- Bags, bank, worn items and the cursor
	----------------------------------------------------------------------

	-- A bag's table and how many slots it has (0 for a bag nobody has).
	local function Bag(bag)
		local own = State("bags")[bag]
		if own then
			return own, own.size or 16
		end
		own = State("bank")[bag]
		if own then
			return own, own.size or 98
		end
		return {}, 0
	end

	local function Nothing() end

	env.C_Container = {
		GetContainerNumSlots = function(bag)
			local _, size = Bag(bag)
			return size
		end,
		GetContainerNumFreeSlots = function(bag)
			local own, size = Bag(bag)
			local free = 0
			for slot = 1, size do
				if not own[slot] then
					free = free + 1
				end
			end
			return free, own.family or 0
		end,
		GetContainerItemInfo = function(bag, slot)
			local held = Bag(bag)[slot]
			if not held then
				return nil
			end
			local _, item = Item(held.id)
			return {
				itemID = held.id,
				hyperlink = Link(held.id),
				stackCount = held.count or 1,
				quality = held.quality or (item and item.quality) or 1,
				iconFileID = item and item.icon or QUESTION_MARK,
				isLocked = held.locked or false,
				isBound = held.bound or false,
			}
		end,
		PickupContainerItem = Nothing,
		UseContainerItem = Nothing,
		SplitContainerItem = Nothing,
	}

	env.C_Bank = {
		FetchPurchasedBankTabIDs = function()
			local ids = {}
			for id in pairs(State("bank")) do
				ids[#ids + 1] = id
			end
			table.sort(ids)
			return ids
		end,
	}

	env.C_TooltipInfo = {
		GetBagItem = function(bag, slot)
			local held = Bag(bag)[slot]
			local _, item = Item(held and held.id)
			if not item then
				return nil
			end
			local lines = { { leftText = item.name } }
			if item.conjured then
				lines[2] = { leftText = env.ITEM_CONJURED }
			end
			return { lines = lines }
		end,
	}

	function env.GetInventoryItemID(_, slot)
		return State("worn")[slot]
	end

	function env.GetCursorInfo()
		local held = world.state.cursor
		if held then
			return held.kind, held.id
		end
	end

	local function Drop()
		world.state.cursor = nil
	end
	env.ClearCursor, env.DeleteCursorItem, env.EquipCursorItem = Drop, Drop, Drop

	function env.GetCursorPosition()
		return world.state.cursorX or 0, world.state.cursorY or 0
	end

	----------------------------------------------------------------------
	-- Loot, money and repairs
	----------------------------------------------------------------------

	function env.GetNumLootItems()
		return #State("loot")
	end

	function env.GetLootSlotLink(slot)
		local entry = State("loot")[slot]
		return entry and (entry.link or (entry.id and Link(entry.id)))
	end

	function env.GetLootSourceInfo(slot)
		local entry = State("loot")[slot]
		if entry and entry.sources then
			return unpack(entry.sources)
		end
	end

	function env.GetLootRollItemLink(rollID)
		return State("rolls")[rollID]
	end

	function env.GetMoney()
		return world.state.money or 0
	end

	function env.GetRepairAllCost()
		local cost = world.state.repairCost or 0
		return cost, cost > 0
	end

	env.RepairAllItems = Nothing

	-- hooksecurefunc([table,] name, hook): the hook runs after, with the same arguments.
	function env.hooksecurefunc(host, name, hook)
		if type(host) == "string" then
			host, name, hook = env, host, name
		end
		local original = host[name]
		host[name] = function(...)
			local results = { original(...) }
			hook(...)
			return unpack(results)
		end
	end

	----------------------------------------------------------------------
	-- Quests
	----------------------------------------------------------------------

	local function QuestCount()
		return #State("quests")
	end
	env.GetNumQuestLogEntries = QuestCount
	env.C_QuestLog = { GetNumQuestLogEntries = QuestCount }

	-- title, level, tag, isHeader, isCollapsed, isComplete
	function env.GetQuestLogTitle(index)
		local quest = State("quests")[index]
		if quest then
			return quest.title, 1, nil, quest.header or false, false, quest.complete and 1 or nil
		end
	end

	function env.GetNumQuestLeaderBoards(index)
		local quest = State("quests")[index]
		return quest and quest.objectives and #quest.objectives or 0
	end

	function env.GetQuestLogLeaderBoard(objective, index)
		local quest = State("quests")[index]
		local board = quest and quest.objectives and quest.objectives[objective]
		if board then
			return board.text, board.kind, quest.complete or false
		end
	end

	----------------------------------------------------------------------
	-- The player, the group and the world
	----------------------------------------------------------------------

	-- "player" or "party1".."party4".
	local function Unit(unit)
		if unit == "player" then
			return State("player")
		end
		local index = tonumber(type(unit) == "string" and unit:match("^party(%d)$"))
		return index and State("party")[index]
	end

	function env.UnitName(unit)
		local who = Unit(unit)
		if who then
			return who.name, who.realm
		end
	end

	function env.UnitFactionGroup(unit)
		local who = Unit(unit)
		if who then
			return who.faction, who.faction
		end
	end

	function env.UnitIsDeadOrGhost(unit)
		local who = Unit(unit)
		return who and who.dead or false
	end

	function env.IsInGroup()
		local grouped = State("player").inGroup
		if grouped == nil then
			return #State("party") > 0
		end
		return grouped
	end

	function env.UnitIsGroupLeader(unit)
		local who = Unit(unit)
		return env.IsInGroup() and who ~= nil and who.leader == true
	end

	function env.UnitIsConnected(unit)
		local who = Unit(unit)
		return who ~= nil and who.connected ~= false
	end

	function env.InCombatLockdown()
		return world.state.combat or false
	end

	function env.GetInstanceInfo()
		local at = world.state.instance
		if not at then
			return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0
		end
		local difficulty = at.difficulty or 1
		return at.name, at.type or "party", difficulty, "Normal", 5, 0, false, at.mapID
	end

	function env.GetRealZoneText()
		return world.state.zone or ""
	end

	env.C_Map = {
		GetBestMapForUnit = function()
			return State("instance").uiMapID
		end,
	}

	env.ResetInstances = Nothing -- the game answers in chat; a scene sends that

	env.C_Spell = {
		GetSpellName = function(id)
			return State("spells")[id]
		end,
	}

	env.C_AddOns = {
		GetAddOnMetadata = function(_, field)
			return field == "Version" and world.state.version or nil
		end,
	}

	----------------------------------------------------------------------
	-- Sound and the Lua guard
	----------------------------------------------------------------------

	local function Play(sound)
		world.sounds[#world.sounds + 1] = sound
		return true, #world.sounds
	end
	env.PlaySound, env.PlaySoundFile = Play, Play

	function env.issecretvalue()
		return false
	end

	Tooltip.Install(world)
end

return Api
