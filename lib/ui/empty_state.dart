import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// What a surface shows when it has nothing to show.
///
/// One shape for every empty list in the app: a quiet icon, the name of the
/// list, one sentence saying what to do about it, and - where there is one -
/// the control that does it. The rule that keeps these from drifting: the
/// sentence is a shared translation, reused wherever that meaning comes up,
/// not rewritten per screen.
class GxEmptyState extends StatelessWidget {
  const GxEmptyState({
    super.key,
    required this.palette,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.fill = true,
  });

  final GxPalette palette;
  final IconData icon;

  /// What is empty, in the user's words: "No favorites yet."
  final String title;

  /// What to do about it. Optional for lists the user cannot fill from here.
  final String? message;

  /// The control that does what [message] says.
  final Widget? action;

  /// Centre it in the space it is given. False when the parent already places
  /// it - a sheet that hugs its content must not be stretched by a child that
  /// fills whatever it is handed.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final muted = palette.text.withValues(alpha: 0.6);
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // A meaningful graphic, not decoration: it clears 3:1 on the
          // surfaces an empty state can sit on, so the icon reads as a
          // library or a search rather than a grey box.
          Icon(
            icon,
            size: 32,
            color: quietTone(palette.text, [
              palette.windowBg,
              palette.panelBg,
              palette.playlistBg,
            ], min: 3.0),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.text.withValues(alpha: 0.85),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 13, height: 1.4),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
    if (!fill) return body;
    // Centred when there is room, and scrollable instead of overflowing when
    // there is not: a banner, a keyboard or a very short window can leave an
    // empty state less height than its own content needs.
    return LayoutBuilder(
      builder: (context, c) {
        if (!c.hasBoundedHeight) return Center(child: body);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: Center(child: body),
          ),
        );
      },
    );
  }
}
