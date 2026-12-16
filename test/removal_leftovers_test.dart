import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

/// What subtracting ReplayGain and the level meter left behind: a settings
/// sheet with a hole where they were, and saved files from older versions that
/// still carry the two keys. Both are quiet - neither throws - so both are
/// checked here rather than left for him to find by tapping.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));

  group('a saved file from before the removal', () {
    test('loads, keeps what it knows, and drops the two dead keys', () async {
      final dir = Directory.systemTemp.createTempSync('gxstate');
      addTearDown(() => deleteTestDir(dir));
      final f = File(p.join(dir.path, 'gexoplayer_state.json'));
      // A blob as the previous version wrote it: the two fields this version
      // no longer has, next to fields it still reads.
      f.writeAsStringSync(
        jsonEncode({
          'tracks': ['/demo/blue_hour.mp3', '/demo/amber.flac'],
          'index': 1,
          'volume': 0.42,
          'repeat': 'all',
          'theme': 'modern',
          'showRemaining': true,
          'speed': 1.25,
          'replayGain': 'track',
          'meter': true,
          'playlistId': 'pl-1',
        }),
      );

      final store = StateStore(file: f);
      final state = await store.load();

      expect(store.loadError, isNull);
      expect(store.asidePath, isNull, reason: 'the file must not be set aside');
      // What it still understands survives.
      expect(state.tracks, ['/demo/blue_hour.mp3', '/demo/amber.flac']);
      expect(state.index, 1);
      expect(state.volume, closeTo(0.42, 1e-9));
      expect(state.repeat, GxRepeat.all);
      expect(state.speed, closeTo(1.25, 1e-9));
      expect(state.showRemaining, isTrue);
      // And the next save does not write the dead keys back. `replayGain`
      // returned with the feature, and this file wrote a mode name where the
      // field is now a switch: a string is not a true, so an old file cannot
      // switch it on by accident.
      final again = state.toJson();
      expect(again.containsKey('meter'), isFalse);
      expect(state.replayGain, isFalse,
          reason: 'an old mode name is not a person turning it on');
      expect(again['replayGain'], isFalse);
    });
  });

  group('the settings sheet', () {
    testWidgets('has no hole and no dead label where they were', (
      tester,
    ) async {
      final dir = Platform.environment['SHOTS_DIR'];
      GxL10n.lang = GxLang.ar;
      addTearDown(() => GxL10n.lang = GxLang.en);
      tester.view.physicalSize = Size(420 * shotDpr, 820 * shotDpr);
      tester.view.devicePixelRatio = shotDpr;
      addTearDown(tester.view.resetPhysicalSize);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: PlayerPage(
              backend: FakeBackend(),
              persist: false,
              initialTracks: demoTracks(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Settings')));
      await tester.pumpAndSettle();

      // Nothing that named the two features is still on the sheet, in either
      // language, as a label, a header or an explanation.
      for (final dead in [
        'ReplayGain',
        'Level meter',
        'Level meter (experimental)',
        'Shows real output loudness, not a spectrum',
        'Evens out the volume between tracks or albums. '
            'It changes nothing in your files.',
      ]) {
        expect(
          find.text(dead, findRichText: true),
          findsNothing,
          reason: '$dead is still on the settings sheet',
        );
        expect(
          find.text(tr(dead), findRichText: true),
          findsNothing,
          reason: 'the Arabic of "$dead" is still on the settings sheet',
        );
      }

      // No empty label left standing: every Text on the sheet says something.
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        final s = t.data ?? t.textSpan?.toPlainText() ?? '';
        expect(s.trim(), isNotEmpty, reason: 'an empty Text is on the sheet');
      }

      // The language row is the last thing before the switches now. If the
      // removal left its spacing or a header behind, the gap below that row
      // would be a hole instead of the one 14px step the column uses.
      // The language row only: the sheet has a second chip row now (the
      // track fade), so counting every ChoiceChip would count that one too
      // and the assertion would stop being about languages.
      final chips = tester
          .widgetList(
            find.byWidgetPredicate(
              (w) => w is ChoiceChip && w.key.toString().contains('lang-'),
            ),
          )
          .toList();
      expect(chips.length, GxLang.values.length);
      final lastChipBottom = tester
          .getRect(find.byKey(ValueKey('lang-${GxLang.values.last.name}')))
          .bottom;
      final nextTop = tester
          .getRect(find.byKey(const ValueKey('show-remaining')))
          .top;
      final gap = nextTop - lastChipBottom;
      expect(
        gap,
        lessThanOrEqualTo(20),
        reason: 'a $gap px hole sits where the two settings were',
      );
      expect(gap, greaterThan(0), reason: 'the controls are touching');

      if (dir != null) {
        await savePng(tester, key, p.join(dir, 'settings_after_removal_ar.png'));
      }
    }, skip: false);
  });
}
