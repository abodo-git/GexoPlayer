import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

/// A queue row whose file is missing, at 2x, in the wide split and at the full
/// floor, in both languages.
///
/// The row says two things at once: the name, struck through because the file is
/// gone, and the words that say why. They are two pieces on purpose - a Latin
/// name and an Arabic marker in one string resolve their own order and one
/// strike runs through both - so the name is the flexible part and the marker is
/// not. At 2x the marker is twice as wide, and the name is a long one.
///
/// Thresholds, named first, in every case:
///   - the row exists, the name carries the strike, and the marker is drawn;
///   - both pieces are fully inside the row and inside the window - the marker
///     cannot be pushed off the end, and the name cannot be cut where it is
///     drawn rather than ellipsized;
///   - the row keeps its 44-pixel minimum;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Two plants, and what each proved:
///   - the marker given a fixed 700 width: all four cases fail with "A
///     RenderFlex overflowed" - 134 pixels in the wide split, 54 at the floor -
///     and in Arabic the name itself is pushed outside the row. The overflow
///     check and the inside-the-row check are both live.
///   - the strike removed from the name: all four cases fail on "the name is not
///     struck through", which is the mark this row exists to carry.
///
/// The 44-pixel assertion has no plant here: at 2x the row is 55 tall because
/// the text sets the height, so lowering the minimum would not move it.
GxTrack missing(String path, String title) => GxTrack(path, title)
  ..duration = const Duration(seconds: 60)
  ..metaLoaded = true
  ..missing = true;

const String longName =
    'An Unnecessarily Long Track Name That Runs Past The Column It Sits In';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, GxLang)>[
    (const Size(1200, 800), GxLang.en),
    (const Size(1200, 800), GxLang.ar),
    (const Size(900, 620), GxLang.en),
    (const Size(900, 620), GxLang.ar),
  ]) {
    testWidgets('a missing track row holds at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at 2x in ${c.$2.name}', (tester) async {
      GxL10n.lang = c.$2;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            missing('/m/gone.mp3', longName),
            ...demoTracks(),
          ],
          frame: FakeFramePort(),
        ),
      ));
      await tester.pumpAndSettle();

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(20, 0.01),
          reason: 'the 2x scale never arrived: $arrived for a 10px unit');

      final row = find.ancestor(
        of: find.textContaining(tr('(file missing)')),
        matching: find.byType(ListTile),
      );
      expect(row, findsOneWidget,
          reason: 'the missing row is not drawn');

      final name = find.descendant(of: row, matching: find.text(longName));
      expect(name, findsOneWidget, reason: 'the name is not in the row');
      expect(tester.widget<Text>(name).style?.decoration,
          TextDecoration.lineThrough,
          reason: 'the name is not struck through');

      final rowRect = tester.getRect(row);
      final window = Offset.zero & c.$1;
      final pieces = find
          .descendant(of: row, matching: find.byType(Text))
          .evaluate()
          .toList();
      final outside = <String>[];
      for (final e in pieces) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.height <= 0) continue;
        if (r.left < rowRect.left - 0.5 ||
            r.right > rowRect.right + 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < rowRect.top - 0.5 ||
            r.bottom > rowRect.bottom + 0.5) {
          outside.add('"${(e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText()}" '
              '${r.left.toStringAsFixed(0)},${r.top.toStringAsFixed(0)}..'
              '${r.right.toStringAsFixed(0)},${r.bottom.toStringAsFixed(0)} '
              'in a row ${rowRect.left.toStringAsFixed(0)},'
              '${rowRect.top.toStringAsFixed(0)}..'
              '${rowRect.right.toStringAsFixed(0)},'
              '${rowRect.bottom.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('missing row ${c.$1.width.toInt()}x${c.$1.height.toInt()} at 2x '
          '${c.$2.name}: row ${rowRect.height.toStringAsFixed(1)} tall, '
          '${pieces.length} texts, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(pieces, isNotEmpty, reason: 'the row drew no text');
      expect(outside, isEmpty,
          reason: 'these pieces left the row: ${outside.join("; ")}');
      expect(rowRect.height, greaterThanOrEqualTo(44),
          reason: 'the row is ${rowRect.height} tall, under the 44 a thumb '
              'target needs');
      expect(overflow, isNull,
          reason: 'the page overflowed with a missing row at 2x');
    });
  }

  // A folder that is gone from disk was drawn as an ordinary folder with
  // ordinary tracks: the row led somewhere that no longer exists, and the only
  // way to find out was to tap it and press play. The rows stay - they are the
  // person's library, and a folder on a drive that is not mounted comes back -
  // but the row that leads to them says so.
  testWidgets('a folder that is gone from disk says so on its row', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('gx_folder_row');
    addTearDown(() => deleteTestDir(dir));
    final goneDir = Directory(p.join(dir.path, 'Albums'))..createSync();
    final keptDir = Directory(p.join(dir.path, 'Kept'))..createSync();
    final a = File(p.join(goneDir.path, 'one.mp3'))..writeAsBytesSync([0]);
    final b = File(p.join(keptDir.path, 'two.mp3'))..writeAsBytesSync([0]);
    final lib = GxLibrary()
      ..entries[a.path] = GxEntry(a.path, 'One', durationMs: 60000)
      ..entries[b.path] = GxEntry(b.path, 'Two', durationMs: 60000);
    goneDir.deleteSync(recursive: true);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Folders')).first);
    await tester.pumpAndSettle();
    expect(find.textContaining(tr('(folder missing)')), findsOneWidget,
        reason: 'one of the two folders is gone, and it says so');
    expect(find.byIcon(Icons.folder_off), findsOneWidget);
    expect(find.byIcon(Icons.folder), findsOneWidget,
        reason: 'the folder that is there is drawn as a folder');
    // Opening it still shows the rows: nothing is taken away.
    await tester.tap(find.textContaining('Albums').first);
    await tester.pumpAndSettle();
    expect(find.text('One'), findsOneWidget,
        reason: 'the tracks are still listed under it');
  });

  // The answer about a folder is about the disk, and the disk changes without
  // the library changing. A cache keyed on the library kept a folder saying
  // "(folder missing)" long after it came back; this pins the lifetime, with a
  // clock the test owns.
  test('a folder answer is re-asked once its lifetime is up', () {
    final lib = GxLibrary();
    var there = false;
    var asked = 0;
    bool exists(String p) {
      asked++;
      return there;
    }

    final t0 = DateTime(2026, 12, 14, 12);
    expect(lib.folderOnDisk('/mnt/stick', exists: exists, now: t0), isFalse);
    expect(asked, 1);
    // Inside the lifetime the answer stands, and the disk is not asked again.
    expect(
      lib.folderOnDisk('/mnt/stick', exists: exists, now: t0.add(const Duration(milliseconds: 400))),
      isFalse,
    );
    expect(asked, 1);
    // The stick is plugged back in. Once the lifetime is up the row finds out.
    there = true;
    expect(
      lib.folderOnDisk('/mnt/stick', exists: exists, now: t0.add(const Duration(seconds: 1))),
      isTrue,
      reason: 'a folder that came back cannot stay marked missing',
    );
    expect(asked, 2);
  });

  // The Folders tab at 360 with 2x text: a tab a test cannot reach is a tab no
  // test will catch a defect in, so this one scrolls the strip the way a person
  // does rather than shrinking the window until the tab happens to fit.
  testWidgets('the folder mark is reachable and fits at 360 with 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final dir = Directory.systemTemp.createTempSync('gx_folder_narrow');
    addTearDown(() => deleteTestDir(dir));
    final goneDir = Directory(p.join(dir.path, 'Albums'))..createSync();
    final a = File(p.join(goneDir.path, 'one.mp3'))..writeAsBytesSync([0]);
    final lib = GxLibrary()
      ..entries[a.path] = GxEntry(a.path, 'One', durationMs: 60000);
    goneDir.deleteSync(recursive: true);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(TabBar), const Offset(-420, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Folders')).first);
    await tester.pumpAndSettle();
    expect(find.textContaining(tr('(folder missing)')), findsOneWidget,
        reason: 'the mark is on the row at the narrowest width');
    expect(tester.takeException(), isNull,
        reason: 'and it shares the line with the name without overflowing');
  });
}
