// ignore_for_file: deprecated_member_use
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/notification_permission.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The notification permission: asked once, at the first start of playback, and
/// a refusal explained once rather than left silent.
///
/// The dialog itself is Android's and cannot be raised here, so what is pinned
/// is everything on this side of it: when the ask goes out, that it goes out
/// once, and that a no produces one line the user can dismiss.

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<FakeBackend> open(
    WidgetTester tester,
    NotificationPermissionPort port,
  ) async {
    final backend = FakeBackend();
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: backend,
          persist: false,
          initialTracks: demoTracks(),
          notificationPermission: port,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return backend;
  }

  testWidgets('the ask goes out when playback starts, not before', (
    tester,
  ) async {
    final port = FakeNotificationPermission(granted: true);
    final backend = await open(tester, port);
    expect(port.calls, 0, reason: 'nothing has played yet');

    // The ask hangs on playback starting, so playback is started where it
    // starts: on the backend's playing stream. The transport button's own
    // behaviour is pinned by its own tests.
    await backend.playOrPause();
    await tester.pumpAndSettle();
    expect(port.calls, 1);
  });

  testWidgets('a granted permission says nothing at all', (tester) async {
    final port = FakeNotificationPermission(granted: true);
    final backend = await open(tester, port);
    await backend.playOrPause();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notif-notice')), findsNothing);
  });

  testWidgets('a refusal is explained once, and only once', (tester) async {
    final port = FakeNotificationPermission(granted: false);
    final backend = await open(tester, port);
    await backend.playOrPause();
    await tester.pumpAndSettle();

    final notice = find.byKey(const ValueKey('notif-notice'));
    expect(notice, findsOneWidget);
    expect(
      find.text(
        tr(
          'Lock-screen controls need the notification permission. Turn it on '
          'in Settings.',
        ),
      ),
      findsOneWidget,
      reason: 'the line has to say what is missing, not just that something is',
    );

    // Dismissing it is the end of the subject.
    await tester.tap(find.text(tr('Got it')));
    await tester.pumpAndSettle();
    expect(notice, findsNothing);

    // Playback starting again does not bring it back, and does not ask again.
    await backend.playOrPause(); // pause
    await tester.pumpAndSettle();
    await backend.playOrPause(); // and play once more
    await tester.pumpAndSettle();
    expect(port.calls, 1, reason: 'the permission is asked for once');
    expect(notice, findsNothing, reason: 'and the line is said once');
  });

  test('the ask is once even if playback starts twice', () async {
    final port = FakeNotificationPermission(granted: false);
    final ask = GxNotificationAsk(port);
    expect(await ask.maybeAsk(), isTrue, reason: 'refused, so explain it');
    expect(await ask.maybeAsk(), isFalse, reason: 'and never ask twice');
    expect(port.calls, 1);
  });

  test('a granted permission asks for no explanation', () async {
    final ask = GxNotificationAsk(FakeNotificationPermission(granted: true));
    expect(await ask.maybeAsk(), isFalse);
  });
}
