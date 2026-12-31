local Text = dofile("scripts/standin/text.lua")

describe("Stand-in text", function()
	describe("Width", function()
		it("is zero for nothing", function()
			assert.are.equal(0, Text.Width("", 12))
		end)

		it("follows the font's glyph widths", function()
			assert.is_true(Text.Width("W", 12) > Text.Width("i", 12))
		end)

		it("scales with the size", function()
			assert.are.near(2 * Text.Width("abc", 12), Text.Width("abc", 24), 0.01)
		end)

		it("gives colour codes no width", function()
			assert.are.equal(Text.Width("Red", 12), Text.Width("|cffff0000Red|r", 12))
		end)

		it("counts a doubled bar as one bar", function()
			assert.are.equal(Text.Width("a|b", 12), Text.Width("a||b", 12))
		end)

		it("adds a texture's size", function()
			assert.are.near(Text.Width("3", 12) + 14, Text.Width("|TInterface\\X:14|t3", 12), 0.01)
		end)

		it("is the widest line of several", function()
			assert.are.equal(Text.Width("WWW", 12), Text.Width("i|nWWW\ni", 12))
		end)

		it("decodes UTF-8, and measures a missing glyph as ?", function()
			local font = dofile("scripts/standin/font/widths.lua")
			local unit = 12 / font.unitsPerEm
			assert.are.near(font.adv[0xB7] * unit, Text.Width("\194\183", 12), 1e-9)
			assert.are.near(font.adv[0x2026] * unit, Text.Width("\226\128\166", 12), 1e-9)
			assert.are.equal(Text.Width("?", 12), Text.Width("\228\184\173", 12))
		end)
	end)

	it("measures a stray or truncated UTF-8 byte as ?", function()
		assert.are.equal(Text.Width("?", 12), Text.Width("\195", 12))
		assert.are.equal(Text.Width("?", 12), Text.Width("\183", 12))
	end)

	describe("Parse", function()
		it("splits runs by colour", function()
			local runs = Text.Parse("|cffffd100Stackin'|r hi")
			assert.are.equal(2, #runs)
			assert.are.equal("Stackin'", runs[1].text)
			assert.are.same({ 1, 209 / 255, 0 }, runs[1].color)
			assert.are.equal(" hi", runs[2].text)
			assert.is_nil(runs[2].color)
		end)

		it("gives a texture its own run", function()
			local runs = Text.Parse("|TInterface\\X:14|t 3")
			assert.are.equal("Interface\\X", runs[1].texture)
			assert.are.equal(14, runs[1].size)
			assert.are.equal(" 3", runs[2].text)
		end)

		it("reads |n as a newline and || as a bar", function()
			local runs = Text.Parse("a|nb||n")
			assert.are.equal(1, #runs)
			assert.are.equal("a\nb|n", runs[1].text)
		end)
	end)

	describe("Lines", function()
		it("wraps at spaces", function()
			assert.are.same({ "one two", "three" },
				Text.Lines("one two three", 12, Text.Width("one two", 12), true))
		end)

		it("splits on newlines without wrapping", function()
			assert.are.same({ "a", "b" }, Text.Lines("a|nb", 12, 999, false))
			assert.are.same({ "a", "", "b" }, Text.Lines("a\n\nb", 12, 999, false))
			assert.are.same({ "one two" }, Text.Lines("one two", 12, 1, false))
		end)

		it("keeps a long word whole", function()
			assert.are.same({ "a", "enormous", "b" }, Text.Lines("a enormous b", 12, 1, true))
		end)

		it("never wraps a code with no width onto a line of its own", function()
			assert.are.same({ "one two |r" },
				Text.Lines("one two |r", 12, Text.Width("one two", 12), true))
		end)

		it("re-opens the colour on each new line", function()
			assert.are.same({ "|cffff0000one", "|cffff0000two|r", "three" },
				Text.Lines("|cffff0000one two|r three", 12, 1, true))
			assert.are.same({ "|cffff0000a", "|cffff0000b" }, Text.Lines("|cffff0000a|nb", 12, 999, false))
		end)
	end)

	it("draws an item link as its name only", function()
		local link = "|cffffffff|Hitem:6948::::::::|h[Hearthstone]|h|r"
		assert.are.same({ { text = "[Hearthstone]", color = { 1, 1, 1 } } }, Text.Parse(link))
		assert.are.equal(Text.Width("[Hearthstone]", 12), Text.Width(link, 12))
		assert.are.same({ link }, Text.Lines(link, 12, 999, true))
	end)

	it("cuts a string too wide for its line with three dots inside the width", function()
		local long = "Dec 28 20:51, Maraudon, 3 runs"
		assert.are.equal(long, Text.Truncate(long, 11, Text.Width(long, 11)))
		local cut = Text.Truncate(long, 11, 80)
		assert.are.equal("...", cut:sub(-3))
		assert.are.equal(long:sub(1, #cut - 3), cut:sub(1, -4))
		assert.is_true(Text.Width(cut, 11) <= 80)
		-- As much as fits: one more letter would not.
		assert.is_true(Text.Width(long:sub(1, #cut - 2) .. "...", 11) > 80)
	end)

	it("keeps colour codes when it cuts", function()
		local cut = Text.Truncate("|cffff0000Blade of Eternal Darkness|r", 11, 70)
		assert.are.equal("|cffff0000", cut:sub(1, 10))
		assert.are.equal("...", cut:sub(-3))
		assert.are.same({ 1, 0, 0 }, Text.Parse(cut)[1].color)
		assert.is_true(Text.Width(cut, 11) <= 70)
	end)

	it("names a font file that exists", function()
		local file = io.open(Text.FONT_FILE, "rb")
		assert.is_not_nil(file)
		file:close()
		assert.are.equal(1, Text.LINE)
	end)
end)
