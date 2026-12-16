# Measurement notes

How this repo reads its own runs, and the numbers behind two decisions that
were made by measuring rather than by looking. Kept short on purpose: each entry
exists because something was read wrong once.


## An empty result from a finder is a claim about the finder

Two probes in one afternoon reported the opposite of the truth, and both were
the instrument rather than the code:

- **Focus survives between tests in one file.** A probe reported that the seek
  slider's arrow keys do nothing. They work: the slider was simply not focused,
  which is correct. A second version, with the same harness and the tests in a
  different order, reported that Arrow Right worked and Arrow Left did not. The
  only difference was which test ran first. Measured properly, on a fresh tree
  per test with Tab before the key: Arrow Right from 1:00 sought 1:12, Arrow
  Left sought 0:48, and a semantics increase sought 1:12. `pumpFresh` in
  `test/support.dart` pumps an empty tree and drops focus first, so a test
  starts where a launch starts.
- **A finder can find the wrong node and say nothing.** `getSemantics(find.
  byType(Slider))` returns the nearest ancestor: label "", value "", zero
  actions - indistinguishable from a control with no accessibility at all. The
  slider's own node carried `value: "Position 1:00"` with increase and decrease.
  `semanticsSaying` walks the tree to the node that says what the test expects,
  and fails with the predicate it was given rather than handing back an empty
  node.

- **`find.descendant` excludes the finder's own widget.** A check for "an icon
  and its label sit together" searched for the label inside each row with
  `find.descendant(of: row, ...)`, and the planted defect - a `Spacer` between
  the two - came back clean. The search was inside the row it was asked about,
  so a row whose only text was the row itself matched nothing and "nothing
  wrong" looked like a pass. The guard now measures the row's own children and
  is proven by planting the defect and watching it fail (`splits=1`).

The rule: before believing a probe that reports nothing, prove the probe can
report something. The cheapest proof is a case that must be non-empty.

## A parenthesised marker is right only where the paragraph is right

The missing-file marker is Arabic inside a line that usually also carries a
Latin track name. Where it is drawn inside an RTL paragraph the engine mirrors
the pair, so `(الملف غير موجود)` opens on the right and closes on the left,
which is correct - verified in the frame, not from the type.

That is a property of the surrounding paragraph, not of the string. Put the same
literal in a title bar, a tooltip or any left-to-right context and the pair
mirrors the other way with no warning. Where the marker must live outside an RTL
paragraph, give it its own direction (`Text(..., textDirection: TextDirection.rtl)`,
which is what `UserText` does for the name beside it) instead of trusting the
ambient one.

The second half of the same lesson: the strike belongs on the name, not on the
sentence that reports it. One `Text` holding the name and the marker resolves
their order itself and a single `lineThrough` runs through both, so the line
that says "this was skipped" reads as cancelled. Name struck, marker plain, two
widgets - in the queue list, the up-next sheet and the notice alike.

## A switch the harness flips is a path nobody runs

The mechanism, first: **injecting a fake backend silently moves a test onto the
harness path.** The app decides `checkFiles` from whether a backend was injected
(`widget.backend == null`), so a test that hands in a fake is on the branch the
user never runs, and nothing says so at the call site.

The incident: the missing-file notice was built, drawn, inspected and accepted -
and it never appeared on the build people run. The engine checks the file itself before
handing it to the backend (`checkFiles`), that check is on in the app and off in
the tests, and only the branch the tests took ever recorded the skip. Every
piece was true; the assembled thing did nothing.

The rule, in order of preference:

1. **Invert it where you can.** The shipped path is the one under test and the
   harness path is the documented exception. A default that makes tests easier
   and production different is how this happens.
2. **Where you cannot invert, every switch that differs between the harness and
   the shipped build gets at least one test at its shipped value** - the value
   the person who runs the app is on, not the default and not the convenient
   one.
3. **Audit the flags for the same shape.** Each one is either a path with no
   coverage or a path with the wrong coverage; say which.

The audit as of this note:

| switch | shipped | in the suite | category |
| --- | --- | --- | --- |
| `AudioEngine.checkFiles` | on | off at 28 call sites | **wrong coverage** - the suite drove a backend error the app never produces; now covered at the shipped value in `missing_mark_test.dart` (engine) and `skip_notice_test.dart` (the notice itself) |
| `PlayerPage.persist` | on | off at 83 call sites, on at 4 | covered at the shipped value by `restore_index_test.dart`, `load_failure_test.dart`, `shot_queue_test.dart`; thin, not absent |
| `NowPlayingPage.debugLyricsFade`, `PlayerPage.debugClearConfirm` | on | tests set them explicitly | fine by construction: the shipped value is the default and the exception is named at the call site |
| `backend == null` (the wiring that sets `checkFiles`) | true in the app | false whenever a test injects a backend | **structural cause**: injecting a backend silently moves the test onto the harness path, so this is the one to keep in mind when adding a fake |

## A clock is printed, never asserted

A scale test that asserts a duration asserts the runner: it fails on a busy
machine and passes on a fast one, and it says nothing about the code. So the
timing is printed - `SCALE rows=40000 flagged=1000 cold=1514us cached=0.08us
list=1624us` - and what is asserted is the answer (the count is the number of
flagged rows, the list has that length). The printed line is read once, by a
person, next to the number it has to beat; the assertion runs on every build and
never goes red for the wrong reason.

## Read a run's status before its numbers

A failed build produces no measurements. The log of a run that did not compile
still contains the previous run's numbers, or nothing at all, and either reads
like a result. So: check the run's conclusion first, and only then read what it
printed. A harness that surfaces a measurement from a run that did not build is
broken and should refuse to report, not report something.

The cost of getting this wrong is not a wrong number, it is a number about the
wrong code that then gets argued with.

## The playlist menu hangs under its button

The menu at the top of the player is a `PopupMenuButton` with
`PopupMenuPosition.under`. The default centres the menu on the button and clamps
it to the screen margin, which for a top-bar button put the menu's surface at
y=8 while the button ran 6..54: the menu covered the header row and started 46px
above the button's bottom edge.

With `under`, at 320x568 and at 280x700, the first item starts at y=54, which is
exactly the button's bottom, and the trailing edges agree to 0.0 (in Arabic the
trailing edge is the left one). The 8px between the menu's surface top and its
first item is the menu's own padding, not an overlap.

The menu's width follows its widest row, not the number of rows, so adding
playlists never moves it. A name long enough to hit the opposite margin does:
the menu clamps, ellipsises the name (`didExceedMaxLines`, 556px of text into
280px of row) and its trailing edge shifts inward by 28px at 320 wide and 52px
at 280 wide. That is the clamp, not the menu landing somewhere new per playlist.

## The lyrics fade is proven by removal

The lyrics band fades its outer 8% so a line that rests across the viewport edge
is not sliced. The gate that measures it lives in
`test/now_playing_layout_test.dart` and needs two things to be meaningful:

**A scroll offset that puts a line across the edge.** At rest the band's edge
rows fall in the line's own leading, so there is no ink there with or without a
fade, and two versions of the gate passed on a page with no fade at all. The
offset is driven to half a line (19px) before measuring.

**A plant.** `NowPlayingPage.debugLyricsFade = false` takes the mask away, and
the same rows are measured on the same page. Removing the mask has to light the
edge up; otherwise the gate is measuring the page and not the fade.

Baseline at 320x568 with a line across the top edge: the band's edge rows are
2.15 and 2.09 against a blank maximum of 15.24, and the brightest row in the
fade zone is 21.12 with the mask against 46.29 without it.

The 280x700 band holds five lines and the demo has four, so no line crosses that
band's bottom edge and the test records that edge as having no ink rather than
asserting about it. It requires at least one edge to carry ink, so the plant
cannot pass by measuring nothing. If a fifth lyric line is ever added to the
demo, that bottom edge starts asserting.

A per-row profile across the fade zone was tried and does not work as an
assertion: the mask multiplies ink that varies row to row, so past the middle of
the zone the numbers are the glyph's shape rather than the gradient
(2.2, 6.0, 10.1, 14.7, 21.1, 5.8, 9.3, 13.3 at 320). The ratio of masked to
unmasked at the same row divides the ink out and is the right formulation; it
needs the two captures to be the same geometry, so compare the ink's bounding
box in both before dividing.

The ramp, measured at 320x568 with the half-line offset: 0.05, 0.16, 0.27,
0.38, 0.49, 0.60, 0.71, 0.82 across the eight rows of the nine-row zone that
carry ink, about 0.11 a row. The gate in `test/now_playing_layout_test.dart`
requires every step to stay between -0.10 and +0.25 and the two ends to be at
least 0.60 apart. Where the ramp finishes cannot be measured on this line: the
ink stops at the zone's inner edge, so there is no row further in to sample,
and the first version of that bound - "0.90 within three rows past the zone" -
failed on an empty list rather than on the fade. The other end is measured in
the middle of the band instead, where the mask is identity and the rows of ink
have to come through at 0.95 to 1.05 of their unmasked selves. With the mask
off every row divides by itself, the profile is 1.00 across, and the same
verdict function refuses it: that is the plant.

The ink box is compared outside the fade zone, not over the whole band. Over
the whole band the masked capture runs 1..112 against the bare 0..113, which is
the fade working - it drives the outermost row below the floor - and a check
that cannot tell that apart from a different picture would refuse every correct
capture. Outside the zone both read 32..83, and the masked box must also sit
inside the bare one, because a mask can hide ink and cannot create it.

## A fake that cannot fail the way the real system fails is not testing the same system

ReplayGain did nothing on a real player while every test of it passed. The
engine read mpv's `metadata` property the instant `open()` returned, and
`open()` returns when the loadfile command is accepted, not when the file has
been parsed - so the read can come back empty, and an empty read is
indistinguishable from a file with no ReplayGain tags. The gain stayed at
unity, the volume was applied unchanged, and nothing anywhere said so.

The tests could not see it because the fake backend answered `property()`
synchronously and always, from a map that was already filled. A fake that never
says "not yet" cannot fail this way, and a suite built on it is measuring the
fake's generosity. The fix is not a better fake in general; it is a fake that
can be wrong in the specific way the real thing is wrong - here, an empty read
first and tags after the length arrives. ReplayGain was removed from the player
on 2026-12-07, and `test/replay_gain_test.dart` was removed with it; the lesson
was not. `FakeBackend.properties` in `lib/core/backend.dart`
still answers `property()` from a map a test fills, so any test that needs an
empty read first can replay the same shape.

The same shape appeared twice more in one night: a toast test whose harness had
no gesture bar to clear, and a meter whose plugin returned success over nothing.
In each case the double was more generous than the system, and the pass meant
nothing.

## A red main is not always a bad commit

Read the failing step and its log before reaching for a revert. On 2026-12-08 a
push to main went red in the android job with "Repository Gradle Central Plugin
Repository is disabled due to earlier error" and "Gradle threw an error while
downloading artifacts from the network" - infrastructure, not code. The test and
windows jobs on the same commit passed, and the tree was byte-identical to a
commit that had built fine.

Reverting there would have been a lie about what happened: it would have told
everyone the change broke the build, and the next person would have looked for a
bug in a commit that had none. The right move was to re-run the failed jobs and
to leave the failing run in the record rather than erasing it.

So: check the conclusion first, then the step, then the log. Revert when the log
names something the commit did. Re-run when it names the runner, the network, a
registry or a quota. When it names neither, say so and ask - do not pick the
quieter of the two.

## A geometry walk is only valid for one column

`test/keyboard_traversal_test.dart` asserts that Tab follows the eye: it takes
the focused box at each stop and requires each one to be below the last, or to
its right when they share a row. That is true of a single column, and this page
is two columns at 1100 wide - a 380-wide library pane beside the queue.

It held for years because the queue's rows were themselves Tab stops, so the
walk never got as far as the second column's lower half. The moment the queue
became one stop and the walk continued into the left pane, the check read a
legitimate move - down the left column, then over to the right one - as a jump
backwards, and failed a page whose keyboard order was correct.

The lesson is the same one the slot numbers exist for: a measurement of where
boxes landed can only answer a question about one layout. Once the order is
declared as numbers (`FocusSlots`), the assertion that matters is that the
numbers are visited in order, and the geometry walk is the thing that catches a
layout the numbers do not describe - not the thing that defines the order.

So: do not widen this check's tolerance to make a two-column page pass. Give
the sections their numbers and assert the numbers.

## One stop with forwarded focus traps Shift-Tab

The second attempt at the queue composite made the queue a single Tab stop and
handed focus to a row inside it, with the row nodes marked `skipTraversal`. Tab
in worked: the queue cost one step forward. Shift-Tab did not. Walking back
from a row, the engine stepped between rows inside the queue instead of leaving
it, so eleven Shift-Tabs never got above the queue and the mirror check had one
stop to compare.

`skipTraversal` keeps a node out of the traversal order; it does not stop that
node being the focused one, and a focused node that the policy has excluded is
where the two directions stop agreeing. If the queue is one stop, the focused
node has to be the queue's own node in both directions, with the row cursor
carried as state and the rows never taking focus at all - or the rows stay
traversal nodes and the queue is not one stop. Those are the two honest shapes;
the half of each that shipped into a failing test is not.

## The reorder callback reports the final index, so the decrement is the bug

`onReorder` reported an insertion point that needed `if (newIndex > oldIndex)
newIndex -= 1` before the list could be updated. `onReorderItem` reports the
index the row ends at, already adjusted for that row's removal, so migrating
means deleting that line rather than keeping it. Keeping it moves every downward
drag one row short and leaves upward drags correct, which is why the test that
pins this drags both ways: `test/queue_reorder_test.dart` fails on the downward
case alone when the decrement is put back, and passes both ways without it.

## An Arabic screenshot with boxes in it is a broken instrument

The test engine draws text with a bundled fallback face (DejaVu) that has Hebrew
but no Arabic. Any Arabic glyph the app's own fonts do not cover renders as a
tofu box, so a screenshot full of boxes says nothing about the product: it says
the harness never loaded the font the app ships. That is what happened to the
first Arabic settings capture, and every frame check read after it was reading
the instrument's failure.

Two things make Arabic render in the engine, and both are needed:

- The asset face has to be loaded by the harness (`loadTestFonts` in
  `test/support.dart` loads `assets/fonts/NotoSansArabic.ttf`).
- The theme has to name it as a fallback family. Two faces declared under one
  family name do not fall back to each other in this engine, so a theme that
  bundles Noto as the second face of the same family still draws boxes.

Measured in a probe on this run: with no fallback family declared, the
Arabic-Indic digits U+0660..U+0669 draw as boxes; with
`fontFamilyFallback: ['NotoSansArabic']` the Arabic letters draw and the ASCII
digits in the same paragraph keep their Latin shapes. So when a frame check
disagrees with a screenshot, check the font path before believing the check.

## The row's trailing control mirrors, and the check has to say so

In English the settings switch sits at the row's trailing edge on the right; in
Arabic the same row puts it at the left, with the label on the right. Measured
on the fade row at 420 wide: English switch `Rect.fromLTRB(344, 676, 404, 716)`
with the label at `16..328`, Arabic switch `Rect.fromLTRB(16, 676, 76, 716)`
with the label at `92..404`. The switch is 60 wide in both, so nothing shrank or
overlapped; the whole row flipped.

That flip is the correct behaviour, and it is the opposite of what an
un-mirrored row would show: a row that did not mirror would leave the switch at
the right in Arabic. A check on this has to assert the switch's edge relative to
the label in both directions, because a check that asserts a fixed side passes
on the day the direction is wrong.

## Fifty thousand tracks do not need an index, and the grouping is the cost

The plan carried "SQLite if 50k+ tracks is slow" for long enough that it read
like a queued task. Measured instead, on this machine, through the real store
(`test/library_store_scale_test.dart`, which prints a `SCALE` line and asserts
only the round trip, never a clock):

    SCALE 50000 tracks: json 10.3 MB, encode 347ms, decode 405ms,
    save 473ms, load 296ms, group 230ms (4000 albums, 800 artists)

Two runs on this machine, because one run is an anecdote: the second printed
encode 325ms, decode 348ms, save 396ms, load 246ms, group 200ms. The figures
below are the slower of the two, so the conclusion is stated against the worst
run rather than the best.

So a library of fifty thousand tracks is a 10.3 MB document that decodes in
about four tenths of a second, and the whole save-and-load round trip is under
a second. An index would buy back a fraction of a second on a start that also
waits for the window, the engine and the first cover, and it would cost a
migration of the file he actually has.

The number that stands out is the last one: `albums()`, `artists()` and
`genres()` are recomputed from every entry each time the library screen asks,
230ms for this library. That is a per-call cost inside a screen that can rebuild
while someone types, which is a different problem from start-up and has a much
cheaper answer than a database: compute the grouping once and invalidate it when
an entry changes.

What would reopen the question: a library where `load` is measured in seconds
rather than tenths, or a screen that needs to query by something other than the
folded text. Neither is true today, and the measurement above is what says so.

## The grouping cache is invalidated by the write, not by the caller

The library screen asks `albums()`, `artists()`, `genres()` and `folders()` on
every rebuild, and each call regrouped every entry: 253ms for fifty thousand
tracks, on a screen that can rebuild while someone types. They are now computed
once and kept until something changes.

The thing that decides whether that is a cache or a bug is what invalidates it.
A counter that one caller raises is a cache keyed on one code path's idea of
"changed": the other paths write the same data and the grouping goes stale, so
the screen shows an album under a name it no longer has and nothing reports a
miss. So the invalidation is attached to the data instead:

- `GxEntry`'s setters for the fields the groupings read (title, artist, album,
  genre, track number, year, duration) call a change callback.
- The library sets that callback on every entry it holds, and clears it on the
  way out.
- `GxLibrary.entries` is a `_GxEntryMap`, a `MapBase` that attaches the callback
  and raises the revision on every insert, remove and clear. It is a type and not
  a plain `Map` so there is no door left that puts an entry in without the
  grouping knowing.

One mistake worth keeping: to prove a planted control, do not edit a tracked file
and then run `git checkout` on it. That throws away the uncommitted work the
plant was tested against as well as the plant. Copy the file, plant in the copy's
place, copy back.

`test/library_group_cache_test.dart` writes through each of those doors and asks
the grouping afterwards: an entry's own setter, every field in turn, the edit
path, a removal, its restore, and a scan that adds a file. With the invalidation
removed, five of its six tests fail - which is the point of writing them.

Measured after the change, same fifty thousand tracks:
`group 253ms, group again 0ms`.

### The one hole in that cache, and the rule that closes it

`GxEntry.groupingWriters` lists every field the groupings read, with a writer for
each, and the cache test drives itself from that map rather than from a list of
its own. What it cannot catch: a field added to a grouping and never added to the
map. Nothing can enumerate a class's fields at test time, so that field would
group stale and every test would stay green. Proved by deleting the notify call
from one setter: the test failed with "writing year left the groupings stale".
Proved the other way too - a field left out of the map entirely is invisible.

So the rule is: adding a field a grouping reads means adding it to
`groupingWriters` in the same edit. The comment sits on the fields themselves,
where the next person meets them, not only in this file.

If a stale grouping ever turns up in the wild, the fix is not a better comment.
It is to make the groupings read their inputs only through the map - a getter per
grouping that pulls every field through `groupingWriters` - so a field that is
not in the map cannot be read by a grouping at all, and the hole closes
structurally. That is the known next step if the convention fails; it is written
down here so the decision is already made when it is needed.

## A visualizer can have a level and still not have a spectrum

The plan has carried "visualizer" as one item. It is two, and only one of them is
honest today.

mpv does not hand out PCM samples through this backend, so an FFT would have to
invent its input: whatever it drew would be a drawing, not a measurement of the
audio. What mpv does hand back is `astats`, a libavfilter measurement filter, and
that is available because the equaliser already runs a libavfilter chain - the
same build, the same mechanism. `astats` reports an RMS level per frame, which is
a real number about what is playing, and it is enough for a level meter.

So `lib/core/audio_level.dart` is a level meter, and says so in its first line:
dBFS in, a 0..1 bar out, a rise that is immediate because a missed transient is
what a meter is for, and a fall that takes about a third of a second because a
bar that drops between frames reads as broken. `test/audio_level_test.dart`
holds the parser (a bare number, a keyed number, a number with a unit, and the
non-numbers `inf`/`nan`/`null` which are a failed read and not silence), the
mapping, the rise and fall, and that the same level always draws the same bars.

The engine polls it only while something listens, and puts the measuring filter
into the chain only then - one place builds the chain (`_afChain`), so the
equaliser and the meter cannot each build their own and drop the other. Both of
those are asserted against the fake backend's filter string.

**Verified against a real mpv**, on a runner, by
`.github/workflows/level-source.yml` running `tool/level-source-probe.sh`. The
first property path this code used was wrong, and the probe is what caught it.

### The level source, measured

The filter measures, and it discriminates. Two tones twenty decibels apart,
through `astats` with `metadata=1:reset=1`, on this machine with ffmpeg:

    loud  (-6 dB)  RMS level dB: -27.064210
    quiet (-26 dB) RMS level dB: -47.064660

Twenty decibels apart, which is the difference that was asked for. So the
measurement is real and it moves with the audio, and a check that plays two known
levels is a check that a constant reply cannot pass.

mpv's own property path, on a runner with mpv and no sound card (`--ao=null`
discards the samples but still runs the filter graph):

    key in use: af-metadata/gxlevel/lavfi.astats.Overall.RMS_level
    loud   -6 dB tone reads: -8.998121
    quiet -26 dB tone reads: -29.001037
    no filter in the chain:  <nothing>
    measured gap: 20.00 dB (expected about 20)
    level source verified

Two things that run taught, both now in the code and the tests:

- **The path is under `lavfi.astats`, not under the label.** The lavfi wrapper
  prefixes the keys it publishes, so a labelled astats filter answers on
  `af-metadata/gxlevel/lavfi.astats.Overall.RMS_level`. Reading
  `af-metadata/gxlevel/Overall/RMS_level` - the shape mpv's documentation
  describes for a filter's own metadata - returns nothing at all, and a meter
  reading nothing is a meter that never moves. `AudioEngine.levelProperty()`
  builds the name from the same label the chain carries, and
  `test/audio_level_test.dart` asserts both the exact name and that the label in
  the path equals the label in the filter string, so the two cannot drift apart
  again.
- **A probe needs a channel the log level cannot close.** The first two attempts
  read the terminal status line, which never reaches a runner's log, and the
  third printed through mpv's log at info level while the probe ran with
  `--msg-level=all=no`. All three reported nothing for everything, including the
  case that is supposed to be nothing. The script now writes to stdout directly,
  and the probe prints the raw output of one run before it reports, so a silent
  probe and a silent property look different in the log.

### When the instrument is wrong and the code is right

The first attempt at a full-scale frame of the level strip failed, and the
failure was the engine working: the frame harness queued a track but never
started playback, the engine reported the read as failed because nothing was
playing, and the bars sat on their floor. The fix was to make the harness play,
not to seed the meter's state. A flat meter in a frame is therefore two
possibilities, and the order to check them is: is anything playing, then is the
filter in the chain, then is the property name the one mpv publishes. The
screenshot that settled it is the loud one; a resting frame cannot show a meter,
because a resting meter is a line by construction.

What the probe does not prove: nothing here has played through a real audio
device, and the meter's numbers have not been compared against what a person
hears. The readings are RMS from the filter graph, which is what a level meter
wants, and the -9 dB reading for a -6 dBFS tone is the filter's own scale (it
reports the RMS of the sample window, not the peak).

## A revision read off the data, and what it does not cover

The missing-file count and the smart lists are both computed by walking the
library, so both are cached against a revision. That revision is read off the
data (how many entries, favourites and recent rows there are, which row is
newest, the sum of the play counts) rather than bumped by the writers that
change it, because a writer that forgets to bump hands back a stale answer and
the list of writers is the thing that drifts.

The price is a documented blind spot: a rename alone does not change the
revision, so the alphabetical tiebreak in Most played and Favourites can be
stale until the next play, scan or favourite change. The set of tracks is
never wrong, only the order among equal play counts. Measured at forty
thousand entries on this machine, cold versus cached: Favourites 13558us to
about 30-70us, Most played 17628us to about 30us, Recently added 7621us to
about 30us. Sorting once per revision is under a frame; sorting per build was
not.

The scale test prints those clocks and asserts the answers (list lengths, the
newest title, the top count), never the clocks.

## What the funnel does not cover

The funnel that made the playlist own its rows found three mutation sites it
was not looking for, and the third one was in the UI: seven places in the
track editor still wrote `p.paths` directly after the rows became a read-only
view. Ctrl+arrow move, Delete, the drag reorder, the per-row remove button,
both undos and the order restore all threw inside a key or drag handler, where
the framework catches the exception, so the gesture did nothing at all.

Two limits to carry forward:

- The funnel test walks the playlist's own mutators. It does not walk the
  callers of those mutators, so a caller left behind in the UI passes the test
  while the app is broken. The next read-only view will do the same thing in a
  different file; grep the callers, not just the type.
- A thrown exception inside a key or drag handler is invisible to the person
  using the app: no error, no change, no clue. The handlers must not be the
  only place this class of failure can hide.

## Driving a setting through the screen, and the three things that cost time

A saved value can be right in the file and still revert on screen. The
round-trip test in `test/state_roundtrip_test.dart` proves the state survives a
load; it cannot see the control the user touched, the page field it set, the
snapshot written 600 ms later, or the field the rebuilt page reads before its
first frame. `test/settings_persist_test.dart` drives that path and asserts what
the screen draws: a switch's own value, a rendered string, a pixel colour, a
slider's position.

Three facts that are not visible from the code you are editing:

- The theme picker is in its own Appearance sheet (more_vert -> Appearance, or
  the palette button, which the compact layout hides). The equalizer is its own
  sheet too. Tapping `theme-*` after opening Settings finds nothing, and the
  failure reads as a missing key rather than as the wrong sheet.
- The page behind a sheet has sliders of its own - the seek bar and the volume.
  Scope a slider finder to the `BottomSheet` or the count is wrong for reasons
  that have nothing to do with the control under test.
- With persistence on, the page loads tag edits through `path_provider`, which
  has no implementation in a widget test: `MissingPluginException`. Inject
  `tagsFile` (and `stateStore` / `libraryStore`) so the plugin is never reached.

And one ordering trap, worth more than the rest: a page that writes a snapshot
on dispose will save whatever the *ambient* state says at that moment. The
language used to be read from the process-wide `GxL10n.lang` at snapshot time,
so resetting the global before tearing the page down saved English over the
user's Arabic choice. The fix was a page-owned field; the guard is the test
resetting the global before the teardown and requiring the store to still hold
the user's choice. Any value written on dispose should be checked the same way:
what it saves must be what the user chose, not what the process happens to say.

## A pipeline per item is a flake waiting for the list to grow

The coverage check in `tool/gates.sh` compared each test file against the
partition with one pipeline per file:

    printf '%s\n' "$listed" | grep -qxF "$f" || gaps+=("$f")

Under `set -o pipefail` that reports a gap whenever `printf` outlives `grep -q`
and takes a SIGPIPE, which starts as soon as the list is bigger than a pipe
buffer. The gate then printed "test/zz_shot_dialogs_ar_test.dart is in no
shard" on a tree where that file is listed, intermittently, on identical bytes.

Rules that follow:

- A membership test builds an array once and looks things up in it. No
  subprocess per item, nothing to race, and it is faster.
- Any check that spawns a reader per item - `| grep -q`, `| head -1`, `| read`
  - is the same bug waiting for the input to grow. `pipefail` turns the reader
  leaving early into a failure of the writer.
- When a gate disagrees with itself on the same bytes, the gate is the suspect
  until proven otherwise, and the way to prove it is to run it repeatedly and
  keep the output of the run that failed. Eight runs in a row found this one;
  the single failing run before it was reported against the wrong gate for two
  rounds because its message had been cut off by a `tail`.

That last point is the one worth carrying: the record was what found the cause.
Adding `analyze.log` and `analyze-history.txt` to the gate was meant to explain
a suspected analyzer flake, and instead showed the analyzer had passed three
times and the failure was in the coverage check - a different gate, in the same
script. Blaming the gate that printed the message cost two reports.

## A silent catch is a claim nobody signed

Ten `catch` blocks in `lib/` had an empty body. Some of them were right to be
quiet - the prune of old `.corrupt-` copies fails by leaving more files on disk,
not fewer - but nothing at the site said so, and an empty body reads the same
whether the author weighed the failure or never saw it. The rule now: every
catch either notifies the person, logs the site and what was lost, or carries a
comment saying why silence is right here.

Where a catch became a log line, the line names the site and the consequence,
not just the exception: `MPV volume-max not set, slider tops out at the default`
tells a reader which behaviour is missing, where `mpv error` tells them nothing.
`test/silent_catch_test.dart` walks `lib/` and fails on a body with no statement
and no comment, with planted controls proving it can see one. It cannot check
whether the line is useful or the comment true; that still needs a reader.

## An aggregate cannot miss what it never counts

An aggregate built by iterating over the records that exist can never detect a
missing record. It answers "what did I find"; the question that matters is "was
everything there". The two are the same number until one item is absent, and
then the answer reads as a complete, smaller truth: no error, no gap, a total
that is simply lower.

The instance: the closing line in `tool/gates.sh` summed the shard records in
`.gates/<tree>/`. A shard that had never run for that tree had no record, so the
loop walked five files, printed `measured 784 tests, failed 0, not-run 0 (5
shards, 109 files)` and then `gates passed`. `not-run` stayed 0 because nothing
ever asked how many shards there should have been. The tree key had moved when
the run was committed, which is exactly the case that line exists to catch.

The rule: an aggregate over a set is compared against an enumeration of that set
taken from somewhere else, and it fails with both numbers when they disagree.
Here the shard files in `tool/gate-shards/` are the enumeration and the records
are the finding, so the check now prints `0 of 6 shards have a record for this
tree` and fails. The same shape appears wherever two lists are meant to match
and only one is walked: a gate list against the run's list, a plant list against
the rules it proves, a table of contents against the headings, an expected set
of routes against the routes that answered. In each of them the check that
works walks the enumeration and looks each item up in the findings, never the
one that walks the findings and trusts them to be all of it.

Corollary, for the same reason: a count that is printed is not a check. `5
shards` was true and useless. `5 of 6` was the sentence that failed.

## The test passed on the code path next to the one it named

Two failures with one shape, a week apart. A guard read `git log -1`, which is
the checked-out commit and not the commits being pushed, so a branch whose tip
said `[skip ci]` carried a commit without it straight through: green, and
narrower than the rule it claimed to enforce. And a test for "the library store
never throws" put a directory where the library file should be. `File.exists()`
is false for a directory, so the store returned an empty library before it ever
read, and the test passed with the promise deliberately broken.

Both are the same mistake: the check ran somewhere adjacent to the thing it
named, and neither the message nor the green said which. What catches it is a
plant - break the code the check claims to cover, and require the check to fail.
A test whose plant still passes is not evidence about the code; it is evidence
about the harness. Every guard added since is reported with its plant, and a
guard whose plant is not possible is reported as observed rather than enforced.

## I read the call site, not the file

The same sentence as "a survey is not a glance", and it is the same mistake.
Asked to count which subscriptions were cancelled, I read the shape of the call:
`session.interruptionEventStream.listen(...)` with no `.cancel()` on the line
looked uncancelled, so I reported two of them as leaking. They are collected in
a `_subs` list and cancelled in that class's dispose, four lines further down the
file. The error ran in the direction that flattered the work - a defect found is
more satisfying to report than a defect absent - which is the direction that
usually survives.

The rule that comes out of it: a count is a claim about files, so it is made by
reading the files. When a grep is the only way to see the shape, the grep gives
the worklist and the file gives the answer.
## Count the thing you are asking about, not its wrapper

Two counts of the same page, an hour apart, on the same bytes.

The question was which controls on the player screen a keyboard cannot reach,
because this page declares its Tab order as a list of numbers and a focusable
control without a number is outside that order. The first count asked the widget
tree for widget types - `IconButton`, `InkWell`, `GestureDetector` with a tap -
and answered 74 controls, 22 of them with no order above them.

Both numbers were wrong. A wrapper is not the control: `GxIconButton` builds its
own `GxFocusSlot` inside itself, so the order sits *below* the wrapper and
looking above it finds nothing, while the control underneath is properly
numbered. Counting wrappers answered a different question - how many widgets
have a tap handler - and the answer to that question is not the answer to "which
controls can the keyboard reach".

The second count asked for focus nodes, which is the thing the question is
about, and answered 7 nodes of ours: 4 numbered, 3 not. Seven describes the
page. Seventy-four describes a survey of widget types.

What the three that are not numbered turned out to be is the rest of the rule.
One is the page's own root node - focusable, and deliberately outside the order,
because it is the window and a ring around the window says nothing. Two are rows
inside a menu, reached with the arrow keys from the stop that opened the menu,
which is the same distinction the queue rows already make in `FocusSlots`: not in
the Tab order, because they are reached from inside another stop.

So a check over this page is a partition, not a filter: every focusable node is
exactly one of numbered, reached-from-a-named-stop, or the root, and the three
counts are printed. A node in none of the three is the failure, because it is
the one nobody has decided about. And "reached from a stop" has to name the stop
rather than say yes: a boolean is a flag that outlives the fact it recorded, the
same shape as a header flag printed on every later frame after the header it was
about is gone.

The general rule, in the form the next reader needs: when the count is of things
that must be classified, the check is a partition with every class counted, and
the failure is the item that falls in none of them - not the item that fails a
yes/no, which can only ever say that it failed.

## A test that puts the app in the background makes every later UI assertion inert

`test/library_flush_test.dart` flushes the library by sending
`AppLifecycleState.paused` before a load lands. That is how the flush is tested,
and it is right for the write. Everything the same test then asserts about the
UI is not: a paused app advances no frames, so a route's exit animation never
runs, and a sheet that was told to leave stays in the tree.

This cost an evening. Tapping outside the editor sheet left it open, in six
different attempts, and it read exactly like a product bug - a sheet that
ignores a barrier tap feels stuck to the person using it. Two measurements
settled it. The same tap in the same test, with the app sent back through
hidden, inactive and resumed first: the editor closes, 1 to 0. A clean test with
no lifecycle event at all: the editor closes too. The two full-screen
`ModalBarrier`s in the tree were the framework's own, not an orphaned route, and
three back presses doing nothing was the same missing frame.

The rule: after a test changes app lifecycle state, send it back to resumed
before asserting anything the user could see, and treat an inert tap as
unproven rather than as a defect until the app is running frames again. A
paused frame is not evidence about the app; it is evidence about the harness.

## The load case, and what it took to make it a trap

The case "an edit made while the library is still loading is not thrown away
when the load lands" began life as a guard: it passed on the tree before the
fix, because it read the editor's own rows, and an open editor holds its own
copy of the playlist's paths. The page's library being replaced underneath it
was invisible there.

With the app resumed, the sheet dismisses, and the case reads the surface a
person actually comes back to: the queue. It closes the editor with a tap
outside it, opens the playlist chip sheet, taps the playlist, and requires the
playing row (`queue-cursor`) to be the track the keyboard moved to the top.
Measured: "Alpha Trio - Amber" plays. Against the tree before the fix the same
case fails - the queue plays "Gexo Quartet - Blue Hour", the order the load
started reading - so the load replacing the session's library is a real,
user-visible defect, and the fix that keeps the session's copy is measured by
it. The other half of the same commit, a refused write keeping the edit
pending, is trapped by "an edit refused while the gate holds is written when it
opens", which fails on the pre-fix tree as well.

## A name that gives way has two numbers, not a judgement

At 320 wide with 1.6x text a queue row drew "Gexo..." - the artist's first
word and nothing that names the track. The fix is not to measure the row and
decide case by case: at 420 wide with normal text the joined name "Neon
Harbor · Night Drive" does not fit either, and dropping the artist there would
remove it from an ordinary phone, where the artist is what tells two
recordings of the same song apart.

So the boundary is written down in `player_page.dart` as two constants:

- `queueNarrowWidth = 360` - below this width the row shows the title alone.
- `queueBigText = 1.3` - above this text scale the row shows the title alone,
  read at the row's own font size so a non-linear scaler is measured where the
  text is drawn.

Outside those two numbers the joined name is drawn exactly as before, and the
tests that assert the artist on an ordinary phone stay green. A whole title is
worth more than an artist beside a cut title; an artist beside a whole title is
worth more than a title alone. Which of the two you are in is a number, not a
matter of taste, and this is the second of them.

## Two thresholds, and which one applies to what

Text holds 4.5:1 against what is behind it. A graphic that carries meaning -
an icon, a focus ring, a divider that separates - holds 3:1. The difference is
the standard's, not a preference: small text is harder to read than a shape,
and one threshold for both either dims the shapes or brightens the text past
the palette's design.

Measured on the Light palette, hand-picked alphas of the text colours:

  text 0.8        8.96 / 8.47   passes
  text 0.7        6.26 / 6.01   passes
  text 0.6        4.48 / 4.35   fails
  lcdText 0.7     3.91          fails
  lcdText 0.6     3.11          fails as text, passes as a graphic
  playlistText 0.6  4.10        fails

So an alpha cannot be read off the source and trusted: 0.7 is fine for one
colour and under the bar for another. `quietTone` computes the alpha that
clears the threshold on the surfaces the tone is drawn over, `quietText` is the
4.5 one and `quietGlyph` the 3.0 one.

Two places still carried a hand-picked alpha under the bar - the queue row's
number at 4.10 and the strip's artist line at 3.91 - and both are quiet tones
now. test/quiet_text_threshold_test.dart measures every palette's quiet tones
and refuses those two patterns by name, so the next hand-picked alpha under the
bar fails rather than ships.

The level meter was the third: its bars were drawn at 0.55 of the accent text
colour, which is 2.07:1 on the light palette's window - a meter that exists to
show a measurement, under the floor for a graphic. It reads `palette.levelBar`
now, computed at 3:1 on both surfaces it sits on, and the palette test measures
it on all six palettes.

## One box is not an instrument, it is a box

Every "gate passed" in this file was measured on one Linux box. That is a fact
about the box, not about the code, and the difference showed up in the plainest
way: a guard read an Arabic file as cp1252. On the Linux box the suite was
green. The same tree on Windows was red, because the machine's default codec
was different and nothing in the code had changed at all.

Until now the only CI was `windows-verify.yml`, which runs on the `win-verify`
branch and answers a different question (does a second launch bring the window
back), and the workflows that watch `main` are skipped by the `[skip ci]` every
ordinary push carries, because nothing is built without the owner's word. So
there has been no daily, automatic proof that the suite passes anywhere but
here.

`.github/workflows/windows-gate.yml` runs the suite on a Windows runner once a
day at 03:17 UTC and publishes nothing: no artifact, no release, no tag, no
installer. It is a test run and only that, and `test/workflow_guard_test.dart`
refuses the file if it ever grows an `upload-artifact`, a `flutter build` or an
archive step.

Where the result is read: the run list at
https://github.com/abodo-git/GexoPlayer/actions, filtered to "Windows gate",
and the job's own summary, which carries the head, the number of tests that
ran and the number that failed. A run that never happened is not green. The
daily pass says "not run" rather than letting the last green speak for a tree
it never saw - the last Windows run before this was written was Dec 11, 2026,
against a tree from days earlier.

## A screenshot is one position of a scroll, and one size of a glyph

Two false defects in one morning, both from reading a picture instead of
measuring what was drawn.

The first: the album grid's first cover looked like it said "اليوم غير معروف"
- "the day is unknown" - where an unknown album should say "ألبوم غير معروف".
At 420 wide the two words are a few pixels apart and the difference is one
letter shape. The grid draws `_shown(a.name)`, and `_shown` maps the library's
own fallback through the catalogue, which carries "ألبوم غير معروف". There was
no defect: there was a reader squinting at 12-point Arabic in a PNG. The rule
the repo already had for numbers applies to words: assert the drawn string
(`find.text`, a key, or `tester.widget<Text>(...).data`), never read it off a
screenshot.

The second: the tag editor's note - "Saved in GexoPlayer only; the audio file
is not changed." - appeared cut at "only;" with a semicolon promising more. It
was the last line of a scrolling body and the screenshot caught the scroll
mid-way: with the keyboard up the fields scroll to the focused field and the
note sits below the fold. Pinning the note under the body was tried and
measured: at 320x568 and 1.6x text the frame overflowed by 78 pixels, because
a pinned line is a line the scrolling area no longer has. The scroll edge is
not a clip; it is a position, and a screenshot has one too.

So before a screenshot becomes a defect, two questions: is the thing I am
reading a measurement or an interpretation, and is the frame a finished state
or a moment in one? If the answer needs the second, the instrument is a widget
test with a rect or a string, not a picture.

## A control can have a name and still be unusable

The tools row had a test for each button's name, but that could not tell
whether the same node exposed a tap or a value. The sleep button had a name
and no tap, then lost its name when the countdown took its place. The speed
button kept its name and tap but returned an empty value even at 1x.

The widget tests now read the name, action and value from the same semantics
node. They invoke the tap through the semantics owner, check what opened, and
check the updated value. For playback speed this opens the menu, chooses 1.5x,
and verifies both the new semantics value and what reached the fake backend.
This verifies the Flutter interface, not the way a physical screen reader
pronounces the value.

## A diagnostic number is not a test count

The Windows job summary searched the full log for a plus or minus followed by
numbers. A two-test passing fixture with a cleanup filename of
`sample-123+87.flac` was reported as 87 run and 123 failed. The job's exit code
still came from the test command; only the numbers in the summary were wrong.

The job now uses the expanded reporter and reads the terminal report's
counters. A partial or missing log reports unavailable, not zero failures. The
check includes CRLF input, an interrupted run, a red run and skipped tests.
These checks were run locally; the scheduled Windows runner has yet to confirm
the workflow end to end.

## A seek belongs to the track it started on

Two tracks with the same length are still two tracks. The first fix cleared a
released seek's held value when the path changed. That did not cover a finger
still on the slider. When the next four-minute track arrived mid-drag, the test
moved the old finger and let go. The new track got a seek to 3:10.

The slider now cancels the drag on a track change. The regression sends the
remaining move and release events and verifies there are no seeks. Then a
fresh gesture seeks once. Real-device scrub timing is still unmeasured.

## Requesting a pause is not the same as pausing

The sleep timer lowered the volume to zero and asked the backend to pause,
then restored the volume without waiting. The original fake completed the
pause immediately. A fake that waits for acknowledgement measured full volume
(80) while the backend was still playing. The timer now keeps the fade at
zero until the pause finishes, then restores the user's setting. A replaced
timer's pending pause cannot restore the new timer's fade. This measures the
order of calls and state, not the sound on hardware.

A pause can also precede a late engine event. Two regressions send an event
only after the fake backend has paused: a missing-file error and a track
completion. Either used to open the next file and start playback. The sleep
pause now clears playback intent, and neither event may advance a paused
queue. Normal completion while playing still advances it.

## The next track is not the track that finished

Reading the queue's current row after calling `next()` reported the newly
selected track to the completion callback. The counter correctly rejected it
because it belonged to the previous start. The wired regression finishes the
first of two tracks without a position tick at the threshold. Before the fix
the second track started and history stayed empty. Now the first track is
counted once and goes into Recently Played. The second track is still opened
but is not counted just for starting.

## A play must reach the library on screen

The player binds history before loading the library. The binding kept the
startup object even after the load replaced it. In a widget test with those
two objects kept separate, playing the restored track past 30 seconds left
the loaded library's counts empty. The binding now gets the current library
when it records a play. The same test sees one play on the loaded library and
none on the discarded startup copy.

The binding also used to notify the library on every track start, even though
it had only armed the counter. Starting a track and skipping at five seconds
produced two change notifications and no history entries. The player uses
that notification to mark the library dirty and schedule its save. The same
sequence now produces no history notifications; the first qualifying play
produces one.

## Every preset says its own plural

Arabic counts inflect: 3 to 10 take the broken plural ("5 دقائق"), 11 and up
the singular accusative ("15 دقيقة"). The sleep menu drew one fixed string,
"الإيقاف بعد {} دقيقة", for all seven presets, so 5 and 10 read as the
singular. Measured on a 360x480 window at 2x text in Arabic: the two shortest
presets said "الإيقاف بعد 5 دقيقة" and "الإيقاف بعد 10 دقيقة", while the
cancel row and the right-to-left item order were already correct. Nothing else
in the catalogue put a number next to a unit noun, so this was the only place
the count could not pick its own form.

`trSleepDelay` now chooses the plural from the number, the menu calls it, and
the Arabic menu test reads all seven presets by their exact drawn text. That
test failed on the 5 and 10 strings before the change and passes after it.

## A running countdown stays on screen

The tools row gives up its words when they do not fit, which is right for a
word like "speed". It did the same to a running timer's countdown, and the
countdown is the control's state. Measured at 360x480 with 2x text in Arabic:
while idle the sleep chip said "نوم"; once a 5-minute timer started, the chip
drew its icon only, so the only sign a timer was running was the chip's
colour, and the number was nowhere on screen. The same flip happened at 320
wide with 1.3 text and at 320 and 360 wide with 1.6 text.

The row now drops the speed value first and keeps the countdown as long as the
row still stays in one run, which is what the words were dropped to avoid. The
test reads the countdown inside the sleep chip at 320 and 360 wide with 2x
text, checks it is on screen and hit-testable, and checks the row did not
overflow. At 360 it found no countdown before the change and finds one after.

## The header counted four pixels short per control

The header decides what it can afford by subtracting a width for every control
in the row, and the width it subtracted for an icon button was 40. Measured,
the button is 44: the app's own density stops four short of Material's 48
rather than eight, and the menu buttons are 48. The fit test next to the header
already measured those numbers; the arithmetic beside it still used the old
one.

No 1x case could show the difference, because the shortfall stayed inside the
space the name did not use. At 640x700 with 2x text and an empty library the
row overflowed by 9 pixels, and the same width is clean once the arithmetic
subtracts 44. The new sweep runs 320 to 800 at 2x text and asserts that nothing
overflows at any width.

## A count inside a sentence is not one word

Arabic inflects a noun by the number: zero is named, one and two have their own
forms, 3 to 10 take the broken plural and 11 and up take the singular
accusative. A noun written into a sentence is therefore wrong for most counts,
and the same mistake was found seven times in seven sentences: the sleep menu's
minutes, the search result count, the folder-scan count, the playlist-import
count, the save sentence, the three sentences about skipped, removed and
unwritten tracks, and the playlist's unreadable lines. An eighth, the sentence
for a queue where nothing can play, was found by the test below rather than by
reading: the sweep had missed it.

Every one now passes its count through a counter - `trTracks`, `trAlbums`,
`trResults`, `trLines`, `trSleepDelay` - so the noun follows the number. The
catalogue is read by a test that fails when a string with a count in it carries
one of those nouns, and the five entries that carry one and are right anyway
each state why: two are the singular and plural halves of the sleep menu, one
is the singular branch of the search count, one names a position rather than a
number of tracks, and one is the word "line" inside "a line break".


## The local gate names what it did not run

The full sixteen-shard run used to stand between every commit and a push. It
stopped paying for itself when a push started running the suite on Windows by
itself: the same tests, on the platform that has caught every real failure this
month, without holding a run open for twenty minutes on one core.

So `tool/gates.sh --touched` closes on the shards that hold the change, and the
set is computed, never typed: it compares the tree against the last complete
green run by path and content, and asks each test whether it imports a changed
library file or names a changed tool. A declaration would be a place to hide,
so there is nothing to declare.

What that costs, stated here because a green line invites the reader to assume
otherwise:

- The local line is not a full pass and must never read as one. It names the
  shards it did not run, and says that the suite is measured on the Windows
  push, not here. The analyzer and the pre-push hook gate still run locally on
  every invocation, because they cost seconds.
- The Windows verdict is mandatory reading every cycle. A red Windows run is a
  red main: the next cycle fixes it before it starts anything new, and says so
  in the report.
- The set buys less than it looks like it buys. Measured when it was written:
  touching `test/equalizer_test.dart` puts shard 4 on the hook, touching
  `test/crossfade_wiring_test.dart` puts shard 16, and touching
  `lib/core/audio_engine.dart` puts all sixteen, because its tests are spread
  across the partition. A change to the engine still needs the full run.

The anchor the comparison uses is written only by a complete green run. It was
bootstrapped once, from the tree at 8135aaf, which really did close green on all
sixteen shards; after that it only ever comes from a real run.

## The decoder census

Six defects were found in the crossfade one evening, one at a time, and four of
them had the same shape: something set on the single decoder that existed when
it was written, and never taught about the second one. Volume, pause, speed, the
filter chain. Finding them one per evening is not a method, so the engine has a
census instead.

Every call in `lib/core/audio_engine.dart` that reaches a decoder is one of two
things: on a named side - `into`, `spare`, `old`, `side`, `backend`, it says
which side it means - or on the audible side, and then the line, or one of the
two above it, carries `// one side:` and the reason the other side is not
involved. The reason is the interesting half: an audible-side call with no
reason is not necessarily wrong, but nobody has said why it is right, and that
is the state all four of those defects were in.

The numbers, on the day it was written: 45 call sites, 21 on a named side, 24 on
the audible side, 24 with a reason and 0 without. The defects it named have
since moved calls to named sides and through one helper, so the line now reads
45 sites, 26 on a named side, 19 on the audible side, 19 with a reason, 0
without. `tool/gates.sh` prints that
line every cycle, next to the guard tests, and fails when any site loses its
reason - measured by deleting one reason, which turns the line into `23 with a
reason, 1 without, FAIL` and names the line, and by putting it back.

Three rows of the census are not reasons but defects, marked as such at the site
so they cannot pass for decisions. Each is its own unit, red test first:

1. The resume seek. `_seekWhenReady` seeks the audible side, and `_play` asks
   for it after opening the next track on the spare - so a fade into a track
   with a resume point seeks the track being faded out. The path guard passes
   because the playing path was already set to the new track. Measured before
   the fix: the resume seek arrived on the side being faded out, at 5.000s, and
   the side that opened the track got nothing. Fixed by giving it the side the
   file was opened on; a restore passes none and gets the audible side, which is
   right there because there is only one.
2. The level meter's filter. Turning the meter on during a fade rebuilt the
   chain on the audible side only, so the side about to be adopted had no
   measuring filter in it and the meter went blind at the handover. Measured
   before the fix: the spare's chain was empty while a meter was listening.
   Fixed by rebuilding it on the spare as well, which is where `applyEq` already
   wrote.
3. The stop paths. Five of them acted on the audible side only: remove the
   current track, clear the queue, or exhaust a skip run while a fade was
   running, and the spare kept playing. This is the pause defect's twin, with
   narrower reach - the fade has to be in flight - which is why it survived.
   Measured before the fix: emptying the queue during a fade left the incoming
   side playing. Four of the five now go through `_stopBothSides`, which abandons
   a running fade and then stops the side being heard; the fifth is the playback
   failure of the track being listened to, which stops that track on purpose and
   says so at the site.

A fourth came out of the census as a leak rather than a behaviour: `dispose`
disposed one decoder, and the spare, made at most once, was never disposed. An
app run that used a crossfade left one decoder alive at quit. Measured before
the fix, with a disposal count on the fake: the side being heard was disposed
once and the spare not at all. `dispose` now disposes both.

And one reading came out the other way, which is worth as much as a defect. The
A-B loop is not one: a loop that includes the fade window ends the loop when the
fade advances, and a loop that excludes it never reaches the window, so there is
nothing to carry to the other side. That is a decision, and it is written at the
site where a reader would ask - not a fix.

## The guard caught its own author three times in one day

A path-shape guard read a slash inside a debug string as a path join. A
teardown guard read a raw directory delete in a brand new test file. A third
guard failed a shard because a test deleted a temp directory instead of going
through the helper that closes the log first.

Every one of those was written by the person adding the guard's subject, in the
same sitting. That is the argument for the guards: the author is the least
likely person to notice, and the check does not care who wrote it.

## A change whose tests span every shard

A change whose tests span every shard pushes on its adjacent tests plus
analyzer and hook gate, and the full suite is measured on the Windows push; the
local line says so and names what it did not run.

This is a rule and not a favour. `lib/core/audio_engine.dart` is imported by
tests in all sixteen shards, so `tool/gates.sh --touched` puts every shard on
the hook for any engine change, and a full local run does not fit one run
budget. The Windows run already executes all sixteen on the platform that
matters, so the local line is for catching obvious breakage in seconds.

What the rule costs, and what keeps it honest: one push, then the Windows
verdict is the next thing read, before any other commit. A red run is the only
work until it is green, and the red is reported when it is seen.

## The local line, defined

Every cycle runs these five things before a push, whatever the change is:

1. the analyzer, through `tool/gates.sh --shard 1/16`, on its zero budget for
errors, warnings and infos;
2. the pre-push hook gate, through `tool/gates.sh`;
3. shard 1 of the suite;
4. the adjacent tests of the files the change touches;
5. the guard tests: `test/log_teardown_guard_test.dart`,
`test/path_shape_guard_test.dart`, `test/semantics_finder_guard_test.dart`,
`test/unawaited_guard_test.dart` and `test/workflow_guard_test.dart`.

The guard tests are in that list for every change, not only when a change lands
in the shard that holds them, and `tool/gates.sh` runs them itself - on a full
run and on a `--shard` run alike - so the line says which ones ran rather than
relying on the person running them to remember. The set is derived from the test
directory by name rather than typed into the gate, so a sixth guard is in it the
day it is written, and the line names each one:

    guard tests: log_teardown, path_shape, semantics_finder, unawaited,
    workflow - 26 tests, 0 failing, pass They are the cheapest tests in the repository and
they hold the rules the rest of the work depends on, so a guard that only runs
when someone happens to touch its shard is the same defect as a check that
cannot run.

That is not hypothetical. The first engine change after the adjacent-set rule
was written - e2987af, the fade that aborts when the side fading in fails -
passed the analyzer, shard 1 and ten adjacent files locally, and the Windows
suite refused it on `test/unawaited_guard_test.dart`: a log write on the side
that is not audible dropped its rejection with no comment saying why. The local
line had a hole where the guard tests live, and the first change through it
found the hole. The fix was one comment. The lesson is the list above.
