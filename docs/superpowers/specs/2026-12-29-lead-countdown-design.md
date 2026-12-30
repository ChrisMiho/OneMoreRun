# Lead countdown — design (short)

## Intent

Between runs the party leader goes offline so that lead passes to the character
that resets. The game takes about two minutes to hand lead over. The player wants a bar
in the middle of the screen that counts that wait down, so they know how long is left
without watching chat. It ends where the addon already speaks up: the ping, the edge
flash and "You are party leader now".

## What the log showed

Only one character on this account loads the addon, and that character (the farmer)
receives lead about 1:40 after walking out (two resets on Dec 28: 99 s and 106 s). The
leader goes offline on a character this addon never sees, so the bar must start from
what the receiving character sees: the leader's unit going offline.

## Approaches

1. **Start when this character sees the leader go offline (picked).** Works whichever
   account or machine the leader is on, and it's the game's own start point.
2. **The leader notes its logout time in the saved data, and the receiver reads it.**
   This only works when both characters are on this account. It is kept as a backup:
   when the receiver logs in after the leader has already left, a fresh note (under
   3 minutes old, from another character) gives the real start.
3. **Start on the receiver's login.** Simple but wrong by the logout time. It's only the
   last fallback, when there is no note.

## Design

- **When it shows:** outside an instance, while farming (`Sound.LeaderWanted`), in a
  group, not leader, with the group leader offline (`UnitIsConnected` false).
- **Start time:** the earliest of the moment this character saw the leader go offline,
  a fresh logout note, or (with neither) now. It counts down `Lead.WAIT` = 120 s.
- **The bar:** centred a little above the middle of the screen. It's a bar in the
  theme's accent that drains as time runs out, with "Party lead in 1:40" over it. At
  0:00 the text reads "Party lead any moment" and the bar stays up.
- **Lead lands:** the existing ping, flash and chat line, and the bar fills and reads
  "Lead is yours: reset now". It hides on the reset message, or after 10 s.
- **It hides early** if the leader comes back online, the group breaks up, or the
  player walks into an instance.
- **Logout note:** on `PLAYER_LOGOUT`, a character that is group leader outside while
  farming saves `db.leadOff = { at, char }`. The note is cleared when lead lands or
  the reset is seen.
- **Settings:** "Lead countdown" switch (`db.hud.leadBar`, on by default), next to
  Screen flash. The bar can be dragged unless the panel is locked, and its spot is kept
  (`db.hud.leadX` / `leadY`).

## Builder's calls (mine)

- Pure logic in `src/Lead.lua` (start time, time left, label), tested in
  `spec/Lead_spec.lua`; the leader check and events in `src/Tracker.lua`, the frame in
  `src/UI.lua`.
- Events: `GROUP_ROSTER_UPDATE`, `PARTY_LEADER_CHANGED`, `UNIT_CONNECTION`, the zone
  checks and `PLAYER_LOGOUT`, all through `ns.On`.
- `db.leadOff` and the `hud` keys are new and optional: older saves load unchanged.

## Non-goals

- No change to when the ping plays.
- No automatic reset: `ResetInstances` stays on the player's click or `/omr reset`.

## Look for the stream (Dec 29, after the first play)

The first version worked in game, but its plain red bar read as a health bar. From
three mockups (a panel card, a crown ring, a broadcast strip), the player picked the
**crown ring**:

- It's a 96 px ring with a gold sweep (theme `accent2`) that drains clockwise like a
  spell cooldown, over a dark track. The game's own Cooldown frame draws the sweep
  (`SetSwipeTexture`, seen working in BetterBlizzFrames on Forever).
- In the middle: a gold crown, with the time under it ("1:40", then "soon" at 0:00),
  on a disc in the theme's panel colour.
- When lead lands, the ring fills, the crown and ring turn gold, and the text reads
  "RESET". It goes away on the reset message, or after 10 s, as before.
- The crown and ring are drawn by `scripts/make_icons.py` (`media/crown.tga`, and a
  white `media/ring.tga` that the addon tints). `trash.tga` and `flag.tga` must come
  out unchanged.
- My call: no caption under the ring, as in the mockup. The crown says what it's for.

## Click to reset (Dec 29, second play)

The player asked to reset from the ring as well as from the panel's button. Once lead
lands, a click on the ring calls `Tracker.ResetInstance` (the click is the hardware
event the reset needs). Before that, a click only says how long is left. With a click
to wait for, RESET no longer hides after 10 s. It stays until the reset message, a
step back inside, lead leaving this character, or 5 minutes. A drag still moves the
ring and fires no click.
