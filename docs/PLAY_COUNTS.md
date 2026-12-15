# What counts as a play

A play count is a number nobody can be wrong about until somebody writes down
what a play is. This is the definition; the tests in `test/play_count_test.dart`
are written against this document, not against the code, and if the code and
this page disagree the code is wrong.

## The rule

**A play is counted when a track has actually been listened to.** Concretely:
the track started, and playback reached the earlier of

- 30 seconds of position, or
- half of the track's length,

whichever comes first. A track whose length is not known yet counts at 30
seconds. A zero or negative length is treated as unknown; it does not replace
a positive length the player already measured.

## What that decides, case by case

- **Skipping does not count.** Pressing next after four seconds is not a play.
  This is the point of the rule: a queue that someone walks through should not
  look like an album they listened to.
- **A short track counts on its own terms.** A 20-second track counts at 10
  seconds, not at 30. Otherwise a library of short pieces would read as unplayed
  forever.
- **Finishing counts even if the threshold was never crossed** - which can only
  happen if the length is wrong or the position jumped - because a track that
  reached its end was certainly listened to.
- **Pausing and resuming does not count twice.** One start, one play. Resuming
  the same start continues the same play.
- **Restarting a track counts again.** Playing it, then playing it from the
  beginning, is two plays: it is a second start, not a resume.
- **A restored session counts nothing by itself.** Opening the app with the
  queue where it was left is not listening. The count happens when playback
  actually starts and reaches the threshold.
- **A track that could not be played counts nothing.** A missing file that the
  queue skips over is not a play, even if its row was selected.
- **Seeking past the threshold counts.** Dragging to 2:00 of a track that has
  been playing for five seconds is listening to it, not skipping it.

## What the counts feed

- **Recently played** is a list of tracks, not of plays: a track appears once,
  most recent first, and replaying it moves it to the front instead of adding a
  second entry. It holds the last 50 distinct tracks.
- **Most played** orders by count, highest first, ties broken by title so the
  order is stable between renders. It is a count and not a ratio: a ratio
  measures how reliably a track is played rather than how often, and would put
  a track played once out of one attempt above one played forty times out of
  fifty. If reliability is ever wanted it is a different list with a different
  name, not a different meaning for this one.
- A track that is no longer in the library drops out of both lists, because both
  are resolved against the index; its count stays, so re-indexing the file
  brings its history back.

## What this document does not decide

- Whether a play should count twice if a track is played to the end and then
  looped by repeat-one. Today it counts each time round, because each is a new
  start; that is defensible and it is written down here so the next person can
  disagree with it in one place.
- Whether counts should ever decay. They do not.
