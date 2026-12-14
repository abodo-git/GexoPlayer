import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/bidi_text.dart';

void main() {
  test('direction comes from the first strong character', () {
    expect(userTextDirection('Gexo Quartet \u00b7 Blue Hour'), TextDirection.ltr);
    expect(userTextDirection('أغنية طويلة'), TextDirection.rtl);
    expect(userTextDirection('2024 - Gexo'), TextDirection.ltr);
    expect(userTextDirection('2024 - أغنية'), TextDirection.rtl);
    expect(userTextDirection('  ...أغنية'), TextDirection.rtl);
    expect(userTextDirection(''), TextDirection.ltr);
    expect(userTextDirection(null), TextDirection.ltr);
  });

  testWidgets('a Latin title keeps its own direction inside Arabic', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Column(
              children: [
                UserText('Gexo Quartet \u00b7 Blue Hour', maxLines: 1),
                UserText('أغنية طويلة بالعربية', maxLines: 1),
              ],
            ),
          ),
        ),
      ),
    );
    final latin = tester.renderObject<RenderParagraph>(
      find.text('Gexo Quartet \u00b7 Blue Hour'),
    );
    final arabic = tester.renderObject<RenderParagraph>(
      find.text('أغنية طويلة بالعربية'),
    );
    // Latin text truncates at its own end, Arabic at its own end.
    expect(latin.textDirection, TextDirection.ltr);
    expect(arabic.textDirection, TextDirection.rtl);
    // Alignment still follows the screen, so both sit at the right edge.
    expect(latin.textAlign, TextAlign.right);
    expect(arabic.textAlign, TextAlign.right);
  });
}
