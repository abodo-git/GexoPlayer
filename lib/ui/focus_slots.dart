import 'package:flutter/material.dart';

/// The keyboard's route through the player, as numbers the code declares.
///
/// OrderedTraversalPolicy reads these numbers, so Tab follows the order the
/// layout was designed in rather than wherever a node happens to sit in the
/// widget tree or where its box happens to be. That distinction matters here:
/// the tree order and the visual order agreed by luck for a long time, and the
/// only thing that caught the difference was a test comparing measured rects.
/// A number per stop is a fact the code states, so a test can assert the order
/// directly instead of inferring it from geometry.
///
/// Numbers are spaced by 10 and grouped by section, so a control can be slotted
/// between two others without renumbering everything below it. A section's
/// numbers are its design order, leading edge first, and because
/// Directionality mirrors the layout, the same numbers read correctly in
/// Arabic.
class FocusSlots {
  FocusSlots._();

  /// The top bar, left to right in a left-to-right layout: the window mode,
  /// then search, then the sound and look of the app, then the two menus.
  static const int topBarMiniToggle = 100;
  static const int topBarSearch = 110;
  static const int topBarEqualizer = 120;
  static const int topBarAppearance = 130;
  static const int topBarPlaylists = 140;
  static const int topBarMore = 150;
  static const int topBarWindowMinimize = 160;
  static const int topBarWindowClose = 170;

  /// Reserved bases for the sections still to be given slots, in the order the
  /// design reads them: search and sort, the queue, the player control, the
  /// transport. They are named here so the numbers are one list in one place
  /// and not something each screen invents.
  static const int searchSortBase = 200;
  static const int queueBase = 300;
  static const int playerControlBase = 400;
  static const int transportBase = 500;
}

/// Gives one control its place in the keyboard's order.
///
/// Wrap a control in this inside a [FocusTraversalGroup] with an
/// [OrderedTraversalPolicy]; Tab then visits it where its number says.
class GxFocusSlot extends StatelessWidget {
  const GxFocusSlot({super.key, required this.slot, required this.child});

  final int slot;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FocusTraversalOrder(
      order: NumericFocusOrder(slot.toDouble()),
      child: child,
    );
  }
}
