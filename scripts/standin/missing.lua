-- The globals (and "Kind:Method" widget methods) the addon asks for that the
-- stand-in leaves out on purpose, because a real client can lack them too. Any
-- other name in world.missing is a gap in the stand-in, and world:Errors() lists
-- it. Add a name only with a comment saying why the client may not have it.

return {
	-- The saved table, read once by LoadSaved before it exists: a first login,
	-- or a new install, has no StackinDB either. The demo fills it after.
	StackinDB = true,
	-- Bag addons the farm kit's button sits on when installed (src/FarmkitBank.lua):
	-- a player without them has neither global, and the button goes on the bank.
	Bagnon = true,
	BagBrother = true,
}
