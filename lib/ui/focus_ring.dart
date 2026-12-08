// ignore_for_file: deprecated_member_use
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Draws the keyboard focus ring around whatever control has focus.
///
/// Material's own focus tint measured 1.28-1.40:1 against the surfaces it sat
/// on - a third of the 3:1 this app already asks of a meaningful graphic (see
/// quietTone in theme.dart) - and the controls here are custom painted enough
/// that the theme's focus colour did not reach the pixels. One ring at the top
/// of the page covers every control, including the ones added later, so a new
/// button cannot arrive without an indicator.
///
/// Only drawn when the keyboard is what is moving focus: a mouse user does not
/// need a ring around what they just clicked, and a ring on every click is
/// noise.
class GxFocusRing extends StatefulWidget {
  const GxFocusRing({super.key, required this.palette, required this.child});

  final GxPalette palette;
  final Widget child;

  @override
  State<GxFocusRing> createState() => _GxFocusRingState();
}

class _GxFocusRingState extends State<GxFocusRing> {
  final _key = GlobalKey();
  Rect? _ring;

  /// Pointer presses seen, so a focus change caused by a tap can be told apart
  /// from one caused by the keyboard or by the app moving focus itself.
  int _pointerTicks = 0;
  int _seenTicks = 0;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_schedule);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_schedule);
    super.dispose();
  }

  void _schedule() {
    // Focus changes arrive mid-frame; measuring the render tree has to wait
    // for the frame those changes produced.
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted) return;
    Rect? rect;
    // A ring for the keyboard, and for focus the app moves itself (a dialog
    // closing and handing focus back). Not for a tap: the control the pointer
    // just landed on does not need pointing at.
    final tapped = _pointerTicks != _seenTicks;
    _seenTicks = _pointerTicks;
    final keyboard = !tapped ||
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final node = FocusManager.instance.primaryFocus;
    final ro = node?.context?.findRenderObject();
    final box = _key.currentContext?.findRenderObject();
    if (keyboard && node != null && ro is RenderBox && box is RenderBox) {
      if (ro.hasSize && !ro.size.isEmpty) {
        final topLeft = ro.localToGlobal(Offset.zero);
        rect = box.globalToLocal(topLeft) & ro.size;
        // The page's own focus node covers the window; a ring around the whole
        // window says nothing about where the keyboard is.
        final area = rect.width * rect.height;
        if (area > box.size.width * box.size.height * 0.4) rect = null;
      }
    }
    if (rect != _ring) setState(() => _ring = rect);
  }

  @override
  Widget build(BuildContext context) {
    final rect = _ring;
    return Listener(
      onPointerDown: (_) => _pointerTicks++,
      child: Stack(
        key: _key,
        children: [
        widget.child,
        if (rect != null)
          Positioned.fromRect(
            rect: rect.inflate(3),
            child: IgnorePointer(
              child: DecoratedBox(
                // Named so a test can find the ring and nothing else: the page
                // has a dozen other bordered boxes.
                key: const ValueKey('gx-focus-ring'),
                decoration: BoxDecoration(
                  border: Border.all(color: widget.palette.focusRing, width: 2),
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
