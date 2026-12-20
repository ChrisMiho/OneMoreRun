local _, ns = ...

-- Animation helpers for the panel (src/UI.lua, src/Window.lua).
--
-- Two halves. The top half is pure (easing, and merging a fast-loot burst into one
-- floating chip) so it runs in tests. The bottom half builds frames and
-- AnimationGroups, but only on first use: nothing is created when this file loads.
-- With "reduce motion" on (ns.db.hud.reduceMotion), motion is skipped and values
-- are set at once; colour flashes and toasts are kept, as the spec says.

local Anim = {}
ns.Anim = Anim

Anim.CHIP_GAP = 0.5

-- Cubic ease-out: fast start, slow finish. p is clamped to 0..1.
function Anim.EaseOut(p)
	if p <= 0 then return 0 end
	if p >= 1 then return 1 end
	local q = 1 - p
	return 1 - q * q * q
end

-- Fast loot empties a corpse in a burst of items. Rather than one chip each, the
-- first amount shows at once and the ones within CHIP_GAP of the last chip shown
-- are held and added up. `state` is a table the caller keeps.
local function take(state)
	local amount, key, best = state.held or 0, nil, -1
	for k, v in pairs(state.parts or {}) do
		if v > best then key, best = k, v end
	end
	state.held, state.parts = nil, nil
	return { amount = amount, key = key }
end

local function hold(state, amount, key)
	key = key or "other"
	state.held = (state.held or 0) + amount
	state.parts = state.parts or {}
	state.parts[key] = (state.parts[key] or 0) + amount
end

-- Returns { amount, key } to show now, or nil when the amount was held. A chip
-- shown after the gap carries anything held with it. `key` is the source of the
-- largest part.
function Anim.Merge(state, now, amount, key)
	hold(state, amount, key)
	if state.lastShown and now - state.lastShown < Anim.CHIP_GAP then
		return nil
	end
	state.lastShown = now
	return take(state)
end

-- Returns the held { amount, key } once the gap since the last chip has passed
-- (and counts it as a chip shown), else nil.
function Anim.Flush(state, now)
	if not state.held then return nil end
	if state.lastShown and now - state.lastShown < Anim.CHIP_GAP then return nil end
	state.lastShown = now
	return take(state)
end

-- Reads the setting each call so the Settings checkbox takes effect at once. A
-- missing db, hud or field means motion on.
function Anim.Reduced()
	local db = ns.db
	local hud = type(db) == "table" and db.hud
	return type(hud) == "table" and hud.reduceMotion == true
end

-- Game side from here on. Every call is guarded: a client that lacks a feature
-- gets the plain result, never an error in a loot handler.

-- One shared OnUpdate frame drives every number tween, made on the first Tween.
local driver
local tweens = {}

local function defaultFormat(v)
	return tostring(math.floor(v + 0.5))
end

local function advance(fs, t, now)
	local p = (now - t.start) / t.seconds
	if p >= 1 then
		tweens[fs] = nil
		fs:SetText(t.format(t.to))
	else
		fs:SetText(t.format(t.from + (t.to - t.from) * Anim.EaseOut(p)))
	end
end

-- Each tween protected: one that throws is dropped (it would throw every frame)
-- and the others keep counting.
local function step()
	local now = GetTime()
	for fs, t in pairs(tweens) do
		if not ns.Protect(advance, fs, t, now) then
			tweens[fs] = nil
		end
	end
	if next(tweens) == nil then driver:Hide() end
end

-- Counts a FontString from one value to another. A new tween on the same
-- FontString replaces the old one.
function Anim.Tween(fontString, from, to, seconds, format)
	format = format or defaultFormat
	if Anim.Reduced() or not seconds or seconds <= 0 or from == to then
		tweens[fontString] = nil
		fontString:SetText(format(to))
		return
	end
	if not driver then
		driver = CreateFrame("Frame")
		driver:SetScript("OnUpdate", step)
	end
	tweens[fontString] = { from = from, to = to, seconds = seconds, start = GetTime(), format = format }
	fontString:SetText(format(from))
	driver:Show()
end

-- Builds the group once and keeps it on the owner under `slot`. Returns the group,
-- or nil when the client refuses (the caller then does nothing).
local function group(owner, slot, build)
	if owner[slot] == nil then
		local ok, ag = pcall(function()
			local g = owner:CreateAnimationGroup()
			build(g)
			return g
		end)
		owner[slot] = ok and ag or false
	end
	return owner[slot] or nil
end

local function restart(ag)
	if ag:IsPlaying() then ag:Stop() end
	ag:Play()
end

-- Panel glow pulse on loot: dips and returns, 0.6 s. Off with reduce motion.
function Anim.Pulse(frame)
	if Anim.Reduced() then return end
	local ag = group(frame, "mfPulse", function(g)
		local down = g:CreateAnimation("Alpha")
		down:SetFromAlpha(1); down:SetToAlpha(0.55)
		down:SetDuration(0.3); down:SetOrder(1); down:SetSmoothing("OUT")
		local up = g:CreateAnimation("Alpha")
		up:SetFromAlpha(0.55); up:SetToAlpha(1)
		up:SetDuration(0.3); up:SetOrder(2); up:SetSmoothing("IN")
	end)
	if ag then restart(ag) end
end

-- Colour flash over a region (split chip: green ahead, red behind), 0.8 s. Kept
-- with reduce motion, since it carries information.
function Anim.Flash(region, r, g, b)
	region:SetColorTexture(r, g, b, 1)
	local ag = group(region, "mfFlash", function(grp)
		local a = grp:CreateAnimation("Alpha")
		a:SetFromAlpha(0.9); a:SetToAlpha(0)
		a:SetDuration(0.8); a:SetSmoothing("OUT")
		grp:SetToFinalAlpha(true)
	end)
	if ag then
		region:SetAlpha(0.9)
		restart(ag)
	end
end

-- Fades a frame in, sliding up by dy from below. Off with reduce motion (the
-- frame is just shown at full alpha).
function Anim.FadeIn(frame, seconds, dy)
	frame:SetAlpha(1)
	if Anim.Reduced() then return end
	local ag = group(frame, "mfFade", function(g)
		local fade = g:CreateAnimation("Alpha")
		fade:SetFromAlpha(0); fade:SetToAlpha(1)
		fade:SetOrder(2); fade:SetSmoothing("OUT")
		g:SetToFinalAlpha(true)
		-- Jump down at once, then slide back into place.
		local jump = g:CreateAnimation("Translation")
		jump:SetOrder(1); jump:SetOffset(0, -(dy or 0)); jump:SetDuration(0.001)
		local back = g:CreateAnimation("Translation")
		back:SetOrder(2); back:SetOffset(0, dy or 0); back:SetSmoothing("OUT")
		g.mfFade, g.mfBack = fade, back
	end)
	if not ag then return end
	ag.mfFade:SetDuration(seconds or 0.25)
	ag.mfBack:SetDuration(seconds or 0.25)
	restart(ag)
end

-- Vertical gradient from colour c1 to c2 ({ r, g, b, a } each). Tries SetGradient
-- with CreateColor, then SetGradientAlpha, then a flat c2.
function Anim.Gradient(texture, orientation, c1, c2)
	texture:SetColorTexture(1, 1, 1, 1)
	if texture.SetGradient and CreateColor then
		local from = CreateColor(c1[1], c1[2], c1[3], c1[4] or 1)
		local to = CreateColor(c2[1], c2[2], c2[3], c2[4] or 1)
		if pcall(texture.SetGradient, texture, orientation, from, to) then return end
	end
	if texture.SetGradientAlpha and pcall(texture.SetGradientAlpha, texture, orientation,
		c1[1], c1[2], c1[3], c1[4] or 1, c2[1], c2[2], c2[3], c2[4] or 1) then
		return
	end
	texture:SetColorTexture(c2[1], c2[2], c2[3], c2[4] or 1)
end
