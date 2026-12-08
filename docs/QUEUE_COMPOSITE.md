# The queue composite

The queue is one Tab stop. Its rows are reached from inside it with the arrow
keys, not by tabbing through two hundred stops.

This is the design, decided before the code because two attempts at the code
taught what not to build. Both attempts are in the measurement notes; this is
the shape they point at.

## The shape

The focused node is the queue's own node, in both directions. The row cursor is
state - an `int` on the page - not focus. The rows and their overflow buttons
never take focus at all, and they are `skipTraversal` so the traversal engine
does not count them.

What went wrong twice:

- handing focus to a row inside the queue made Shift-Tab walk the rows instead
  of leaving the queue, because a focused node that the policy has excluded is
  where the two directions stop agreeing;
- asserting the order from the boxes under the keyboard only holds for a
  one-column layout, and this page is two at 1100 wide.

## The keys, while the queue has focus

| Key | What it does |
| --- | --- |
| Down / Up | moves the cursor one row |
| Home / End | first and last row |
| Enter / Space | plays the row under the cursor |
| the arrow pointing at the trailing edge | opens that row's overflow menu |
| the other arrow, or Escape | closes the menu and leaves the cursor where it is |

Which arrow is the trailing-edge one follows the reading direction: right in
English, left in Arabic. The gesture is the same in both.

## What the row looks like

While focus is inside the queue, the row under the cursor carries the full
highlight - the same treatment the playing row gets, so the cursor is never a
guess.

When focus leaves the queue, that row does not lose its highlight entirely. It
drops to a quieter "this is where you were" treatment. A cursor that vanishes
the moment you Tab away makes the person hunt for their place, and surviving the
Tab is the whole reason the cursor is state rather than focus.

## The numbers

The queue's own stops take the 300 series in `lib/ui/gx_button.dart`:

| Slot | Control |
| --- | --- |
| 300 | the playlist chip in the queue header |
| 310 | save changes, when the queue is dirty |
| 320 | select tracks |
| 330 | the queue itself, one stop |

The rows carry no numbers, because they are not in the Tab order.

## The tests

- The queue costs exactly one Tab stop, forwards and backwards: walk Tab to the
  queue, then Tab again and assert the next stop is outside it; walk back with
  Shift-Tab and assert the same.
- Down and Up move the cursor, and the row that carries the full highlight
  follows it.
- The trailing-edge arrow opens that row's menu, Escape closes it, and focus is
  still the queue's own node afterwards.
- The order is asserted from the numbers, not from the boxes: the walk collects
  the declared slot of each stop it meets and requires them to climb.
