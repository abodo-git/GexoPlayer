import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/ui/cover_cache.dart';

import 'support.dart';

/// The cache has only ever been exercised through an injected loader, which
/// proves the bookkeeping and says nothing about the real one. These go through
/// the real path - a real tagged file, read and decoded off the UI isolate - and
/// print what it costs, so the first device run has something to compare to.
void main() {
  setUpAll(loadTestFonts);

  testWidgets('the real loader reads a tagged file once and remembers it', (
    tester,
  ) async {
    final cache = GxCoverCache();
    const path = 'test/fixtures/tagged.mp3';
    expect(File(path).existsSync(), isTrue);

    late Uint8List? first;
    late int firstMs;
    late Uint8List? second;
    late int secondMs;
    await tester.runAsync(() async {
      final sw = Stopwatch()..start();
      first = await cache.read(path);
      firstMs = sw.elapsedMilliseconds;
      expect(cache.knows(path), isTrue);
      expect(cache.peek(path), isNotNull);

      final sw2 = Stopwatch()..start();
      second = await cache.read(path);
      secondMs = sw2.elapsedMilliseconds;
    });

    // ignore: avoid_print
    print('cover cache: first read ${firstMs}ms, cached read ${secondMs}ms');
    expect(first, isNotNull);
    expect(first!.isNotEmpty, isTrue);
    expect(identical(first, second), isTrue, reason: 'one read per path');
    expect(secondMs, lessThanOrEqualTo(firstMs));
  });

  testWidgets('a file with no cover is remembered as missing, not retried', (
    tester,
  ) async {
    final cache = GxCoverCache();
    const path = 'test/fixtures/untagged_song.mp3';
    await tester.runAsync(() async {
      final a = await cache.read(path);
      final b = await cache.read(path);
      expect(a, isNull);
      expect(b, isNull);
    });
    expect(cache.knows(path), isTrue, reason: 'no second file read');
    expect(cache.peek(path), isNull);
  });

  testWidgets('a path that does not exist is missing, and does not throw', (
    tester,
  ) async {
    final cache = GxCoverCache();
    await tester.runAsync(() async {
      expect(await cache.read('/nowhere/none.mp3'), isNull);
    });
    expect(cache.knows('/nowhere/none.mp3'), isTrue);
  });

  testWidgets('the cache drops its oldest entry instead of growing', (
    tester,
  ) async {
    final cache = GxCoverCache(
      loader: (p) async => Uint8List.fromList([1]),
      maxEntries: 2,
    );
    await tester.runAsync(() async {
      await cache.read('/a');
      await cache.read('/b');
      await cache.read('/c');
    });
    expect(cache.knows('/a'), isFalse);
    expect(cache.knows('/b'), isTrue);
    expect(cache.knows('/c'), isTrue);
  });

  testWidgets('one read per path even when two rows ask at once', (
    tester,
  ) async {
    var loads = 0;
    final cache = GxCoverCache(
      loader: (p) async {
        loads++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return Uint8List.fromList([7]);
      },
    );
    await tester.runAsync(() async {
      await Future.wait([cache.read('/x'), cache.read('/x'), cache.read('/x')]);
    });
    expect(loads, 1);
  });

  testWidgets('what a large cover costs to decode here', (tester) async {
    // A 2000x2000 cover is an ordinary size for album art. The tile that shows
    // it is 28px, so this is the decode the app pays for art it will never
    // display at that size - the number a device run needs to beat or accept.
    late int decodeMs;
    late int bytes;
    await tester.runAsync(() async {
      // Noise, not flat colour: a flat 2000x2000 encodes to 19KB, which is
      // not what a photo costs to hold or to decode. This compresses like a
      // photo does.
      const side = 2000;
      final rgba = Uint8List(side * side * 4);
      var seed = 12345;
      for (var i = 0; i < rgba.length; i += 4) {
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
        rgba[i] = seed & 0xFF;
        rgba[i + 1] = (seed >> 8) & 0xFF;
        rgba[i + 2] = (seed >> 16) & 0xFF;
        rgba[i + 3] = 0xFF;
      }
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        rgba,
        side,
        side,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      final img = await completer.future;
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      final png = data!.buffer.asUint8List();
      bytes = png.length;

      final sw = Stopwatch()..start();
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      decodeMs = sw.elapsedMilliseconds;
      expect(frame.image.width, side);
      frame.image.dispose();
      codec.dispose();
    });
    // ignore: avoid_print
    print(
      'cover decode: 2000x2000 png, ${(bytes / 1024).round()}KB, ${decodeMs}ms',
    );
    expect(decodeMs, lessThan(10000));
  });
}
