import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// Every focusable node this page creates is exactly one of three things, and
/// the counts are printed so the three together describe the page.
///
/// The partition exists because a filter cannot say what it missed. "Every
/// focusable node has a number" was the first form of this check, and it was
/// false for two reasons at once: the page's own root node is deliberately not
/// a stop, and a control inside another stop is reached by the arrow keys
/// instead. Both are decisions, and a check that calls them failures teaches
/// the reader to ignore it.
///
///   numbered  - it declares its place with a FocusSlots number.
///   reached   - it is inside a stop and says which one, with GxReachedFrom.
///   skipped   - it declares skipTraversal, which is how the page's own root
///               node stays out of the order: a stop the size of the window
///               gives the keyboard somewhere to land with nothing to act on.
///
/// A node in none of the three is the failure, and it is named. A node in more
/// than one is a failure too: two declarations of the same fact disagree
/// eventually.
///
/// The boundary of this count is the page, and that is a decision worth
/// recording: the tools row under the seek bar sat in the scaffold's bottom
/// bar, outside the traversal group this walk was written against, and the
/// count was right while the page was missing two controls. A count that is
/// correct about a narrower question reads as a count about the whole page.
class Partition {
  Partition(this.numbered, this.reached, this.skipped, this.unclassified);
  final List<String> numbered;
  final List<String> reached;
  final List<String> skipped;
  final List<String> unclassified;
  int get total =>
      numbered.length + reached.length + skipped.length + unclassified.length;
}

bool _frameworkOwned(Element e) {
  var owned = false;
  e.visitAncestorElements((a) {
    if (a.widget is RawTooltip || a.widget is Scrollable) {
      owned = true;
      return false;
    }
    return true;
  });
  return owned;
}

String _nameOf(Element e) {
  final own = e.widget.key;
  if (own != null) return 'Focus($own)';
  String? key;
  e.visitAncestorElements((a) {
    if (a.widget.key != null) {
      key = '${a.widget.runtimeType} ${a.widget.key}';
      return false;
    }
    return true;
  });
  final kids = <String>[];
  e.visitChildElements((c) => kids.add('${c.widget.runtimeType}'));
  return 'Focus(key=$key child=${kids.join(",")})';
}

Partition classify(Element root) {
  final numbered = <String>[];
  final reached = <String>[];
  final skipped = <String>[];
  final unclassified = <String>[];
  void visit(Element e) {
    if (e.widget is Focus) {
      final f = e.widget as Focus;
      final node = f.focusNode;
      final can = node?.canRequestFocus ?? f.canRequestFocus;
      final skip = node?.skipTraversal ?? f.skipTraversal;
      if (can && !_frameworkOwned(e)) {
        final hasOrder = FocusTraversalOrder.maybeOf(e) != null;
        final from = GxReachedFrom.maybeOf(e);
        if (hasOrder) {
          numbered.add(_nameOf(e));
        } else if (from != null) {
          reached.add('${_nameOf(e)} from slot $from');
        } else if (skip) {
          skipped.add(_nameOf(e));
        } else {
          unclassified.add(_nameOf(e));
        }
      }
    }
    e.visitChildElements(visit);
  }

  visit(root);
  return Partition(numbered, reached, skipped, unclassified);
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('every focusable node on the page falls in exactly one class',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(
          cover: File('test/fixtures/cover.png').readAsBytesSync(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(PlayerPage)));
    // ignore: avoid_print
    print('focus partition: ${p.total} focusable nodes of ours - '
        '${p.numbered.length} numbered, ${p.reached.length} reached from a '
        'stop, ${p.skipped.length} skipped, ${p.unclassified.length} in none');
    expect(p.total, greaterThan(4),
        reason: 'the walk found ${p.total} focusable nodes, too few to say '
            'anything about the page - a count over nothing is green over '
            'nothing');
    expect(p.unclassified, isEmpty,
        reason: '${p.total} focusable nodes on this page: ${p.numbered.length} '
            'numbered, ${p.reached.length} reached from a stop, '
            '${p.skipped.length} skipped, and these are in none of the three: '
            '${p.unclassified.join("; ")}');
  });

  testWidgets('a fourth kind of node is named, and the other three are not',
      (tester) async {
    // The plant. A tree with one node of each declared class and one that
    // declares nothing: only the last may come back, and it has to come back by
    // name.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          GxFocusSlot(
            slot: 100,
            child: Focus(
              child: const SizedBox(width: 10, height: 10),
            ),
          ),
          GxReachedFrom(
            slot: 100,
            child: Focus(child: const SizedBox(width: 10, height: 10)),
          ),
          Focus(
            skipTraversal: true,
            child: const SizedBox(width: 10, height: 10),
          ),
          Focus(
            key: const ValueKey('undeclared'),
            child: const SizedBox(width: 10, height: 10),
          ),
        ]),
      ),
    ));

    final p = classify(tester.element(find.byType(Scaffold)));
    expect(p.numbered, hasLength(1));
    expect(p.reached, hasLength(1));
    expect(p.skipped, hasLength(1));
    expect(p.unclassified, hasLength(1),
        reason: 'the plant must leave exactly one unclassified node: '
            '${p.unclassified}');
    expect(p.unclassified.single, contains('undeclared'),
        reason: 'the failure has to name the node: ${p.unclassified.single}');
  });
}
