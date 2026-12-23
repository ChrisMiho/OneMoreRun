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

-- Spring and Approach work in copper (the tip's gold, the plot's lo / hi): not for 0..1 values.
-- Spring for the graph's live tip: overshoots once, then settles. Semi-implicit
-- Euler (velocity first, then position). dt is clamped to 1/30 so a loading hitch
-- cannot make it diverge. Returns pos, vel, settled; when settled it returns the
-- target exactly with zero velocity, so callers can stop ticking.
local SPRING_STIFFNESS, SPRING_DAMPING, SPRING_MAX_DT = 180, 13, 1 / 30
function Anim.Spring(pos, vel, target, dt)
	dt = math.min(dt, SPRING_MAX_DT)
	local force = -SPRING_STIFFNESS * (pos - target) - SPRING_DAMPING * vel
	vel = vel + force * dt
	pos = pos + vel * dt
	local eps = math.max(1, math.abs(target) * 0.001)
	if math.abs(target - pos) <= eps and math.abs(vel) <= eps then
		return target, 0, true
	end
	return pos, vel, false
end

-- Copper units (the plot's lo / hi), like Spring: not for 0..1 values.
-- Exponential approach, frame-rate independent: each call closes min(1, dt*rate)
-- of the gap. Returns target once within eps of it, eps = max(1, |target| * 0.001)
-- (the same tolerance as Spring, so a target of 0 still settles). Rate for scale.
Anim.SCALE_RATE = 7
function Anim.Approach(cur, target, dt, rate)
	local v = cur + (target - cur) * math.min(1, dt * rate)
	local eps = math.max(1, math.abs(target) * 0.001)
	if math.abs(target - v) <= eps then
		return target
	end
	return v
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
-- The chart calls this per fill column, so the two colours are made once and reset
-- with SetRGBA (SetGradient copies them; Leatrix Maps reuses its pair the same way).
local gradFrom, gradTo
function Anim.Gradient(texture, orientation, c1, c2)
	texture:SetColorTexture(1, 1, 1, 1)
	if texture.SetGradient and CreateColor then
		if not gradFrom then
			gradFrom, gradTo = CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0)
		end
		gradFrom:SetRGBA(c1[1], c1[2], c1[3], c1[4] or 1)
		gradTo:SetRGBA(c2[1], c2[2], c2[3], c2[4] or 1)
		if pcall(texture.SetGradient, texture, orientation, gradFrom, gradTo) then return end
	end
	if texture.SetGradientAlpha and pcall(texture.SetGradientAlpha, texture, orientation,
		c1[1], c1[2], c1[3], c1[4] or 1, c2[1], c2[2], c2[3], c2[4] or 1) then
		return
	end
	texture:SetColorTexture(c2[1], c2[2], c2[3], c2[4] or 1)
end
