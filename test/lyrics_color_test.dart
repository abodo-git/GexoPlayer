import 'dart:io';

import 'package:path/path.dart' as p;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/cover_color.dart';
import 'package:gexoplayer/core/lyrics.dart';

import 'support/log_cleanup.dart';

Uint8List solid(int r, int g, int b, int n, {int a = 255}) =>
    Uint8List.fromList([
      for (var i = 0; i < n; i++) ...[r, g, b, a],
    ]);

void main() {
  group('lrc parsing', () {
    test('basic lines, metadata, fractions', () {
      final l = GxLyrics.parse(
        '[ti:Song]\n[ar:Band]\n[al:Rec]\n[00:01.50]one\n[00:05.5]two\n[01:02.123]three\n',
      );
      expect(l.title, 'Song');
      expect(l.artist, 'Band');
      expect(l.album, 'Rec');
      expect(l.synced, isTrue);
      expect(l.lines.map((x) => x.text), ['one', 'two', 'three']);
      expect(l.lines[0].time, const Duration(milliseconds: 1500));
      expect(l.lines[1].time, const Duration(milliseconds: 5500));
      expect(l.lines[2].time, const Duration(milliseconds: 62123));
    });
    test(
      'multiple stamps per line are expanded and sorted; CRLF and BOM ok',
      () {
        final l = GxLyrics.parse(
          '\uFEFF[00:10.00][00:02.00]chorus\r\n[00:05.00]verse\r\n',
        );
        expect(l.lines.map((x) => x.text), ['chorus', 'verse', 'chorus']);
        expect(l.lines.map((x) => x.time.inSeconds), [2, 5, 10]);
      },
    );
    test('offset shifts lines earlier and never goes negative', () {
      final l = GxLyrics.parse('[offset:1500]\n[00:01.00]a\n[00:04.00]b');
      expect(l.lines[0].time, Duration.zero);
      expect(l.lines[1].time, const Duration(milliseconds: 2500));
    });
    test('plain text without stamps is unsynced', () {
      final l = GxLyrics.parse('just words\nmore words');
      expect(l.synced, isFalse);
      expect(l.lines.length, 2);
      expect(l.indexAt(const Duration(seconds: 30)), -1);
    });
    test('empty and garbage input do not throw', () {
      expect(GxLyrics.parse('').isEmpty, isTrue);
      expect(
        GxLyrics.parse('[xx:yy]\n[99]\n').lines.length,
        1,
      ); // unknown tag dropped, rest plain
    });
    test('indexAt finds the current line', () {
      final l = GxLyrics.parse('[00:05.00]a\n[00:10.00]b\n[00:20.00]c');
      expect(l.indexAt(const Duration(seconds: 1)), -1);
      expect(l.indexAt(const Duration(seconds: 5)), 0);
      expect(l.indexAt(const Duration(milliseconds: 9999)), 0);
      expect(l.indexAt(const Duration(seconds: 10)), 1);
      expect(l.indexAt(const Duration(minutes: 5)), 2);
    });
    test(
      'forTrack reads a sidecar .lrc and returns null when missing',
      () async {
        final d = Directory.systemTemp.createTempSync('lrc');
        addTearDown(() => deleteTestDir(d));
        File(p.join(d.path, 'a.mp3')).writeAsStringSync('x');
        expect(await GxLyrics.forTrack(p.join(d.path, 'a.mp3')), isNull);
        File(p.join(d.path, 'a.lrc')).writeAsStringSync('[00:01.00]hi');
        final l = await GxLyrics.forTrack(p.join(d.path, 'a.mp3'));
        expect(l!.lines.single.text, 'hi');
      },
    );
  });

  group('accent colour', () {
    test('picks the dominant vivid hue', () {
      final px = Uint8List.fromList([
        ...solid(220, 30, 30, 80),
        ...solid(30, 30, 220, 20),
      ]);
      final c = accentFromPixels(px)!;
      expect((c >> 16) & 255, greaterThan(180)); // red channel high
      expect(c & 255, lessThan(120)); // blue low
    });
    test('grey, black and white art give no accent', () {
      expect(accentFromPixels(solid(128, 128, 128, 50)), isNull);
      expect(accentFromPixels(solid(0, 0, 0, 50)), isNull);
      expect(accentFromPixels(solid(255, 255, 255, 50)), isNull);
      expect(accentFromPixels(solid(200, 20, 20, 50, a: 0)), isNull);
    });
    test('very dark vivid colours are lifted for readability', () {
      final c = accentFromPixels(solid(60, 0, 90, 50))!;
      final lum =
          0.2126 * ((c >> 16) & 255) +
          0.7152 * ((c >> 8) & 255) +
          0.0722 * (c & 255);
      expect(lum / 255, greaterThan(0.4));
    });
    test(
      'decodes a real PNG: blue background wins over the yellow square',
      () async {
        final c = await accentFromImage(
          File('test/fixtures/cover.png').readAsBytesSync(),
        );
        expect(c, isNotNull);
        expect(c! & 255, greaterThan((c >> 16) & 255)); // blue > red
      },
    );
    test('garbage bytes return null', () async {
      expect(await accentFromImage(Uint8List.fromList([1, 2, 3])), isNull);
    });
  });
}
