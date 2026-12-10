import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/track.dart';

/// Raster density for the screenshot tests. The logical size stays whatever
/// the test asks for; only the PNG gets denser, so Arabic set at 12px can be
/// read at 1:1 instead of guessed at from a 420px-wide frame.
double get shotDpr =>
    double.tryParse(Platform.environment['SHOTS_DPR'] ?? '') ?? 1.0;

/// flutter test renders with a block font by default; load real fonts so
/// screenshots are readable. Fonts are bundled in test/fonts so results match CI.
Future<void> loadTestFonts({bool arabic = false}) async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var any = false;
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        any = true;
      }
    }
    if (any) await loader.load();
  }

  const d = 'test/fonts';
  // Roboto has no Arabic glyphs, so a test that drew Arabic through it drew
  // boxes - and a frames check that cannot read its own screenshot is not a
  // check. The app's theme names NotoSansArabic as a font fallback (see
  // GxTheme._material), so registering the same face here is enough for every
  // test, Arabic or not. DejaVu was the old answer and it was wrong: it covers
  // Hebrew, not Arabic, so every Arabic screenshot this suite produced was
  // boxes. (Test only: the real build takes the font from pubspec.)
  await load('NotoSansArabic', ['assets/fonts/NotoSansArabic.ttf']);
  if (arabic) {
    await load('Roboto', ['$d/DejaVuSans.ttf']);
  } else {
    await load('Roboto', ['$d/Roboto-Regular.ttf', '$d/Roboto-Bold.ttf']);
  }
  await load('MaterialIcons', ['$d/MaterialIcons-Regular.otf']);
  await load('monospace', ['$d/DejaVuSansMono.ttf']);
}

/// Widget tests run without plugins, so desktop persistence (path_provider)
/// throws. Point it at a throwaway temp dir so `persist: true` is testable.
void stubPathProvider() {
  final dir = Directory.systemTemp.createTempSync('gexo-test-');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir.path,
      );
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });
}

/// Demo library with tags (no files needed).
List<GxTrack> demoTracks({Uint8List? cover}) => [
  GxTrack('/demo/blue_hour.mp3', 'Blue Hour')
    ..artist = 'Gexo Quartet'
    ..album = 'Tone Poems'
    ..duration = const Duration(minutes: 3, seconds: 41)
    ..cover = cover
    ..metaLoaded = true,
  GxTrack('/demo/amber.flac', 'Amber')
    ..artist = 'Alpha Trio'
    ..album = 'Tone Poems'
    ..duration = const Duration(minutes: 4, seconds: 12)
    ..metaLoaded = true,
  GxTrack('/demo/night_drive.mp3', 'Night Drive')
    ..artist = 'Neon Harbor'
    ..album = 'After Dark'
    ..duration = const Duration(minutes: 5, seconds: 3)
    ..metaLoaded = true,
  GxTrack('/demo/untagged.ogg', 'untagged')..metaLoaded = true,
];

/// Render the widget under [key] to a PNG file.
Future<void> savePng(WidgetTester tester, GlobalKey key, String path) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: shotDpr);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
