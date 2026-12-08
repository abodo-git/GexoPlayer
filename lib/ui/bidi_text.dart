import 'package:material_ui/material_ui.dart';

/// True for the scripts that read right to left.
bool _isRtl(int r) =>
    (r >= 0x0590 && r <= 0x05FF) || // Hebrew
    (r >= 0x0600 && r <= 0x06FF) || // Arabic
    (r >= 0x0700 && r <= 0x074F) || // Syriac
    (r >= 0x0750 && r <= 0x077F) || // Arabic supplement
    (r >= 0x08A0 && r <= 0x08FF) || // Arabic extended
    (r >= 0xFB1D && r <= 0xFDFF) || // Hebrew/Arabic presentation forms
    (r >= 0xFE70 && r <= 0xFEFF); // Arabic presentation forms-B

/// True for the letters that read left to right. Digits and punctuation are
/// skipped on purpose: they take their direction from the letters around them.
bool _isLtr(int r) =>
    (r >= 0x41 && r <= 0x5A) ||
    (r >= 0x61 && r <= 0x7A) ||
    (r >= 0x00C0 && r <= 0x024F) || // Latin-1 supplement and extended
    (r >= 0x0370 && r <= 0x03FF) || // Greek
    (r >= 0x0400 && r <= 0x04FF); // Cyrillic

/// Reading direction of a piece of user text, taken from its first strong
/// character: a Latin title is laid out left to right even inside an Arabic
/// screen, so it loses the end of the string when it truncates instead of
/// losing its beginning.
TextDirection userTextDirection(String? s) {
  if (s == null) return TextDirection.ltr;
  for (final r in s.runes) {
    if (_isRtl(r)) return TextDirection.rtl;
    if (_isLtr(r)) return TextDirection.ltr;
  }
  return TextDirection.ltr;
}

/// Text for user data - track titles, artists, album and playlist names -
/// which carries its own reading direction instead of inheriting the app's.
class UserText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  const UserText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    // Alignment follows the screen, truncation follows the text: a Latin
    // title in an Arabic screen still sits at the right edge, but loses the
    // end of the string rather than its beginning.
    textAlign:
        textAlign ??
        (Directionality.of(context) == TextDirection.rtl
            ? TextAlign.right
            : TextAlign.left),
    textDirection: userTextDirection(text),
  );
}
