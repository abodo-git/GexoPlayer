import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gexoplayer/core/app_info.dart';
import 'package:gexoplayer/ui/about_dialog.dart';
import 'package:gexoplayer/ui/theme.dart';

/// The app's own card, and the two rules it has to keep.
///
/// The first is that there is exactly one place the site is written, and it is
/// the site root: a link to a page that does not exist is worse than no link,
/// which is why there is no privacy or terms row to go with it.
///
/// The second is that the version on the card is not written anywhere in Dart.
/// It comes from the runner, which reads FLUTTER_VERSION - the definition
/// Flutter's Windows build fills from pubspec.yaml - so the card and the tray
/// menu's footer cannot end up saying two different versions.
void main() {
  test('the site is the site root, written once', () {
    expect(gxWebsiteUrl, 'https://gexogate.com');
    final info = File('lib/core/app_info.dart').readAsStringSync();
    expect(RegExp(r'https?://').allMatches(info).length, 1,
        reason: 'a second address is a second thing to keep right');
    final about = File('lib/ui/about_dialog.dart').readAsStringSync();
    expect(RegExp(r'https?://').hasMatch(about), isFalse,
        reason: 'the card writes an address of its own instead of using '
            'gxWebsiteUrl');
    expect(about.contains('gxWebsiteUrl'), isTrue);
    // No invented legal rows: there is no page behind them, so neither word is
    // a row on the card.
    expect(about.contains("tr('Privacy')"), isFalse);
    expect(about.contains("tr('Terms')"), isFalse);
  });

  test('the version is asked for, not written down', () {
    final info = File('lib/core/app_info.dart').readAsStringSync();
    expect(info.contains("invokeMethod<String>('version')"), isTrue,
        reason: 'the card does not ask the runner for the version');
    expect(RegExp(r'\d+\.\d+\.\d+').hasMatch(info), isFalse,
        reason: 'a version number is written into app_info.dart, which makes it '
            'a second place to forget when pubspec.yaml moves');

    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();
    expect(runner.contains('"gexo/app"'), isTrue,
        reason: 'the runner does not answer on the channel the card calls');
    expect(runner.contains('GxAppVersion()'), isTrue,
        reason: 'the runner answers the version from somewhere other than the '
            'build definition the footer reads');
  });

  testWidgets('the card shows the name, the licence and the site',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GxAboutDialog(palette: modernPalette)),
      ),
    );
    await tester.pump();

    expect(find.text('GexoPlayer'), findsOneWidget);
    expect(find.text('GPL-3.0'), findsOneWidget);
    expect(find.textContaining('https://gexogate.com'), findsOneWidget);
    // No runner answers here, so the version reads as a dash rather than as a
    // number nobody measured.
    expect(find.text('—'), findsOneWidget);
  });
}
