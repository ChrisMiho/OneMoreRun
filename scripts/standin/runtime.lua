-- The stand-in game's time: the clock, C_Timer, running scripts, firing events and
-- playing animations. Nothing moves until a scene calls Advance, so the same scene
-- always renders the same image.
--
-- rt = Runtime.New(world), after Frames.New(world). It sets world.rt and puts
-- GetTime, time, GetServerTime, date and C_Timer in world.env, all in UTC (time of a
-- date table too), and a math whose random is seeded, so renders repeat exactly.
--   rt:SetTime(epoch), rt:Now()   the wall clock; GetTime only moves with Advance
--   rt:Advance(seconds, step)     step by step (1/30 s): due timers, then OnUpdate on
--                                 visible frames, then animations
--   rt:Fire(event, ...)           OnEvent on every frame registered for it
--   rt:Script(obj, name, ...)     obj's script and then its hooks
-- A timer or animation started during a step counts from the next one.
--
-- What the drawer reads: obj._anim = { alpha, scaleX, scaleY, dx, dy } on a target
-- with a playing animation group, nil otherwise.
--   alpha   nil, or what an Alpha animation shows: it REPLACES the object's own
--           _alpha (ancestors' alpha still applies), as in the client
--   scaleX, scaleY   multiply the object's size, each axis on its own
--   dx, dy  SetOffset's units, to the right and up
-- Playing never touches the object's own alpha; only SetToFinalAlpha writes the
-- end alpha into it (SetAlpha) when the group finishes.

local Runtime = {}

Runtime.SEED = 1337
local STEP = 1 / 30
local EPS = 1e-9

local function Smooth(kind, p)
	if kind == "IN" then
		return p * p
	elseif kind == "OUT" then
		return 1 - (1 - p) * (1 - p)
	elseif kind == "IN_OUT" then
		return p * p * (3 - 2 * p)
	end
	return p
end

local function Between(from, to, p)
	return from + (to - from) * p
end

-- Days from 1970-01-01 to year-month-01 (proleptic Gregorian, any month number).
local function DaysToMonth(year, month)
	year = year + math.floor((month - 1) / 12)
	month = (month - 1) % 12 + 1
	if month <= 2 then
		year = year - 1
	end
	local era = math.floor(year / 400)
	local yoe = year - era * 400
	local mp = (month + 9) % 12 -- March is 0
	local doy = math.floor((153 * mp + 2) / 5)
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

-- A calendar table as a UTC epoch, carrying over out-of-range fields.
function Runtime.Epoch(t)
	local days = DaysToMonth(t.year, t.month) + (t.day or 1) - 1
	return days * 86400 + (t.hour or 12) * 3600 + (t.min or 0) * 60 + (t.sec or 0)
end

function Runtime.New(world)
	local api = assert(world.frames, "standin: Frames.New(world) comes first")
	local env = world.env
	local rt = {}
	local elapsed, base = 0, 0 -- seconds advanced, and the epoch at elapsed 0
	local steps = 0
	local timers, made = {}, 0 -- pending, and how many were ever made
	local playing = {} -- animation groups, in the order they were played

	----------------------------------------------------------------------
	-- Scripts and events
	----------------------------------------------------------------------

	function rt.Script(_, obj, name, ...)
		if not obj._scripts then
			return
		end
		local script = obj._scripts[name]
		if script then
			script(obj, ...)
		end
		for _, hook in ipairs(obj._hooks[name] or {}) do
			hook(obj, ...)
		end
	end

	local function Wants(frame, event, unit)
		local filter = frame._events[event]
		if type(filter) ~= "table" then
			return filter
		end
		for _, wanted in ipairs(filter) do
			if wanted == unit then
				return true
			end
		end
	end

	function rt:Fire(event, ...)
		-- A copy: a handler may register or unregister while the event goes round.
		local frames = { unpack(api.events[event] or {}) }
		for _, frame in ipairs(frames) do
			if Wants(frame, event, (...)) then
				self:Script(frame, "OnEvent", event, ...)
			end
		end
	end

	----------------------------------------------------------------------
	-- Clock and timers
	----------------------------------------------------------------------

	function rt.SetTime(_, epoch)
		base = epoch - elapsed
	end

	function rt.Now()
		return base + elapsed
	end

	local function Time()
		return math.floor(base + elapsed + EPS)
	end

	env.GetServerTime = Time

	-- The addon's own math, whose random is seeded (Park-Miller, Runtime.SEED or
	-- world.seed), so sparks and the like land the same in every render.
	local seed = world.seed or Runtime.SEED
	local math_ = {}
	for name, fn in pairs(math) do
		math_[name] = fn
	end
	local function Next()
		seed = seed * 16807 % 2147483647
		return seed
	end
	function math_.random(m, n)
		local f = (Next() - 1) / 2147483646
		if m == nil then
			return f
		end
		if n == nil then
			m, n = 1, m
		end
		return m + math.floor(f * (n - m + 1))
	end
	function math_.randomseed(s)
		seed = math.floor(s or 0) % 2147483646 + 1
	end
	env.math = math_

	-- time() is now; time({ year, month, day, hour, min, sec }) is that date as
	-- UTC, to match date(). Fields out of range carry over as os.time's do (day 0
	-- is the last of the month before); hour defaults to 12, as in os.time.
	function env.time(t)
		if type(t) ~= "table" then
			return Time()
		end
		return Runtime.Epoch(t)
	end

	function env.GetTime()
		return elapsed
	end

	-- Always UTC, so an image never depends on the machine's timezone.
	function env.date(fmt, t)
		return os.date("!" .. (fmt or "%c"):gsub("^!", ""), t or Time())
	end

	local Timer = {}
	Timer.__index = Timer

	function Timer:Cancel()
		self.cancelled = true
	end

	local function Schedule(seconds, fn, interval, count)
		made = made + 1
		local timer = setmetatable({
			due = elapsed + seconds, seq = made, fn = fn, interval = interval, count = count,
		}, Timer)
		timers[#timers + 1] = timer
		return timer
	end

	env.C_Timer = {
		After = function(seconds, fn)
			-- The client passes an After callback nothing.
			Schedule(seconds, function() fn() end)
		end,
		NewTimer = function(seconds, fn)
			return Schedule(seconds, fn)
		end,
		NewTicker = function(seconds, fn, iterations)
			return Schedule(seconds, fn, seconds, iterations)
		end,
	}

	local function Sooner(a, b)
		if a.due ~= b.due then
			return a.due < b.due
		end
		return a.seq < b.seq
	end

	-- Takes the due timers out first, so one made by a callback waits a step.
	local function FireTimers()
		local due, waiting = {}, {}
		for _, timer in ipairs(timers) do
			local list = timer.due <= elapsed + EPS and due or waiting
			list[#list + 1] = timer
		end
		timers = waiting
		table.sort(due, Sooner)
		for _, timer in ipairs(due) do
			if not timer.cancelled then
				if timer.count then
					timer.count = timer.count - 1
				end
				if timer.interval and timer.count ~= 0 then
					-- At most once a step, however short the interval.
					timer.due = math.max(timer.due + timer.interval, elapsed)
					timers[#timers + 1] = timer
				end
				timer.fn(timer)
			end
		end
	end

	----------------------------------------------------------------------
	-- Animations
	----------------------------------------------------------------------

	-- Unknown methods read as nil and are recorded, as on frames.
	local function Meta(kind)
		local class = {}
		api.classes[kind] = class
		return class, {
			__index = function(_, key)
				local method = class[key]
				if method ~= nil then
					return method
				end
				if type(key) == "string" and key:match("^%u") then
					world.missing[kind .. ":" .. key] = true
				end
			end,
		}
	end

	local Group, groupMeta = Meta("AnimationGroup")
	local Anim, animMeta = Meta("Animation")
	local KINDS = { Alpha = true, Scale = true, Translation = true }

	-- When each order starts, and how long the whole group runs.
	local function Timeline(group)
		local length, orders = {}, {}
		for _, anim in ipairs(group._anims) do
			local order = anim._order
			if not length[order] then
				length[order] = 0
				orders[#orders + 1] = order
			end
			length[order] = math.max(length[order], anim._delay + anim._duration)
		end
		table.sort(orders)
		local start, total = {}, 0
		for _, order in ipairs(orders) do
			start[order] = total
			total = total + length[order]
		end
		return start, total, orders
	end

	-- What one group does to its target at time t.
	local function Sample(group, t)
		local start, _, orders = Timeline(group)
		local now = { scaleX = 1, scaleY = 1, dx = 0, dy = 0 }
		-- In order, so a later order's alpha takes over from an earlier one's.
		for _, order in ipairs(orders) do
			for _, anim in ipairs(group._anims) do
				local since = t - start[order] - anim._delay
				if anim._order == order and since >= -EPS then
					local p = 1
					if since < anim._duration - EPS then
						p = Smooth(anim._smoothing, math.max(0, since / anim._duration))
					end
					if anim._kind == "Alpha" then
						now.alpha = Between(anim._fromAlpha, anim._toAlpha, p)
					elseif anim._kind == "Scale" then
						local x = Between(anim._fromX, anim._toX, p)
						local y = Between(anim._fromY, anim._toY, p)
						now.scaleX, now.scaleY = now.scaleX * x, now.scaleY * y
					else
						now.dx = now.dx + anim._x * p
						now.dy = now.dy + anim._y * p
					end
				end
			end
		end
		return now
	end

	-- target._anim from every group playing on it; of two giving an alpha, the one
	-- played later wins.
	local function Compose(target)
		local anim
		for _, group in ipairs(playing) do
			if group._target == target then
				anim = anim or { scaleX = 1, scaleY = 1, dx = 0, dy = 0 }
				local now = group._now
				anim.alpha = now.alpha or anim.alpha
				anim.scaleX, anim.scaleY = anim.scaleX * now.scaleX, anim.scaleY * now.scaleY
				anim.dx, anim.dy = anim.dx + now.dx, anim.dy + now.dy
			end
		end
		target._anim = anim
	end

	-- Takes a group off; final is the alpha it leaves behind (SetToFinalAlpha).
	local function Remove(group, final)
		group._playing = false
		for i, other in ipairs(playing) do
			if other == group then
				table.remove(playing, i)
				break
			end
		end
		if final then
			group._target:SetAlpha(final)
		end
		Compose(group._target)
	end

	function Group:CreateAnimation(kind)
		assert(KINDS[kind], "standin: no animation kind " .. tostring(kind))
		local anim = setmetatable({
			_kind = kind, _order = 1, _duration = 0, _delay = 0,
			_fromAlpha = 1, _toAlpha = 1, _fromX = 1, _fromY = 1, _toX = 1, _toY = 1, _x = 0, _y = 0,
		}, animMeta)
		self._anims[#self._anims + 1] = anim
		return anim
	end

	function Group:Play()
		if self._playing then
			return
		end
		self._playing, self._time, self._started = true, 0, steps
		self._now = Sample(self, 0)
		playing[#playing + 1] = self
		Compose(self._target)
	end

	function Group:Stop()
		if self._playing then
			Remove(self)
		end
	end

	function Group:IsPlaying()
		return self._playing
	end

	function Group:SetLooping(looping)
		self._looping = looping
	end

	function Group:SetToFinalAlpha(toFinal)
		self._toFinal = toFinal
	end

	function Group:SetScript(name, script)
		self._scripts[name] = script
	end

	function Anim:SetDuration(seconds)
		self._duration = seconds
	end

	function Anim:SetOrder(order)
		self._order = order
	end

	function Anim:SetStartDelay(seconds)
		self._delay = seconds
	end

	function Anim:SetSmoothing(smoothing)
		self._smoothing = smoothing
	end

	function Anim:SetFromAlpha(alpha)
		self._fromAlpha = alpha
	end

	function Anim:SetToAlpha(alpha)
		self._toAlpha = alpha
	end

	function Anim:SetScaleFrom(x, y)
		self._fromX, self._fromY = x, y
	end

	function Anim:SetScaleTo(x, y)
		self._toX, self._toY = x, y
	end

	function Anim:SetOffset(x, y)
		self._x, self._y = x, y
	end

	function api.classes.Region:CreateAnimationGroup()
		return setmetatable({
			_target = self, _anims = {}, _scripts = {}, _hooks = {}, _playing = false,
		}, groupMeta)
	end

	local function Animate(group, dt)
		group._time = group._time + dt
		local _, total = Timeline(group)
		local done = false
		if group._time >= total - EPS then
			if group._looping == "REPEAT" and total > 0 then
				group._time = math.max(0, group._time % total)
			else
				group._time, done = total, true
			end
		end
		group._now = Sample(group, group._time)
		if done then
			Remove(group, group._toFinal and group._now.alpha)
			rt:Script(group, "OnFinished", false)
		else
			Compose(group._target)
		end
	end

	----------------------------------------------------------------------
	-- Stepping
	----------------------------------------------------------------------

	local function Step(dt)
		steps = steps + 1
		elapsed = elapsed + dt
		FireTimers()
		-- The count is taken now: a frame made by an OnUpdate waits a step.
		for i = 1, #api.objects do
			local obj = api.objects[i]
			local scripts = obj._scripts
			if scripts and (scripts.OnUpdate or obj._hooks.OnUpdate) and obj:IsVisible() then
				rt:Script(obj, "OnUpdate", dt)
			end
		end
		for _, group in ipairs({ unpack(playing) }) do
			if group._playing and group._started < steps then
				Animate(group, dt)
			end
		end
	end

	function rt.Advance(_, seconds, step)
		step = step or STEP
		local left = seconds
		while left > EPS do
			-- A crumb left by rounding goes into the last step.
			local dt = left <= step + EPS and left or step
			left = left - dt
			Step(dt)
		end
	end

	world.rt = rt
	return rt
end

return Runtime
