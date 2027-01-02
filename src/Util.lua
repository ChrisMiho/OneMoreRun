local addonName, ns = ...

-- Shared helpers. Values this client hands an addon may be "secret": they throw
-- when compared, indexed or concatenated. Anything read from the game goes
-- through Plain or Call before it is used or saved.

ns.name = addonName
-- The addon's name as players read it, in chat, titles and shared lines. The
-- one place to change when the addon is renamed (the folder name, which media
-- paths need, is `addonName`).
ns.TITLE = "Stackin'"

local issecret = issecretvalue

local function Plain(value, fallback)
	if issecret and issecret(value) then
		return fallback
	end
	return value
end
ns.Plain = Plain

-- Calls a game function that may not exist or may throw; up to four plain results.
function ns.Call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b, c, d = pcall(fn, ...)
	if not ok then
		return nil
	end
	return Plain(a), Plain(b), Plain(c), Plain(d)
end

function ns.Now()
	local now = ns.Call(GetServerTime)
	if type(now) == "number" then
		return now
	end
	return time()
end

-- Marks the saved data as changed, for the caches that read it (src/Stats.lua):
-- db.rev counts every change to the runs, the open run, sessions, blocks or what
-- was learned; db.closedRev only changes to the closed ones (db.runs, db.worldRuns),
-- which the costly all-time sums are built from. Every writer of those calls
-- this: the Run.* mutators do it for themselves (end of src/Run.lua).
function ns.Changed(db, closed)
	if type(db) ~= "table" then
		return
	end
	db.rev = (db.rev or 0) + 1
	if closed then
		db.closedRev = (db.closedRev or 0) + 1
	end
end

-- Item lookups. Forever moved these under C_Item and dropped some of the old globals
-- (GetItemIcon is gone: calling it threw in the Kit tab), so every file asks here.
-- Like ns.Call (resolved at each call, protected, secret values made plain), but
-- every value comes back: GetItemInfo's useful ones go past ns.Call's four.
-- Nothing comes back when the client has neither or the lookup throws.
local function plainAll(ok, ...)
	if not ok then
		return
	end
	local n = select("#", ...)
	local out = { ... }
	for i = 1, n do
		out[i] = Plain(out[i])
	end
	return unpack(out, 1, n)
end

function ns.ItemInfo(item)
	local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if get then
		return plainAll(pcall(get, item))
	end
end

function ns.ItemIcon(id)
	local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
	if get then
		return (plainAll(pcall(get, id)))
	end
end

function ns.Version()
	local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	local version = ns.Call(getMeta, addonName, "Version")
	-- The packager fills the version in at release time; a raw checkout has the token.
	if type(version) ~= "string" or version:find("@", 1, true) then
		return "dev"
	end
	return version
end

--------------------------------------------------------------------------
-- Text
--------------------------------------------------------------------------

function ns.Duration(seconds)
	if type(seconds) ~= "number" or seconds < 0 then
		return "-"
	end
	seconds = math.floor(seconds + 0.5)
	if seconds >= 3600 then
		return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
	end
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- The usual gold / silver / copper colours, the same in every theme. The one
-- place they are set: src/Theme.lua takes them from here for its money colours.
ns.COIN_HEX = { gold = "FFD100", silver = "C7C7CF", copper = "EDA55F" }

local PLAIN = { g = "%s", s = "%s", c = "%s" }
local COLOURED = {
	g = "|cff" .. ns.COIN_HEX.gold:lower() .. "%s|r",
	s = "|cff" .. ns.COIN_HEX.silver:lower() .. "%s|r",
	c = "|cff" .. ns.COIN_HEX.copper:lower() .. "%s|r",
}

local function Coins(copper, wrap)
	if type(copper) ~= "number" then
		return "-"
	end
	local sign = copper < 0 and "-" or ""
	copper = math.floor(math.abs(copper) + 0.5)
	local gold = math.floor(copper / 10000)
	local silver = math.floor(copper % 10000 / 100)
	local rest = copper % 100
	if gold > 0 then
		return sign .. wrap.g:format(gold .. "g") .. " " .. wrap.s:format(string.format("%02ds", silver))
	elseif silver > 0 then
		return sign .. wrap.s:format(silver .. "s") .. " " .. wrap.c:format(string.format("%02dc", rest))
	end
	return sign .. wrap.c:format(rest .. "c")
end

-- Copper as "12g 34s". Copper is dropped once there is gold, to keep it short.
function ns.Coins(copper)
	return Coins(copper, PLAIN)
end

-- Coins with the usual gold / silver / copper colours.
function ns.Money(copper)
	return Coins(copper, COLOURED)
end

-- Money as the panel shows it: 100g+ gold only, 1g+ gold and silver, else silver and copper.
-- opts.colour: wrap only the g / s / c letters.
function ns.Gold(copper, opts)
	if type(copper) ~= "number" then
		return "-"
	end
	local wrap = opts and opts.colour and COLOURED or PLAIN
	local sign = copper < 0 and "-" or ""
	copper = math.floor(math.abs(copper) + 0.5)
	local gold = math.floor(copper / 10000)
	local silver = math.floor(copper % 10000 / 100)
	if gold >= 100 then
		return sign .. gold .. wrap.g:format("g")
	elseif gold > 0 then
		return sign .. gold .. wrap.g:format("g") .. " " .. string.format("%02d", silver) .. wrap.s:format("s")
	elseif silver > 0 then
		return sign .. silver .. wrap.s:format("s") .. " " .. string.format("%02d", copper % 100) .. wrap.c:format("c")
	end
	return sign .. copper .. wrap.c:format("c")
end

-- The most a typed amount can be: 999g 99s.
ns.MAX_AMOUNT = 9999900

-- A gold and a silver amount typed into the settings, as copper; nil when either
-- is not a whole number or both are empty (an empty one counts as 0). Silver past
-- 99 carries into gold; the total is clamped to ns.MAX_AMOUNT.
function ns.ParseAmount(goldText, silverText)
	local function Read(text)
		text = type(text) == "string" and text:match("^%s*(.-)%s*$") or ""
		if text == "" then
			return 0, true
		end
		if not text:match("^%d+$") then
			return nil
		end
		-- Long digit strings would lose precision; anything this long is clamped anyway.
		if #text > 9 then
			return ns.MAX_AMOUNT, false
		end
		return tonumber(text), false
	end
	local gold, noGold = Read(goldText)
	local silver, noSilver = Read(silverText)
	if not gold or not silver or (noGold and noSilver) then
		return nil
	end
	return math.min(gold * 10000 + silver * 100, ns.MAX_AMOUNT)
end

-- A time difference with its sign, "-0:12" or "+1:03" (ASCII: the game font has no minus sign).
function ns.Signed(seconds)
	if type(seconds) ~= "number" then
		return "-"
	end
	local text = ns.Duration(math.abs(seconds))
	return (seconds < 0 and "-" or "+") .. text
end

-- A ratio (new / old - 1) as a signed whole percent, "+6%" or "-12%".
function ns.Pct(ratio)
	if type(ratio) ~= "number" then
		return "-"
	end
	local value = math.floor(math.abs(ratio) * 100 + 0.5)
	return (ratio < 0 and value > 0 and "-" or "+") .. value .. "%"
end

-- "1 run", "3 runs"
function ns.Count(n, noun)
	return n .. " " .. noun .. (n == 1 and "" or "s")
end

function ns.Print(text)
	print("|cffffd100" .. ns.TITLE .. "|r " .. tostring(text))
end

-- Tracking notes. Always kept in the saved file (the last LOG_SIZE of them), so
-- what happened in a run can be read afterwards; printed only with /stackin debug.
local LOG_SIZE = 400

function ns.Debug(...)
	local db = ns.db
	if not db then
		return
	end
	if type(db.log) == "table" then
		local parts = {}
		for i = 1, select("#", ...) do
			parts[i] = tostring((select(i, ...)))
		end
		db.log[#db.log + 1] = date("%H:%M:%S ") .. table.concat(parts, " ")
		if #db.log > LOG_SIZE then
			table.remove(db.log, 1)
		end
	end
	if db.debug then
		print("|cff888888" .. ns.TITLE .. "|r", ...) -- grey: a note, not a player message
	end
end

--------------------------------------------------------------------------
-- Parsing what the game says
--------------------------------------------------------------------------

local patterns = {}

-- "%2$s loots %1$s" -> a Lua pattern and which argument each capture is.
local function FormatPattern(fmt)
	local cached = patterns[fmt]
	if cached then
		return cached[1], cached[2]
	end
	local out, order, i, n = {}, {}, 1, 0
	while i <= #fmt do
		local pos, kind = fmt:match("^%%(%d+)%$([sd])", i)
		local len
		if pos then
			len = #pos + 3
		else
			kind = fmt:match("^%%([sd])", i)
			len = 2
		end
		if kind then
			n = n + 1
			order[n] = tonumber(pos) or n
			out[#out + 1] = kind == "d" and "(%-?%d+)" or "(.-)"
			i = i + len
		else
			local c = fmt:sub(i, i)
			out[#out + 1] = (c:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
			i = i + 1
		end
	end
	local pattern = "^" .. table.concat(out) .. "$"
	patterns[fmt] = { pattern, order }
	return pattern, order
end

-- The arguments `text` was formatted with, in argument order, or nil.
function ns.MatchFormat(text, fmt)
	if type(text) ~= "string" or type(fmt) ~= "string" or fmt == "" then
		return nil
	end
	local pattern, order = FormatPattern(fmt)
	local found = { text:match(pattern) }
	if #found == 0 or #found ~= #order then
		return nil
	end
	local args = {}
	for i, position in ipairs(order) do
		args[position] = found[i]
	end
	return unpack(args, 1, #order)
end

-- The item link and count from one of the player's own loot lines, or nil.
-- `multiple` and `single` are the client's LOOT_ITEM_SELF_MULTIPLE / LOOT_ITEM_SELF.
function ns.ParseLoot(text, multiple, single)
	-- Multiple first: the single format also matches "[Item]x3".
	local link, count = ns.MatchFormat(text, multiple)
	if link then
		return link, tonumber(count) or 1
	end
	link = ns.MatchFormat(text, single)
	if link then
		return link, 1
	end
	return nil
end

function ns.ItemID(link)
	if type(link) ~= "string" then
		return nil
	end
	return tonumber(link:match("item:(%d+)"))
end

-- "Creature-0-4372-349-1234-13596-00004A2B3C" -> 13596
function ns.NpcID(guid)
	if type(guid) ~= "string" then
		return nil
	end
	-- Lenient about the middle fields: only the kind and the sixth field matter.
	local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)")
	if kind == "Creature" or kind == "Vehicle" then
		return tonumber(id)
	end
	return nil
end

-- The instance copy a creature GUID belongs to: its fifth field (the zone's
-- unique id), which changes when the instance is reset. nil for anything that
-- is not a creature. NovaInstanceTracker reads the same field for the same reason.
function ns.CopyID(guid)
	if type(guid) ~= "string" then
		return nil
	end
	-- A spell cast's GUID ("Cast-3-server-map-copy-spell-...") has the copy where a
	-- creature's does; Nova Instance Tracker reads it from casts the same way.
	-- Also returns the map (instance) id, the fourth field, to check the GUID is
	-- from the dungeon the run is in.
	local kind, map, copy = guid:match("^(%a+)%-[^-]*%-[^-]*%-([^-]*)%-([^-]*)%-%d+")
	if (kind == "Creature" or kind == "Vehicle" or kind == "Cast") and copy ~= "" and copy ~= "0" then
		return copy, tonumber(map)
	end
	return nil
end

--------------------------------------------------------------------------
-- Events and timers
--------------------------------------------------------------------------

local handlers = {}
local reported = {}
local frame

-- Runs fn; an error is told once in chat (and kept in the log, to read after a
-- reload) instead of breaking the game's UI. Returns false when fn threw.
-- Use it wherever one failure would stop the rest: each entry of a list of drawers
-- or listeners, each part of a repaint, each click and slash command.
function ns.Protect(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok and not reported[tostring(err)] then
		reported[tostring(err)] = true
		ns.Print("error: " .. tostring(err))
		ns.Debug("error", err)
	end
	return ok
end

-- Sets target's OnUpdate to fn(target, dt), protected. One that throws would throw
-- again every frame, so after an error it is taken off. A nil fn clears it.
function ns.OnUpdate(target, fn)
	if not fn then
		target:SetScript("OnUpdate", nil)
		return
	end
	target:SetScript("OnUpdate", function(self, dt)
		if not ns.Protect(fn, self, dt) then
			self:SetScript("OnUpdate", nil)
		end
	end)
end

-- fn(...) on `event`. An event this client does not know is skipped quietly.
function ns.On(event, fn)
	if not frame then
		frame = CreateFrame("Frame")
		frame:SetScript("OnEvent", function(_, name, ...)
			local list = handlers[name]
			for i = 1, #list do
				ns.Protect(list[i], ...)
			end
		end)
	end
	if not handlers[event] then
		if not pcall(frame.RegisterEvent, frame, event) then
			ns.missingEvents = ns.missingEvents or {}
			ns.missingEvents[#ns.missingEvents + 1] = event
			return false
		end
		handlers[event] = {}
	end
	local list = handlers[event]
	list[#list + 1] = fn
	return true
end

-- fn(...) on `event` for `unit` only (e.g. "player"), so the game does not wake
-- the addon for every unit's casts. Each call gets its own frame. Where
-- RegisterUnitEvent is missing or refuses, it listens to every unit and drops
-- the others itself. Seen working on Forever: BetterBlizzFrames registers
-- UNIT_SPELLCAST_SUCCEEDED for "player" this way.
function ns.OnUnit(event, unit, fn)
	local own = CreateFrame("Frame")
	local filter = false
	if not (own.RegisterUnitEvent and pcall(own.RegisterUnitEvent, own, event, unit)) then
		if not pcall(own.RegisterEvent, own, event) then
			ns.missingEvents = ns.missingEvents or {}
			ns.missingEvents[#ns.missingEvents + 1] = event
			return false
		end
		filter = true
	end
	own:SetScript("OnEvent", function(_, _, first, ...)
		if filter and ns.Plain(first) ~= unit then
			return
		end
		ns.Protect(fn, first, ...)
	end)
	return true
end

function ns.After(seconds, fn)
	C_Timer.After(seconds, function()
		ns.Protect(fn)
	end)
end
