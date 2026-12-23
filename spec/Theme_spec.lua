describe("Theme", function()
	local ns, Theme

	before_each(function()
		ns = LoadModel()
		Theme = ns.Theme
	end)

	it("follows the faction until a theme is chosen", function()
		assert.equal("horde", Theme.Key({ hud = {} }, "Horde"))
		assert.equal("alliance", Theme.Key({ hud = {} }, "Alliance"))
		assert.equal("neutral", Theme.Key({ hud = {} }, nil))
		assert.equal("neutral", Theme.Key({ hud = { theme = "neutral" } }, "Horde"))
		assert.equal("horde", Theme.Key({ hud = { theme = "bogus" } }, "Horde"))
		assert.equal("neutral", Theme.Key({}, nil))
	end)

	it("has every colour in every theme", function()
		for _, key in ipairs(Theme.ORDER) do
			local t = Theme.Get(key)
			for _, k in ipairs({ "bg", "panel", "accent", "accent2", "text", "muted", "pos", "neg", "hdr1", "hdr2" }) do
				assert.is_number(t[k][1], key .. "." .. k)
			end
			for _, k in ipairs(ns.Stats.BUCKETS) do assert.is_table(t.bar[k], key .. ".bar." .. k) end
			assert.is_string(t.crest.texture)
			assert.equal(4, #t.crest.coords)
			assert.is_string(Theme.LABELS[key])
		end
	end)

	it("has a colour for every segment of the loot bar's flavors, the new ones distinct", function()
		for _, key in ipairs(Theme.ORDER) do
			local t, seen = Theme.Get(key), {}
			for _, k in ipairs(ns.Data.TYPES) do assert.is_table(t.bar[k], key .. ".bar." .. k) end
			for _, k in ipairs({ "ah", "vendor", "rest" }) do assert.is_table(t.bar[k], key .. ".bar." .. k) end
			for _, k in ipairs({ "weapon", "armor", "jewel", "cloth", "cook", "potion", "recipe", "ah", "vendor" }) do
				local hex = table.concat(t.bar[k], ",")
				assert.is_nil(seen[hex], key .. ": " .. k .. " matches " .. tostring(seen[hex]))
				seen[hex] = k
			end
			assert.equal(t.bar.skin, t.bar.leather)
			assert.equal(t.bar.herb, t.bar.herbs)
			assert.equal(t.bar.mine, t.bar.ore)
		end
	end)

	it("converts hex to 0..1 colour", function()
		local r, g, b = Theme.Hex("FFD100")
		assert.equal(1, r)
		assert.near(0.819, g, 0.001)
		assert.equal(0, b)
	end)

	it("takes its values from the spec, other in the muted colour", function()
		local t = Theme.Get("horde")
		assert.same({ Theme.Hex("B3261E") }, t.accent)
		assert.same({ Theme.Hex("E0E4EA") }, t.bar.mine)
		assert.same(t.muted, t.bar.other)
		assert.same({ Theme.Hex("FFD100") }, t.money.gold)
	end)
it("keeps every source colour apart from the others, so the legend can be read", function()
		for _, key in ipairs(Theme.ORDER) do
			local bar = Theme.Get(key).bar
			for i, a in ipairs(ns.Stats.BUCKETS) do
				for j = i + 1, #ns.Stats.BUCKETS do
					local b = ns.Stats.BUCKETS[j]
					local p, q = bar[a], bar[b]
					local d = math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2)
					assert.is_true(d >= 0.25, key .. ": " .. a .. " and " .. b .. " are too alike")
				end
			end
		end
	end)
end)
