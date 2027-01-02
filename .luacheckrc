std = "lua51"
max_line_length = 120
codes = true

exclude_files = {
	"Libs/",
	".release/",
	".lua/",      -- Lua installed by CI
	".luarocks/", -- LuaRocks installed by CI
	".luacheckrc",
	".claude/worktrees/",
	".superpowers/",
}

-- Globals this addon creates
globals = {
	"StackinDB",
	"SLASH_STACKIN1",
	"SLASH_STACKIN2",
	"SlashCmdList",
	"BINDING_HEADER_STACKIN",
	"BINDING_NAME_STACKIN_KIT",
}

-- WoW API this addon reads. Add each new API here as it is used, so a typo in
-- an API name fails lint instead of failing in game.
read_globals = {
	"Auctionator",
	"BANK_CONTAINER",
	"BankFrame",
	"C_Bank",
	"C_TooltipInfo",
	"EquipCursorItem",
	"Enum",
	"GetInventoryItemID",
	"GetNumQuestLeaderBoards",
	"GetNumQuestLogEntries",
	"GetQuestLogLeaderBoard",
	"GetQuestLogTitle",
	"ITEM_CONJURED",
	"KEYRING_CONTAINER",
	"NUM_BANKBAGSLOTS",
	"NUM_BAG_SLOTS",
	"NUM_TOTAL_EQUIPPED_BAG_SLOTS",
	"C_Container",
	"C_Map",
	"C_QuestLog",
	"C_Spell",
	"ClearCursor",
	"DeleteCursorItem",
	"GetCursorInfo",
	"GetCursorPosition",
	"InCombatLockdown",
	"PlaySoundFile",
	"C_AddOns",
	"C_Item",
	"C_Timer",
	"ChatFrame_OpenChat",
	"CreateColor",
	"CreateFrame",
	"GameTooltip",
	"GetAddOnMetadata",
	"GetInstanceInfo",
	"GetItemIcon",
	"GetItemInfo",
	"GetLootSlotLink",
	"GetLootSourceInfo",
	"GetLootRollItemLink",
	"GetMoney",
	"GetRealZoneText",
	"GetRepairAllCost",
	"hooksecurefunc",
	"RepairAllItems",
	"GetNumLootItems",
	"GetServerTime",
	"GetSpellInfo",
	"GetTime",
	"INSTANCE_RESET_SUCCESS",
	"ITEM_QUALITY_COLORS",
	"IsInGroup",
	"LOOT_ITEM_SELF",
	"LOOT_ITEM_SELF_MULTIPLE",
	"MenuUtil",
	"PlaySound",
	"ResetInstances",
	"STANDARD_TEXT_FONT",
	"TRANSFER_ABORT_TOO_MANY_INSTANCES",
	"UIParent",
	"UISpecialFrames",
	"UnitFactionGroup",
	"UnitIsDeadOrGhost",
	"UnitIsConnected",
	"UnitIsGroupLeader",
	"UnitName",
	"date",
	"issecretvalue",
	"time",
	"tinsert",
}

files["spec/"] = {
	std = "+busted",
	read_globals = { "LoadAddonFile", "LoadModel" },
}

files["spec/helper.lua"] = {
	globals = { "LoadAddonFile", "LoadModel" },
}

-- The stand-in game (scripts/standin/): plain Lua that fakes the client. Its fake
-- game globals live in an env table of its own, so it creates none in _G. world.lua
-- loads the addon into that table with setfenv, which std lua51 already allows.
files["scripts/standin/"] = {
	std = "lua51",
	globals = {},
}
