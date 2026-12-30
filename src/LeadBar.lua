local _, ns = ...

-- The lead countdown: a crown in a ring a little above the middle of the screen. The
-- ring's gold sweep drains, like a spell cooldown, over the two minutes the game takes
-- to pass party lead on once the leader is offline (timing in src/Lead.lua). When lead
-- lands it fills gold and says RESET, where Sound.LeaderCheck already speaks up, and a
-- click on it resets the instance, as the panel's reset button does (the player asked
-- for both paths). It stays up until the reset, a step back inside, or lead leaving
-- this character. Its own frame on UIParent, so it shows with the panel hidden. Settings > Lead countdown
-- (db.hud.leadBar) turns it off.
--
-- The look was picked for the stream from three mockups (design doc, 2026-12-29); a
-- plain bar read as a health bar. The game's Cooldown frame draws the sweep, masked
-- to media/ring.tga (SetSwipeTexture, seen working in BetterBlizzFrames on Forever).
-- If the client refuses one, the ring shows full and only the time counts down.
--
-- The leader going offline is watched everywhere, inside too: a leader who logs off
-- before this character walks out still gives the right start. The first check after
-- a login only takes a baseline, as the moment the leader left is unknown then (the
-- leader's logout note may know it).

local Lead = ns.Lead

local LeadBar = {}
ns.LeadBar = LeadBar

local MEDIA = "Interface\\AddOns\\" .. ns.name .. "\\media\\"
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a white circle
local SIZE = 96
local DONE_TIME = 300 -- seconds RESET waits for a click before it gives up
local POP = 0.35     -- seconds of the RESET pop

local ring
local known, offline, offlineAt -- what the last check saw of the leader
local start, doneAt, popAt

-- A method the client may not have: false when it is missing or throws.
local function Try(obj, method, ...)
	local fn = obj and obj[method]
	return type(fn) == "function" and pcall(fn, obj, ...)
end

local function Colours()
	return ns.Theme.Get(ns.Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player")))
end

-- The ring's size, Settings > Lead ring size (db.hud.leadScale): the player wanted it
-- bigger on stream.
LeadBar.MIN_SCALE, LeadBar.MAX_SCALE = 0.75, 3

function LeadBar.Scale()
	local scale = tonumber(ns.db.hud.leadScale) or 1
	return math.min(LeadBar.MAX_SCALE, math.max(LeadBar.MIN_SCALE, scale))
end

-- leadX / leadY are kept in UIParent's units, so a new size keeps the ring's centre;
-- a point's offsets are in the ring's own (scaled) units.
local function Place()
	local scale = LeadBar.Scale()
	ring:SetScale(scale)
	ring:ClearAllPoints()
	ring:SetPoint("CENTER", UIParent, "CENTER", (ns.db.hud.leadX or 0) / scale, (ns.db.hud.leadY or 180) / scale)
end

local function Tint(tex, c, alpha)
	tex:SetVertexColor(c[1], c[2], c[3], alpha or 1)
end

-- Colours for counting (done false) or for lead landed.
local function Paint(done)
	local c = Colours()
	Tint(ring.disc, c.panel, 0.92)
	Tint(ring.track, c.bg, 0.9)
	Tint(ring.full, c.accent2)
	ring.full:SetShown(done or not ring.cd)
	ns.UI.Kit.Ink(ring.time, done and c.accent2 or c.text)
	if ring.cd then
		Try(ring.cd, "SetSwipeColor", c.accent2[1], c.accent2[2], c.accent2[3], 1)
	end
end

local function Tick(self, elapsed)
	if popAt then
		local t = (GetTime() - popAt) / POP
		if t >= 1 then
			popAt = nil
			self:SetScale(LeadBar.Scale())
		else
			self:SetScale(LeadBar.Scale() * (1 + 0.18 * math.sin(math.pi * t)))
		end
	end
	self.wait = (self.wait or 0) - elapsed
	if self.wait > 0 then
		return
	end
	self.wait = 0.25
	local now = ns.Now()
	if doneAt then
		if now - doneAt >= DONE_TIME then
			LeadBar.Hide()
		end
		return
	end
	ring.time:SetText(Lead.Clock(Lead.Left(start, now)))
end

-- The art is drawn large (ring 512 px, crown 128 px) so it stays sharp at 300%;
-- trilinear filtering keeps it smooth when it is shown smaller. A client that
-- refuses the filter argument gets the plain texture.
local function Sharp(tex, file)
	if not pcall(tex.SetTexture, tex, file, nil, nil, "TRILINEAR") then
		tex:SetTexture(file)
	end
end

local function Build()
	local kit = ns.UI.Kit
	ring = CreateFrame("Button", nil, UIParent)
	ring:SetSize(SIZE, SIZE)
	ring:SetFrameStrata("HIGH")
	ring:SetClampedToScreen(true)
	ring:SetMovable(true)
	ring:EnableMouse(true)
	ring:RegisterForDrag("LeftButton")
	ring:RegisterForClicks("LeftButtonUp")
	-- A click is the hardware event ResetInstances needs; a drag fires no click.
	ring:SetScript("OnClick", function()
		if doneAt then
			ns.Tracker.ResetInstance()
		elseif start then
			ns.Print("Party lead is not yours yet (" .. Lead.Clock(Lead.Left(start, ns.Now())) .. ").")
		end
	end)
	ring:SetScript("OnEnter", function(self)
		local t = ns.Theme.Get(ns.Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player"))).text
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(doneAt and "Click to reset the instance" or "Waiting for party lead",
			t[1], t[2], t[3])
		if not doneAt then
			GameTooltip:AddLine("Click to reset once lead is yours", 1, 1, 1)
		end
		if not ns.db.hud.locked then
			GameTooltip:AddLine("Drag to move", 0.7, 0.7, 0.7)
		end
		GameTooltip:Show()
	end)
	ring:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	ring:SetScript("OnDragStart", function(self)
		if not ns.db.hud.locked then
			self:StartMoving()
		end
	end)
	ring:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local x, y = self:GetCenter()
		local px, py = UIParent:GetCenter()
		if x and px then
			local scale = self:GetScale()
			ns.db.hud.leadX = math.floor(x * scale - px + 0.5)
			ns.db.hud.leadY = math.floor(y * scale - py + 0.5)
		end
		Place()
	end)
	ring.disc = ring:CreateTexture(nil, "BACKGROUND")
	Sharp(ring.disc, DISC)
	ring.disc:SetPoint("CENTER")
	ring.disc:SetSize(SIZE * 0.84, SIZE * 0.84)
	ring.track = ring:CreateTexture(nil, "BORDER")
	Sharp(ring.track, MEDIA .. "ring")
	ring.track:SetAllPoints()
	ring.full = ring:CreateTexture(nil, "ARTWORK")
	Sharp(ring.full, MEDIA .. "ring")
	ring.full:SetAllPoints()
	local ok, cd = pcall(CreateFrame, "Cooldown", nil, ring, "CooldownFrameTemplate")
	if ok and cd and Try(cd, "SetSwipeTexture", MEDIA .. "ring") then
		cd:SetAllPoints()
		Try(cd, "SetDrawEdge", false)
		Try(cd, "SetDrawBling", false)
		Try(cd, "SetHideCountdownNumbers", true)
		Try(cd, "SetReverse", false)
		ring.cd = cd
	else
		ns.Debug("lead", "no cooldown sweep on this client: the ring stays full")
	end
	-- Above the sweep, so the crown and time are never covered.
	local top = CreateFrame("Frame", nil, ring)
	top:SetAllPoints()
	top:SetFrameLevel(ring:GetFrameLevel() + 5)
	ring.crown = top:CreateTexture(nil, "OVERLAY")
	Sharp(ring.crown, MEDIA .. "crown")
	ring.crown:SetSize(30, 30)
	ring.crown:SetPoint("CENTER", 0, 12)
	ring.time = kit.Text(top, 20, "CENTER")
	ring.time:SetPoint("CENTER", 0, -15)
	ring:Hide()
	Place()
end

local function Show()
	if not ring then
		Build()
	end
	if not ring:IsShown() then
		local left = Lead.Left(start, ns.Now())
		ns.Debug("lead", "countdown from", left, "s left")
		Paint(false)
		ring:SetScale(LeadBar.Scale())
		if ring.cd then
			-- The Cooldown frame runs on GetTime; start is in server seconds.
			Try(ring.cd, "SetCooldown", GetTime() - (Lead.WAIT - left), Lead.WAIT)
		end
		ring.time:SetText(Lead.Clock(left))
	end
	ring.wait = 0
	ring:SetScript("OnUpdate", Tick)
	ring:Show()
end

local previewing = 0

-- The size changed in settings: resize now, and when no countdown is up, show the
-- ring for a few seconds so the size can be judged.
function LeadBar.SetScale(scale)
	ns.db.hud.leadScale = scale
	if not ring then
		Build()
	end
	Place()
	if start then
		return
	end
	previewing = previewing + 1
	local mine = previewing
	Paint(false)
	ring.full:Show()
	ring.time:SetText(Lead.Clock(Lead.WAIT))
	ring:SetScript("OnUpdate", nil)
	ring:Show()
	ns.After(3, function()
		if mine == previewing and not start and ring then
			ring:Hide()
		end
	end)
end

function LeadBar.Hide()
	start, doneAt = nil, nil
	popAt = nil
	if ring then
		ring:SetScript("OnUpdate", nil)
		ring:Hide()
	end
end

-- The group leader's unit, or nil when this character leads or is not grouped.
local function LeaderUnit()
	for i = 1, 4 do
		local unit = "party" .. i
		if ns.Call(UnitIsGroupLeader, unit) == true then
			return unit
		end
	end
	return nil
end

-- Re-reads the group: shows, keeps or hides the bar. Called on group, connection
-- and zone events.
function LeadBar.Check()
	local db, now = ns.db, ns.Now()
	local grouped = ns.Call(IsInGroup) == true
	local unit = grouped and ns.Call(UnitIsGroupLeader, "player") ~= true and LeaderUnit()
	local isOff = unit and ns.Call(UnitIsConnected, unit) == false or false
	if isOff and not offline then
		offlineAt = known and now or nil
		ns.Debug("lead", "leader offline", known and "seen" or "at login")
	elseif not isOff then
		offlineAt = nil
	end
	known, offline = true, isOff
	if doneAt then
		-- RESET waits for the click while this character still leads outside.
		local leads = grouped and ns.Call(UnitIsGroupLeader, "player") == true
		if not leads or not ns.Sound.LeaderWanted(db, now) then
			LeadBar.Hide()
		end
		return
	end
	local want = isOff and db.hud.leadBar ~= false and ns.Sound.LeaderWanted(db, now)
	if not want then
		if start then
			LeadBar.Hide()
		end
		return
	end
	if not start then
		start = Lead.Start(db, now, ns.Call(UnitName, "player"), offlineAt)
	end
	Show()
end

-- Lead came to this character while farming (Sound.LeaderCheck).
function LeadBar.Done()
	Lead.Clear(ns.db)
	if not start then
		return
	end
	doneAt = ns.Now()
	if ring.cd then
		Try(ring.cd, "Clear")
	end
	Paint(true)
	ring.time:SetText("RESET")
	if not ns.Anim.Reduced() then
		popAt = GetTime()
	end
end

-- The instance was reset: nothing left to wait for.
function LeadBar.Reset()
	Lead.Clear(ns.db)
	if doneAt then
		LeadBar.Hide()
	end
end

-- PLAYER_LOGOUT: a leader leaving while farming notes when, for a character on this
-- account that logs in after.
function LeadBar.Logout()
	local db = ns.db
	if ns.Call(IsInGroup) == true and ns.Call(UnitIsGroupLeader, "player") == true
		and ns.Sound.LeaderWanted(db, ns.Now()) then
		Lead.Note(db, ns.Now(), ns.Call(UnitName, "player"))
	end
end
