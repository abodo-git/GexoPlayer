import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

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
///   skipped   - it declares skipTraversal, which is how the page's own root
///               node stays out of the order: a stop the size of the window
///               gives the keyboard somewhere to land with nothing to act on.
///
/// A control inside another stop - a queue row, reached with the arrow keys
/// from the stop that owns the list - is numbered and skips Tab at once. That is
/// this codebase's existing way of saying "reached from the stop that owns me",
/// and it is the only way now: a second marker was written for the same sentence
/// before I knew the convention was there, and two vocabularies for one idea is
/// how two counts of the same thing end up disagreeing.
///
/// A node in neither class is the failure, and it is named.
///
/// The boundary of this count is the page, and that is a decision worth
/// recording: the tools row under the seek bar sat in the scaffold's bottom
/// bar, outside the traversal group this walk was written against, and the
/// count was right while the page was missing two controls. A count that is
/// correct about a narrower question reads as a count about the whole page.
///
/// It happened twice. This walk first exempted everything inside a Tooltip or a
/// Scrollable, which hid the queue's rows and nineteen controls wrapped in
/// tooltips: it reported 7 nodes where the page has 30. Ownership is now decided
/// by walking from the page's own element - which leaves the navigator's and the
/// modal scopes out by construction - and by a positive list of the framework's
/// own focus owners, one node at a time. A node that matches that list is
/// counted and printed, never dropped. The corrected count found the one control
/// the page really had left unnumbered: the favourite button.
class Partition {
  Partition(this.numbered, this.skipped, this.framework, this.unclassified);
  final List<String> numbered;
  final List<String> skipped;

  /// Controls a framework widget builds and keeps to itself: Material's TabBar
  /// makes each tab a focus stop inside itself and exposes no per-tab order, so
  /// a page cannot number them. They are counted and printed rather than
  /// dropped, because a node that is not ours to place is still a node the
  /// keyboard reaches.
  final List<String> framework;
  final List<String> unclassified;
  int get total =>
      numbered.length + skipped.length + framework.length + unclassified.length;
}

/// Whether a node belongs to Flutter's own machinery rather than to us.
///
/// The first version of this test exempted everything inside a Tooltip or a
/// Scrollable, which was wrong in the way that matters: the queue's rows live
/// inside a scroll view, so the exemption hid twenty of our own controls and the
/// count went on looking complete. Ownership is now decided by walking from our
/// page's element, which leaves out the navigator's scopes, the localisations
/// scope and the modal scope by construction, and by nothing else. A node that
/// is really the framework's own focus for a scroll view is named here, one at a
/// time, with the reason it is not ours.
/// The navigator's own route scopes. Every modal route carries a _ModalScope
/// and a _LocalizationsScope focus node above its content, so a sheet walked
/// from the app root finds them. They belong to the framework, and they are
/// counted as framework rather than dropped, so the sheet's count still adds up
/// to what the walk found.
bool _routeScopeOwned(Element e) {
  final n = _nameOf(e);
  return n.contains('_ModalScope') || n.contains('_LocalizationsScope');
}

/// Two nodes that appear only while the library is in selection mode, and that
/// carry no label, no action and no key of ours: the framework's pointer shells
/// (an IgnorePointer and a MouseRegion) around the list. They are exempted one
/// at a time and counted as framework, so the print names them on every run
/// rather than the exemption hiding whatever sits beside them.
bool _pointerShellOwned(Element e) {
  final n = _nameOf(e);
  return n.contains('key=IgnorePointer') || n.contains('key=MouseRegion');
}

bool _frameworkOwned(Element e) {
  final label = (e.widget as Focus).debugLabel;
  if (label == 'Navigator' || label == 'Scrollable') return true;
  // A tooltip keeps its own focus node so it can open on focus. That node sits
  // inside the tooltip with no control between the two; a control inside the
  // tooltip has an InkWell or a FocusableActionDetector above it, and that is
  // where the walk stops. This is a positive list of the framework's own focus
  // owners, and a node that matches it is counted and printed rather than
  // dropped: the first version of this test exempted whole subtrees and nineteen
  // of our own controls vanished from the count without changing its shape.
  var owned = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is RawTooltip || w is Tooltip) {
      owned = true;
      return false;
    }
    if (w is InkWell ||
        w is FocusableActionDetector ||
        w is Semantics ||
        w is Focus) {
      return false;
    }
    return true;
  });
  return owned;
}

/// Whether Material's TabBar built this focus node and keeps it.
///
/// The walk stops at the first Focus, so a control placed inside a tab is not
/// mistaken for the tab: only the node whose own wrapper is the tab matches.
bool _tabBarOwned(Element e) {
  var owned = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is TabBar) {
      owned = true;
      return false;
    }
    if (w is Focus) return false;
    return true;
  });
  return owned;
}

String _nameOf(Element e) {
  final own = e.widget.key;
  if (own != null) return 'Focus($own)';
  // A control's own tooltip names it better than the key of whatever wraps it:
  // naming this node by its nearest keyed ancestor once called the favourite
  // button "RawTooltip", which sent me looking for a framework widget when the
  // unnumbered control was one of ours.
  String? tip;
  var seen = 0;
  e.visitAncestorElements((a) {
    final w = a.widget;
    // The node a tooltip creates sits between Tooltip and RawTooltip, so the
    // message is one level further up than the widget that wraps the control.
    if (w is Tooltip) {
      tip = w.message;
      return false;
    }
    return ++seen < 30;
  });
  if (tip != null) return 'control "$tip"';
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
  final skipped = <String>[];
  final framework = <String>[];
  final unclassified = <String>[];
  void visit(Element e) {
    if (e.widget is Focus) {
      final f = e.widget as Focus;
      final node = f.focusNode;
      final can = node?.canRequestFocus ?? f.canRequestFocus;
      final skip = node?.skipTraversal ?? f.skipTraversal;
      if (can && !_frameworkOwned(e)) {
        final hasOrder = FocusTraversalOrder.maybeOf(e) != null;
        // A node that both carries a number and skips Tab is the queue's own
        // convention for "reachable with the arrows from the stop that owns
        // it": it is counted as numbered, because the number is what places it.
        if (hasOrder) {
          numbered.add(_nameOf(e));
        } else if (skip) {
          skipped.add(_nameOf(e));
        } else if (_tabBarOwned(e)) {
          framework.add(_nameOf(e));
        } else if (_routeScopeOwned(e)) {
          framework.add(_nameOf(e));
        } else if (_pointerShellOwned(e)) {
          framework.add(_nameOf(e));
        } else {
          unclassified.add(_nameOf(e));
        }
      }
    }
    e.visitChildElements(visit);
  }

  visit(root);
  return Partition(numbered, skipped, framework, unclassified);
}

/// The declared number and the drawn position, read from the same frame, for
/// each control named by its tooltip. Every pair must agree with the reading
/// direction: a number that exists but sits in the wrong place fails, which is
/// the half a class check cannot reach.
void expectNumbersFollowTheRow(
  WidgetTester tester,
  GxLang lang,
  List<String> tooltips,
) {
  final xs = <double>[];
  final orders = <double>[];
  for (final n in tooltips) {
    final f = find.byTooltip(tr(n)).first;
    final o = FocusTraversalOrder.maybeOf(tester.element(f));
    expect(o, isA<NumericFocusOrder>(),
        reason: 'the "${tr(n)}" control declares no number');
    orders.add((o! as NumericFocusOrder).order);
    xs.add(tester.getRect(f).center.dx);
  }
  // The direction the row is laid out in, read off the tree rather than taken
  // from the language: the player bar is pinned left-to-right in both
  // languages now (his rule: the playback controls never mirror), so the
  // numbers ascend with the screen and not with the reading direction.
  final sign =
      Directionality.of(tester.element(find.byTooltip(tr(tooltips.first)).first)) ==
              TextDirection.rtl
          ? -1
          : 1;
  for (var i = 0; i < tooltips.length; i++) {
    for (var j = i + 1; j < tooltips.length; j++) {
      expect((orders[j] - orders[i]).sign, (xs[j] - xs[i]).sign * sign,
          reason: 'in ${lang.name}, "${tr(tooltips[i])}" sits at ${xs[i]} with '
              'number ${orders[i]} and "${tr(tooltips[j])}" sits at ${xs[j]} '
              'with number ${orders[j]}: the numbers and the row disagree '
              'about which one comes first');
    }
  }
}

/// The numbers the keyboard actually visits, in order, stopping at the second
/// wrap. Nodes without a number are skipped: they are not what this measures.
/// A walk must ascend, allowing equal steps for framework nodes that inherit an
/// order, and one wrap back to the first stop. A decrease is the failure: a
/// control numbered above one the walk has already passed.
void expectWalkAscends(List<double> walked, String where) {
  expect(walked.length, greaterThan(3),
      reason: 'the $where walk recorded ${walked.length} numbered stops, too few '
          'to say anything');
  for (var i = 1; i < walked.length; i++) {
    if (walked[i] == -1) continue;
    expect(walked[i], greaterThanOrEqualTo(walked[i - 1]),
        reason: 'on the $where the walk went backwards from '
            '${walked[i - 1].toInt()} to ${walked[i].toInt()}: '
            '${walked.map((v) => v.toInt()).toList()}');
  }
}

Future<List<double>> tabWalk(WidgetTester tester, {int presses = 60}) async {
  final visited = <double>[];
  var wraps = 0;
  for (var i = 0; i < presses; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) continue;
    final o = FocusTraversalOrder.maybeOf(ctx);
    if (o is! NumericFocusOrder) continue;
    final v = o.order;
    if (visited.isNotEmpty && v < visited.last) {
      if (wraps == 1) break;
      wraps++;
      visited.add(-1); // marks where the page wrapped
    }
    visited.add(v);
  }
  return visited;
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
        '${p.numbered.length} numbered, ${p.skipped.length} skipped, '
        '${p.framework.length} framework, ${p.unclassified.length} in none');
    expect(p.total, greaterThan(4),
        reason: 'the walk found ${p.total} focusable nodes, too few to say '
            'anything about the page - a count over nothing is green over '
            'nothing');
    expect(p.unclassified, isEmpty,
        reason: '${p.total} focusable nodes on this page: ${p.numbered.length} '
            'numbered, ${p.skipped.length} skipped, ${p.framework.length} '
            'framework, and these are in none of them: '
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
    expect(p.skipped, hasLength(1));
    expect(p.unclassified, hasLength(1),
        reason: 'the plant must leave exactly one unclassified node: '
            '${p.unclassified}');
    expect(p.unclassified.single, contains('undeclared'),
        reason: 'the failure has to name the node: ${p.unclassified.single}');
  });

  testWidgets('the now-playing screen declares its own order', (tester) async {
    // A pushed route is built by the navigator, so it inherits neither the
    // player page's traversal group nor its ordered policy. Measured before the
    // page had either: 8 focusable nodes, all 8 in none - the queue button, the
    // "Up next" line and the five transport controls.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    e.playlist.add(demoTracks(
      cover: File('test/fixtures/cover.png').readAsBytesSync(),
    ));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: ValueNotifier(0),
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(const Duration(minutes: 3)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(NowPlayingPage)));
    // ignore: avoid_print
    print('now playing partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none');
    expect(p.total, greaterThan(4),
        reason: 'the walk found ${p.total} nodes, too few to say anything');
    expect(p.unclassified, isEmpty,
        reason: 'these controls on the now-playing screen have no place in the '
            'order: ${p.unclassified.join("; ")}');
  });

  testWidgets('the library screen declares what it can and names the rest',
      (tester) async {
    // Measured before this: 9 focusable nodes, all 9 in none. The page now
    // numbers its own two controls and its tab strip is counted as the
    // framework's: Material's TabBar builds each tab's focus node inside itself
    // and exposes no per-tab order, so a page cannot place them. That is printed
    // rather than exempted - seven nodes the keyboard reaches and this page
    // cannot order.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary()..favorites.add('/demo/blue_hour.mp3');
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: LibraryPage(
        library: lib,
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ));
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(LibraryPage)));
    // ignore: avoid_print
    print('library partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none');
    expect(p.numbered, hasLength(2),
        reason: 'the search button and the tab chevron are the two controls this '
            'page owns: ${p.numbered}');
    expect(p.framework, hasLength(7),
        reason: 'the seven tabs are TabBar'"'"'s own: ${p.framework}');
    expect(p.unclassified, isEmpty,
        reason: 'these nodes are neither placed nor named: '
            '${p.unclassified.join("; ")}');
  });

  testWidgets('the equalizer sheet places every control it has', (tester) async {
    // Measured before this: 31 focusable nodes, 0 numbered, 31 in none - the
    // largest undeclared screen in the app, on the one sheet that is a bank of
    // sliders and therefore the one a keyboard user would want most.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GxEqSheet(engine: e, palette: modernPalette, onChanged: () {}),
      ),
    ));
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(GxEqSheet)));
    // ignore: avoid_print
    print('eq partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none');
    expect(p.total, greaterThan(20));
    expect(p.unclassified, isEmpty,
        reason: 'these equalizer controls have no place in the order: '
            '${p.unclassified.join("; ")}');
    expect(p.numbered.length, greaterThanOrEqualTo(p.total - 1),
        reason: 'every control on this sheet should carry a number');
  });

  testWidgets('the up-next sheet places every control it has', (tester) async {
    // A sheet is built by the navigator above the page that opened it, so it
    // inherits nothing from the page: not the traversal group, not the ordered
    // policy, not a number. The now-playing page had exactly this defect, and
    // the sleep timer and the A-B loop were unreachable for the same reason.
    // This walks the one sheet nothing has walked.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    e.playlist.add(demoTracks(
      cover: File('test/fixtures/cover.png').readAsBytesSync(),
    ));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: ValueNotifier(0),
          position: ValueNotifier(const Duration(seconds: 30)),
          duration: ValueNotifier(const Duration(minutes: 3)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();

    // From the app root, so the sheet is measured with the page it covers: the
    // page is already fully classified, so anything in "none" belongs to the
    // sheet.
    final p = classify(tester.element(find.byType(MaterialApp)));
    // ignore: avoid_print
    print('up-next partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none'
        '${p.unclassified.isEmpty ? "" : ": ${p.unclassified.join(" | ")}"}');
    expect(p.unclassified, isEmpty,
        reason: 'these controls in the up-next sheet have no place in the tab '
            'order and no number that would put them there: '
            '${p.unclassified.join(", ")}');
    expect(p.numbered.length, greaterThanOrEqualTo(11),
        reason: 'the eight nodes of the page behind plus the sheet\'s three '
            'rows, and the walk found ${p.numbered.length}');

    // The other half of the sheet: nothing after this track, where the only
    // control is the way out. It is a different branch and it had no number
    // either, so it is measured rather than assumed from the branch above.
    Navigator.of(tester.element(find.byType(NowPlayingPage))).pop();
    await tester.pumpAndSettle();
    e.playlist.index = e.playlist.tracks.length - 1;
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('np-repeat-all')), findsOneWidget);
    final q = classify(tester.element(find.byType(MaterialApp)));
    // ignore: avoid_print
    print('up-next empty partition: ${q.total} - ${q.numbered.length} numbered, '
        '${q.skipped.length} skipped, ${q.framework.length} framework, '
        '${q.unclassified.length} in none'
        '${q.unclassified.isEmpty ? "" : ": ${q.unclassified.join(" | ")}"}');
    expect(q.unclassified, isEmpty,
        reason: 'the empty up-next sheet leaves these controls unreachable: '
            '${q.unclassified.join(", ")}');
  });

  testWidgets('the search bar places every control it opens', (tester) async {
    // The search bar is a second set of controls that only exists while it is
    // open, and nothing has walked it. It declares a slot for the field and one
    // for the sort control; this is what says the declaration covers what the
    // bar actually builds.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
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
    await tester.tap(find.byTooltip(tr('Search (Ctrl+F)')).first);
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(PlayerPage)));
    // ignore: avoid_print
    print('search bar partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none'
        '${p.unclassified.isEmpty ? "" : ": ${p.unclassified.join(" | ")}"}');
    expect(p.unclassified, isEmpty,
        reason: 'the open search bar leaves these controls unreachable: '
            '${p.unclassified.join(", ")}');
    // A number as well as a class: a control added to the bar without a slot
    // would show up in "none", but one removed would not show up anywhere.
    // One more than it placed before the header gained its quick add: the
    // plus is a stop with a slot of its own, and it is on screen behind
    // whatever this opens.
    expect(p.numbered.length, 29,
        reason: 'the bar placed ${p.numbered.length} controls where it placed '
            '28 when this was written');
  });

  testWidgets('the library selection bar places the actions it adds',
      (tester) async {
    // Selecting a track opens a bar of actions that exist nowhere else: play
    // next, add to playlist, add to queue, remove, done. They are the controls a
    // keyboard user needs most and they appear only after a long press.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary()
      ..entries['/m/a.mp3'] = GxEntry('/m/a.mp3', 'Blue Hour',
          artist: 'Gexo Quartet', durationMs: 221000)
      ..favorites.add('/m/a.mp3');
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: LibraryPage(
        library: lib,
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Favorites')).first);
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(LibraryPage)));
    // ignore: avoid_print
    print('selection bar partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none'
        '${p.unclassified.isEmpty ? "" : ": ${p.unclassified.join(" | ")}"}');
    expect(p.unclassified, isEmpty,
        reason: 'the library selection bar leaves these controls unreachable: '
            '${p.unclassified.join(", ")}');
  });

  testWidgets('the queue row menu places the actions it opens', (tester) async {
    // The row's overflow menu is the one surface that sits inside a row the
    // keyboard already reaches: the row has a number, the button does not (it is
    // reached with the arrow key from the row's own node), and what it opens is
    // a menu. This measures what that menu actually puts on screen.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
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
    await tester.tap(find.byKey(const ValueKey('track-actions-1')));
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(MaterialApp)));
    // ignore: avoid_print
    print('row menu partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none'
        '${p.unclassified.isEmpty ? "" : ": ${p.unclassified.join(" | ")}"}');
    expect(p.unclassified, isEmpty,
        reason: 'the queue row menu leaves these controls unreachable: '
            '${p.unclassified.join(", ")}');
    // A number as well as a class: an item added without a place shows up in
    // "none", but one removed shows up nowhere.
    // One more than it placed before the header gained its quick add: the
    // plus is a stop with a slot of its own, and it is on screen behind
    // whatever this opens.
    expect(p.numbered.length, 37,
        reason: 'the open menu placed ${p.numbered.length} controls where it '
            'placed 36 when this was written');
  });

  testWidgets('the playlists sheet places every control it opens',
      (tester) async {
    // The last sheet that lists rows and opens another sheet from them: saving
    // the queue as a playlist, loading one, deleting one. Nothing has walked it.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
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
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(MaterialApp)));
    // ignore: avoid_print
    print('playlists sheet partition: ${p.total} - ${p.numbered.length} '
        'numbered, ${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none'
        '${p.unclassified.isEmpty ? "" : ": ${p.unclassified.join(" | ")}"}');
    expect(p.unclassified, isEmpty,
        reason: 'the playlists sheet leaves these controls unreachable: '
            '${p.unclassified.join(", ")}');
    // A number as well as a class, so a control removed from the menu shows up
    // somewhere: an addition would land in "none", a removal in neither.
    // One more than it placed before the header gained its quick add: the
    // plus is a stop with a slot of its own, and it is on screen behind
    // whatever this opens.
    expect(p.numbered.length, 33,
        reason: 'the open playlists menu placed ${p.numbered.length} controls '
            'where it placed 32 when this was written');
  });

  testWidgets('the edit-tags dialog places every field it opens',
      (tester) async {
    // A dialog rather than a sheet: by the pattern the last three defects
    // followed, anything the navigator builds above the page inherits no order.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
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
    await tester.tap(find.byKey(const ValueKey('track-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tags')).last);
    await tester.pumpAndSettle();

    final p = classify(tester.element(find.byType(MaterialApp)));
    // ignore: avoid_print
    print('edit tags partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none'
        '${p.unclassified.isEmpty ? "" : ": ${p.unclassified.join(" | ")}"}');
    expect(p.unclassified, isEmpty,
        reason: 'the edit-tags dialog leaves these controls unreachable: '
            '${p.unclassified.join(", ")}');
    // A number as well as a class: six fields and two actions on top of the
    // page's own, so a field removed shows up here and one added shows up in
    // "none".
    // One more than it placed before the header gained its quick add: the
    // plus is a stop with a slot of its own, and it is on screen behind
    // whatever this opens.
    expect(p.numbered.length, 36,
        reason: 'the dialog placed ${p.numbered.length} controls where it '
            'placed 35 when this was written');
  });

  testWidgets('the notice bar places the action it carries', (tester) async {
    // The last surface: the transient bar that carries Undo after something is
    // thrown away. It is built by the Scaffold rather than by the navigator, so
    // the pattern above predicts nothing about it - which is why it is measured
    // instead of assumed.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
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
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plmenu-clear')));
    await tester.pumpAndSettle();

    // Reachable, or nowhere? The class alone cannot say: an unnumbered node in
    // an ordered group is visited after the numbered ones, not skipped. So the
    // keyboard is driven until it lands inside the bar, and the count of presses
    // is printed.
    var tabs = -1;
    for (var i = 0; i < 45; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx != null &&
          ctx.findAncestorWidgetOfExactType<SnackBar>() != null) {
        tabs = i + 1;
        break;
      }

    }
    // ignore: avoid_print
    print('notice action reached after $tabs tabs');
    // Recorded as a defect rather than asserted as correct. Forty-five presses
    // move the focus through the page and never land inside the bar, so Undo
    // cannot be reached by keyboard at all after a playlist is cleared. It
    // cannot be fixed by numbering: SnackBar.action is typed SnackBarAction, not
    // Widget, so there is nothing to wrap. What would enforce a place is a
    // notice bar of our own with a widget slot. If this number ever becomes
    // positive, delete this assertion and assert the press count instead.
    expect(tabs, -1,
        reason: 'the notice bar action became reachable after $tabs presses: '
            'that is the fix, and this assertion should be replaced by the '
            'number rather than kept');

    final p = classify(tester.element(find.byType(MaterialApp)));
    // ignore: avoid_print
    print('notice bar partition: ${p.total} - ${p.numbered.length} numbered, '
        '${p.skipped.length} skipped, ${p.framework.length} framework, '
        '${p.unclassified.length} in none'
        '${p.unclassified.isEmpty ? "" : ": ${p.unclassified.join(" | ")}"}');
    // Not empty, and named rather than hidden. The action in the bar cannot be
    // given a number from here: SnackBar.action is typed SnackBarAction, not
    // Widget, so there is nothing to wrap - the two nodes are its ink and its
    // shell. It sits inside the page's ordered group, so it is visited after
    // every numbered control rather than nowhere. What would enforce a place is
    // a snackbar of our own with a widget slot, which is a bigger change than
    // this walk should carry.
    expect(p.unclassified.length, 2,
        reason: 'the notice bar carries ${p.unclassified.length} nodes with no '
            'declared place: ${p.unclassified.join(", ")} - if this is not 2, '
            'something else in the bar has gone unplaced');
  });

  testWidgets('the transport is numbered in the order the row reads',
      (tester) async {
    // A place is not an order. The class check says each control declares a
    // number; it cannot say the numbers follow the screen. This reads both from
    // the same frame - the declared number and the drawn position - and requires
    // them to agree with the reading direction, so a swapped pair fails in the
    // language where the swap shows.
    Future<void> pumpPlayer(WidgetTester tester, GxLang lang) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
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
    }

    for (final lang in [GxLang.en, GxLang.ar]) {
      await pumpPlayer(tester, lang);
      // The tooltips carry the state now: a fresh player shuffles nothing and
      // repeats nothing.
      expectNumbersFollowTheRow(tester, lang,
          ['Shuffle off (S)', 'Previous', 'Next', 'Repeat off (R)']);
    }
    GxL10n.lang = GxLang.en;
  });

  testWidgets('the other two rows are numbered in the order they read',
      (tester) async {
    // The same check on the two rows beside the transport: the now-playing
    // screen's own transport, and the player page's top bar.
    Future<void> pumpPlayer(WidgetTester tester, GxLang lang) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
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
    }

    Future<void> pumpNowPlaying(WidgetTester tester, GxLang lang) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final e = AudioEngine(
        backend: FakeBackend(),
        onChanged: () {},
        checkFiles: false,
      );
      e.playlist.add(demoTracks(
        cover: File('test/fixtures/cover.png').readAsBytesSync(),
      ));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: NowPlayingPage(
            engine: e,
            changes: ValueNotifier(0),
            position: ValueNotifier(const Duration(seconds: 5)),
            duration: ValueNotifier(const Duration(minutes: 3)),
            palette: modernPalette,
            lyricsLoader: (_) async => null,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    for (final lang in [GxLang.en, GxLang.ar]) {
      await pumpPlayer(tester, lang);
      expectNumbersFollowTheRow(
          tester, lang, ['Mini player', 'Search (Ctrl+F)', 'Playlists', 'Menu']);
      await pumpNowPlaying(tester, lang);
      expectNumbersFollowTheRow(tester, lang, ['Previous', 'Next']);
    }
    GxL10n.lang = GxLang.en;
  });

  testWidgets('the keyboard walks the numbers it is given', (tester) async {
    // The last link in the chain. The class check says every control has a
    // place; the position check says the places agree with the screen. This
    // says the keyboard actually walks them: Tab is pressed and the numbers are
    // recorded in the order they are visited. A control that declares a number
    // and never gets visited - the way a skipTraversal flag would hide it - is
    // the failure, and so is a sequence that goes backwards.
    GxL10n.lang = GxLang.en;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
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

    final visited = <double>[];
    var wraps = 0;
    for (var i = 0; i < 60; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx == null) continue;
      final o = FocusTraversalOrder.maybeOf(ctx);
      if (o is! NumericFocusOrder) continue;
      final v = o.order;
      if (visited.isNotEmpty && v < visited.last) {
        // One wrap is the end of the page, and a wrap can only return to the
        // first stop. A step backwards to anything else is a control numbered
        // above one the walk has already passed, which is the defect this check
        // exists for: the heart sat at 395 and was drawn above the queue strip
        // at 300, so the walk went down to the queue and came back up.
        expect(v, visited.first,
            reason: 'the walk went backwards from ${visited.last.toInt()} to '
                '${v.toInt()}, and the only legitimate backwards step is the '
                'wrap to the first stop at ${visited.first.toInt()}');
        if (wraps == 1) break;
        wraps++;
      }
      visited.add(v);
    }
    // ignore: avoid_print
    print('tab sequence: ${visited.map((v) => v.toInt()).toList()}');
    expect(visited.length, greaterThan(8),
        reason: 'the walk recorded ${visited.length} numbered stops, too few to '
            'say anything about the order');

    final seen = visited.toSet();
    for (final slot in [
      FocusSlots.topBarSearch,
      FocusSlots.transportPrevious,
      FocusSlots.queueSelect,
    ]) {
      expect(seen, contains(slot.toDouble()),
          reason: 'the control numbered $slot declares a place and the keyboard '
              'never visits it; the walk recorded '
              '${visited.map((v) => v.toInt()).toList()}');
    }
    expect(wraps, lessThanOrEqualTo(1),
        reason: 'the sequence went backwards more than once, so the numbers are '
            'not what the keyboard follows: '
            '${visited.map((v) => v.toInt()).toList()}');
  });

  testWidgets('the walk ascends on the now-playing screen and the library',
      (tester) async {
    // The same walk on the two screens whose numbers have never been compared to
    // the order the keyboard actually takes. The player page was the first; a
    // number that reads well and walks badly is the defect this looks for.
    void expectAscends(List<double> walked, String where) {
      expect(walked.length, greaterThan(4),
          reason: 'the $where walk recorded ${walked.length} numbered stops, too '
              'few to say anything');
      for (var i = 1; i < walked.length; i++) {
        if (walked[i] == -1) continue; // the page wrapped here
        // Equal is allowed: the library's seven tab-strip nodes are framework
        // nodes that inherit the bar's order, so each Tab between them reports
        // the same number. A decrease is the failure - a control numbered above
        // one the walk has already passed.
        expect(walked[i], greaterThanOrEqualTo(walked[i - 1]),
            reason: 'on the $where the walk went backwards from '
                '${walked[i - 1].toInt()} to ${walked[i].toInt()}: '
                '${walked.map((v) => v.toInt()).toList()}');
      }
    }

    GxL10n.lang = GxLang.en;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    e.playlist.add(demoTracks(
      cover: File('test/fixtures/cover.png').readAsBytesSync(),
    ));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: ValueNotifier(0),
          position: ValueNotifier(const Duration(seconds: 5)),
          duration: ValueNotifier(const Duration(minutes: 3)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final np = await tabWalk(tester);
    // ignore: avoid_print
    print('now-playing walk: ${np.map((v) => v.toInt()).toList()}');
    expectAscends(np, 'now-playing screen');

    final lib = GxLibrary()
      ..entries['/m/a.mp3'] = GxEntry('/m/a.mp3', 'Blue Hour',
          artist: 'Gexo Quartet', durationMs: 221000)
      ..favorites.add('/m/a.mp3');
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: LibraryPage(
        library: lib,
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ));
    await tester.pumpAndSettle();
    final libraryWalk = await tabWalk(tester);
    // ignore: avoid_print
    print('library walk: ${libraryWalk.map((v) => v.toInt()).toList()}');
    expectAscends(libraryWalk, 'library');
  });

  testWidgets('the walk ascends inside the sheets and the dialog',
      (tester) async {
    // The numbers in these three were added by hand this morning and have never
    // been walked. The edit-tags dialog is the one where it matters most: six
    // fields, and Tab is the only way through them.
    GxL10n.lang = GxLang.en;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Future<void> pumpPlayer(WidgetTester tester) async {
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
    }

    // The edit-tags dialog.
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const ValueKey('track-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tags')).last);
    await tester.pumpAndSettle();
    final dialog = await tabWalk(tester, presses: 30);
    // ignore: avoid_print
    print('edit-tags walk: ${dialog.map((v) => v.toInt()).toList()}');
    expectWalkAscends(dialog, 'edit-tags dialog');
    await tester.tap(find.byKey(const ValueKey('tag-save')));
    await tester.pumpAndSettle();

    // The playlists menu.
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
    final menu = await tabWalk(tester, presses: 30);
    // ignore: avoid_print
    print('playlists menu walk: ${menu.map((v) => v.toInt()).toList()}');
    expectWalkAscends(menu, 'playlists menu');

    // The up-next sheet, on the now-playing screen.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    e.playlist.add(demoTracks(
      cover: File('test/fixtures/cover.png').readAsBytesSync(),
    ));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: ValueNotifier(0),
          position: ValueNotifier(const Duration(seconds: 5)),
          duration: ValueNotifier(const Duration(minutes: 3)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    final upNext = await tabWalk(tester, presses: 30);
    // ignore: avoid_print
    print('up-next walk: ${upNext.map((v) => v.toInt()).toList()}');
    expectWalkAscends(upNext, 'up-next sheet');
  });
}
