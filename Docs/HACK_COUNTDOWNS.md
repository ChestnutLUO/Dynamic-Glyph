# Hack countdowns

Status: readings, the countdown model, the display and the reminder are
built. The floating window shows the countdowns in one of five styles, the
Dynamic Island and the Lock Screen show them with a bar the system drains,
and an alerting Live Activity update opens the Island before a portal's
cooldown ends, never during a hack ("The display and the reminder" below).
Run in the iOS 27 simulator; not yet run on a phone.

The app reads three countdowns the game states on screen, and never guesses
one:

- a portal's cooldown, from the message the game shows when a portal is hacked
  too soon ("Portal running hot. Cooldown in 118s");
- a portal's burnout, from the message the game shows when a burned-out
  portal is hacked ("Portal burned out. The Portal will reset in 03:29:05."),
  in every game language ("The burnout message" below);
- the drone's move timer, from the drone view, whether or not a hack was
  made from it.

Mods, faction, names and hack counts are not read.

## Where each is read

### The cooldown message

The message appears in the game's message banner across the middle of the
screen: a dark band between two thin bright lines that run the full width,
centred at 41.5% of the height. English fits on one line of text (the lines
are at 37.7% and 45.3%). Japanese breaks over two lines (36.2% and 46.8%).
"Portal not in range" uses the same banner.

None of the existing text reads sees this banner:

- the command lane crops 16 to 29% of the height;
- the gear lane needs a panel's lavender border, and the banner's border is
  brown (195, 159, 141);
- the header read crops the top of the screen.

So the banner has its own pixel check and its own crop:

1. `CooldownBannerDetector` samples 24 columns across 6 to 94% of the width,
   between 33 and 50% of the height. It looks for two thin bright rows (22 of
   the 24 columns at least 100 in grey) spaced 6 to 15% of the height apart
   and centred between 39.5 and 43.5%, with a band between them that is
   mostly dark (75% of samples at most 70). When no pair meets 100, a
   fallback pass allows a scaled-down line (as on 562x1218 iPhone 13 mini
   captures where a 1-pt bottom line splits across two rows at 91 to 97) to
   pair first with a 100-level line and only then with another fallback line,
   provided the same 22 of 24 columns reach at least 75 in grey and rise at
   least 40 grey levels above the dark band two rows inside the banner (never
   requiring dark pixels outside the banner, where a bright map may sit). It
   works on the capture's planes as they arrive, NV12 or BGRA, without
   rendering an image. The app meters it as `bannerCheck`.
2. A candidate is never a cooldown by itself. The text read decides.
   `CountdownTextReader` reads the text between the lines, inside the banner's
   corner brackets, with accurate Vision in the capture's language. Lines below
   the language's notice confidence floor are left out. The rest are joined
   top to bottom, because a Japanese message breaks over two lines, and then
   tried one by one.

   The band is translucent, so what lies behind it shows through. On a report
   the banner showed over the map with the game's round button
   behind its right end: the button's grey glyph touched the unit, its timer
   (`5d 18h`) sat below, and "Cooldown in 42s" read as "Cooldown in 42$k". So
   a read that holds the message's opening words with digits right after
   them, but no number the rules accept, gets a second look at the crop's
   lettering alone. The game draws every banner message in one pink, about
   (140 to 200, 50, 90); the band (14, 23, 64), the button (55, 53, 77) and
   the map's links have red at most a little above green. Each pixel's red
   above its green, doubled, dark on white, keeps the lettering and drops the
   rest. The second look only confirms the unit: its number must be exactly
   the digits the first look read after the opening. It never supplies a
   number of its own. A first look that read the unit as a digit
   ("Cooldown in 935" for "93s") is not settled by it, because the number
   could be 93 or 935. On the long English recording five first looks read the
   unit as a 5, all at confidence 1.00, and later reads of the same messages
   gave their numbers. On a long map session a "4s" read as "45" in four
   first looks and in two of their four lettering looks, so the lettering
   confuses the two as well; that portal's countdown was already running.
   Anything else is no read. Each line is searched for those digits before
   all lines joined, so the timer read as its own line lends them nothing.
   On the report's two frames, with the crop moved up to 2 pixels each way,
   the first read 42 in 15 crops of 25 without the second look and in 19
   with it; 6 more read "425" and stay unread. The second read 45 in 12
   crops without the second look and in all 25 with it.
   The lettering alone does not replace the crop: on banner frames of the
   recordings it misread one English digit in 230 ("56s" as 55, which the
   digit rule refuses), read 55 of 141 Japanese frames without their number,
   and loses white text such as the bounty counter.

   The detector was not the cause on that report. Over the map the band read
   25 in grey and its lines 119 to 178, as over the command screen, and both
   frames' banners were found; the rule is unchanged. Nor were the lane or the
   pace. The session had no countdown reading, but its text counters show
   eleven reads that were no header, gear, portal or command read, in the
   watch's pattern: four 0.1 s apart, then one a second while the banner
   stayed. Five came while the 42 s message showed and six while a 45 s one
   did, with the tracker interrupted; the last was taken in quiet mode. All
   finished, none stale. So at most one read of each message gave its
   number. The session log does not keep what each read said, so the texts
   of those eleven reads, and whether the second look would have read them,
   are not shown; the session's screen recording would show both. Later
   builds log each read's text (`read` rows, "Logs and state" below).
3. The read goes through the shared text lane in a mode of its own,
   `countdown`. Result, gear, portal and command reads take priority over it;
   it takes priority over the header. It never runs during a presentation or
   input, when the header owns the lane.

`CooldownBannerWatch` paces the reads of a banner:

- A message gets up to four reads at the lane's pace until two of them agree.
- While the banner stays up, it is read once a second.
- A read with a different number starts a new message. The game writes each
  new message into a banner that is already up ("Cooldown in 91s", then 2 s
  later "Cooldown in 93s" for another portal). Nothing cheaper than a read
  tells the two apart: a cell sample of the lettering changed as much from
  frame to frame (10 to 19 of 255) as from one number to another.
- Clear text with no digit in it, such as "Portal not in range", ends the
  banner's reads.
- A digit in text that is not a cooldown counts as no read, because it may
  be a misread number ("Cooldown in 1345" for "134s"). The banner is read
  again.
- But clear text with a digit that does not hold the message's opening words,
  read the same twice in a row, ends the banner's reads. A bounty counter
  (`0/10 BOUNTIES`) or a scanner message that the detector takes for a banner
  reads the same every time, and was read until it went. The text is kept
  when the banner goes and comes back, so a reappearance whose first read
  repeats it gets that one read. A misread of the cooldown message still
  holds its opening words ("Portal running hot. Cooldown in"), so it is read
  again as before. `CountdownTextReader` reports such text as
  `textWithDigits`, normalized, and the watch compares it.
- One appearance gets at most 12 reads.

### The burnout message

A portal hacked too often burns out, and a hack then shows the game's burnout
message in the same banner, in the same pink, instead of the cooldown
message. The banner's detector, crop, reads and pacing are the cooldown
message's. `CountdownTextReader` tries each candidate line as a cooldown
first, then as a burnout (`burnout`, with the seconds and the pack's
language).

What the screen tells:

- The time left until the portal resets, as hours, minutes and seconds
  (`03:29:05`, 12,545 s, on the Simplified Chinese recording; `03:47:34` and
  the like in all five languages on two sessions). That is the
  whole of the time: the message names no clock time, and it is the same on
  every read of one appearance, so the end is the read's source time plus
  the stated seconds, as for the cooldown, and up to about 1 s late. Each
  new hack of the portal shows a new message with the time then left.
- Nothing else about the reset: not how many hacks led to it, nor how long
  the burnout lasts in all. The game also has a form without the time ("Portal
  burned out. It may take significant time for the Portal to reset."). It
  gives no countdown and reads as other text.
- Not known: how the time is written under an hour. The rule takes one or
  two digits of hours, so `00:45:10` is read and `45:10` is not.

The burnout rule (`GameText.burnout`) finds a clock in the line, one or two
digits of hours, then twice a colon (or a full-width colon) and two digits, in
ASCII or full-width digits. Hours are below 24, minutes and seconds below 60,
and the time above zero. The text before the clock and after it, compared as
other game text is, must be exactly the template's text before and after
`{0}`. A reading above four hours is accepted and marked `unusual`; burnout
is understood to last at most four hours, but nothing on screen shows it.
A misread time whose text still holds the message's opening words reads as
no read, and the banner is read again, as for the cooldown.

The burnout message stays up over the map for as long as the player keeps
hacking, and what lies behind the band shows through it as for the cooldown.
On the English session the game's round button sat behind the
message's right end with its grey timer (`13d 13h`) below it. Vision read the
button's edge as a stray "s" after "will" ("…The Portal wills") and the timer
as a line of its own, and 8 of the session's 9 English reads matched no rule,
so the burnout was never confirmed and no question was asked. The read at
133.87 s read both message lines exactly; the timer alone, a clear line below
them, kept the lines joined from matching, and no single line holds the whole
message. The Simplified Chinese session lost about half its reads the same
way. So a read that is no cooldown or burnout, but has a clock in any of its
lines at any confidence, gets the cooldown's second look at the lettering
alone (`burnoutSecondLook`). The grey button, its timer and the white map
text have red no higher than green and drop out. Its burnout counts only when
its time is one the first look read: it never supplies a time of its own,
and when the lettering reads another time (`03:47:11` and `03:46:11`
against the first look's `03:47:17` and `03:46:17`, on four reads of the
replays) the read is no read.

### The drone timer

The drone view shows its move timer in pink above MOVE. After the drone
moves, it counts down from 60:00 (`59:23`, `59:21` and so on), and it reads
`0:00` while the drone may move again. On the drone recording the timer
counted from the drone's move, about 22 s before the hack, not from the hack.
`DroneTimerProbe` crops 66.5 to 86.5% of the width and 85.2 to 89.3% of the
height, measured on the drone recording. A narrower box cut off the first
digit. A wider one took in the map's red lines, which read as a leading `1`.

The timer is read whenever the drone view shows, with or without a hack, so
a move made without one gets its countdown too, as does a view opened while
the drone cools down. A replay study of a drone recording
set the rules.

On that recording the countdown showed for only 1.25 s after the move,
while the view panned the map, and was then hidden: the box stays empty
while MOVE is enabled, and shows `0:00` while MOVE is grey. So the timer
must be read quickly when it appears, and every look at the view must be
cheap.

`DroneViewWatch` paces the reads from two pixel facts per look:

- **The label.** `DroneFooterProbe.showsLabel`: as much yellow as a footer
  candidate, within the middle 60% of the footer's region. The probe's own
  candidate test refuses the label once the drone's yellow marker sits beside
  it, as it did from 2.3 s on. Before the label's region is rendered, the
  planes' yellow (`RegionGate.footerMayHoldCandidate`) must pass: every label
  `showsLabel` sees passes it (`RegionGateTests`), and on other screens it
  ends the look without a render. Until the label shows, it is looked for
  twice a second. An item panel on screen covers the view, so there is no
  look then, as the footer probe makes none.
- **The box.** Which cells of a 16 by 4 grid over the timer box hold the
  timer's pink (`DroneTimerProbe.pinkCells`), read in the capture's planes
  (`DroneTimerPlanes`): red at least 150, blue at least 20 above green,
  green 0.36 to 0.56 of red and blue 0.55 to 0.76 of it. A timer set 8 to 14
  cells on the recording, an empty box at most one.

An appearance is the label seen with gaps of at most 1 s. Within it:

- An empty box is never read, and reads stop there.
- Nothing is read in the first second. As the view slid in, the box showed a
  stale `10:35` for 0.46 s before `0:00`, and its last 0.3 s held still, so
  the stability rule below alone did not stop it. A stale value held longer
  than 1 s would still be read; the recording has none.
- A read needs the grid within 5 cells of the previous look's, so a box in
  motion is not read: the view sliding out read `9:07`.
- The first read also checks the footer's text, read with the command lane's
  footer reader on the same frame. A footer that is not the drone view's
  leaves the timer unread for the rest of the appearance.
- Reads are 0.5 s apart, and two agreeing ones make a reading. A read that
  makes one, or agrees with the drone countdown already running, settles the
  appearance: no more reads.
- `0:00` (read as `ready`), or three reads in a row without a value, stop
  reads until the grid differs by more than 5 cells from the frame that
  stopped them. On the recording the box changed by 8 to 14 cells from `0:00`
  or empty to a countdown, and by 0 to 5 while it stayed as it was, the map
  panning behind it or the countdown ticking.
- From the first look of an appearance until a read is taken, the capture
  keeps its full pace (gate reason `drone view`), so the stable look and the
  second read come while the countdown is still on screen, also on the
  constrained pace.

### With gear reading off

Both countdowns are read whatever the gear and result switches say,
including in gear-only capture (no shape list). The drone timer no longer
needs the command lane: its watch checks the footer's text itself.

## Text rules

`GameText` holds one template per language, `Pack.cooldownTemplate`. The
templates are the game's own text for this message:

| Pack | Template |
|---|---|
| en | `Portal running hot. Cooldown in {0}s` |
| zh-Hans | `能量塔过热。尚需{0}秒冷却。` |
| ja | `ポータルはまだヒート状態です。クールダウンまで残り{0}秒` |
| zh-Hant | `能量塔過熱。尚需{0}秒冷卻。` |
| ko | `포탈 과열! 필요 냉각 시간: {0}초` |

A message matches a pack's template when, compared as other game text is
(lowercased letters and digits only), it is the text before `{0}`, then one
to three digits, then the text after `{0}`.

- The unit after the number is required. The rules refuse a template with
  nothing after `{0}`. So `1185`, a misread of `118s`, is no message.
- The number is 1 to 999, in ASCII or full-width digits, with no leading
  zero. `0` and four digits are refused.
- A number above 300 is accepted and marked `unusual` in the log. The game's
  older fixed-value messages stopped at 300, but nothing shows the
  template never goes higher.

The burnout templates, the game's own text for this message:

| Pack | Template |
|---|---|
| en | `Portal burned out. The Portal will reset in {0}.` |
| zh-Hans | `能量塔过热故障。该能量塔将在 {0} 后重置。` |
| zh-Hant | `能量塔過熱了，該能量塔將於{0}後重新啟動。` |
| ja | `ポータルがバーンアウトしました。ポータルは {0} 秒後にリセットされます。` |
| ko | `포털이 번아웃되었습니다. 포털이 {0} 후에 초기화됩니다.` |

The Simplified Chinese one was first seen on a recording. On a
session the player switched the game through all five
languages and showed the message in each; every one writes the time as a
clock: English and Korean over two lines, Traditional Chinese over two with
the clock at the end of the first, and Japanese over three, with the
seconds' unit still after the clock (`03:46:29` / `秒後にリセットされます。`).
`CountdownTextTests` ("burnoutLanguages") holds the five messages as the
frames show them.

The game also has older fixed-value messages with other wording. They are not matched: no recording shows
one. Two Japanese recordings show the template's wording,
broken over two lines (`…クー` / `ルダウンまで残り151秒`), and a Simplified
Chinese one of the same day shows it on one line (`能量塔过热。尚需49秒冷却。`).

The drone timer rule (`GameText.droneTimerSeconds`) takes one or two digits of
minutes, a colon and two digits of seconds. ASCII marks other than the colon
are dropped from the line's ends, with the spaces beside them: Vision read
`59:39*`, `59:38*` and `59:37'` on one drone recording, where a map marker
touched the timer. Anything else on the line, such as a letter or a
non-ASCII mark, refuses it. The seconds must be below 60. The result in seconds must be 1 to 3,600, so
`0:00` and anything above `60:00` give no countdown. A clear line the rule
refused whose digits begin `000` with a colon is `0:00`, the drone ready to
move (`ready`): Vision read it as `0:001` and `L0:001` on the recording, a
mark beside the digits. The timer looks the same in every language.

### Adding a language

For the message, add the language's template from the same key to its pack.
The matching code does not change. French, German, Italian, Spanish and
Portuguese have no pack yet. Each would need:

- a `GameText` pack with its Vision language;
- the drone footer labels in both spellings (
  such as `DROHNENAUFNAHME` / `Drohnenaufnahme`), because without them the
  drone view isn't recognised and the drone timer is never read;
- the cooldown template.

Their templates spell the unit out (`{0} secondes`, `{0} Sekunden`,
`{0} secondi`, `{0} segundos`) or abbreviate it (`{0}s` in Portuguese). These
fit the rule as they are. Spanish ends `segundos.` after `Espera`, so its
suffix is `segundos`.

Before calling a language checked, see
[Game languages](GAME_LANGUAGES.md#adding-a-language).

## Confirmation

One read is never a reading. Two reads make one:

- **Portal**: the same seconds, from reads at least 0.1 s and at most 3 s
  apart. One message stays on screen about 2 s.
- **Drone**: reads at least 0.1 s apart whose end times (source time plus
  seconds) agree within 1.5 s, since the timer counts down between them.
- **Burnout**: as a portal; the time on screen does not change while the
  banner shows.

The reading takes the first read's seconds and source time. Later reads of
the same value repeat that reading and are absorbed.

## The countdown model

`HackCountdownTracker` holds the countdowns, sorted by end time:

- At most **8** countdowns. A ninth drops the one started longest ago. Each
  countdown is dropped when it ends (`expire(at:)`).
- A portal reading whose end time is within **2 s** of a running portal
  countdown is the same portal, hacked again while it cools down. The
  running countdown is kept. Any other portal reading starts a new
  countdown.
- Burnout readings follow the portal rule among burnouts: within 2 s of a
  running burnout countdown is the same portal. A burnout and a portal
  cooldown never merge, whatever their ends.
- There is **one** drone countdown. A newer drone reading replaces it.
- `next(at:)` gives the countdown that ends next. `running(at:)` gives how
  many are running.

### Why 2 s

The message states whole seconds, so it can be up to 1 s off. A message
written into a banner that is already up is first read at the next recheck,
up to 1 s late. So one portal's readings can end up to 2 s apart.

On the long English recording, one portal's readings ended at most 1.5 s from
its first reading. The two portals hacked around 309 and 311 s ended at
399.3 and 402.8 s, 3.5 s apart. These end-time groups were seen: 275.9; 348.2
and 348.5; 399.1 to 400.6 and 402.3 to 404.3 (two portals); 419.3; 507.5 to
508.3; 594.4 to 595.4; and 608.7 to 609.2.

A tolerance of 1 s would split one portal in two. A tolerance of 3.5 s or
more would merge the two portals.

## Pacing has no C++ twin; the rules and the model do

The text rules (`gl_game_text_cooldown`, `gl_game_text_burnout`,
`gl_game_text_drone_timer`), the
lane's `countdown` mode (`gl_text_schedule_take_countdown`) and the model
(`glyph_logic_countdown.h`) have C++ twins. The logic set picks Swift or C++
as it does for the other rules (`RecognitionLogicSet.countdownTracker`), and
`CxxCountdownTests` and `CxxPaceTests` hold the two to the same answers.

The banner detector, the text reader and the two watches are Swift only,
like the other probes and settle limiters. They pace and crop Vision reads
for both engines.

## Logs and state

- `countdowns.jsonl` in the session folder gets one row per accepted reading:
  `kind` (`portal`, `burnout` or `drone`), `seconds`, `sourceTime`, and
  `unusual: true` when a portal states more than 300 s or a burnout more than
  four hours.

  It also gets a row of `kind` `read` for every countdown read that finished,
  written before the reading the read may make: `watch` (`banner` or
  `drone`), the read frame's `sourceTime`, its arrival `uptime` and its
  `analysisMode` (as `recognition.jsonl` names it), the `language` it read
  in, its `outcome` (`seconds` with `seconds`, `burnout` with `seconds`,
`otherText`, `nothing`,
  `textWithDigits` with the normalized `text`, `ready` for the drone timer at
  `0:00`, or `failed` with the `error`), `footer` (`drone` or `other`) when
  the read checked the drone footer, `lines`, the text and confidence of each
  line Vision read in the crop, `letteringLines` when the second look ran,
  and `stale`, true when a clock
  break, an invalidation or the end of capture threw the read away unused.
  A read that finished after the last frame is logged when capture stops; one
  still running then is not. Only the crop's text is kept, nothing else from
  the frame, and no Vision work is added. The file is made with the first
  read, so a session without a countdown read has no such file. A reader of
  the readings skips the `read` rows.
- `LiveGlyphOutput.countdownState` is a `HackCountdownState`: the countdowns,
  a revision, and the frame time and uptime it was made at. It is delivered
  through `deliverCountdowns` whenever a reading starts or changes a
  countdown, or one ends.
- The text-read metrics count `countdownSubmitted` and `countdownCompleted`.
  The power meter lists countdown reads (`cooldownBanner`, `droneTimer`), the
  banner's pixel check (`bannerCheck`), the drone view watch's looks
  (`droneLook`, with the label region's render, so `footerRender` stays the
  footer probe's) and the looks the planes' yellow ended (`droneGated`, under "plane gate"). The
  drone footer check is counted as a `droneFooter` read.
- `glyph-replay` reports `countdownReadings` and `countdowns` when there are
  any, counts `countdown` among its text requests, and with
  `--countdown-trace` lists each banner frame and read.

## A possible second signal

The game also shows `Drone running hot.\n{0} seconds remaining.` (and a
minutes form) when the drone is asked to move too soon. It is not read. The
timer above MOVE stays the drone reading. That message could later confirm
or correct a drone countdown.

## The display and the reminder

The Next hack reminder setting (Settings, While you play) governs both; it is
on by default. Off, nothing is shown and nothing alerts, and the countdowns
are still read and logged. In short:

- **Floating window.** The style chosen under Floating window style draws the
  countdowns in every state, during a hack too: the border (the window's top
  edge as a five-minute bar), the blocks (five one-minute blocks in the top
  edge), the badge (a pill with the nearest portal's clock and `+N`), the
  colour (the edge's colour alone), or the border and the badge together, the
  default. While a countdown shows, the style replaces the status edge; the
  two are never drawn together. Only a warning (stopped, stale, our own
  window over the slot indicators, a changed slot count) keeps its red edge.
  With no countdown the status edge is drawn as before.
- **Dynamic Island and Lock Screen.** During a hack and while a gear panel is
  read, the hack or the gear status, with the nearest countdown beside the
  camera. Once the hack is over, the countdown in the tiles' place: a caption,
  a large clock and a bar of up to four portal bands that the system drains.
  The compact and minimal Island show the countdown only with no hack on
  screen, no Glyph to draw and no gear being read. Under Show on the Island's
  "Countdown only", while the floating window is open, the Island shows a
  running hack as it shows the time between hacks, with the countdown known
  when the hack began, or with none "Glyphs shown in floating window"
  expanded and only the idle mark compact; the Lock Screen keeps the hack.

### When the hack is over

The hack ends at its completion screen or, when the completion screen is not
read, at its result panel (`HackEndWatch`, fed by `LiveGlyphOutput` every
frame). From then until the next hack's first Glyph, `GlyphDisplaySnapshot`
says `hackOver`, and every surface drops the finished hack's tiles: the
Island's expanded, compact and minimal presentations and the Lock Screen
(`GlyphActivityContentState.init(_:table:atUptime:)` sends no slots once the
hack is over), and the floating window, which draws its waiting line. A gear
panel read after the hack shows its status, and when it goes the countdown, or
"Waiting for a Glyph hack", comes back, not the tiles. Before this rule, a
completion screen missed with the header reads skipped under the window
(`headerCoverSkip`) left the tracker in `interrupted` with the hack's slots,
and the Island went back to the Glyph tiles after a gear read.

### Burnout on the displays

A burnout first read at more than 5:00 is a long cooldown: it is never drawn
on the floating window, the Island or the Lock Screen, and it goes to the long
cooldown reminder (its question "Portal resets in …. Remind me?", its own
flame mark and red tint). Burnouts whose ends fall within five minutes of the
first one share one question and one reminder ("3 portals resetting ·
14:00–14:04"); a burnout never joins the drone's. A burnout first read at
5:00 or less is shown and reminded as a portal cooldown, since the portal can
be hacked again as soon.

### The reminder

An alerting Live Activity update, a chosen lead before each portal countdown
ends: 3, 5, 10 or 15 s, 5 by default. The update carries the content of that
moment and an `AlertConfiguration`: the Island opens by itself with a sound,
and where there is no Island the alert shows as a banner on the Lock Screen
and on Apple Watch, "Portal cooldown ending" / "You can hack again in N
seconds." No notification is scheduled, so there is no notification permission
to ask for, and the app sends no push and holds no push token. Without a
running Live Activity there is no alert; the Settings page then says that the
reminder shows only in the floating window, whose last 10 s turn orange.

`CountdownReminderPlan` decides when, `CountdownDisplayPlan` puts the alert on
the update of that moment, and `ActivityUpdateSchedule` sends it at once,
whatever the update pace, carried by every later offer until it is sent.

- One per countdown. Once its time has come it has had its turn, and that
  countdown gets no other, whatever the lead becomes.
- Never for the drone. The game sends its own "Drone ready to deploy to next
  Target Portal." push, and an alert from the app would repeat it.
- None at or after the end, and none when no more than the lead is left when
  the countdown is first known: the player has just read the cooldown on the
  game's screen. A longer lead that no longer fits withdraws a waiting one.
- Portal countdowns that end within 3 s of one another share one reminder, as
  they share one Ready.
- Withdrawn when its countdown is dropped or replaced, when the setting goes
  off and when capture stops.

**Nothing during a hack.** From a hack's first Glyph until it is over, the
countdowns send the Live Activity nothing: no content and no alert, so an
update never lands on the Island while the player reads or draws the Glyphs.
A reminder that falls due then is held. When the hack is over, one update
carries the countdowns as they are then, with one alert however many
reminders were held, naming the seconds left to the nearest of them, or
"Portal cooldown ended" / "You can hack again now." once one of them has
ended. A held reminder whose countdown is dropped or replaced before its end
is dropped with it. The release waits for the hack's end only, not for a
gear panel: the panel is read after the alert, with its status on the Island
as before. The hack's own updates (Glyphs, phases, the input check) go on
as before and never alert. The floating window is not held: it shows every
countdown change during the hack, in its style, and its last 10 s turn orange.

**The update budget.** A portal countdown costs the Live Activity at most
five updates: when it is read, 10 s before its end (orange), at its
reminder, at its end (Ready) and 3 s later. A 10 s lead is the orange update
itself. The drone costs one when read and one when it ends. Between them the
system draws every time and bar (`Text(timerInterval:)`,
`ProgressView(timerInterval:)`), so nothing is sent for the seconds. Apple
documents no limit on alerting updates an app sends itself; none was met in
the simulator runs.

**The suspension limit.** Every update, the alert among them, is sent by the
app at its moment. While capture runs the app keeps running in the
background. If iOS suspends it, or capture stops while a countdown runs, the
system still draws the times and bars, but the orange, the alert and Ready
do not come, and a timer that reaches its end shows 0:00 until the app runs
again.

Not yet confirmed on a phone: that the alert opens the Island over the game
at the right moment with the app in the background, beside the
screen-recording indicator; whether the border and the blocks can be seen in
a small window; and whether the badge's clock can be read in the smallest
floating window.

### When a countdown starts relative to the read

The end time is the first agreeing read's source time plus the stated
seconds. The message may have appeared before that read: up to the lane's
wait when a banner appears, and up to 1 s when a new message is written into
a banner already up. So an end can be about 1 s late, plus the message's
rounding to whole seconds; the 5 s default lead covers it. The reading is
accepted at the second read, 0.1 to 1 s after its source time.

### Language coverage

English, Japanese and Simplified Chinese cooldown messages were read from
recordings, and the burnout message in all five languages. The Traditional Chinese and Korean messages are the game's own
text and match drawn text only. No recording in those languages shows the
message, so it is unconfirmed that the live game prints the countdown there
and not a fixed-value message.

## Evidence

Replays with the release `glyph-replay`, before and after the change, on both
engines (`--engine cpp --logic cpp` and the Swift ones), at the recordings'
own size (602×1310 and 562×1218), with `--gear live --results live
--commands live --ocr-latency 0.025`. Both engines gave the same readings on
every recording.

- **Long English recording (10 min, many cooldowns):** 25 readings from 82
  countdown passes. The lane has one place, so the 82 reads took the place of
  82 header reads (3,809 before, 3,727 after); the total of text reads is
  unchanged. Hacks, results, commands, gear and portal levels are identical;
  one phase change moved 0.1 s later (540.03 to 540.13 s), behind a
  countdown read. Every message seen in the recording was read, including
  the ones written into a banner already up (91 then 93 s, 28 then 81 then
  76 s, 141 then 125 s) and three that the hand-made list had missed (48, 42
  and 56 s). "Portal not in range" read as other text. A read of
  "Cooldown in 1345" for "134s" counted as no read, and the next read gave
  134. Eight countdowns started; the 2 s tolerance merged the rest.
- **Drone (English):** one drone reading, 3,563 s (`59:23`), read at 45.6 s
  and confirmed by a second read at 46.7 s; two countdown passes; one drone
  countdown.
- **Japanese (two recordings with the message):** the template's wording,
  over two lines. One reading (151 s) from 4 passes, and six (78, 167, 138,
  124, 23 and 3 s) from 21 passes. The 3 s reading ended within 0.5 s of the
  78 s one: the same portal, merged.
- **Simplified Chinese (one session with the message):** four messages in
  the template's wording, on one line. Three readings (140, 36 and 76 s) from
  15 passes. The 76 s reading ended within 0.4 s of the 140 s one: the same
  portal, merged. The 49 s message showed for about 0.25 s before a gear
  panel covered it. It was read clearly once, so it gave no reading. Five of
  the passes went to the burnout message (`能量塔过热故障。该能量塔将在
  03:29:05 后重置。`), whose digits keep it from counting as other text.
- **Burnout (the same Simplified Chinese session):** with the burnout rule,
  both engines give a burnout reading of 12,545 s (`03:29:05`) from the read
  at 83.85 s, confirmed by the next read at 83.95 s, beside the same three
  portal readings. The session took 14 countdown passes instead of 15; the
  place went to a header read. Hacks, results, commands and gear are
  unchanged.
- **Burnout in five languages (two sessions, 603×1311 and
  562×1218):** the banner shown in English, Simplified and Traditional
  Chinese, Japanese and Korean, each range replayed in its own game language
  on both engines, with the earlier build and with the second look and the
  three new templates. Both engines agree on every read and reading. Before:
  on the first session no language gave a reading (English 2 ranges, 11
  reads, 1 burnout); on the second, Simplified Chinese and English gave
  theirs, the other three none. After: every range gives its reading, 2 to
  4 per range as the player hacked again, and on the first session's English
  ranges every read is the burnout (12 of 12, 11 by the second look). Of 103
  banner reads in all the ranges after the change, 94 are the burnout. The
  other 9 are read again: a clock misread (`0B:46:29`) in both looks or in
  the first with no clock to match, a second look whose lettering was no
  clearer, or a second look whose time differed from the first's.
  The added reads took header places: 1 to 8 fewer header reads per range;
  hacks, results, commands and gear are unchanged.
- **Two more drone hacks (English):** one drone reading each, 3,580 s and
  3,579 s, from two passes each. On the first, Vision read `59:40`, then
  `59:39*`: the stray-mark rule above is what makes the second read agree.
  Without it, that hack took four passes and gave nothing.
- **Without the message:** two other gear recordings had no countdown pass,
  and every output was identical. The first
  600 s of a long gear session had 10 countdown passes and no
  reading: three reads of "Scanner overload. Too many items." in the same
  banner, the last of them clear other text that ended the reads, and seven
  of a bounty counter (`0/10 BOUNTIES`) that the detector took for a banner.
  Its digits keep it from counting as other text, so it was read until it
  went. Again the passes took header places; every other output was
  identical.
- **Second look at the lettering:** the same long English, Japanese, Chinese
  and gear-session replays, and two long map sessions (English, 517 s, and
  Simplified Chinese, 543 s), before and after it, on both engines. Banner
  frames are the same on all of them, and both engines agree. Long English,
  Japanese, Chinese and the gear session are identical in every output; long English
  took 5 second looks, all of them first looks that read the unit as a 5,
  which stay unread. On the map sessions the readings are the same seconds
  for the same messages: the English one took 5 second looks and the Chinese
  one 4, and 3 of them read messages whose first look had a stray mark
  before the opening ("ẠỊPortal running hot…", "上能量塔过热…"), so 15, 10
  and 119 s were confirmed 0.10 to 0.15 s sooner, the last two from a frame
  0.10 and 0.25 s earlier. The freed places went to header reads, and 2 and
  5 frames moved to an unknown header phase.
