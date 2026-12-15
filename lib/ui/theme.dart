import 'package:material_ui/material_ui.dart';

import '../core/state.dart' show GxThemeMode;
import '../core/strings.dart';

/// WCAG contrast ratio between two opaque colours (1.0 to 21.0).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// [fg] nudged toward white or black until it clears [min] against [bg].
///
/// Used for accent colours that double as text or icons: the saturated
/// accent stays right for borders, fills and indicators, but as a glyph on a
/// dark surface it is often too dim to read.
Color ensureContrast(Color fg, Color bg, {double min = 4.5}) {
  if (contrastRatio(fg, bg) >= min) return fg;
  final towards = bg.computeLuminance() > 0.18 ? Colors.black : Colors.white;
  for (var i = 1; i <= 20; i++) {
    final c = Color.lerp(fg, towards, i / 20)!;
    if (contrastRatio(c, bg) >= min) return c;
  }
  return towards;
}

/// A quiet tone of [text] that still clears [min] against the worst of
/// [surfaces].
///
/// Alpha rather than a flat colour, so it composites over whichever surface
/// sits behind it. Used for anything the app draws quietly but still needs
/// read: a disabled label (4.5:1, text), a meaningful graphic such as an
/// empty-state icon (3:1). Material's own disabled tone lands at about 2:1 on
/// these palettes, which reads as a smudge: a control that vanishes and a
/// control you cannot read are the same problem.
Color quietTone(Color text, List<Color> surfaces, {double min = 4.5}) {
  for (var a = 0.55; a < 1.0; a += 0.05) {
    final tone = text.withValues(alpha: a);
    if (surfaces.every(
      (s) => contrastRatio(Color.alphaBlend(tone, s), s) >= min,
    )) {
      return tone;
    }
  }
  return text;
}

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

  /// The quiet tone of [text], computed rather than written by hand.
  ///
  /// The UI used to write `text.withValues(alpha: 0.6)` in 31 places. Measured,
  /// that tone is 4.35:1 on the light palette's panel - under the 4.5:1 this app
  /// already holds text to, and drawn at 11px, which is small text and needs the
  /// full threshold rather than the 3:1 a graphic gets. quietTone walks the
  /// alpha up until the composited colour clears 4.5:1 on every surface given,
  /// so one tone serves every palette.
  Color get quietText => quietTone(text, [panelBg, windowBg, playlistBg]);

  /// The quiet tone of [text] for a meaningful graphic: an icon that carries
  /// meaning rather than decoration. 3:1 is the threshold this app already
  /// states for that, and a hand-written 0.3 measured 2.50:1 on the modern
  /// palette's panel - under it.
  Color get quietGlyph =>
      quietTone(text, [panelBg, windowBg, playlistBg], min: 3.0);

  /// The level meter's bars: a graphic that carries a measurement, so it holds
  /// 3:1 and not the 4.5:1 text holds.
  ///
  /// The bars were drawn at 0.55 of [accentText], which measured 2.07:1 on the
  /// light palette's window - a meter that is the point of the strip, at less
  /// than the floor this app already states for a meaningful graphic.
  Color get levelBar =>
      quietTone(accentText, [windowBg, panelBg], min: 3.0);

  /// [accent] made readable as text or an icon on [panelBg] and [windowBg].
  /// Borders, fills and indicators keep the saturated [accent].
  Color get accentText {
    // Both surfaces matter, so clear the harder one last.
    final onPanel = ensureContrast(accent, panelBg);
    return ensureContrast(onPanel, windowBg);
  }

  /// The colour of the keyboard focus ring.
  ///
  /// Opaque and pushed until it clears 3:1 on both surfaces a control sits on,
  /// the threshold this app already holds a meaningful graphic to (quietTone:
  /// 4.5:1 for text, 3:1 for a graphic). The ring is drawn by GxFocusRing, not
  /// by Material's focus tint, which measured 1.28-1.40:1 here.
  Color get focusRing =>
      ensureContrast(ensureContrast(accent, panelBg, min: 3.0), windowBg,
          min: 3.0);

  /// The tint a keyboard-focused control is drawn with.
  ///
  /// Material's default is a 12% overlay of the text colour. Measured off the
  /// pixels on this palette that is 1.32:1 against the bar it sits on - a
  /// third of the 3:1 this app already asks of a meaningful graphic (see
  /// quietTone), so a keyboard user could not see where the focus was. This
  /// keeps the same shape, a tint over the control rather than a solid fill,
  /// and pushes the alpha until the tint clears 3:1 on every surface a control
  /// sits on: the panel and the window.
  Color get focusTint {
    for (var a = 0.16; a <= 1.0; a += 0.02) {
      final tone = accent.withValues(alpha: a);
      if (surfacesForFocus.every(
        (s) => contrastRatio(Color.alphaBlend(tone, s), s) >= 3.0,
      )) {
        return tone;
      }
    }
    return accent;
  }

  /// The surfaces a focusable control is drawn on, in this app: rows and
  /// buttons on the panel, controls directly on the window.
  List<Color> get surfacesForFocus => [panelBg, windowBg];

  /// Readable tone for destructive actions: delete, clear, remove.
  ///
  /// Never the saturated error red as text on a dark surface (that lands
  /// under 4.5:1); this tone is pushed until it reads.
  Color get dangerText => ensureContrast(
    light ? const Color(0xFFB3261E) : const Color(0xFFF7B5BE),
    panelBg,
  );

  /// Tone for a state, not an action: a row that cannot play because every
  /// track it names is gone. Distinct from [dangerText], which marks a
  /// destructive button; this one has to read as broken at a glance and hold
  /// up as body text, so it is a true red pushed to 6.6:1 on [windowBg].
  Color get alertText =>
      light ? const Color(0xFFB3261E) : const Color(0xFFFF6B6B);

  /// Hairline between a dialog's scrolling body and its pinned actions.
  ///
  /// The border tone is meant for edges around surfaces, not for a line whose
  /// job is to say "this part scrolls": it measures about 1.3:1 on [panelBg].
  /// This tone is pushed until it reads as a line, without competing with text.
  Color get dialogDivider => ensureContrast(
    // Blend first: a translucent colour's own luminance says nothing about how
    // it lands on the surface, which is how a 1.3:1 line could look fine in
    // code and be invisible on screen.
    Color.alphaBlend(text.withValues(alpha: 0.45), panelBg),
    panelBg,
    // 3:1 is the WCAG floor for a non-text boundary; the light theme lands just
    // above it, so aim a little higher to keep headroom on pale surfaces.
    min: 3.3,
  );

  /// Text/icon colour that sits on a filled [accent] surface.
  Color get onAccent => _on(accent);

  /// Fill for the one destructive action a dialog exists to confirm.
  ///
  /// Not [dangerText]: that tone is pushed until it reads as *text* on the
  /// panel, and as a fill it would come out pale. A fill carries its own label
  /// colour, so it can stay the saturated error red.
  Color get dangerFill => const Color(0xFFB3261E);

  /// Label colour for a [dangerFill] surface.
  Color get onDanger => _on(dangerFill);

  /// Text/icon colour that sits on the readable [accentText] tone.
  Color get onAccentText => _on(accentText);

  /// Whichever of white or black reads better on [bg].
  static Color _on(Color bg) =>
      contrastRatio(Colors.white, bg) >= 4.5 ? Colors.white : Colors.black;

  /// Public form of [_on]: a swatch paints its own check, and that check has
  /// to read on the swatch's colour rather than on the panel behind it.
  static Color onColor(Color bg) => _on(bg);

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

  ThemeData material() {
    final t = _material();
    // The snackbar's content style is applied on its own, not merged over the
    // text theme, so it has to carry the family too - otherwise a toast drops
    // to the platform default font.
    return t.copyWith(
      snackBarTheme: SnackBarThemeData(
        backgroundColor: panelBg,
        contentTextStyle: t.textTheme.bodyMedium?.copyWith(color: text),
        // The default resolves to black on this surface: 1.25:1, invisible.
        actionTextColor: accentText,
      ),
    );
  }

  ThemeData _material() => ThemeData(
    useMaterial3: true,
    // Arabic needs a face with Arabic glyphs. The platform font usually has
    // one, but "usually" is how a screen full of boxes ships, so the app
    // carries its own and names it here as the fallback: Latin keeps the
    // system font's metrics and Arabic finds a glyph wherever it is drawn.
    fontFamilyFallback: const ['NotoSansArabic'],
    // Keyboard focus has to be visible: the default tint measures 1.32:1 here.
    focusColor: focusTint,
    brightness: light ? Brightness.light : Brightness.dark,
    scaffoldBackgroundColor: windowBg,
    colorScheme: (light ? ColorScheme.light : ColorScheme.dark)(
      // Text buttons, tab labels and anything else drawn *in* the primary
      // colour need the readable tone; filled buttons then take onPrimary.
      primary: accentText,
      onPrimary: onAccentText,
      secondary: accentText,
      onSecondary: onAccentText,
      surface: panelBg,
      onSurface: text,
      // Error roles follow the readable tone, so a destructive button built
      // from the scheme is legible by default.
      error: dangerText,
      onError: onAccent,
    ),
    // Filled buttons keep the saturated accent as their fill, so their label
    // takes the on-colour computed against that fill rather than the theme's
    // onPrimary (which belongs to the readable tone).
    // A disabled text button is how the app says "this is here, but not
    // now" (the playlist editor's bulk actions behind a filter), so its label
    // has to be readable: see [quietTone].
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        disabledForegroundColor: quietTone(text, [windowBg, panelBg]),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        disabledBackgroundColor: accent.withValues(alpha: 0.38),
        disabledForegroundColor: onAccent.withValues(alpha: 0.6),
      ),
    ),
    iconTheme: IconThemeData(color: text),
    sliderTheme: const SliderThemeData(
      trackHeight: 2,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: panelBg,
      // The handle is the one dismissal route a scrollable sheet cannot
      // swallow, so it has to be visible: a faint tone reads as a smudge.
      dragHandleColor: Color.alphaBlend(text.withValues(alpha: 0.4), panelBg),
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

/// Wraps modal content (bottom sheets, dialogs) in the app theme.
///
/// A route opened with showModalBottomSheet or showDialog is built by the
/// navigator, above the page's own Theme, so without this its buttons and
/// controls fall back to the Material default colour scheme instead of the
/// palette's readable tones.
Widget themedModal(GxPalette p, Widget child) => Theme(
  data: p.material(),
  // A modal route is built by the navigator, above the page that opened it,
  // so it inherits neither the palette theme nor the page's reading
  // direction. Both have to be supplied here.
  child: Directionality(
    textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
    child: child,
  ),
);

/// Carries the app's reading direction into a route the navigator builds.
///
/// A popup menu is a route: the navigator builds it above the page that opened it,
/// and it takes its direction from there. `Directionality` is not an
/// `InheritedTheme`, so the button's own direction is not carried across - only
/// inherited themes are - and in Arabic every item of the library's row menus laid
/// out left to right under a right-to-left page. Measured: the button's context
/// said rtl and the menu's items said ltr.
///
/// This is the missing piece: an inherited theme that wraps the captured subtree
/// in the app's direction. Put it around a page's body and every popup it opens
/// comes out in the page's direction, with no per-item work.
class GxDirectionTheme extends InheritedTheme {
  const GxDirectionTheme({super.key, required this.rtl, required super.child});

  final bool rtl;

  @override
  Widget wrap(BuildContext context, Widget child) => Directionality(
    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    child: child,
  );

  @override
  bool updateShouldNotify(GxDirectionTheme oldWidget) => oldWidget.rtl != rtl;
}

/// A bottom sheet that inherits the palette theme.
///
/// The rule for the next sheet someone adds: a sheet that only shows
/// information, or applies its changes immediately, is dismissible by scrim,
/// back, Escape and the drag handle - all on by default. A sheet that carries
/// unsaved state (a draft the user has not committed) must not be silently
/// dismissible at all: pass `showDragHandle: false` and give it an explicit
/// exit that names what happens to the edit. Nothing needs that today; the
/// playlist editor writes through, so it keeps the handle.
///
/// A drag handle is opt-in: pass `showDragHandle: true` for a sheet whose body
/// is a plain scroll view, where the body swallows the drag and the barrier may
/// be off screen. It is off by default because it does not compose with a
/// builder that returns its own DraggableScrollableSheet: the handle takes the
/// top of the sheet and the scrollable lays its content out at the bottom,
/// leaving a gap between them. Fix that composition before turning it on.
Future<T?> showGxSheet<T>({
  required BuildContext context,
  required GxPalette palette,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  Color? backgroundColor,
  bool showDragHandle = false,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: isScrollControlled,
  backgroundColor: backgroundColor,
  showDragHandle: showDragHandle,
  builder: (ctx) => themedModal(palette, Builder(builder: builder)),
);

/// A dialog with a pinned title, a scrollable body and pinned actions.
///
/// The default [AlertDialog] has no edge between the body and the actions, so
/// when the body is clipped - a short screen with the keyboard up - the last
/// line of content looks like it bled into the buttons. This frame draws a
/// divider there and tightens its insets when the keyboard is open, which
/// gives the body the height it needs on a small phone.
class GxDialogFrame extends StatelessWidget {
  const GxDialogFrame({
    super.key,
    required this.palette,
    required this.title,
    required this.body,
    required this.actions,
    this.pinnedTitle = false,
  });

  final GxPalette palette;
  final Widget title;
  final Widget body;
  final List<Widget> actions;

  /// Keep the title on screen while the body scrolls.
  ///
  /// Off by default, because a title that scrolls away is the cheaper promise:
  /// the frame cannot be pushed past its surface by a title of any length. Turn
  /// it on when the title is the answer to a question the reader needs while
  /// they type - the tag editor names the track that Save will write to, and
  /// with the keyboard up that name was scrolling off the top of the surface,
  /// leaving a clipped field label where it had been. The caller keeps such a
  /// title short: it is drawn at its natural height, outside the scroll.
  final bool pinnedTitle;

  @override
  Widget build(BuildContext context) {
    final tight = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Dialog(
      backgroundColor: palette.panelBg,
      insetPadding: tight
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
          : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The title scrolls with the body, and that is what makes the
            // frame's promise hold for any title it is handed. The action row
            // below is a non-flexible child, so it is laid out first at its own
            // height and this Flexible gets what is left; a title of a thousand
            // characters then costs the scrolling area, never the buttons. With
            // the title outside the scroll it was the other way round: the title
            // took its full height and pushed the actions out of the surface -
            // measured at 3px past it with a long playlist name at 2x.
            if (pinnedTitle)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(24, 20, 24, 2),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w500,
                  ),
                  child: title,
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!pinnedTitle)
                      Padding(
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(24, 20, 24, 2),
                        child: DefaultTextStyle.merge(
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                          ),
                          child: title,
                        ),
                      ),
                    Padding(
                      padding:
                          const EdgeInsetsDirectional.fromSTEB(24, 10, 24, 16),
                      child: body,
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: palette.dialogDivider),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 10),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                // When the actions do not fit on one line Material stacks them;
                // without this they stack from the leading edge, which drops the
                // primary action to the left of the secondary ones.
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 4,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A dialog that inherits the palette theme.
Future<T?> showGxDialog<T>({
  required BuildContext context,
  required GxPalette palette,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: (ctx) => themedModal(palette, Builder(builder: builder)),
);

/// A snackbar that carries an action.
///
/// A fixed snackbar sits flush against the bottom of the screen, and on a phone
/// the system gesture bar occupies exactly that strip, so an action button there
/// competes with the home indicator for the same taps. This lifts the content
/// clear of the inset.
/// `persist: false` is not decoration. Since this SDK a snackbar with an action
/// persists by default (`persist = persist ?? action != null`), which means it
/// never leaves the screen and has no close control: the tag-reset toast sat
/// over the transport controls until it was tapped. An undo is worth waiting
/// for, not worth living with.
///
/// Eight seconds rather than four: four is not long enough to notice a message,
/// read it and reach the action, so the undo was effectively unreachable.
SnackBar gxActionSnackBar(
  BuildContext context, {
  required Widget content,
  required SnackBarAction action,
  Duration duration = const Duration(seconds: 8),
}) => SnackBar(
  content: content,
  action: action,
  persist: false,
  duration: duration,
  padding: EdgeInsetsDirectional.fromSTEB(
    16,
    12,
    16,
    12 + MediaQuery.viewPaddingOf(context).bottom,
  ),
);

/// Show a toast, and say so loudly in debug when a modal is on top.
///
/// A snackbar is raised in the page's Scaffold, which sits under a sheet or
/// dialog route: the toast is painted behind the modal, invisible and
/// untappable. Call sites close the sheet first; this turns a silent mistake
/// into a failed assert the moment it happens.
void gxToast(BuildContext context, SnackBar bar) {
  assert(
    ModalRoute.of(context)?.isCurrent ?? true,
    'gxToast while a modal route is on top: this toast would be hidden behind '
    'it. Close the sheet or dialog first.',
  );
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(bar);
}

/// Whether a hardware keyboard is plausible on this device. Used to keep
/// keyboard hints off phone screens, where they are dead weight.
bool hasHardwareKeyboard(BuildContext context) {
  final p = Theme.of(context).platform;
  return p == TargetPlatform.linux ||
      p == TargetPlatform.macOS ||
      p == TargetPlatform.windows;
}

/// Style for a destructive text button: the danger tone, never the accent.
ButtonStyle dangerButtonStyle(GxPalette p) =>
    TextButton.styleFrom(foregroundColor: p.dangerText);

/// Style for the single destructive action a dialog exists to confirm.
///
/// The accent fill means "press this, it is safe and it is what you want".
/// A confirm that destroys something keeps that weight and takes the error
/// fill instead, so the dangerous choice is the easiest to find and the least
/// inviting to press by accident.
ButtonStyle dangerFilledStyle(GxPalette p) => FilledButton.styleFrom(
  backgroundColor: p.dangerFill,
  foregroundColor: p.onDanger,
);

/// Style for a destructive button that is also the recommended way out.
///
/// The filled accent means "press this, it is safe and it is what you want".
/// A destructive action must not wear it, so this keeps the danger tone and
/// only borrows the outline that makes it read as the main choice.
ButtonStyle dangerOutlinedStyle(GxPalette p) => OutlinedButton.styleFrom(
  foregroundColor: p.dangerText,
  side: BorderSide(color: p.dangerText),
);

/// A text controller whose caret starts at the end of [initial].
///
/// `TextEditingController(text: ...)` leaves the selection invalid (-1). A
/// field that gains focus with an invalid selection makes Flutter place the
/// caret and then show its selection handle, which paints a teardrop on the
/// field's underline: a stray dot under prefilled text. A valid collapsed
/// selection skips that path, and it is also where the caret belongs.
TextEditingController gxTextController([String initial = '']) =>
    TextEditingController(text: initial)
      ..selection = TextSelection.collapsed(offset: initial.length);

/// Monospace LCD-style text used for time readouts.
TextStyle lcdStyle(GxPalette p, {double size = 15}) => TextStyle(
  fontFamily: 'monospace',
  fontSize: size,
  letterSpacing: 1.5,
  color: p.lcdText,
);
