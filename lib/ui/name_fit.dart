import 'package:material_ui/material_ui.dart';

import 'bidi_text.dart';

/// The first of [options] that fits on one line at [width].
///
/// One question, asked in three places now: a row of text has a width, and the
/// longest form that fits in it should be the one drawn. The queue row drops
/// the artist before it cuts the title, the strip drops the album before it
/// leaves a separator with nothing after it, and the now-playing page's "Up
/// next" line names the artist when the line can hold both.
///
/// Measured with the scaler the text is drawn with: without it a 1.6x window
/// measured as if it were 1.0x, said the line fitted, and the line wrapped.
String fitOneLine(
  List<String> options,
  TextStyle style,
  double width,
  BuildContext context,
) {
  for (final s in options) {
    final painter = TextPainter(
      text: TextSpan(text: s, style: style),
      maxLines: 1,
      textDirection: userTextDirection(s),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    if (fits) return s;
  }
  return options.last;
}
