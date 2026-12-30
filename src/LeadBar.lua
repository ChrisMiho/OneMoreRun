local _, ns = ...

-- The lead countdown: a bar a little above the middle of the screen that drains over
-- the two minutes the game takes to pass party lead on once the leader is offline
-- (timing in src/Lead.lua). It ends where Sound.LeaderCheck already speaks up: the
-- bar fills and says to reset. Its own frame on UIParent, so it shows with the panel
-- hidden. Settings > Lead countdown (db.hud.leadBar) turns it off.
--
-- The leader going offline is watched everywhere, inside too: a leader who logs off
-- before this character walks out still gives the right start. The first check after
-- a login only takes a baseline, as the moment the leader left is unknown then (the
-- leader's logout note may know it).

local Lead = ns.Lead

local LeadBar = {}
ns.LeadBar = LeadBar

local W, H = 260, 14
local DONE_TIME = 10 -- seconds "reset now" stays up

local bar
local known, offline, offlineAt -- what the last check saw of the leader
local start, doneAt

local function Colours()
	return ns.Theme.Get(ns.Theme.Key(ns.db, ns.Call(UnitFactionGroup, "player")))
end

local function Place()
	bar:ClearAllPoints()
	bar:SetPoint("CENTER", UIParent, "CENTER", ns.db.hud.leadX or 0, ns.db.hud.leadY or 180)
end

local function Paint(fraction, text, done)
	local kit, c = ns.UI.Kit, Colours()
	kit.Fill(bar.track, c.panel, 0.85)
	kit.Fill(bar.fill, done and c.accent2 or c.accent)
	kit.Ink(bar.label, c.text)
	bar.fill:SetWidth(math.max(1, W * math.min(1, math.max(0, fraction))))
	bar.label:SetText(text)
end

local function Tick(self, elapsed)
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
	local left = Lead.Left(start, now)
	Paint(left / Lead.WAIT, Lead.Label(left))
end

local function Build()
	local kit = ns.UI.Kit
	bar = CreateFrame("Frame", nil, UIParent)
	bar:SetSize(W, H)
	bar:SetFrameStrata("HIGH")
	bar:SetClampedToScreen(true)
	bar:SetMovable(true)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function(self)
		if not ns.db.hud.locked then
			self:StartMoving()
		end
	end)
	bar:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local x, y = self:GetCenter()
		local px, py = UIParent:GetCenter()
		if x and px then
			ns.db.hud.leadX = math.floor(x - px + 0.5)
			ns.db.hud.leadY = math.floor(y - py + 0.5)
		end
		Place()
	end)
	bar.track = kit.Solid(bar, "BACKGROUND")
	bar.track:SetAllPoints()
	bar.fill = kit.Solid(bar, "ARTWORK")
	bar.fill:SetPoint("TOPLEFT")
	bar.fill:SetPoint("BOTTOMLEFT")
	bar.label = kit.Text(bar, 15, "CENTER")
	bar.label:SetPoint("BOTTOM", bar, "TOP", 0, 5)
	bar:Hide()
	Place()
end

local function Show()
	if not bar then
		Build()
	end
	if not bar:IsShown() then
		ns.Debug("lead", "countdown from", Lead.Left(start, ns.Now()), "s left")
	end
	bar.wait = 0
	bar:SetScript("OnUpdate", Tick)
	bar:Show()
end

function LeadBar.Hide()
	start, doneAt = nil, nil
	if bar then
		bar:SetScript("OnUpdate", nil)
		bar:Hide()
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
	Paint(1, "Lead is yours: reset now", true)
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
