// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/frame.dart';

/// Makes the window draggable from its background.
///
/// The drag layer is the bottom of a stack, not a wrapper around the content:
/// anything drawn over it takes its own presses first, so a button, a slider or
/// the queue never loses a press to the drag, and an empty patch of background
/// falls through to it. A drag region drawn *over* the content is the version
/// that turns working buttons into dead ones.
class GxDragArea extends StatelessWidget {
  final FramePort port;
  final Widget child;

  const GxDragArea({super.key, required this.port, required this.child});

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Positioned.fill(
        child: GestureDetector(
          key: const ValueKey('window-drag'),
          behavior: HitTestBehavior.opaque,
          // The native move loop: snap to a screen edge, maximise at the top
          // and restore by dragging back off it all come from Windows rather
          // than from anything reimplemented here. There is no double click on
          // purpose - maximise is a gesture, not a click.
          onPanStart: (_) => unawaited(port.startDragging()),
          child: const SizedBox.expand(),
        ),
      ),
      child,
    ],
  );
}
