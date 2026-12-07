import 'package:flutter/widgets.dart';


/// The three window shapes the player has.
///
/// They are three layouts, not one layout at three widths: mini is a wide, short
/// now-playing strip with no queue at all, medium is the narrow tall column with
/// the card over the list, and full is the wide two-column window. The mode
/// therefore decides the window's size as well as what is drawn inside it -
/// switching modes and leaving the window the same shape was the defect he
/// found, and it is the reason these sizes live next to the layouts.
enum GxWindowMode { mini, medium, full }

extension GxWindowModeSize on GxWindowMode {
  /// The shape this mode opens at.
  ///
  /// Mini's figures come from the frame he sent, which is 641x344 - 1.86 wide to
  /// tall. The width is raised to give the toolbar and the transport room; the
  /// height follows the same ratio, because the tight dimension in that frame
  /// is the height, not the width.
  Size get defaultSize => switch (this) {
        GxWindowMode.mini => const Size(760, 410),
        GxWindowMode.medium => const Size(540, 860),
        GxWindowMode.full => const Size(1200, 800),
      };

  /// The smallest window this layout still reads in.
  ///
  /// Measured rather than rounded: see window_mode_test, which renders each
  /// layout at its floor and fails on an overflow. A mode whose own minimum
  /// breaks its layout is worse than one with a larger floor.
  Size get minimumSize => switch (this) {
        GxWindowMode.mini => const Size(560, 300),
        GxWindowMode.medium => const Size(420, 600),
        GxWindowMode.full => const Size(900, 620),
      };

  /// The next shape the mode control goes to. It stops at full rather than
  /// wrapping: a control that cycles forever can never show "this is the last
  /// one", and a press that lands one too many times then looks like a bug.
  GxWindowMode get next => switch (this) {
        GxWindowMode.mini => GxWindowMode.medium,
        GxWindowMode.medium => GxWindowMode.full,
        GxWindowMode.full => GxWindowMode.full,
      };
}
