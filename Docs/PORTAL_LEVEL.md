# Portal level for gear drops

Status: PL1–PL2 implemented behind “Read gear drops (test)”; PL3 field test
pending. A companion to gear-drop recognition.

Each hack's gear record carries the hacked portal's level, with a confidence
and every source that decided it. The level is never inferred from the items
that dropped.

## Sources

| Source | Where | Gives | Strength |
|---|---|---|---|
| Resonator labels | Portal screen, two columns of four `L1`–`L8` | All eight read: exact level, the sum over eight rounded down with an empty slot as zero. Fewer: a range, since an unread slot may be empty or L8. | Strong |
| Level badge colour | Portal screen, top left | One level for calibrated hues, a range otherwise | Medium |
| Glyph count | The hack itself, from the presentation tracker | L1: 1, L2: 2, L3–L5: 3, L6–L7: 4, L8: 5 | Weak (a range) |

Each source gives a set of levels; the estimate keeps the levels they share.
The Glyph table was validated on complex hacks, so a count from a hack whose
presentation command wasn't resolved is unreliable
(`HackCommandSummary.settlesGlyphCount`). Then the count never narrows the
level: if it contradicts the other sources it still flags the conflict, as
before, and the strongest source's range is kept; otherwise it is left out.
The uncalibrated badge range warmer than L5 (L1–L4) doesn't narrow it either.
The resonators, the calibrated hues and the L7 band narrow it as before, and
the count and the badge read stay in the estimate. An L7 portal with 3
Glyphs, an unread command and a badge read as L1–L4 had come out as L3–L4
in a field session; it now comes out as L1–L7, from its one read resonator.

- One level left: **high** confidence when an exact resonator read and at
  least one other source agree; **medium** with an exact resonator read alone,
  or an exact badge that another source agrees with.
- Several left: a range with **low** confidence.
- None left: the strongest source's value, marked **conflict**, low
  confidence. Every source is logged, so conflicts can be reviewed in reports.

## Findings from the recordings (PL0)

- The order before a hack is: map, portal screen (0.25–2.5 s), a command
  screen where the player draws command Glyphs (chips such as “COMPLEX HACK”
  and “NO KEY”), then the presentation. The presentation tracker's hack start
  is 1.5–4 s after the portal screen.
- All 11 readable hacks in field tests 1 and 2 match the Glyph-count table.
  All were complex hacks: the complex command was drawn every time. A
  normal hack has not been checked; the label is not read yet.
- Resonator labels fade in with the screen, so often only one frame of two is
  readable. OCR reads labels with an agent name beneath them better than
  labels on enemy portals, which have none.
- Badge hues, the same on two phones: L8 258–260°, L6 328–330°, L5 343–344°.
  A fading badge has too few coloured pixels and is reported unread. L7 and
  L1–L4 are not calibrated: L7 is taken as the band between L6 and L8, and
  anything warmer than L5 as L1–L4.
- Portal screens have resonator bars at both edges, in pairs at the same
  height, about 5% of the height each, in the portal's faction colour:
  Resistance blue about (40, 105, 145), Enlightened green about
  (30, 80–186, 20–47), Machina red about (146, 0, 0). No other screen in the
  recordings has two such pairs; portal beams on the map can light one edge,
  and Machina beams carry blue (143, 18, 43). Earlier versions looked only
  for blue, so Enlightened and Machina portals got no screen and no level
  from it.
- The outermost 1% of the width on each side is not searched for bars. A
  broadcast frame scaled to 603 by 1305 (ReplayKit, iOS 18 to 26) keeps a
  last pixel column and row the scaler never wrote, which decode as one
  green on every row. That column passed the Enlightened colour test, joined
  the right-hand bars into one run as tall as the band, and left no pair: in
  two field sessions no Enlightened portal screen was found,
  and a hack on a level 8 Enlightened portal took the level 6 Resistance
  screen read 6.5 s earlier. The bars sit at 4–9% of the width. The
  unwritten column and row are still in the frame; other readers have not
  been checked against them.
- A neutral portal has no resonators, so no bars: its screen is not found
  this way, and no recording has one yet.
- Vision reads L1 labels as `L7` or `17` (13 of 57 L1 labels across 114
  portal screens, on Resistance and Machina portals alike). A label whose
  L is mostly L1's yellow (hue 50–78°, at least 60% of its 20 or more strongly
  coloured pixels, sampled from Vision's box for that character) is read as
  L1. On those 114 screens it changed exactly the 13 misreads and no other
  label.

## Design

- `PortalScreenDetector` (paired bars in one faction's colour, decoded band
  only; it names that faction, kept as `faction` in the screen's evidence and
  its `portalScreen` log row) and
  `PortalScreenReader` (OCR of the two label columns, 2× enlarged; badge hue)
  read the portal screen. Agent names beside the labels are never parsed,
  logged or stored; only `L` and a digit count.
- The shared OCR lane gets a `portal` mode at up to 5 Hz, never during a
  presentation or input and never over a result or gear panel.
- `PortalLevelObserver` keeps the fullest read of one screen fading in
  (reads within 1.5 s), and the newest screen otherwise. At the hack's start
  it hands that screen to the hack if it is at most 10 s old, then forgets it.
  A different known faction replaces the screen immediately, even with fewer
  or no readable labels. A replacement also clears the old badge. Out-of-order
  reads and late reads taken before the last hack started are discarded.
  This association is temporal: an entirely missed intervening portal screen
  can leave the previous screen within the window. No portal identity is kept,
  and the level's confidence does not measure association certainty.
- The Glyph count is recorded during input. The estimate is made when the
  hack's gear record is delivered, saved in it (`portalLevel`, optional so
  older gear still opens) and logged in `gear-drops.jsonl` as `portalScreen`
  and `portalLevel` rows.
- The card's Gear section shows the level, “Portal L6”, or a range such
  as “Portal L6–L7”, and “Portal level not read” when no source gave one.
  When the hack's portal screen was read, its faction follows in its colour,
  “Portal L6 · Resistance”, named as the English game names it. The estimate
  keeps it as `factionCode`, saved with the hack's gear; a hack without a
  portal screen shows none. The
  confidence stays in the logs; “Check against the panels” shows each source.

### Lazy portal level (`lazyPortalLevel`, off by default)

Without the switch the lane reads a portal screen about every 0.2 s for as
long as it shows, and the screen keeps analysis at the full pace (0.05 s),
though most portal screens are followed by no hack. With it, and with gear
reading, nothing is read on the screen and it is no activity for the pace.
It is a `RecognitionCut` in Settings, Power saving, “Lazy portal level”;
gear reading off, it does nothing: no picture, no read, no pace hold.

- **What is kept.** On each analysed look that finds a portal screen,
  `PortalPictureKeeper` may keep a `PortalScreenPicture`: the two label
  columns OCR reads, each with an 8-pixel margin, and the level badge,
  copied out of the frame with pixels of their own (the faction's bars lie
  inside the columns). Reading a picture gives the evidence reading its
  frame gives (`PortalScreenPictureTests`, on synthetic screens, a Core Image
  render and the masked recorded fixtures). A picture of a 603 by 1311 frame
  takes 0.99 MB (1.12 MB at 644 by 1398), a third of the frame's pixels. A
  visit keeps at most two; a hack's claim takes them over, and at most two
  claims wait, so at most six pictures, 6 to 6.7 MB, are ever held, and two
  in the usual case.
- **Steady pictures.** A look is steady once the regions' 16-pixel grids
  (`StillSignature`, from the capture's planes) have held within 12 grey
  levels, every cell, of the first look of the run for 0.3 s: the labels
  fade in over about that long. The newest steady picture is taken again
  every second, so it is as recent as a lane read would have been; a
  steady look that no longer matches it (a resonator deployed or
  destroyed) is kept as a new picture and the one before it is the other
  picture. Until a look is steady the latest changing looks are kept, at
  the lane's 0.2 s: a hack started while the screen still faded in.
- **When pictures go.** A new visit: another faction; the screen gone
  1.5 s, the observer's same-screen window; or a portal screen after two
  or more analysed looks in a row without one, however soon, since another
  screen came between and what follows may be another portal of the same
  faction. One look without the screen is taken for the portal check
  missing it and keeps the visit, its steady picture and its run (see
  "The visit rule" below); two bright looks in a row,
  which the luma gate finds no candidate on (the day map); no sign of a
  hack within 4 s of the screen's last look (the node array fitted, the
  slot strip, the input countdown, a command notice, a hack under way: a
  hack starts 1.5 to 4 s after its screen, and replays found the first
  sign up to 2.6 s after it; 2 s lost two levels);
  10 s after the screen's last look in any case (the observer's attach
  window); lost continuity.
- **Reading.** A hack's start claims the visit's pictures. Their reads take
  the lane only outside a hack and its signs (the array fitted, the slot
  strip, the input countdown), a result or gear panel, an open drop group,
  and any command or countdown waiting: in practice on the completion
  screen or between the result and the drop. A hack the tracker calls
  interrupted (the header read no phase, as on the map after a drop panel
  that came straight over the completion screen) counts as under way for
  5 s after its last phase, so there the read comes up to 5 s after the
  panel, its level after the gear. Then a read takes the lane's
  portal turn, ahead of a header-only read, as a portal screen's read does
  without the switch. A result or drop panel that appears while it runs
  waits for it, as it waits for a header read in flight; one or two reads a
  hack. Two stricter rules failed in replays: waiting for a
  turn no read wants read nothing until capture stop without power saving,
  where the header takes every free turn; and waiting until no hack's drop
  was still to come held the gear past the 30 s hold it then had, and lost
  the level, when a few hacks were queued. The newest picture is read first; one read
  of a steady picture is enough. A failed read moves to the other picture,
  then retries, three reads at most. Pictures from a screen fading in are
  read until one decides the level, and combined through
  `PortalLevelObserver` as the lane's reads are, and the level reaches the
  record by the same path: the estimate, the gear record, the
  `portalScreen` and `portalLevel` log rows. A kept read's `portalScreen`
  row carries `keptFor`, the hack it was read for, and `failed` when it
  failed.
- **Delivery.** A hack's gear never waits for its level. Gear done before
  its claim's reads goes at once without a level, saved and shown, after a
  `portalLevelAwaited` row; when the reads are done the level, by the
  estimate's usual rules (value, confidence, conflict, faction), is written
  onto that same saved gear (`HackResultStore.saveGear` replaces the gear
  of the existing record: the same row, date and key, no new field), after
  a `portalLevel` row and a `portalLevelLate` row with the time it came and
  the time the gear went. Only the level is added: the items, the read in
  full and partly read flags and the pictures stay as they were saved. The
  results page writes it only onto gear it still holds with no level (a
  level from a better source is never overwritten), and only onto a record
  still saved: a hack deleted, cleared away or from an earlier capture
  session, or after Delete all, gets nothing and is not recreated; a hack
  whose gear never came gets nothing either. A read that fails, or a claim
  dropped by a third one or by lost continuity, leaves the gear with no
  level, as before. At capture stop the waiting claims are read at once,
  off the lane (one read each in the usual case, six at most), and their
  levels land after Stop. While a level is awaited the gear export leaves
  the hack out as still being read; that mark lives only in the running
  app, so after a relaunch an awaited level counts as not read. The Live
  Activity and the floating window never show the portal level: their gear
  status comes as the gear closes and never waited.
- **Pace.** With the switch the screen is no activity, so a still portal
  screen settles to the resting pace (0.25 s) after 2 s. A hack wakes it
  at once: the change to the command or hack screen moves the gate's mean
  luma by more than 8 within 0.3 s (the screen-switch burst), and entering
  the dark hack screen gives a full-pace look.

**A picture never attaches to a hack on another portal.** Without the
switch the observer hands a hack the newest screen read within 10 s, so a
screen of portal A, the map, and a hack of portal B started without a
portal screen the capture saw (a long-press, or a screen between two
looks) took A's level. The switch is stricter: the map is bright, so A's
pictures go on its second bright look; a dark map or other screen keeps
them only while a sign of a hack follows within 4 s of A's last look; a
portal screen seen after them, of another faction or after two looks at
another screen, starts a new visit that A's pictures don't belong to; a
hack can claim only pictures still held, and a claimed picture belongs to
that hack alone. So when B's screen is seen at all, B's hack reads only
B's pictures, and a failed read of them gives no level rather than A's.
What it cannot rule out is the case the observer cannot either: B's hack
starting within 4 s of A's screen with no look at anything in between, or
B's screen following A's with at most one look at anything else.

**The visit rule.** Before it, a screen of portal A, 1.35 s of the dark
map, and a screen of portal B of the same faction made one visit, since
the screen was gone less than 1.5 s; B's hack got A's and B's pictures,
and only B's being the newer kept A's from being read. Had B given one
look and its read failed, the hack would have taken A's level. Now two
analysed looks in a row without a portal screen end the visit for any
portal look after them. Whether one look is enough was measured on the
nine recordings, every recorded frame analysed (20 per second): of 170
portal looks that followed looks without a portal screen, 147 followed
ten or more, the rest 1 (9), 2 (5), 4 (3), 5, 6 (2), 7 (2) and 9; none
came back to the same pictures (every region within 12 grey levels of the
look before): the runs of one or two were frames of a screen changing,
its labels fading in or the map giving way to it. No missed detection on
a screen that held still was found. One look is still tolerated, so a
single miss keeps the visit at any pace, while at the 4 Hz resting pace
half a second of another screen already ends it. Replayed with the rule
and without it, the nine give the same 52 levels; one claim holds one
picture fewer (a screen whose fade-in had two missed frames), read once
instead of twice. A failed read now gives no level where it would have
fallen back to the earlier screen's picture (`LazyPortalLevelTests`,
`PortalPictureKeeperTests`).

The switch reads other frames than the lane would: the kept pictures
rather than the frames the lane happened to take. By replay of nine
recordings (52 hacks, English, Japanese and Simplified Chinese), 50 levels
keep their value and confidence, 18 of them from other label reads, and
two change, both from a conflict to a medium-confidence level: one where
the lane had merged two portals' screens, one where it had read a badge
still fading in. No level is lost, and portal reads fall from 983 to 84.

## Milestones

- **PL0** Recording check: done, above.
- **PL1** Package and replay: detector, reader, rules, observer, scheduler
  mode, `glyph-replay --gear` reports `portalLevels`; masked fixtures (only the
  bar columns and the badge).
- **PL2** App: live reading, gear record, log rows, card display.
- **PL3** Field test: slow and fast hacks, a normal (not complex) hack, a
  portal with empty resonator slots, a drone hack.

## Still open

- Whether a normal hack's Glyph count differs from a complex one's. Reading
  the command chips would let the rule account for it.
- Calibrating the badge for L7 and L1–L4.
- The drone view's header digit as a strong source for drone hacks.
- Better OCR of labels without an agent name. Each label's L is drawn in its
  level's colour; only L1's yellow is used so far. The other levels'
  colours are distinct on a dark backdrop (L4 3–12°, L5 339–345°, L6
  323–327°, L7 275–281°, L8 252–259°) but a blue or green backdrop shifts the
  sampled hue by up to 100°, so they don't correct a read yet.
