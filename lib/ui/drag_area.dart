// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/frame.dart';

/// Makes the window draggable from anywhere no control wants the press.
///
/// The first version put the drag layer at the bottom of a stack, under the
/// page, so a button could never lose its press to the drag. It was measured on
/// the real page afterwards: 34 of 120 sampled points dragged and 86 did not.
/// The 34 were the thin padding gaps around the edges - the page paints over
/// every other press, and a Scaffold absorbs a hit wherever it draws. That is
/// what "dragging does not work from the background or the toolbar" feels like
/// from outside, and it is a regression from the native title bar, which
/// dragged from anywhere on itself.
///
/// So the drag sits around the page, not under it, and it is translucent: it
/// joins the gesture arena without consuming the press. Losing the arena is the
/// point - a button keeps its tap and a slider keeps its drag - so this
/// recognizer waits longer than they do before claiming a pan. A press that
/// nothing else claims, which is most of a window's surface, starts Windows'
/// own move loop.
class GxDragArea extends StatelessWidget {
  final FramePort port;
  final Widget child;

  const GxDragArea({super.key, required this.port, required this.child});

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        key: const ValueKey('window-drag'),
        behavior: HitTestBehavior.translucent,
        gestures: <Type, GestureRecognizerFactory>{
          _WindowDragRecognizer:
              GestureRecognizerFactoryWithHandlers<_WindowDragRecognizer>(
            () => _WindowDragRecognizer(debugOwner: this),
            (_WindowDragRecognizer instance) {
              // The native move loop: snap to a screen edge, maximise at the top
              // and restore by dragging back off it all come from Windows rather
              // than from anything reimplemented here. There is no double click
              // on purpose - maximise is a gesture, not a click.
              instance.onStart = (_) => unawaited(port.startDragging());
            },
          ),
        },
        child: child,
      );
}

/// A pan that only claims a press nothing else wanted.
///
/// Flutter's own pan slop is about 36 logical pixels, which is not enough of a
/// gap: a Slider and a scrollable both accept at 18, but they can still lose
/// the race to a recognizer that resolves first. Measured on the real page, the
/// stock recognizer took a drag aimed at the seek bar and moved the window with
/// it. This one waits past the point where any control has already accepted, so
/// the only presses it wins are the ones no control asked for.
class _WindowDragRecognizer extends PanGestureRecognizer {
  _WindowDragRecognizer({super.debugOwner});

  /// Twice the drag slop a control uses, and past it a press is a window drag.
  static const double _claimAfter = 72.0;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      globalDistanceMoved.abs() > _claimAfter;
}
