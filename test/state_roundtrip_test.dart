// Round-trip coverage derived from the snapshot itself.
//
// The failure this guards against is a field that is written to the saved
// state but never read back (or read under a different key): the setting
// looks saved, the file holds it, and it silently reverts on restart.
//
// Two rules for whoever extends this file.
//
// An exemption list does not exist yet, deliberately. If a field ever needs
// one, the exemption carries a reason and its own test - an assertion that the
// field genuinely is not persisted, or that it is deliberately derived - so the
// list cannot become the place fields go to be forgotten.
//
// The alias map accepts one thing only: one field written under one different
// key (schemaVersion is saved as 'version'). No inference, no pattern, no entry
// that covers more than a single field.
//
// The assertions are not a hand-written list. They enumerate the keys of
// GxPlayerState.toJson() and require, for every key, that the value comes
// back. A key the test does not know how to check fails the test rather than
// being skipped, so a setting added later cannot pass by being invisible.

import 'dart:convert';
import 'dart:io';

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
  'replayGain',
  'mini',
  'nativeTitleBar',
  'lang',
  'notifNoticeShown',
  'speed',
  'fadeMs',
  'eq',
  'resume',
  'playlistId',
  'startInTray',
  'defaultSpeed',
  'defaultRepeat',
  'defaultShuffle',
  'resumePosition',
  'skipSeconds',
  'listFontScale',
  'manualOrder',
  'sort',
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
  s.replayGain = true;
  s.mini = true;
  s.nativeTitleBar = true;
  s.lang = GxLang.ar;
  s.notifNoticeShown = true;
  s.speed = 1.25;
  s.fadeMs = 500;
  s.playlistId = 'pl-roundtrip';
  s.startInTray = true;
  s.defaultSpeed = 1.5;
  s.defaultRepeat = GxRepeat.one;
  s.defaultShuffle = true;
  s.resumePosition = true;
  s.skipSeconds = 15;
  s.listFontScale = 1.15;
  s.manualOrder = ['/music/two.mp3', '/music/one.mp3'];
  s.sort = 'artist';
  s.resume['/music/one.mp3'] = 12_000;
  s.eq.enabled = true;
  s.eq.preampDb = 3.5;
  for (var i = 0; i < s.eq.bands.length; i++) {
    s.eq.bands[i] = -6.0 + i;
  }
  return s;
}

/// Every instance field declared on GxPlayerState, read from its own source.
///
/// The key check below runs from toJson outwards: it proves that what is
/// written comes back. It cannot see a field that is never written at all, and
/// that is the same defect from the other side - a setting the app holds and
/// forgets on every restart. Dart has no reflection here, so the class's
/// source is the list.
List<String> declaredStateFields() {
  final src = File('lib/core/state.dart').readAsStringSync();
  final start = src.indexOf('class GxPlayerState {');
  expect(start, greaterThan(-1), reason: 'GxPlayerState moved or was renamed');
  final body = src.substring(start);
  final end = body.indexOf(RegExp(r'^}', multiLine: true));
  final cls = end == -1 ? body : body.substring(0, end);
  final field = RegExp(
    r'^  (?!static\b)(?:final\s+)?[A-Za-z_][\w<>, ?]*\s+(\w+)\s*(?:=|;)',
    multiLine: true,
  );
  return [
    for (final m in field.allMatches(cls)) m.group(1)!,
  ];
}

void main() {
  test('every declared state field is written to the saved state', () {
    final fields = declaredStateFields();
    expect(fields, isNotEmpty, reason: 'the field parser found nothing, so it '
        'would pass for the wrong reason');
    // The one field whose key is not its own name.
    const aliases = <String, String>{'schemaVersion': 'version'};
    final keys = stateWithEveryFieldSet().toJson().keys.toSet();
    for (final f in fields) {
      final key = aliases[f] ?? f;
      expect(
        keys.contains(key),
        isTrue,
        reason: 'GxPlayerState.$f is never written to the saved state, so it '
            'is lost on every restart',
      );
    }
    // And the other direction: a key that is not a field (a value written
    // under a name nothing reads back) shows up here and nowhere else.
    // 'version' is the static schema constant, not an instance field.
    final expected = {
      for (final f in fields) aliases[f] ?? f,
      'version',
    };
    expect(
      keys,
      expected,
      reason: 'the saved state and the class disagree about what is saved',
    );
  });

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
