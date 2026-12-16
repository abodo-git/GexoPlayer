// A fire-and-forget call that fails has to leave a mark.
//
// `unawaited(f)` drops the rejection: it goes to the zone, nobody reads it, and
// the person watches the action not happen. Two things are checked here: the
// helper writes the site and the error to the log and calls the reporter, and
// the one failure a person meets face to face - pressing a track that will not
// play - reaches the screen as well.
//
// What this does not cover: the other 24 sites that now go through the helper.
// They are covered by the same two lines of helper code, and their own notices
// would each need their own scenario.

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';
import 'package:gexoplayer/core/async_guard.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

/// A backend that cannot open one file. mpv failing to open is a real thing:
/// an unsupported codec, a file that vanished between the scan and the press.
class _DeadTrackBackend extends FakeBackend {
  @override
  Future<void> open(String path, {bool play = true}) async {
    if (path.contains('dead')) throw StateError('cannot open $path');
    await super.open(path, play: play);
  }
}

void main() {
  setUpAll(loadTestFonts);

  group('gxUnawaited', () {
    late Directory dir;
    late File log;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('gxun');
      log = File(p.join(dir.path, 'gexoplayer.log'));
      GxAppLog.useForTesting(log);
    });

    tearDown(() => deleteTestDir(dir));

    test('a failing future reaches the log with its site, and the reporter',
        () async {
      var reported = 0;
      // The handler runs when the error is delivered, so the test waits for the
      // reporter to be called rather than for a delay: the log write happens on
      // that same turn, and a clock here was the test failing on a slower
      // machine rather than on the code.
      final heard = Completer<void>();
      gxUnawaited(
        Future<void>.error(StateError('boom')),
        'PLAY from the queue',
        onFailed: (_) {
          reported++;
          if (!heard.isCompleted) heard.complete();
        },
      );
      await heard.future;
      final text = await readLog(log);
      expect(text, contains('PLAY from the queue'));
      expect(text, contains('boom'));
      expect(reported, 1, reason: 'the person has to hear about this one');
    });

    test('a future that succeeds writes nothing and reports nothing', () async {
      var reported = 0;
      gxUnawaited(
        Future<void>.value(),
        'QUEUE remove one',
        onFailed: (_) => reported++,
      );
      // Nothing is written, so there is no write to wait for: drain the event
      // queue, which is what the handler would have run on.
      await pumpEventQueue();
      expect(await readLog(log), isEmpty);
      expect(reported, 0, reason: 'a notice on every action is the same as none');
    });
  });

  testWidgets('a track that will not play says so on screen', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final backend = _DeadTrackBackend();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: backend,
          persist: false,
          initialTracks: [GxTrack('/music/good.mp3', 'Good'), GxTrack('/music/dead.mp3', 'Dead')],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Dead').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    expect(find.text('That track could not be played'), findsOneWidget,
        reason: 'a press that plays nothing cannot be silent');
  });
}
