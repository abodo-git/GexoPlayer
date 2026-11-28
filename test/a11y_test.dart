import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('transport buttons and sliders are labelled for screen readers', (
    tester,
  ) async {
    final h = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tree = tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!
        .toStringDeep();
    for (final label in [
      'Next',
      'Previous',
      'Equalizer',
      'Appearance',
      'Mini player',
    ]) {
      expect(tree, contains('"$label"'), reason: label);
    }
    expect(tree, contains('Position 0:00'));
    expect(tree, contains('Volume 80%'));
    h.dispose();
  });
}
