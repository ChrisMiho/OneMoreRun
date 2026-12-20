local _, ns = ...

-- The game side of the farm kit (planning is src/Farmkit.lua): reads the bags, the
-- bank and the worn gear, then grabs what the kit needs one move at a time. One entry
-- point, Press, serves the /omr kit command, the key binding and the bank button.
--   * It only takes from the bank and equips; it never puts anything back. A move
--     that only grabs needs no preview, so a press acts at once.
--   * It only moves things at an open bank, and never in combat.
--   * After each move it waits for BAG_UPDATE_DELAYED (or half a second) and plans
--     again from fresh state, so a move that did not happen cannot be repeated
--     forever (Farmkit.Stalled), and full bags stop it with "No room".
--   * Loop guard, for kits no edit should produce: it never equips into a slot it
--     already equipped this run.
--   * Never starts with something already on the cursor. Anything a failed equip or
--     split leaves on the cursor is put back (ClearCursor) and the move counts as
--     stalled.
-- Where each call was seen working (read-only, nothing copied):
--   C_Container.UseContainerItem        Mastercraft QoL.lua (4th/5th args: bank type)
--   C_Container.SplitContainerItem      LaguneXP Gold.lua (exists on C_Container; only hooked there)
--   C_Container.PickupContainerItem     TrinketMenu TrinketMenu.lua
--   C_Container.GetContainerNumFreeSlots (2nd result: bag type)  Mastercraft QoL.lua
--   GetInventoryItemID                  DBM-Core RaidChecks.lua
--   EquipCursorItem                     TrinketMenu TrinketMenu.lua
--   C_TooltipInfo.GetBagItem            Mastercraft Forever.lua, SchmendrickFishingForever Inventory.lua
--   BANKFRAME_OPENED / _CLOSED          Mastercraft Forever.lua, SchmendrickFishingForever BankStock.lua
--   Bank containers                     Mastercraft Inventory.lua: on Forever the bank is tabs
--                                       (C_Bank.FetchPurchasedBankTabIDs) and -1 is the keyring;
--                                       elsewhere -1 plus the bank bags
--   Enum.BagIndex.Keyring               ForeverCharacterDataExporter Inventory.lua
--   Bagnon's bank frame: BagBrother core/api/frames.lua keeps a Registry; Frames:Get("bank")
--                                       returns the entry, which becomes the live frame (a table
--                                       with [0], so IsShown works) once created. The global is
--                                       the addon table (WildAddon-1.1 NewAddon sets _G[name]);
--                                       Bagnon/BagBrother are both tried. The frame may be built
--                                       only after BANKFRAME_OPENED, so anchoring waits a tick.
--   ITEM_CONJURED has no example in the installed addons; the plain English text is the fallback.

local Farmkit = ns.Farmkit

local FarmkitBank = {}
ns.FarmkitBank = FarmkitBank

BINDING_HEADER_ONEMORERUN = "OneMoreRun"
BINDING_NAME_ONEMORERUN_KIT = "Grab farm kit"

local MAX_MOVES = 200
local STALL_LIMIT = 3
local WAIT = 0.5

local GetItem = ns.ItemInfo

local bankOpen = false
local listeners = {}
local run = nil -- the move loop in progress, or nil

local function fireChange()
	for _, fn in ipairs(listeners) do
		ns.Protect(fn, bankOpen)
	end
end

function FarmkitBank.OnChange(fn)
	listeners[#listeners + 1] = fn
end

function FarmkitBank.IsOpen()
	return bankOpen
end

local function nameOf(id)
	local name = ns.Call(GetItem, id)
	if type(name) == "string" and name ~= "" then
		return name
	end
	return "item " .. tostring(id)
end

local function inCombat()
	return ns.Call(InCombatLockdown) and true or false
end

-- Containers --------------------------------------------------------------

local function bagIDs()
	local ids = {}
	for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
		ids[#ids + 1] = bag
	end
	return ids
end

local function keyringID()
	local index = Enum and Enum.BagIndex
	return (index and index.Keyring) or KEYRING_CONTAINER or -2
end

-- The character's own bank, never the warband's. Forever has bank tabs; elsewhere
-- it is the main bank (-1) and its bags.
local function bankTabs()
	local bankType = Enum and Enum.BankType and Enum.BankType.Character
	if bankType ~= nil and C_Bank and C_Bank.FetchPurchasedBankTabIDs then
		local ok, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, bankType)
		if ok and type(ids) == "table" and #ids > 0 then
			return ids, bankType
		end
	end
	return nil, nil
end

local function bankIDs()
	local tabs = bankTabs()
	if tabs then
		local ids = {}
		for _, id in ipairs(tabs) do
			ids[#ids + 1] = ns.Plain(id)
		end
		return ids
	end
	-- -1 is the keyring on Forever, never part of the bank.
	local ids = {}
	local main = BANK_CONTAINER or -1
	if main ~= keyringID() then
		ids[1] = main
	end
	local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
	for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do
		ids[#ids + 1] = bag
	end
	return ids
end

-- 0 for an ordinary bag; anything else is a profession bag, quiver or the like.
local function bagType(bag)
	local _, kind = ns.Call(C_Container.GetContainerNumFreeSlots, bag)
	return kind or 0
end

local conjuredCache = {}

-- Whether the item in a bag slot is conjured (mage food and water, a healthstone).
-- Read from the tooltip once per item id, since it never changes.
local function isConjured(id, bag, slot)
	if conjuredCache[id] ~= nil then
		return conjuredCache[id]
	end
	if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then
		return false
	end
	local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
	if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then
		return false
	end
	local word = ITEM_CONJURED or "Conjured Item"
	local found = false
	for _, line in ipairs(data.lines) do
		local text = ns.Plain(line.leftText)
		if type(text) == "string" and text == word then
			found = true
			break
		end
	end
	conjuredCache[id] = found
	return found
end

local function readSlot(bag, slot, withTooltip)
	local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	if not ok or type(info) ~= "table" then
		return nil
	end
	local id = ns.Plain(info.itemID)
	if not id then
		return nil
	end
	return {
		bag = bag,
		slot = slot,
		id = id,
		count = ns.Plain(info.stackCount) or 1,
		locked = ns.Plain(info.isLocked) and true or false,
		conjured = withTooltip and isConjured(id, bag, slot) or false,
	}
end

-- The bags and the keyring: kit items are found in either.
local function readBags()
	local list = {}
	local function scan(bag, withTooltip)
		local count = ns.Call(C_Container.GetContainerNumSlots, bag) or 0
		for slot = 1, count do
			local s = readSlot(bag, slot, withTooltip)
			if s then
				list[#list + 1] = s
			end
		end
	end
	for _, bag in ipairs(bagIDs()) do
		scan(bag, true)
	end
	scan(keyringID(), false)
	return list
end

-- The bank's stacks.
local function readBank()
	local list = {}
	for _, bag in ipairs(bankIDs()) do
		local count = ns.Call(C_Container.GetContainerNumSlots, bag) or 0
		for slot = 1, count do
			local s = readSlot(bag, slot, false)
			if s then
				list[#list + 1] = s
			end
		end
	end
	return list
end

local function readWorn()
	local worn = {}
	for slot = 1, 19 do
		local id = ns.Call(GetInventoryItemID, "player", slot)
		if id then
			worn[slot] = id
		end
	end
	return worn
end

-- What Farmkit.Plan reads: { bags, bank, worn }. The bank is empty while it is closed.
function FarmkitBank.Snapshot()
	local state = { bags = readBags(), bank = {}, worn = readWorn() }
	if bankOpen then
		state.bank = readBank()
	end
	return state
end

-- The first empty slot of an ordinary container in `ids`: bag, slot, or nil.
local function emptySlot(ids)
	for _, bag in ipairs(ids) do
		if bagType(bag) == 0 then
			local count = ns.Call(C_Container.GetContainerNumSlots, bag) or 0
			for slot = 1, count do
				local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
				if ok and info == nil then
					return bag, slot
				end
			end
		end
	end
	return nil
end

-- Moves ---------------------------------------------------------------------

local function holding()
	return ns.Call(GetCursorInfo) ~= nil
end

-- Puts back whatever a failed move left on the cursor. True when there was something.
local function putBack()
	if holding() then
		pcall(ClearCursor)
		return true
	end
	return false
end

-- Does one planned move. Returns "ok" when it was started, "noroom" when a split had
-- no empty bag slot to go to, "stuck" when it left the item on the cursor (put back).
local function doMove(m, state)
	if m.kind == "equip" then
		C_Container.PickupContainerItem(m.bag, m.slot)
		EquipCursorItem(m.invSlot)
		return putBack() and "stuck" or "ok"
	end
	if m.count then
		local total
		for _, list in ipairs({ state.bags, state.bank }) do
			for _, s in ipairs(list) do
				if s.bag == m.bag and s.slot == m.slot then
					total = s.count
				end
			end
		end
		if total and m.count >= total then
			m.count = nil -- the whole stack: a plain move does it
		end
	end
	if not m.count then
		C_Container.UseContainerItem(m.bag, m.slot)
		return "ok"
	end
	local bag, slot = emptySlot(bagIDs())
	if not bag then
		pcall(ClearCursor)
		return "noroom"
	end
	C_Container.SplitContainerItem(m.bag, m.slot, m.count)
	C_Container.PickupContainerItem(bag, slot)
	return putBack() and "stuck" or "ok"
end

local function finish(text)
	local r = run
	run = nil
	if r and text then
		ns.Print(text)
	end
end

local function step() end

-- Plans again after a move landed (or the wait ran out). `token` is the step the
-- wait belongs to, so the event and the timer cannot both advance the same one.
local function advance(token)
	if run and run.token == token and run.waiting then
		run.waiting = false
		step()
	end
end

local function wait()
	run.waiting = true
	run.token = run.token + 1
	local token = run.token
	ns.After(WAIT, function()
		advance(token)
	end)
end

local function summaryOf(missing)
	return Farmkit.Summary(run.done, missing, nameOf)
end

-- Why a move cannot be done this run, or nil: it would undo an earlier one.
local function undoes(move)
	if move.kind == "equip" and run.equipped[move.invSlot] then
		return "keeps swapping"
	end
end

local function stepBody()
	if not run then
		return
	end
	if not bankOpen then
		return finish(summaryOf({}))
	end
	if inCombat() then
		return finish("Not in combat. " .. summaryOf({}))
	end
	-- Press refuses to start with a held item, so this is ours: put it back.
	if holding() then
		run.cleared = run.cleared + 1
		if run.cleared > STALL_LIMIT then
			return finish("Put down what is on your cursor first.")
		end
		pcall(ClearCursor)
		return wait()
	end
	local kit = Farmkit.Get(ns.db, run.char)
	local state = FarmkitBank.Snapshot()
	local plan = Farmkit.Plan(kit, state)
	local move = plan.moves[1]
	if not move then
		return finish(summaryOf(plan.missing))
	end
	if run.moves >= MAX_MOVES then
		return finish("Stopped after " .. MAX_MOVES .. " moves. " .. summaryOf(plan.missing))
	end
	local stalled = Farmkit.Stalled(run.last, move)
	-- A repeat of the last move is a stall (it did not land), not a loop.
	local loop = not stalled and undoes(move)
	if loop then
		ns.Debug("kit", "loop", move.kind, move.id)
		return finish("Stopped: the kit " .. loop .. " " .. nameOf(move.id)
			.. ". Check it in Settings > Kit. " .. summaryOf(plan.missing))
	end
	local amount = move.count
	if not amount then
		amount = 1
		for _, list in ipairs({ state.bags, state.bank }) do
			for _, s in ipairs(list) do
				if s.bag == move.bag and s.slot == move.slot then
					amount = s.count
				end
			end
		end
	end
	local counts = true
	if stalled then
		run.stalls = run.stalls + 1
		counts = not run.counted
		if run.stalls >= STALL_LIMIT then
			local why = move.kind == "equip" and "Could not equip " or "No room for "
			return finish(why .. nameOf(move.id) .. ". " .. summaryOf(plan.missing))
		end
	else
		run.stalls = 0
	end
	run.last = { kind = move.kind, bag = move.bag, slot = move.slot, id = move.id }
	run.moves = run.moves + 1
	ns.Debug("kit", move.kind, move.id, move.count or 1)
	local ok, result = pcall(doMove, move, state)
	if not ok then
		pcall(ClearCursor)
		ns.Debug("kit", "move failed", move.kind, move.id, tostring(result))
		return finish("Could not move " .. nameOf(move.id) .. ". " .. summaryOf(plan.missing))
	end
	if result == "noroom" then
		return finish("No room for " .. nameOf(move.id) .. ". " .. summaryOf(plan.missing))
	end
	if result == "stuck" then
		-- Put back; the next plan offers the same move and counts it as a stall.
		ns.Debug("kit", "put back", move.kind, move.id)
		run.counted = false
		return wait()
	end
	if counts then
		if move.kind == "equip" then
			run.done.equipped = run.done.equipped + 1
		else
			run.done.taken = run.done.taken + amount
		end
	end
	run.counted = true
	if move.kind == "equip" then
		run.equipped[move.invSlot] = true
	end
	wait()
end

-- Protected: a step that throws would leave `run` set with nothing to move it on,
-- and every later press would do nothing until the bank closed. It ends the run.
step = function()
	if not ns.Protect(stepBody) then
		pcall(ClearCursor)
		run = nil
		ns.Print("Kit grab stopped after an error; press again to retry.")
	end
end

ns.On("BAG_UPDATE_DELAYED", function()
	if run and run.waiting then
		advance(run.token)
	end
end)

ns.On("BANKFRAME_OPENED", function()
	bankOpen = true
	fireChange()
end)

ns.On("BANKFRAME_CLOSED", function()
	bankOpen = false
	if run then
		ns.Protect(function()
			finish(summaryOf({}))
		end)
		run = nil -- even when the summary threw
	end
	fireChange()
end)

-- Messages ----------------------------------------------------------------

local function printLines(lines)
	for _, line in ipairs(lines) do
		ns.Print(line)
	end
end

local function character()
	return ns.Call(UnitName, "player") or "?"
end

-- Prints what a press would do, without doing it.
function FarmkitBank.Preview()
	local kit = Farmkit.Get(ns.db, character())
	if #kit.items == 0 then
		return ns.Print("Your farm kit is empty. Add to it in the settings.")
	end
	local state = FarmkitBank.Snapshot()
	local plan = Farmkit.Plan(kit, state)
	printLines(Farmkit.Describe(plan, nameOf, state))
	-- Away from the bank, "missing" may only mean "in the bank": say so, and only then.
	if not bankOpen and #plan.missing > 0 then
		ns.Print("What is missing may be in the bank: open it to see.")
	end
end

-- The one entry point: the key, /omr kit and the panel button.
function FarmkitBank.Press()
	if run then
		return
	end
	if inCombat() then
		return ns.Print("Not in combat.")
	end
	local char = character()
	local kit = Farmkit.Get(ns.db, char)
	if #kit.items == 0 then
		return ns.Print("Your farm kit is empty. Add to it in the settings.")
	end
	if holding() then
		return ns.Print("Put down what is on your cursor first.")
	end
	if not bankOpen then
		-- Away from the bank: what the bags lack, and the bank only when it is needed.
		local state = FarmkitBank.Snapshot()
		local plan = Farmkit.Plan(kit, { bags = state.bags, bank = {}, worn = state.worn })
		if #plan.moves == 0 and #plan.missing == 0 then
			return ns.Print("Kit ready, nothing to grab.")
		end
		for _, line in ipairs(Farmkit.Describe(plan, nameOf, state)) do
			if line:sub(1, 8) == "Missing:" then
				ns.Print(line)
			end
		end
		return ns.Print(#plan.missing > 0 and "Open the bank to grab it." or "Open the bank to put your farm gear on.")
	end
	run = {
		char = char,
		done = { equipped = 0, taken = 0 },
		moves = 0,
		stalls = 0,
		cleared = 0,
		counted = false,
		token = 0,
		waiting = false,
		equipped = {}, -- [invSlot]: equipped this run
	}
	step()
end

-- The button -----------------------------------------------------------------
-- One "Grab kit" button, built on the first bank open (ns.UI loads after this
-- file). It sits on top of Bagnon's bank frame, else Blizzard's, else the panel.

local button = nil

local function bagnonBank()
	for _, name in ipairs({ "Bagnon", "BagBrother" }) do
		local addon = _G[name]
		local frames = type(addon) == "table" and addon.Frames
		if type(frames) == "table" and frames.Get then
			local ok, frame = pcall(frames.Get, frames, "bank")
			if ok and type(frame) == "table" and frame[0] and type(frame.IsShown) == "function" then
				local shown = ns.Call(frame.IsShown, frame)
				if shown then
					return frame
				end
			end
		end
	end
	return nil
end

local function anchorTarget()
	local bagnon = bagnonBank()
	if bagnon then
		return bagnon
	end
	if BankFrame and ns.Call(BankFrame.IsShown, BankFrame) then
		return BankFrame
	end
	return _G["OneMoreRunHUD"] or UIParent
end

local function place()
	if not (button and bankOpen) then
		return
	end
	local target = anchorTarget()
	button:ClearAllPoints()
	if target == UIParent then
		button:SetPoint("TOP", UIParent, "TOP", 0, -80)
	else
		button:SetPoint("BOTTOMLEFT", target, "TOPLEFT", 0, 4)
	end
	button:SetFrameStrata("HIGH")
end

local function paint()
	local Theme = ns.Theme
	if not (button and Theme) then
		return
	end
	local theme = Theme.Get(Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player")))
	ns.UI.Kit.PaintButton(button, theme)
end

local function showTip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Grab kit", 1, 1, 1)
	local kit = Farmkit.Get(ns.db, character())
	if #kit.items == 0 then
		GameTooltip:AddLine("Your farm kit is empty. Add to it in the settings.", 0.8, 0.8, 0.8, true)
	else
		local state = FarmkitBank.Snapshot()
		for _, line in ipairs(Farmkit.Describe(Farmkit.Plan(kit, state), nameOf, state)) do
			GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true)
		end
	end
	GameTooltip:Show()
end

local function build()
	if button then
		return button
	end
	if not (ns.UI and ns.UI.Kit) then
		return nil
	end
	button = ns.UI.Kit.FlatButton(UIParent, "Grab kit", 80, function()
		FarmkitBank.Press()
	end)
	button:SetScript("OnEnter", function(self)
		ns.Protect(showTip, self)
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	button:Hide()
	return button
end

FarmkitBank.OnChange(function(open)
	if not open then
		if button then
			button:Hide()
		end
		return
	end
	if not build() then
		return
	end
	paint()
	button:Show()
	place()
	-- Bagnon builds its bank frame after the event, so look again a moment later.
	ns.After(0, place)
	ns.After(0.3, place)
end)
