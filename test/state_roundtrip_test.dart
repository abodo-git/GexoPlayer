// Round-trip coverage derived from the snapshot itself.
//
// The failure this guards against is a field that is written to the saved
// state but never read back (or read under a different key): the setting
// looks saved, the file holds it, and it silently reverts on restart.
//
// The assertions are not a hand-written list. They enumerate the keys of
// GxPlayerState.toJson() and require, for every key, that the value comes
// back. A key the test does not know how to check fails the test rather than
// being skipped, so a setting added later cannot pass by being invisible.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/strings.dart';

/// Every key the saved state is allowed to contain. Adding a key to
/// toJson() without adding it here is a test failure, not a silent gap.
const knownKeys = <String>{
  'version',
  'tracks',
  'index',
  'shuffle',
  'repeat',
  'positionMs',
  'volume',
  'theme',
  'accent',
  'showRemaining',
  'mini',
  'nativeTitleBar',
  'lang',
  'notifNoticeShown',
  'speed',
  'fadeMs',
  'eq',
  'resume',
  'playlistId',
};

/// The same, for the nested equalizer snapshot.
const knownEqKeys = <String>{'enabled', 'preampDb', 'bands'};

GxPlayerState stateWithEveryFieldSet() {
  final s = GxPlayerState();
  s.tracks = ['/music/one.mp3', '/music/two.mp3'];
  s.index = 1;
  s.shuffle = true;
  s.repeat = GxRepeat.all;
  s.positionMs = 91_234;
  s.volume = 0.42;
  s.theme = GxThemeMode.ocean;
  s.accent = 0xFF3366CC;
  s.showRemaining = true;
  s.mini = true;
  s.nativeTitleBar = true;
  s.lang = GxLang.ar;
  s.notifNoticeShown = true;
  s.speed = 1.25;
  s.fadeMs = 500;
  s.playlistId = 'pl-roundtrip';
  s.resume['/music/one.mp3'] = 12_000;
  s.eq.enabled = true;
  s.eq.preampDb = 3.5;
  for (var i = 0; i < s.eq.bands.length; i++) {
    s.eq.bands[i] = -6.0 + i;
  }
  return s;
}

void main() {
  test('the saved state contains exactly the keys the test checks', () {
    final written = stateWithEveryFieldSet().toJson();
    expect(
      written.keys.toSet(),
      knownKeys,
      reason: 'a key was added to or removed from GxPlayerState.toJson(); '
          'teach this test how it round-trips before shipping it',
    );
    final eq = written['eq'] as Map<String, dynamic>;
    expect(eq.keys.toSet(), knownEqKeys);
  });

  test('every saved key survives a save and a load', () {
    final before = stateWithEveryFieldSet();
    final wire = jsonEncode(before.toJson());
    final after = GxPlayerState.fromJson(
      jsonDecode(wire) as Map<String, dynamic>,
    );

    final a = before.toJson();
    final b = after.toJson();

    for (final key in a.keys) {
      if (key == 'version') continue;
      expect(b.containsKey(key), isTrue, reason: 'key $key vanished');
      expect(
        jsonEncode(b[key]),
        jsonEncode(a[key]),
        reason: 'key $key did not come back from a reload',
      );
    }

    final ea = a['eq'] as Map<String, dynamic>;
    final eb = b['eq'] as Map<String, dynamic>;
    for (final key in ea.keys) {
      expect(
        jsonEncode(eb[key]),
        jsonEncode(ea[key]),
        reason: 'equalizer key $key did not come back from a reload',
      );
    }
  });

  test('a reload is stable: loading a loaded state changes nothing', () {
    final first = GxPlayerState.fromJson(
      jsonDecode(jsonEncode(stateWithEveryFieldSet().toJson()))
          as Map<String, dynamic>,
    );
    final second = GxPlayerState.fromJson(
      jsonDecode(jsonEncode(first.toJson())) as Map<String, dynamic>,
    );
    expect(jsonEncode(second.toJson()), jsonEncode(first.toJson()));
  });
}
