import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/tray.dart';

/// The tray menu's two ends agree, and the menu is the app's.
///
/// The channel name and both method names are written twice - once in Dart,
/// once in the runner - and a channel whose ends disagree is silent: the icon
/// would open nothing and nothing would say why. This reads both files and
/// fails on a drift, the way the second-launch channel is held together.
void main() {
  test('the channel and its methods are named the same on both sides', () {
    final dart = File('lib/core/tray_windows.dart').readAsStringSync();
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();

    expect(dart.contains("MethodChannel('gexo/tray_menu')"), isTrue,
        reason: 'the Dart end does not name the channel');
    expect(runner.contains('"gexo/tray_menu"'), isTrue,
        reason: 'the runner does not name the channel');
    for (final method in ['show', 'hide', 'selected']) {
      expect(dart.contains("'$method'"), isTrue,
          reason: 'the Dart end never uses "$method"');
      expect(runner.contains('"$method"'), isTrue,
          reason: 'the runner never answers "$method"');
    }
  });

  test('the drawn menu is the fallback the system one sits under', () {
    final dart = File('lib/core/tray_windows.dart').readAsStringSync();
    // The system menu is still set: a runner that cannot show the drawn one
    // leaves the icon working rather than dead.
    expect(dart.contains('setContextMenu'), isTrue,
        reason: 'the system menu is no longer set as the fallback');
    expect(dart.contains('popUpContextMenu'), isTrue,
        reason: 'nothing puts the system menu up when the drawn one fails');
  });

  test('the look the page hands over is the palette it is showing', () {
    final page = File('lib/ui/player_page.dart').readAsStringSync();
    expect(page.contains('GxTrayLook _lookFor(GxPalette p)'), isTrue);
    expect(page.contains('tray.setLook('), isTrue,
        reason: 'the page never tells the menu what the app looks like');
    expect(const GxTrayLook().background, isNot(0),
        reason: 'the default look is transparent: a menu drawn in nothing');
  });
}
