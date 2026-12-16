import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

/// The log path is reachable from settings, not only from a failed load.
///
/// A player can misbehave without failing to restore: no notification, a track
/// that will not play, a window that opens the wrong shape. In every one of
/// those the log is the only thing worth sending, and a person who has to be
/// told where it lives will not send it.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));

  testWidgets('settings copies the log path, not the log', (tester) async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') calls.add(call);
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final tmp = Directory.systemTemp.createTempSync('gx_settings_log');
    final log = File(p.join(tmp.path, 'gexoplayer.log'));
    GxAppLog.useForTesting(log);
    addTearDown(() async {
      GxAppLog.file = null;
      await deleteTestDir(tmp);
    });

    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Settings')));
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('settings-copy-log'));
    expect(row, findsOneWidget, reason: 'no way to reach the log from settings');
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    final args = calls.single.arguments as Map<Object?, Object?>;
    expect(args['text'], log.path);
    expect(find.text('Copied the log path'), findsOneWidget);
  });

  testWidgets('the row is inside the sheet at a narrow width, in Arabic', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Settings')));
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('settings-copy-log'));
    expect(row, findsOneWidget);
    final r = tester.getRect(row);
    final win = tester.view.physicalSize / tester.view.devicePixelRatio;
    // Arabic sets the row from the right, so an over-long label runs off the
    // left edge; both edges are checked because which one overflows depends on
    // the direction.
    expect(r.right, lessThanOrEqualTo(win.width + 0.5),
        reason: 'the row runs past the window edge in Arabic');
    expect(r.left, greaterThanOrEqualTo(-0.5),
        reason: 'the row runs off the left edge in Arabic');
  });
}
