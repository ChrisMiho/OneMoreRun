local _, ns = ...

-- Destroying grey items to keep bags clear during a farm. Destroying cannot be
-- undone, so it is narrow on purpose:
--   * only on a click (the settings' Destroy next grey, the panel's trash can when
--     turned on, or /stackin junk), one item
--     per click: the client refuses an addon's destroy without one, which the
--     saved log showed when an automatic sweep was tried (it was removed);
--   * only grey (poor) items, and only ones this addon saw looted in a dungeon
--     (db.junk), so a grey the player was carrying for a reason is never touched;
--   * never a stack Auctionator prices at db.junkKeep (1g by default) or more;
--   * never while something is already on the cursor.
-- After each destroy the bags are checked again, and only what really went is
-- counted. The bags can catch up late, so the slot is looked at on each bag update
-- and at LOOKS seconds; it is called refused only when the last look still finds
-- the item (a single look at 0.8 s once called a real destroy refused). No other
-- destroy starts while one is being checked.

local Run = ns.Run

local Junk = {}
ns.Junk = Junk

local GetItem = ns.ItemInfo

-- Seconds after a destroy to look at its slot; the last look decides "refused".
local LOOKS = { 0.8, 2, 4 }

-- Remembers that a grey item was looted in the instance.
function Junk.Note(itemID)
	if itemID then
		ns.db.junk[itemID] = true
	end
end

-- Whether a bag slot's contents may be destroyed. No game calls: `info` is the
-- slot ({ itemID, quality, stackCount, isLocked }), `ah` the auction price of
-- one, `known` the looted-grey list, `keep` the copper a stack must not reach.
function Junk.Allowed(info, ah, known, keep)
	if type(info) ~= "table" or not info.itemID then
		return false
	end
	if info.quality ~= 0 or info.isLocked or not known[info.itemID] then
		return false
	end
	if type(ah) == "number" and ah * (info.stackCount or 1) >= keep then
		return false
	end
	return true
end

-- Sorts the bag slots (`slots`, a list of what Allowed takes, plus `name` or
-- `link`) into the greys that may go and the ones only the worth limit keeps.
-- `ahOf(info)` is the auction price of one. No game calls. Returns
-- { can = n, allowed = { { info, ah } }, kept = { { name, ah } } }, where a kept
-- item's `ah` is its stack's worth. The sweep and the settings' bag check both
-- read this, so the count shown is what the button would do.
function Junk.Split(slots, ahOf, known, keep)
	local split = { can = 0, allowed = {}, kept = {} }
	for _, info in ipairs(slots) do
		if info.quality == 0 and info.itemID and known[info.itemID] and not info.isLocked then
			local ah = ahOf(info)
			if Junk.Allowed(info, ah, known, keep) then
				split.allowed[#split.allowed + 1] = { info = info, ah = ah }
			else
				local name = info.name or (type(info.link) == "string" and info.link:match("%[(.-)%]"))
				split.kept[#split.kept + 1] = {
					name = name or ("item " .. tostring(info.itemID)),
					ah = ah * (info.stackCount or 1),
				}
			end
		end
	end
	split.can = #split.allowed
	return split
end

local function SlotInfo(bag, slot)
	local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	if not ok or type(info) ~= "table" then
		return nil
	end
	return {
		bag = bag,
		slot = slot,
		itemID = ns.Plain(info.itemID),
		quality = ns.Plain(info.quality),
		stackCount = ns.Plain(info.stackCount) or 1,
		isLocked = ns.Plain(info.isLocked),
		link = ns.Plain(info.hyperlink),
	}
end

-- What is in the bags now, one entry per filled slot.
local function Slots()
	local list = {}
	if not C_Container or not C_Container.GetContainerItemInfo then
		return list
	end
	for bag = 0, 4 do
		local count = ns.Call(C_Container.GetContainerNumSlots, bag) or 0
		for slot = 1, count do
			list[#list + 1] = SlotInfo(bag, slot)
		end
	end
	return list
end

local function AuctionOf(info)
	return info.link and ns.Tracker.AuctionPrice(info.link, nil)
end

-- The bag check the settings show: Junk.Split over the bags as they are now.
function Junk.Check()
	local db = ns.db
	return Junk.Split(Slots(), AuctionOf, db.junk, db.junkKeep)
end

-- The next grey that may go: { bag, slot, itemID, count, value, worth, link }, or nil.
local function NextCandidate()
	local item = Junk.Check().allowed[1]
	if not item then
		return nil
	end
	local info = item.info
	local ok, _, _, _, _, _, _, _, _, _, _, price = pcall(GetItem, info.itemID)
	price = ok and ns.Plain(price) or 0
	price = type(price) == "number" and price or 0
	return {
		bag = info.bag, slot = info.slot, itemID = info.itemID, count = info.stackCount,
		value = price, worth = Run.Worth({ value = price, ah = item.ah }), link = info.link,
	}
end

-- What a look at the destroyed item's slot says. `now` is the slot as it is
-- (SlotInfo, nil when empty), `last` whether this is the final look. No game calls.
-- Returns "gone" (count it), "wait" (look again) or "refused".
function Junk.Verdict(item, now, last)
	if not now or now.itemID ~= item.itemID then
		return "gone"
	end
	return last and "refused" or "wait"
end

-- After a destroy: the panel, the window and an open settings window catch up.
local function Refresh()
	ns.UI.Refresh()
	if ns.Settings and ns.Settings.Refresh then
		ns.Settings.Refresh()
	end
end

-- The destroy being checked, { item }, until its verdict; nil otherwise.
local pending
local listening

-- Looks at the pending destroy's slot. `last` on the final timed look.
local function Look(last)
	local p = pending
	if not p then
		return
	end
	local item = p.item
	local verdict = Junk.Verdict(item, SlotInfo(item.bag, item.slot), last)
	if verdict == "wait" then
		return
	end
	pending = nil
	ns.Debug("junk destroy", tostring(item.link), "x" .. item.count, verdict)
	if verdict == "gone" then
		Run.Destroyed(ns.db, ns.Now(), item.count, item.value, item.worth, item.itemID)
		ns.Print("Destroyed " .. tostring(item.link) .. (item.count > 1 and ("x" .. item.count) or "") .. ".")
	else
		ns.Print("The game refused to destroy " .. tostring(item.link) .. ".")
	end
	Refresh()
end

-- Destroys the next allowed grey; called from a click. Returns true when it tried.
function Junk.DestroyNext()
	if pending then
		ns.Print("Still checking the last destroy; click again in a moment.")
		return false
	end
	if not C_Container or not C_Container.PickupContainerItem or not DeleteCursorItem then
		ns.Print("This client does not offer what is needed to destroy items from an addon.")
		return false
	end
	if ns.Call(GetCursorInfo) ~= nil then
		return false -- the player is holding something; never touch the cursor then
	end
	local item = NextCandidate()
	if not item then
		ns.Print("No grey items from a dungeon left to destroy.")
		Refresh()
		return false
	end
	local tried = false
	pcall(C_Container.PickupContainerItem, item.bag, item.slot)
	local kind, id = ns.Call(GetCursorInfo)
	if kind == "item" and id == item.itemID then
		pcall(DeleteCursorItem)
		tried = true
	end
	-- Whatever happened, leave the cursor empty.
	if ns.Call(GetCursorInfo) ~= nil then
		pcall(ClearCursor)
	end
	if not tried then
		Refresh()
		return false
	end

	-- The bags catch up a moment later: only then is it known whether it went.
	local mine = { item = item }
	pending = mine
	if not listening then
		listening = true
		ns.On("BAG_UPDATE_DELAYED", function()
			Look(false)
		end)
	end
	for i, seconds in ipairs(LOOKS) do
		ns.After(seconds, function()
			if pending == mine then
				Look(i == #LOOKS)
			end
		end)
	end
	return true
end
