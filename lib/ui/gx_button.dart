// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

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
    this.traversalOrder,
  });

  /// Where this button sits in the keyboard's order, as a number the code
  /// declares. Null leaves it to the widget tree's own order. See
  /// lib/ui/focus_slots.dart.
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
