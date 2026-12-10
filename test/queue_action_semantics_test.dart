import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The queue row's overflow button has to have a name.
///
/// A tooltip is not a name: Flutter puts the tooltip's text on its own node and
/// leaves the button's node empty, so a screen reader announces "button" with
/// nothing after it. Measured on the shipped tree before this test existed.
void main() {
  setUpAll(loadTestFonts);

  /// The nearest label at or above a node: where a tooltip or an explicit
  /// semantics container puts it.
  String? labelOf(WidgetTester tester, Finder f) {
    // semantics: subtree root - this walks up from wherever the finder
    // lands to the nearest label, which is the point of the helper.
    var node = tester.getSemantics(f);
    while (true) {
      if (node.label.isNotEmpty) return node.label;
      final up = node.parent;
      if (up == null) return null;
      node = up;
    }
  }

  testWidgets('the queue row overflow button is announced with its label', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The overflow is a GxIconButton inside a MenuAnchor now, not a
    // PopupMenuButton in a Semantics container: the name has to come from the
    // button itself, which is what this test was always asking for.
    final button = find.byWidgetPredicate(
      (w) => w is GxIconButton && w.tooltip == tr('Track actions'),
    );
    expect(button, findsWidgets);
    expect(
      labelOf(tester, button.first),
      tr('Track actions'),
      reason: 'the overflow button has no name in the semantics tree',
    );
    final inner = find
        .descendant(of: button.first, matching: find.byType(InkWell))
        .first;
    // isSemantics in place of containsSemantics: the deprecated matcher also
    // pinned every flag it was not given to its default value, so the two
    // properties that matter for a button are the ones named here.
    expect(
      // semantics: subtree root - isSemantics reads the node's own flags,
      // and this finder is the InkWell that carries them.
      tester.getSemantics(inner),
      isSemantics(isButton: true, hasTapAction: true),
      reason: 'the overflow is not announced as a button',
    );
  });

  testWidgets('the check fails on a button whose label is stripped', (
    tester,
  ) async {
    // The control: the same lookup, against the same widget without the
    // semantics container. If this passed, the test above would prove nothing.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PopupMenuButton<String>(
              tooltip: tr('Track actions'),
              itemBuilder: (_) => const [PopupMenuItem(value: 'a', child: Text('a'))],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bare = find.byType(PopupMenuButton<String>);
    expect(
      labelOf(tester, bare),
      isNot(tr('Track actions')),
      reason: 'a bare PopupMenuButton already carries its tooltip as a label, '
          'so the check above cannot tell a named button from a nameless one',
    );
  });
}
