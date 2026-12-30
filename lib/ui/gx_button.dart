import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';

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
///
/// They live in this file rather than one of their own because every file that
/// imports Material costs an analyze notice, and the budget for those only
/// comes down. GxIconButton already carries the number, so the list and the
/// widget that applies it are one file.
class FocusSlots {
  FocusSlots._();

  /// The top bar, left to right in a left-to-right layout: the window mode,
  /// then search, then the sound and look of the app, then the two menus.
  static const int topBarMiniToggle = 100;
  static const int topBarSearch = 110;
  static const int topBarEqualizer = 120;
  static const int topBarAppearance = 130;
  static const int topBarPlaylists = 140;
  /// The one way to add music, in every mode: it opens the same two flows the
  /// menu used to carry, and it is a control rather than two rows in a menu.
  static const int topBarQuickAdd = 145;
  static const int topBarMore = 150;
  /// The window's own controls, in the order they read: the dash, the tray
  /// button, the square, then the X. Two numbers used to sit here for two
  /// buttons; the tray button and the square are buttons of their own now, and
  /// each needs its own stop or the keyboard walks past it.
  static const int topBarWindowMinimize = 160;
  static const int topBarWindowMinimizeToTray = 163;
  static const int topBarWindowMaximize = 166;
  static const int topBarWindowClose = 170;

  /// Reserved bases for the sections still to be given slots, in the order the
  /// design reads them: search and sort, the queue, the player control, the
  /// transport. They are named here so the numbers are one list in one place
  /// and not something each screen invents.
  static const int searchSortBase = 200;
  static const int queueBase = 300;

  /// The queue: its header's controls, then the list itself, which is one Tab
  /// stop. The rows and their overflow buttons are reached from inside that
  /// stop with the arrow keys, so they carry no numbers - they are not in the
  /// Tab order at all.
  static const int queueChip = 300;
  static const int queueSave = 310;
  static const int queueSelect = 320;
  static const int queueList = 330;
  static const int playerControlBase = 400;
  static const int transportBase = 500;

  /// Search, and the sort that goes with it. The sort itself lives in the
  /// three-dot menu, which already has a top-bar number; what is here is the
  /// search field, which only exists while the search bar is open.
  static const int searchSortSearch = 200;

  /// The player control: the seek bar, then the readout beside it that flips
  /// between the elapsed total and the time left. That readout is a control - a
  /// person chooses which number they want to see - so it has a stop of its own.
  /// It used to have a Focus node and no number, which on this page means no
  /// stop at all: OrderedTraversalPolicy sorts by the declared numbers, and a
  /// focusable descendant without one is not in the order.
  /// The favourite button sits under the title, above the queue strip and the
  /// seek bar. Its number was 395 - just below the seek's 400 - on the reasoning
  /// that it reads before the seek. Measured, it also reads before the queue
  /// strip at 300, so the walk went down to the queue and came back up to the
  /// heart. It takes the place after the top bar's last control instead.
  static const int playerControlFavorite = 155;
  static const int playerControlSeek = 400;
  static const int playerControlRemaining = 410;

  /// The tools row under the seek bar: speed, sleep and the A-B loop, in the
  /// order the row reads. They are real controls - a person sets a sleep timer
  /// from there - and they had no numbers at all, so the tab walk never reached
  /// them: measured, the row's two chips were among the three focusable nodes
  /// on this page that no rule covered.
  static const int playerControlSpeed = 420;
  static const int playerControlSleep = 430;
  static const int playerControlLoop = 440;

  /// The transport, in the order the row reads: the two modes, then the three
  /// ways through the queue, then the sound. The volume slider comes last
  /// because it is the only control there that takes arrow keys itself.
  static const int transportShuffle = 500;
  static const int transportPrevious = 510;
  /// The two seek-by-a-step buttons, either side of play. They exist only when
  /// the skip duration is set, and they sit where they read: back before play,
  /// forward after it.
  static const int transportSkipBack = 515;
  static const int transportPlayPause = 520;
  static const int transportSkipForward = 525;
  static const int transportNext = 530;
  static const int transportRepeat = 540;
  static const int transportMute = 550;
  static const int transportVolume = 560;

  /// The now-playing screen, in the order it reads: the app bar's queue button,
  /// the "Up next" line under the artist, then the transport row. It is the same
  /// transport as the player's, on a screen of its own, so it takes its own
  /// block rather than reusing 500s that belong to a page it is not on.
  static const int nowPlayingUpNext = 600;
  static const int nowPlayingNextLine = 610;
  static const int nowPlayingSeek = 620;
  static const int nowPlayingShuffle = 630;
  static const int nowPlayingPrevious = 640;
  static const int nowPlayingPlayPause = 650;
  static const int nowPlayingNext = 660;
  static const int nowPlayingRepeat = 670;

  // The up-next sheet, in the order it reads: the rows top to bottom, then the
  // way out. A sheet is built by the navigator above the page that opened it,
  // so it inherits neither the page's traversal group nor its policy: without
  // these numbers its rows are reachable by Tab in whatever order the framework
  // happens to find them.
  static int upNextRow(int i) => 1100 + i * 10;
  static const int upNextRepeat = 1300;

  // The library's selection bar: the actions that exist only while tracks are
  // selected, in the order they read.
  static int libSelection(int i) => 1400 + i * 10;

  // The playlists menu, top to bottom: the library, the saved playlists, then
  // the actions. A menu is built into an overlay by the navigator, so it
  // inherits no order from the button that opened it.
  static int plMenuItem(int i) => 1500 + i * 10;

  // The edit-tags dialog: the six fields top to bottom, then its actions. A
  // dialog is built by the navigator, so it inherits no order either.
  static int tagField(int i) => 1600 + i * 10;
  static const int tagReset = 1700;
  static const int tagCancel = 1710;
  static const int tagSave = 1720;

  /// The library screen, in the order it reads: the search button in the app
  /// bar, then the tab strip, then the chevron that scrolls the strip. The tabs
  /// themselves cannot take numbers - Material's TabBar builds each tab's focus
  /// node inside itself and exposes no per-tab order - so the strip is one gap
  /// in this list that the partition counts and names rather than hides.
  static const int librarySearch = 700;
  static const int libraryMoreTabs = 780;

  /// The equalizer sheet, in the order it reads: the on/off switch, the presets
  /// left to right, the preamp, the ten bands from bass to treble, then reset.
  /// The bands and presets are generated, so their numbers come from their
  /// index rather than from a list of constants that would have to be kept in
  /// step with the equalizer's own.
  static const int eqEnabled = 800;
  static int eqPreset(int i) => 810 + i * 10;
  static const int eqPreamp = 900;
  static int eqBand(int i) => 910 + i * 10;
  static const int eqReset = 1000;
}

/// A glyph that points along the text, drawn so it turns with the reader.
///
/// Material marks the glyphs that flip for a right-to-left layout with
/// `matchTextDirection`, and it marks skip_previous and skip_next as *not*
/// directional. That is wrong for a transport: the row mirrors, so in Arabic
/// "previous" sits on the right, and a glyph that still points left there sends
/// the eye towards the next track while the finger presses the previous one.
/// This turns those two by hand and leaves the shapes that are the same in both
/// languages alone.
class GxDirectionalIcon extends StatelessWidget {
  const GxDirectionalIcon(this.icon, {super.key, this.size, this.color});

  final IconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final icon0 = Icon(icon, size: size, color: color);
    // The direction comes from the tree, not from the language flag: a widget
    // built once and reused across a language change would keep the turn it was
    // first built with, and a const one would never rebuild at all.
    if (Directionality.of(context) != TextDirection.rtl) return icon0;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()..scaleByDouble(-1.0, 1.0, 1.0, 1.0),
      child: icon0,
    );
  }
}

/// Gives one control its place in the keyboard's order.
///
/// Wrap a control in this inside a [FocusTraversalGroup] with an
/// [OrderedTraversalPolicy]; Tab then visits it where its number says.
/// Material's compact density subtracts 8 from the interactive minimum, which
/// puts a button's tap target at 40 - below the 44 floor a thumb needs. This one
/// subtracts 4, so the target is 44 and the glyph is the same size it was: the
/// button's box grows, nothing inside it changes.
const VisualDensity gxCompact = VisualDensity(horizontal: -1, vertical: -1);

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

/// An icon button whose declared name reaches the semantics tree.
///
/// An icon button's tooltip does not reach the button's own semantics node, so
/// a screen reader says "button" and nothing after it. The label is merged into
/// the button's node here rather than put on a container above it, because a
/// container name is not the button's name: test/semantics_labels_test.dart
/// asks that each button's declared string be carried inside its own subtree.
class GxIconButton extends IconButton {
  const GxIconButton({
    super.key,
    required super.icon,
    super.iconSize,
    super.color,
    super.padding,
    super.constraints,
    super.visualDensity,
    super.tooltip,
    super.onPressed,
    super.focusNode,
    this.traversalOrder,
  });

  /// Where this button sits in the keyboard's order, as a number the code
  /// declares. Null leaves it to the widget tree's own order. See
  /// the FocusSlots class above.
  final int? traversalOrder;

  @override
  Widget build(BuildContext context) {
    final button = super.build(context);
    final label = tooltip;
    final content = label == null || label.isEmpty
        ? button
        : MergeSemantics(child: Semantics(label: label, child: button));
    final slot = traversalOrder;
    if (slot == null) return content;
    return FocusTraversalOrder(
      order: NumericFocusOrder(slot.toDouble()),
      child: content,
    );
  }
}


/// A control a keyboard can reach and use.
///
/// Three controls shipped as bare GestureDetectors - the remaining-time label
/// and the window's minimize and close buttons - so a mouse was the only way to
/// work them. A GestureDetector has no focus node and handles no keys; this
/// adds both and leaves what the mouse does exactly as it was.
class GxTapTarget extends StatelessWidget {
  const GxTapTarget({
    super.key,
    required this.onTap,
    required this.child,
    this.slot,
  });

  final VoidCallback onTap;
  final Widget child;

  /// Where this control sits in the keyboard's order. Null leaves it out of the
  /// order entirely, which is only right for a control that is not one.
  final int? slot;

  @override
  Widget build(BuildContext context) {
    final target = Focus(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: child,
      ),
    );
    final slot = this.slot;
    return slot == null ? target : GxFocusSlot(slot: slot, child: target);
  }
}
