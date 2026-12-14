// A tag edit that cannot be written has to say so where the person is.
//
// The editor's Save reports a failed write by returning the error, and the page
// puts it in the dialog the person is still standing in, with the track put back
// to what is actually stored. This test drives that through the screen: a tags
// file that cannot be written, an edit, a Save, and the line on screen.
//
// The plant is in the report for this commit: deleting `saveError = err;` makes
// this fail, which is the only thing that makes a notice a fact rather than a
// claim.

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  setUp(() => GxTagOverrides.instance = GxTagOverrides());

  testWidgets('a tag save that cannot be written says so, and keeps the old tags',
      (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // The write is injected rather than faked with an unwritable path: the page
    // has a seam for exactly this (saveTags), and a real failing write inside a
    // widget test races the test's own clock.
    var writeAttempts = 0;

    final t = GxTrack('/music/a.mp3', 'Original');
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          // An injected tags file is the page's own way in to the write path.
          tagsFile: File('/tmp/gx-tag-notice-test.json'),
          saveTags: (f) async {
            writeAttempts++;
            return 'no space left on device';
          },
          initialTracks: [t],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byTooltip(tr('Track actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('tag-title')), 'Renamed');
    await tester.tap(find.byKey(const ValueKey('tag-save')));
    await tester.pumpAndSettle();

    expect(writeAttempts, 1, reason: 'the save has to be attempted, not skipped');
    expect(find.byKey(const ValueKey('tag-save-error')), findsOneWidget,
        reason: 'a save that did not land cannot close the dialog in silence');
    expect(find.text('Could not save the tags'), findsOneWidget);
    // The edit is rolled back to what is stored, so the next start cannot show
    // a title the file never had.
    expect(GxTagOverrides.instance.of(t.path)?.title, isNot('Renamed'));
  });

  testWidgets('undoing a tag reset says so when the save fails', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var writeAttempts = 0;
    final t = GxTrack('/music/b.mp3', 'Keep me');
    // Reset only exists when there is something to reset.
    GxTagOverrides.instance.set(t.path, const GxTagEdit(title: 'Overridden'));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          tagsFile: File('/tmp/gx-tag-undo-test.json'),
          saveTags: (f) async {
            writeAttempts++;
            return 'read-only file system';
          },
          initialTracks: [t],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byTooltip(tr('Track actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tag-reset')));
    await tester.pumpAndSettle();
    // The undo in the reset's own snackbar is the second writer: it restores the
    // override and then saves, and its failure used to be dropped because save()
    // returns the error instead of throwing.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(writeAttempts, 1, reason: 'the undo has to attempt its own save');
    expect(find.text('Your tag edits could not be saved'), findsOneWidget,
        reason: 'an undo that did not reach the disk is not an undo');
  });
}
