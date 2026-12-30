# Instances-this-hour tooltip — design (short)

## Intent

The pips' tooltip listed each entry as "21:38:57 Maraudon · frees 22:38:57". To know
when they can go in again, the player had to find the earliest slot and subtract from
the current time. They are fine with the 24-hour clock but want to see at a glance
when the next slot frees.

## Approaches

1. **Countdown first, clock second (picked).** "frees in 19 min 22:38": the wait is
   what the player acts on, and the clock stays for planning.
2. Keep clocks and add the current time to the title. That still leaves the
   subtraction to the player.
3. Countdown only. This loses "when exactly" for planning a break.

## Design (approved Dec 29)

- **Rows:** `Maraudon  21:38` on the left; `in 32 min  22:51` on the right, with the
  countdown in white and the clock in grey. The oldest row (the next to free) reads
  "frees in …" and is drawn in gold (my call: colour rather than an arrow glyph, as
  the game font may not have one).
- **Countdown wording** (`View.Wait`): "1h 00m" from an hour, "19 min" (rounded up)
  from 10 minutes, "6:12" under 10 minutes, "now" at 0.
- **Summary line under the title:** below the cap it says "4 free now · another frees
  in 57 min" in green ("All 5 free" with none used). At the cap it says "Full · next
  run in 3:20 (at 21:00)" in amber. The cap's old foot line ("Next run allowed at")
  goes; "This run 18:07 of 12:00" stays.
- **No seconds** in clock times (`%H:%M`).
- **Live:** while hovered the tooltip rebuilds every second from `View.Lockout`.
- The pips and the panel's "next m:ss" are unchanged.
