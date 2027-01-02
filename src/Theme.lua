local _, ns = ...

-- The three colour themes. Every frame takes its colours from the active theme,
-- so the panel and the window can be repainted by switching the key. The hex
-- values are the design's (docs/superpowers/specs/2026-12-17-ui-redesign-design.md,
-- "Themes" and the Mining colours), except the source colours: Mobs and Mining were
-- changed after play showed Mobs beside Skinning, and Mining beside "other" (the
-- muted colour), could not be told apart. A test keeps every source distinct.
-- No game calls: the faction is passed in.

local Theme = {}
ns.Theme = Theme

Theme.ORDER = { "neutral", "horde", "alliance" }
Theme.LABELS = { neutral = "Maraudon Crystal", horde = "Horde", alliance = "Alliance" }

local HEX = {
	neutral = {
		bg = "0F0B14", panel = "1B1424", accent = "9B6BD6", accent2 = "5FD38D",
		text = "F2EEF7", muted = "A79BB8", pos = "5FD38D", neg = "E5534B",
		heatCool = "4C6FA8", heatHot = "FF3B30",
		hdr1 = "2A1B3D", hdr2 = "0F0B14",
		bar = { boss = "C77DFF", mob = "6FA8FF", skin = "C98A4B", herb = "5FD38D", mine = "E0E4EA", coin = "FFD100",
			pick = "FF6F91", box = "4FD6D6",
			place1 = "C77DFF", place2 = "6FA8FF", place3 = "5FD38D", place4 = "FFB347" },
		-- A gem icon; the drawing code gives it a round mask.
		crest = { texture = "Interface\\Icons\\INV_Misc_Gem_Amethyst_02", coords = { 0.07, 0.93, 0.07, 0.93 } },
	},
	horde = {
		bg = "140808", panel = "24100E", accent = "B3261E", accent2 = "D9A441",
		text = "F5ECE4", muted = "B8A396", pos = "7BD35F", neg = "FF5A4A",
		heatCool = "4F7A96", heatHot = "FF3B28",
		hdr1 = "3A0E0B", hdr2 = "140808",
		bar = { boss = "E04A3A", mob = "5FA8D3", skin = "C98A4B", herb = "8FD35F", mine = "E0E4EA", coin = "FFD100",
			pick = "D45FD3", box = "6E6EFF",
			place1 = "E04A3A", place2 = "D9A441", place3 = "5FA8D3", place4 = "8FD35F" },
		-- The emblem sits in the top left of a 64 x 64 texture.
		crest = { texture = "Interface\\TargetingFrame\\UI-PVP-Horde", coords = { 7 / 64, 36 / 64, 1 / 64, 36 / 64 } },
	},
	alliance = {
		bg = "080C16", panel = "0F1729", accent = "3D6FD9", accent2 = "E8C766",
		text = "EEF2FA", muted = "98A6BF", pos = "5FD3A0", neg = "E5534B",
		heatCool = "3D6FA8", heatHot = "FF453A",
		hdr1 = "13234A", hdr2 = "080C16",
		bar = { boss = "5A8CFF", mob = "D9739A", skin = "C98A4B", herb = "5FD3A0", mine = "E0E4EA", coin = "FFD100",
			pick = "FF5A4A", box = "B46EFF",
			place1 = "5A8CFF", place2 = "E8C766", place3 = "5FD3A0", place4 = "D9739A" },
		crest = { texture = "Interface\\TargetingFrame\\UI-PVP-Alliance", coords = { 7 / 64, 36 / 64, 1 / 64, 36 / 64 } },
	},
}

-- The loot bar's other flavors (src/Flavor.lua), the same in every theme: what kind
-- of thing an item is, and where it sells. Leather, herbs and ore take the theme's
-- skinning, herbalism and mining colours; junk and "everything else" the muted one.
local FLAVOUR = {
	weapon = "E5534B", armor = "7C8CFF", jewel = "F29BFF", cloth = "F2E3C2", cook = "FF9F45", potion = "3FD0C9",
	recipe = "B9E05A", ah = "5FD38D", vendor = "C9A66B",
}
local ALIAS = { leather = "skin", herbs = "herb", ore = "mine" }

-- "FFD100" -> 1, 0.82, 0
function Theme.Hex(hex)
	return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

local function Colour(hex)
	return { Theme.Hex(hex) }
end

local cache = {}

-- The theme's colours, each { r, g, b } in 0..1: bg, panel, accent, accent2, text,
-- muted, pos, neg, hdr1 / hdr2 (header gradient), heatCool / heatHot (the ends of
-- the heat view), bar[source key] for each of
-- Stats.BUCKETS ("other" is the muted colour) and for the loot bar's other flavors
-- (every Data.TYPES key, "ah", "vendor", "rest"), bar.place1 .. place4 (the by-place
-- view), money.gold / silver / copper, and
-- crest = { texture, coords = { left, right, top, bottom } }.
function Theme.Get(key)
	if cache[key] then
		return cache[key]
	end
	local hex = HEX[key] or HEX.neutral
	local t = { bar = {}, money = {}, crest = hex.crest }
	for _, role in ipairs({ "bg", "panel", "accent", "accent2", "text", "muted", "pos", "neg", "hdr1", "hdr2", "heatCool",
		"heatHot" }) do
		t[role] = Colour(hex[role])
	end
	for source, value in pairs(hex.bar) do
		t.bar[source] = Colour(value)
	end
	t.bar.other = t.muted
	for segment, value in pairs(FLAVOUR) do
		t.bar[segment] = Colour(value)
	end
	for segment, source in pairs(ALIAS) do
		t.bar[segment] = t.bar[source]
	end
	t.bar.junk, t.bar.rest = t.muted, t.muted
	-- The same in every theme (ns.COIN_HEX, src/Util.lua).
	for coin, value in pairs(ns.COIN_HEX) do
		t.money[coin] = Colour(value)
	end
	cache[key] = t
	return t
end

-- The theme to use: the one chosen in settings (db.hud.theme), else the
-- player's faction ("Horde" / "Alliance", from UnitFactionGroup), else neutral.
function Theme.Key(db, faction)
	local chosen = db.hud and db.hud.theme
	if chosen and HEX[chosen] then
		return chosen
	end
	if faction == "Horde" then
		return "horde"
	elseif faction == "Alliance" then
		return "alliance"
	end
	return "neutral"
end
