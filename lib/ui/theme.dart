import 'package:flutter/material.dart';

import '../core/state.dart' show GxThemeMode;

/// Hand-tuned palettes: the modern Material look and the classic
/// Winamp look (green-on-black playlist, LCD-style readouts).
class GxPalette {
  final String name;
  final Color windowBg;
  final Color panelBg;
  final Color border;
  final Color text;
  final Color accent;
  final Color playlistBg;
  final Color playlistText;
  final Color playlistSelectedBg;
  final Color playlistSelectedText;
  final Color lcdBg;
  final Color lcdText;
  final bool light;

  const GxPalette({
    required this.name,
    required this.windowBg,
    required this.panelBg,
    required this.border,
    required this.text,
    required this.accent,
    required this.playlistBg,
    required this.playlistText,
    required this.playlistSelectedBg,
    required this.playlistSelectedText,
    required this.lcdBg,
    required this.lcdText,
    this.light = false,
  });

  GxPalette withAccent(Color c) => GxPalette(
    name: name,
    windowBg: windowBg,
    panelBg: panelBg,
    border: border,
    text: text,
    accent: c,
    playlistBg: playlistBg,
    playlistText: playlistText,
    playlistSelectedBg: Color.alphaBlend(c.withValues(alpha: 0.28), playlistBg),
    playlistSelectedText: playlistSelectedText,
    lcdBg: lcdBg,
    lcdText: lcdText,
    light: light,
  );

  ThemeData material() => ThemeData(
    useMaterial3: true,
    brightness: light ? Brightness.light : Brightness.dark,
    scaffoldBackgroundColor: windowBg,
    colorScheme: (light ? ColorScheme.light : ColorScheme.dark)(
      primary: accent,
      secondary: accent,
      surface: panelBg,
    ),
    iconTheme: IconThemeData(color: text),
    sliderTheme: const SliderThemeData(
      trackHeight: 2,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: panelBg,
      contentTextStyle: TextStyle(color: text),
    ),
  );
}

const classicPalette = GxPalette(
  name: 'Classic',
  windowBg: Color(0xFF141414),
  panelBg: Color(0xFF202020),
  border: Color(0xFF3A3A3A),
  text: Color(0xFFE8E8E8),
  accent: Color(0xFF00E060),
  playlistBg: Color(0xFF000000),
  playlistText: Color(0xFF00E060),
  playlistSelectedBg: Color(0xFF0A2E14),
  playlistSelectedText: Color(0xFFFFFFFF),
  lcdBg: Color(0xFF000000),
  lcdText: Color(0xFF00FF66),
);

const modernPalette = GxPalette(
  name: 'Modern',
  windowBg: Color(0xFF191022),
  panelBg: Color(0xFF241833),
  border: Color(0xFF3A2C4D),
  text: Color(0xFFF2ECFA),
  accent: Color(0xFF7C4DFF),
  playlistBg: Color(0xFF141018),
  playlistText: Color(0xFFE6DEF2),
  playlistSelectedBg: Color(0xFF3A2C5A),
  playlistSelectedText: Color(0xFFFFFFFF),
  lcdBg: Color(0xFF0D0A12),
  lcdText: Color(0xFFB79CFF),
);

const oceanPalette = GxPalette(
  name: 'Ocean',
  windowBg: Color(0xFF0B1620),
  panelBg: Color(0xFF12222F),
  border: Color(0xFF244056),
  text: Color(0xFFE6F1F8),
  accent: Color(0xFF29B6F6),
  playlistBg: Color(0xFF08121A),
  playlistText: Color(0xFFD5E7F2),
  playlistSelectedBg: Color(0xFF173B52),
  playlistSelectedText: Color(0xFFFFFFFF),
  lcdBg: Color(0xFF050C12),
  lcdText: Color(0xFF7FD6FF),
);

const sunsetPalette = GxPalette(
  name: 'Sunset',
  windowBg: Color(0xFF211214),
  panelBg: Color(0xFF2E1A1C),
  border: Color(0xFF55302F),
  text: Color(0xFFFBEDE6),
  accent: Color(0xFFFF7043),
  playlistBg: Color(0xFF1A0E10),
  playlistText: Color(0xFFF3DAD0),
  playlistSelectedBg: Color(0xFF5A2A22),
  playlistSelectedText: Color(0xFFFFFFFF),
  lcdBg: Color(0xFF120809),
  lcdText: Color(0xFFFFB199),
);

const forestPalette = GxPalette(
  name: 'Forest',
  windowBg: Color(0xFF0F1A14),
  panelBg: Color(0xFF16261D),
  border: Color(0xFF2B4636),
  text: Color(0xFFE7F3EA),
  accent: Color(0xFF66BB6A),
  playlistBg: Color(0xFF0B140F),
  playlistText: Color(0xFFD3E8D8),
  playlistSelectedBg: Color(0xFF244A30),
  playlistSelectedText: Color(0xFFFFFFFF),
  lcdBg: Color(0xFF070D09),
  lcdText: Color(0xFF9BE3A0),
);

const lightPalette = GxPalette(
  name: 'Light',
  windowBg: Color(0xFFF5F3F8),
  panelBg: Color(0xFFFFFFFF),
  border: Color(0xFFD7D1E0),
  text: Color(0xFF1E1A26),
  accent: Color(0xFF6A3DE8),
  playlistBg: Color(0xFFFFFFFF),
  playlistText: Color(0xFF2A2433),
  playlistSelectedBg: Color(0xFFE7DEFF),
  playlistSelectedText: Color(0xFF1E1A26),
  lcdBg: Color(0xFFEDE8F5),
  lcdText: Color(0xFF4A2BB0),
  light: true,
);

/// Palette for a saved theme choice, with an optional custom accent
/// (0xAARRGGBB).
GxPalette paletteFor(GxThemeMode m, {int? accent}) {
  final base = switch (m) {
    GxThemeMode.modern => modernPalette,
    GxThemeMode.classic => classicPalette,
    GxThemeMode.ocean => oceanPalette,
    GxThemeMode.sunset => sunsetPalette,
    GxThemeMode.forest => forestPalette,
    GxThemeMode.light => lightPalette,
  };
  return accent == null ? base : base.withAccent(Color(accent));
}

/// Accent swatches offered in the appearance sheet.
const accentChoices = <int>[
  0xFF7C4DFF,
  0xFF29B6F6,
  0xFF26C6DA,
  0xFF66BB6A,
  0xFFFFCA28,
  0xFFFF7043,
  0xFFEC407A,
  0xFFEF5350,
];

/// Monospace LCD-style text used for time readouts.
TextStyle lcdStyle(GxPalette p, {double size = 15}) => TextStyle(
  fontFamily: 'monospace',
  fontSize: size,
  letterSpacing: 1.5,
  color: p.lcdText,
);
