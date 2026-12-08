import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/bidi_text.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// Every frame-based check in this suite diffs two renders of the same row, so
/// all of them rest on the row being deterministic across pumps. This asserts
/// that premise instead of assuming it: two pumps of one row must be pixel
/// identical. When it is not, that is a product finding - something animates
/// on build or settles over two frames - and it is the kind of defect that
/// makes an unrelated frame test fail weeks later with no obvious cause.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<ui.Image> pump(WidgetTester tester) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(420, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Center(
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Material(
                color: modernPalette.panelBg,
                child: SizedBox(
                  width: 320,
                  child: ListTile(
                    dense: true,
                    title: UserText(
                      'أغنية طويلة جدا Song Title Number Seven',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: modernPalette.text),
                    ),
                    subtitle: const SizedBox(height: 16),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '4:12',
                          style: TextStyle(
                            color: modernPalette.text.withValues(alpha: 0.6),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 40, height: 40),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return b.toImage();
    }))!;
  }

  testWidgets('the same row pumped twice is pixel identical', (tester) async {
    final a = await pump(tester);
    final b = await pump(tester);
    final da = (await tester.runAsync(
      () => a.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!.buffer.asUint8List();
    final db = (await tester.runAsync(
      () => b.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!.buffer.asUint8List();
    var diff = 0;
    var first = -1;
    for (var i = 0; i < da.length; i += 4) {
      if (da[i] != db[i] || da[i + 1] != db[i + 1] || da[i + 2] != db[i + 2]) {
        diff++;
        if (first < 0) first = i ~/ 4;
      }
    }
    debugPrint(
      'DETERMINISM diff=$diff size=${a.width}x${a.height} first=$first',
    );
    expect(diff, 0);
  });
}
