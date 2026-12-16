import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library by keyboard, measured rather than assumed.
///
/// Every other surface has been through a walk that names what it finds. The
/// library had not, and it is the surface with the most controls on it: two
/// header buttons, a tab strip, a search field, a sort button, the selection
/// bar and a row per album. The question this answers is not "does Tab move" -
/// it always moves - but "does every control the page draws get reached", and
/// it answers it by walking until the focus returns to where it started and
/// then naming whatever was never visited.
///
/// Two guards against the greens this project has produced before: the walk
/// fails if it visited nothing, and it fails if it visited fewer controls than
/// the page declares. A walk over an empty set passes every other assertion in
/// the file.

/// Every widget above the stop the keyboard landed on, the stop's own widget
/// included.
///
/// Identity of the widget object rather than a Focus node: a Material button
/// puts its focus somewhere inside itself, and reaching for the node found
/// nothing at all while falling back to an ancestor found the Scaffold - both
/// wrong, one silently. The control the page draws is what has to be in this
/// set for the walk to have reached it.
Set<Widget> widgetsAbove(BuildContext stop) {
  final out = <Widget>{};
  stop.visitAncestorElements((a) {
    out.add(a.widget);
    return true;
  });
  return out;
}

/// What a walk found: how many times the keyboard stopped, and every widget
/// above each stop.
///
/// Collected as the walk goes rather than afterwards from stored nodes: a node
/// kept past its frame has a deactivated context, and asking it for its
/// ancestors throws "looking up a deactivated widget's ancestor is unsafe" -
/// which is how this file failed the first time it ran the library case.
class Walk {
  final int stops;
  final Set<Widget> reached;
  const Walk(this.stops, this.reached);
}

/// Tab until the focus comes back to where it started.
Future<Walk> walkAll(WidgetTester tester, {int limit = 200}) async {
  final reached = <Widget>{};
  var stops = 0;
  FocusNode? first;
  for (var i = 0; i < limit; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final f = FocusManager.instance.primaryFocus;
    if (f == null) continue;
    first ??= f;
    if (i > 0 && identical(f, first)) break;
    final ctx = f.context;
    if (ctx == null) continue;
    stops++;
    reached.addAll(widgetsAbove(ctx));
  }
  return Walk(stops, reached);
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('the walk reaches every control the library declares',
      (tester) async {
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    for (final t in demoTracks()) {
      lib.entries[t.path] = GxEntry(t.path, t.title, artist: 'Gexo Quartet')
        ..durationMs = 200000;
      lib.favorites.add(t.path);
    }
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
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
    // The Albums tab with no album tags is empty; the Favorites tab has the
    // rows, and rows are the controls most likely to be skipped by a walk.
    final favTab = find.text(tr('Favorites')).first;
    await tester.ensureVisible(favTab);
    await tester.pumpAndSettle();
    await tester.tap(favTab);
    await tester.pumpAndSettle();

    // What the page declares: every button and every row that is on screen.
    // Off-screen controls in a tab that is not selected are not this case's
    // business, and counting them would fail the walk for the wrong reason.
    final screen = tester.getRect(find.byType(MaterialApp));
    final declared = <String, Widget>{};
    for (final element in find
        .byWidgetPredicate((w) =>
            w is GxIconButton || w is TextButton || w is ListTile)
        .evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      if (rect.isEmpty || !screen.overlaps(rect)) continue;
      final name = element.widget is GxIconButton
          ? 'icon:${(element.widget as GxIconButton).tooltip}'
          : element.widget is TextButton
              ? 'text:${(element.widget as TextButton).child}'
              : 'row:${rect.top.round()}';
      declared[name] = element.widget;
    }
    // ignore: avoid_print
    print('library walk: ${declared.length} controls declared on screen');

    final walk = await walkAll(tester);
    // ignore: avoid_print
    print('library walk: ${walk.stops} focus stops visited');

    expect(declared.length, greaterThan(2),
        reason: 'the library declared ${declared.length} controls, too few to '
            'say anything about it');
    expect(walk.stops, greaterThan(0),
        reason: 'the walk visited no focus stop at all - green over nothing');

    final missed = <String>[];
    for (final entry in declared.entries) {
      if (!walk.reached.contains(entry.value)) missed.add(entry.key);
    }
    expect(missed, isEmpty,
        reason: 'the keyboard never reaches these controls the library draws: '
            '${missed.join(", ")}');
  });

  testWidgets('a control that refuses focus is named by the walk',
      (tester) async {
    // The plant. A tree with two focusable buttons and one that refuses focus:
    // the walk has to reach the two and name the third. Without this the case
    // above could pass while the walk measured nothing.
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          TextButton(onPressed: () {}, child: const Text('one')),
          TextButton(onPressed: () {}, child: const Text('two')),
          ExcludeFocus(
            child: TextButton(
              key: const ValueKey('unreachable'),
              onPressed: () {},
              child: const Text('never'),
            ),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    final declared = <String, Widget>{};
    for (final w in ['one', 'two', 'never']) {
      declared[w] = tester.widget(find.byType(TextButton).at(
        w == 'one' ? 0 : (w == 'two' ? 1 : 2),
      ));
    }
    final walk = await walkAll(tester);
    final missed = [
      for (final e in declared.entries)
        if (!walk.reached.contains(e.value)) e.key,
    ];
    // ignore: avoid_print
    print('plant walk: ${walk.stops} stops, missed $missed');
    expect(missed, ['never'],
        reason: 'the walk has to name exactly the control that refuses focus');
  });
}
