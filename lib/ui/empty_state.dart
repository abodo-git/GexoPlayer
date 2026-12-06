import 'package:flutter/material.dart';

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
  });

  final GxPalette palette;
  final IconData icon;

  /// What is empty, in the user's words: "No favorites yet."
  final String title;

  /// What to do about it. Optional for lists the user cannot fill from here.
  final String? message;

  /// The control that does what [message] says.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final muted = palette.text.withValues(alpha: 0.6);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: palette.text.withValues(alpha: 0.3)),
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
      ),
    );
  }
}
