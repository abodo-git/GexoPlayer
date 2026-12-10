import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// Every button has to declare a name, and the name has to reach the tree.
///
/// Two checks, because they fail differently. A button that declares no name is
/// a defect in the source and is counted there, with no tree involved. A button
/// that declares a name the semantics tree never carries is a defect in how the
/// widget is built - a tooltip's text lives on the tooltip's node, not the
/// button's - and is caught at runtime. Neither check is fooled by a row title
/// above a button: a row title is not the string the button declared.
void main() {
  setUpAll(loadTestFonts);

  /// The balanced argument block that follows [open], from its first paren.
  String argsAfter(String src, int open) {
    var depth = 0;
    for (var i = open; i < src.length; i++) {
      final c = src[i];
      if (c == '(') depth++;
      if (c == ')') {
        depth--;
        if (depth == 0) return src.substring(open, i + 1);
      }
    }
    return src.substring(open);
  }

  test('every button in the widget files declares a name', () {
    final files = Directory('lib/ui')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final nameless = <String>[];
    for (final f in files) {
      final src = f.readAsStringSync();
      for (final ctor in ['IconButton(', 'PopupMenuButton<']) {
        var at = src.indexOf(ctor);
        while (at >= 0) {
          // GxIconButton contains IconButton: only a bare constructor counts.
          final before = at == 0 ? '' : src[at - 1];
          final line = '\n'.allMatches(src.substring(0, at)).length + 1;
          final open = src.indexOf('(', at);
          final args = argsAfter(src, open);
          final bare = !RegExp(r'[A-Za-z_]').hasMatch(before);
          if (bare &&
              !args.contains('tooltip:') &&
              !args.contains('semanticLabel:')) {
            nameless.add('${f.path}:$line');
          }
          at = src.indexOf(ctor, at + ctor.length);
        }
      }
    }
    // ignore: avoid_print
    print('UNDECLARED ${nameless.length}: ${nameless.join(" ")}');
    expect(
      nameless,
      isEmpty,
      reason: 'these buttons declare no name at all: $nameless',
    );
  });

  testWidgets('every declared name reaches the semantics tree', (tester) async {
    final handle = tester.ensureSemantics();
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

    /// The declared names carried anywhere in this widget's semantics subtree.
    Set<String> labelsUnder(SemanticsNode node) {
      final out = <String>{};
      void walk(SemanticsNode n) {
        final l = n.getSemanticsData().label.trim();
        if (l.isNotEmpty) out.add(l);
        n.visitChildren((c) {
          walk(c);
          return true;
        });
      }

      walk(node);
      return out;
    }

    final missing = <String>[];
    for (final e in find.byType(IconButton).evaluate()) {
      final w = e.widget as IconButton;
      final declared = w.tooltip;
      if (declared == null || declared.isEmpty) continue; // the first check's job
      // semantics: subtree root - labelsUnder walks the children, so an
      // ancestor node is the right starting point here.
      final labels = labelsUnder(tester.getSemantics(find.byWidget(w)));
      if (!labels.contains(declared)) {
        missing.add('IconButton("$declared")');
      }
    }
    for (final e in find.byType(PopupMenuButton<String>).evaluate()) {
      final w = e.widget as PopupMenuButton<String>;
      final declared = w.tooltip;
      if (declared == null || declared.isEmpty) continue;
      // semantics: subtree root - same reason as the IconButton case.
      final labels = labelsUnder(tester.getSemantics(find.byWidget(w)));
      if (!labels.contains(declared)) {
        missing.add('PopupMenuButton("$declared")');
      }
    }
    // ignore: avoid_print
    print('UNREACHED ${missing.length}: ${missing.join(" ")}');
    // A budget that only comes down, in the same commit that lowers it, and it
    // is at zero. What each of the last four was, since a zero without the list
    // is just a number: the four queue rows' overflow menus, PopupMenuButtons
    // wrapped in Semantics(container: true) with the name on the container. A
    // container's name is not the button's name, so a screen reader said
    // "button" and stopped. Each row's overflow is a GxIconButton inside a
    // MenuAnchor now, which merges the name into the button's own node. Before
    // them, the toolbar's three-dot menu and the six after it came down the
    // same way, 8 to 6 to 4 to here.
    const budget = 0;
    expect(
      missing.length,
      lessThanOrEqualTo(budget),
      reason: 'more buttons declare a name the tree never carries than the '
          'budget of $budget: $missing',
    );
    handle.dispose();
  });

  testWidgets('the runtime check fails when a declared name is stripped', (
    tester,
  ) async {
    // The control: a button that declares a name the tree does not carry. This
    // is the queue overflow button as it shipped.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: IconButton(
              tooltip: 'Declared name',
              onPressed: () {},
              icon: const Icon(Icons.star),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final w = tester.widget<IconButton>(find.byType(IconButton));
    // semantics: subtree root - the labels are gathered from the subtree.
    final node = tester.getSemantics(find.byType(IconButton));
    final labels = <String>{};
    void walk(SemanticsNode n) {
      final l = n.getSemanticsData().label.trim();
      if (l.isNotEmpty) labels.add(l);
      n.visitChildren((c) {
        walk(c);
        return true;
      });
    }

    walk(node);
    expect(
      labels.contains(w.tooltip),
      isFalse,
      reason: 'a declared name was carried into the tree here, so the runtime '
          'check above cannot tell a carried name from a dropped one',
    );
    handle.dispose();
  });
}
