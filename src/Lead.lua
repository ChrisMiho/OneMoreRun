local _, ns = ...

-- The wait for party lead between runs. The leader goes offline and the game hands
-- lead to the character that resets about two minutes later (seen twice on Dec 28:
-- 1:39 and 1:46 after walking out, with the leader's logout before that). The bar
-- (src/LeadBar.lua) counts that wait down. No game calls (spec/Lead_spec.lua).
--
-- The clock starts when the leader went offline. The character receiving lead sees
-- that happen when it is already logged in. When it logs in after the leader left
-- (both on this account), the leader's logout note (db.leadOff) says when. A note is
-- trusted only from another character and only while fresh: a leader's own /reload
-- writes one too.

local Lead = {}
ns.Lead = Lead

Lead.WAIT = 120  -- seconds from the leader going offline to lead passing
Lead.FRESH = 180 -- a logout note older than this belongs to an earlier swap

-- When the wait began: the earliest of `seenAt` (this character saw the leader go
-- offline) and a fresh note from another character, else `now`.
function Lead.Start(db, now, char, seenAt)
	local start = seenAt
	local note = db.leadOff
	if type(note) == "table" and type(note.at) == "number" and note.char ~= char
		and now - note.at <= Lead.FRESH and (not start or note.at < start) then
		start = note.at
	end
	return start or now
end

-- Seconds left of the wait, never below zero.
function Lead.Left(start, now)
	return math.max(0, start + Lead.WAIT - now)
end

-- The time in the ring: "1:40", then "soon" once the wait has run out and lead has
-- not come yet.
function Lead.Clock(left)
	if left <= 0 then
		return "soon"
	end
	local s = math.ceil(left)
	return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- The leader logging out while farming notes when, for a character that logs in later.
function Lead.Note(db, now, char)
	db.leadOff = { at = now, char = char }
end

function Lead.Clear(db)
	db.leadOff = nil
end
