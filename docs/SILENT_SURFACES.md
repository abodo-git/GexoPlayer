# Silence calibrated for a different size of change

A surface that says nothing can be right, and can stop being right without a
line of it changing. The question is not "does this path report?" but "what size
of change was it written for, and can it now carry a bigger one?"

## The case that produced this note

The queue's save was silent. It was written when the queue could only be edited
by hand, one row at a time: a person removing four tracks had watched themselves
remove four tracks, and the save needed to say nothing they had not just done.

Then the wall - the screen a queue of gone files shows - gained one action,
"Remove them", which takes every dead row in a single tap. The save path did not
change. Saving after that action can halve a saved playlist, and the only word
on screen was the notice about the queue. The silence had been calibrated for a
change of one row and was now carrying a change of forty.

The fix is not "always report": a save that reports every time is noise on the
ordinary path. It is to report the size of the change - "Saved «Road Trip»: 2
tracks fewer than it had" - and to say the plain count when nothing was lost.

## The same shape in a cache

A cached answer is a message calibrated for a lifetime. `folderOnDisk` was keyed
on the library's revision, which was the wrong lifetime: the disk changes without
the library changing, so a folder that came back kept saying "(folder missing)".
The lifetime now follows the thing measured, not the thing that happened to be
convenient to key on.

One is a message calibrated for the wrong scale, the other a measurement
calibrated for the wrong lifetime. Both are the same fault: something that was
true when it was written, still being said when it is not.

## What to do when adding an action to an old surface

1. Name the size of change the new action can make. If it can make a bigger
   change than the surface was written for, the surface has a defect the moment
   the action lands, and nothing in it was edited.
2. Check every silent path the action now feeds: saves, counts, headers,
   notices, caches.
3. Report the size, not the act. "2 tracks fewer" is information; "Saved" is a
   receipt for something the person already knows they did.

## The other half: a claim may only change when the thing was looked at

Every mark this pass added says a file is gone. Clearing one is the same kind of
claim in the other direction, and it needs the same rule: the clearing may only
happen for a path that was actually looked at and found.

`GxLibrary.isPresent` is that rule as one function: a path is present when the
index holds an entry for it and that entry is not marked. Not "no objection
found", not "probably fine" - looked at, and there. It is one function rather
than a lambda passed by the caller because a lambda is exactly where the wrong
question gets asked, and every caller gets to answer differently.

The reason is not tidiness. The moment a scan is allowed to say "probably fine",
the whole pass inverts: the app that spent a day learning to say a file is gone
starts saying a file is there when nobody looked. The two negative cases are
what keep that honest - a folder that is not there at all, and a folder that is
there and holds nothing, both leave every mark standing. "I found nothing" is
not "everything is fine".
