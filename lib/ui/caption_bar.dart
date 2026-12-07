// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/frame.dart';
import 'theme.dart';

/// The app's own title bar, for the window that has no native one.
///
/// Three things have to be true of it or it is worse than the bar it replaces:
/// the window can be dragged by it, a click on a button is not a drag, and the
/// buttons are where a Windows user's hand already goes. The strip is the drag
/// region and the buttons sit above it in the stack, so a press on a button
/// never reaches the drag.
class GxCaptionBar extends StatelessWidget {
  final FramePort port;
  final GxPalette palette;

  const GxCaptionBar({super.key, required this.port, required this.palette});

  @override
  Widget build(BuildContext context) {
    final buttons = gxCaptionButtons(resizable: port.resizable);
    return Directionality(
      // Windows chrome does not mirror with the text. An Arabic window still
      // has its close button in the top right corner, and someone reaching for
      // it out of habit should find it there.
      textDirection: TextDirection.ltr,
      child: SizedBox(
        key: const ValueKey('caption-bar'),
        height: gxCaptionHeight,
        child: Stack(
          children: [
            // The whole strip drags; the buttons are drawn over it below.
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('caption-drag'),
                behavior: HitTestBehavior.opaque,
                // The native move loop, so snapping to a screen edge and
                // dragging a maximised window back off the top both work the
                // way they do with a real title bar.
                onPanStart: (_) => unawaited(port.startDragging()),
                onDoubleTap: () => unawaited(port.toggleMaximize()),
                child: const SizedBox.expand(),
              ),
            ),
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: port.maximized,
                builder: (context, maximized, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final b in buttons)
                      _CaptionButton(
                        key: ValueKey('caption-${b.name}'),
                        button: b,
                        maximized: maximized,
                        label: captionTooltip(b, maximized: maximized),
                        palette: palette,
                        onTap: () => unawaited(_press(b)),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _press(GxCaptionButton b) => switch (b) {
    GxCaptionButton.minimize => port.minimize(),
    GxCaptionButton.maximizeRestore => port.toggleMaximize(),
    GxCaptionButton.close => port.close(),
  };
}

/// One caption button: a flat 46x32 cell that fills on hover, and goes red for
/// close, which is the one place Windows puts colour on a caption.
class _CaptionButton extends StatefulWidget {
  final GxCaptionButton button;
  final bool maximized;
  final String label;
  final GxPalette palette;
  final VoidCallback onTap;

  const _CaptionButton({
    super.key,
    required this.button,
    required this.maximized,
    required this.label,
    required this.palette,
    required this.onTap,
  });

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;

  /// 46 wide, the Windows 11 caption cell. Narrow enough that three of them
  /// fit a 160px window, wide enough to hit without aiming.
  static const double _width = 46;

  bool get _isClose => widget.button == GxCaptionButton.close;

  Color get _background {
    if (!_hover) return Colors.transparent;
    return _isClose
        ? const Color(0xFFC42B1C)
        : widget.palette.text.withValues(alpha: 0.10);
  }

  IconData get _icon => switch (widget.button) {
    GxCaptionButton.minimize => Icons.remove,
    // Restore is the two overlapping squares Windows draws; maximise is one.
    GxCaptionButton.maximizeRestore =>
      widget.maximized ? Icons.filter_none : Icons.crop_square,
    GxCaptionButton.close => Icons.close,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: Tooltip(
        message: widget.label,
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Container(
              width: _width,
              height: gxCaptionHeight,
              color: _background,
              child: Icon(
                _icon,
                size: 15,
                color: _hover && _isClose ? Colors.white : widget.palette.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
