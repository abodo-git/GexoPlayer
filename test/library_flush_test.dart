import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

// An edit to a playlist is saved on a 1 s debounce. Android can kill a
// backgrounded app without running dispose, so what the debounce still holds
// at that moment is lost. Leaving the app must write it out, now.
bool _samePaths(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  late Directory tmp;
  late File file;
  setUp(() {
    resetInputState();
    tmp = Directory.systemTemp.createTempSync('gxflush');
    file = File('${tmp.path}/library.json');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  GxLibrary library() {
    final l = GxLibrary();
    for (final t in demoTracks()) {
      l.entries[t.path] = GxEntry(t.path, t.title)
        ..artist = t.artist
        ..durationMs = t.duration?.inMilliseconds;
    }
    l.createPlaylist(
      'Morning',
      paths: ['/demo/blue_hour.mp3', '/demo/amber.flac'],
      id: 'pl-a',
    );
    return l;
  }

  // File IO needs the real zone: a write started under the test's fake clock
  // never gets its continuations run, so the lifecycle event is sent from
  // inside runAsync as well.
  Future<List<String>?> savedOrder(
    WidgetTester tester, {
    AppLifecycleState? send,
  }) async {
    return tester.runAsync<List<String>?>(() async {
      if (send != null) tester.binding.handleAppLifecycleStateChanged(send);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!file.existsSync()) return null;
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final pls = j['playlists'] as List;
      final a = pls.cast<Map<String, dynamic>>().firstWhere(
        (p) => p['id'] == 'pl-a',
      );
      return (a['paths'] as List).cast<String>();
    });
  }

  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ]) {
    testWidgets('a reorder is on disk when the app goes ${state.name}, '
        'without waiting for the debounce', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final lib = library();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: lib,
            libraryStore: GxLibraryStore(() async => file),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('playlist-chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Playlist actions').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit tracks'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('edit-0-/demo/blue_hour.mp3')),
      );
      await tester.pumpAndSettle();
      // Sent as separate down and up events rather than a press-and-release
      // with the modifier held: the simulator can split that into messages the
      // framework drops, and the failure then looks like a missing edit.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      final moved = ['/demo/amber.flac', '/demo/blue_hour.mp3'];
      await waitFor(
        tester,
        () => _samePaths(lib.playlistById('pl-a')!.paths, moved),
        reason: 'the keyboard move to reach the playlist',
      );

      // Instrument check: the debounce is still holding it, nothing on disk.
      expect(await savedOrder(tester), isNull, reason: 'debounce pending');

      final onDisk = await savedOrder(tester, send: state);
      debugPrint('FLUSH ${state.name}: on disk = $onDisk');
      expect(onDisk, moved, reason: 'saved on leaving the app');
    });
  }
}
