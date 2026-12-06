import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  testWidgets('shot: queue rows with and without art, arabic', (tester) async {
    await loadTestFonts(arabic: true);
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    final cover = File('test/fixtures/cover.png').readAsBytesSync();
    final key = GlobalKey();
    final titles = [
      'Blue Hour',
      'Amber',
      'Night Drive',
      'Untagged',
      'Slow Tide',
      'Paper Moon',
      'Copper Sky',
      'Half Light',
    ];
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: [
              for (var i = 0; i < titles.length; i++)
                GxTrack('/m/$i.mp3', titles[i])
                  ..artist = i.isEven ? 'Gexo Quartet' : null
                  ..duration = const Duration(minutes: 3, seconds: 20)
                  ..metaLoaded = true
                  ..cover = i.isEven ? cover : null,
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await savePng(tester, key, '/tmp/shots/queue_art_ar.png');
  });
}
