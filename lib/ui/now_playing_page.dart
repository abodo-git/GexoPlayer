import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/strings.dart';

import '../core/async_guard.dart';
import '../core/audio_engine.dart';
import '../core/cover_color.dart';
import '../core/lyrics.dart';
import '../core/library.dart';
import 'playlist_picker.dart';
import '../core/playlist.dart';
import '../core/track.dart';
import 'bidi_text.dart';
import 'empty_state.dart';
import 'level_bars.dart';
import 'name_fit.dart';
import 'seek_slider.dart';
import 'theme.dart';
import 'gx_button.dart';

/// Full-screen now playing: big cover, accent colour from the art,
/// synced lyrics (.lrc next to the file) and transport.
class NowPlayingPage extends StatefulWidget {
  /// The lyrics band fades its first and last few pixels so a line that rests
  /// half out of the viewport is not sliced. A test sets this to false to
  /// measure the band without the fade: that is the plant the pixel gate needs,
  /// because dark edges alone do not prove the fade is what darkened them.
  @visibleForTesting
  static bool debugLyricsFade = true;

  final AudioEngine engine;
  final Listenable changes;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final GxPalette palette;

  /// The library, when the caller has one: enables favorite and
  /// add-to-playlist straight from this screen.
  final GxLibrary? library;
  final void Function()? onLibraryChanged;

  /// Test hook for lyrics lookup.
  final Future<GxLyrics?> Function(String path)? lyricsLoader;

  const NowPlayingPage({
    super.key,
    required this.engine,
    required this.changes,
    required this.position,
    required this.duration,
    required this.palette,
    this.library,
    this.onLibraryChanged,
    this.lyricsLoader,
  });

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  String? _path;
  GxLyrics? _lyrics;
  Color? _accent;
  final ScrollController _scroll = ScrollController();
  int _lastLine = -2;
  /// A lyric line's row height at the default text size.
  ///
  /// The list below uses it as a fixed extent, so the row has to follow the text
  /// scale or it cuts the line: measured at 2x, the line being sung needed 49
  /// pixels in a 38 pixel row and every line on the screen was clipped. The band
  /// then shows fewer lines, which is what twice the text means.
  static const _lineH = 38.0;

  /// That row's height at the current text setting: the row grows by exactly as
  /// much as the line inside it grows, so the air between lines stays the air it
  /// had at the default size.
  ///
  /// Two measurements, the line at the ambient setting and the same line with no
  /// scaling. At the default size they are equal and the row is the constant,
  /// pixel for pixel, which keeps the band's geometry where the fade ramp was
  /// measured; scaling the constant by the text factor instead wasted the band
  /// (76 pixels for a 49 pixel line at 2x, one and a half lines on screen) and
  /// adding a fixed 14 pixels of air to a measured line moved every row by a
  /// third of a pixel at 1x, which was enough to change what the ramp sampled.
  static double _lineHeight(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.bold,
        );
    double lineAt(TextScaler scaler) {
      final painter = TextPainter(
        text: TextSpan(text: 'Xy', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final h = painter.height;
      painter.dispose();
      return h;
    }

    final grown = lineAt(MediaQuery.textScalerOf(context)) -
        lineAt(TextScaler.noScaling);
    return _lineH + (grown > 0 ? grown : 0);
  }

  GxPalette get pal => widget.palette;

  /// Saturated tone for gradients, glows and fills.
  Color get accent => _accent ?? pal.accent;

  /// Readable tone for text and icons drawn on the window background.
  Color get accentText => ensureContrast(accent, pal.windowBg);

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_trackMaybeChanged);
    _trackMaybeChanged();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_trackMaybeChanged);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _trackMaybeChanged() async {
    final t = widget.engine.playlist.current;
    if (t?.path == _path && (t?.cover == null) == (_coverFor == null)) return;
    _path = t?.path;
    _coverFor = t?.cover;
    _lastLine = -2;
    final path = _path;
    if (path == null) {
      setState(() {
        _lyrics = null;
        _accent = null;
      });
      return;
    }
    final lyr = await (widget.lyricsLoader ?? GxLyrics.forTrack)(path);
    final cover = t!.cover;
    final c = cover == null ? null : await accentFromImage(cover);
    if (!mounted || _path != path) return;
    setState(() {
      _lyrics = lyr;
      _accent = c == null ? null : Color(c);
    });
  }

  Object? _coverFor;

  @override
  Widget build(BuildContext context) {
    // A pushed route is built by the navigator, above the page that opened it,
    // so it inherits neither the palette theme nor the reading direction. This
    // page had neither, which left the whole screen laying out left to right in
    // Arabic: the app bar title against the wrong edge and the up-next line's
    // icon leading from the wrong side.
    // The page declares its own traversal group: a pushed route is built by the
    // navigator, so it inherits neither the player page's group nor its ordered
    // policy. Without this the numbers below would be decoration.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Directionality(
      textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Theme(
        data: pal.material().copyWith(
          colorScheme: pal.material().colorScheme.copyWith(
            primary: accentText,
            secondary: accentText,
          ),
        ),
        child: Scaffold(
          // This page has no text field, so a keyboard on screen is always one
          // from a sheet or dialog opened above it - and a page behind a modal
          // should not be re-laid out for it. Left on, the body gave up the
          // keyboard's height and the column had nowhere to take it from:
          // measured at the floor at 2x with the picker's filter focused, the
          // page behind overflowed by 197 px, and the cover and the band
          // collapsed and sprang back as the keyboard came and went.
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              tr('Now playing'),
              style: TextStyle(color: pal.text, fontSize: 14),
            ),
            actions: [
              // What is coming, from the one screen where you are listening:
              // before this the queue was only reachable by going back.
              GxIconButton(
                key: const ValueKey('np-up-next'),
                traversalOrder: FocusSlots.nowPlayingUpNext,
                tooltip: tr('Up next'),
                icon: Icon(Icons.queue_music, color: pal.text, size: 20),
                onPressed: _showUpNext,
              ),
            ],
          ),
          body: ListenableBuilder(
            listenable: widget.changes,
            builder: (_, _) => _body(),
          ),
        ),
      ),
    ),
    );
  }

  Widget _body() {
    final e = widget.engine;
    final t = e.playlist.current;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent.withValues(alpha: 0.28), pal.windowBg],
          stops: const [0, 0.6],
        ),
      ),
      child: Column(
        children: [
          _cover(t),
          const SizedBox(height: 12),
          // The title sits inside the screen edge: at 320 the box ran 0 to 320
          // and the text touched both edges, so the ellipsis and the last
          // Arabic letter were pressed against the glass.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // Two lines on the narrowest phones. A title is either a tag or,
            // when there is none, the file name (GxTrack.fromPath strips the
            // extension), and at 320 a single line cut a long one at the
            // identifying end. The cover cap below gives the height back.
            child: t != null && t.missing
                // The queue below this screen says "(file missing)" for this
                // track. A title that names it as if it could play would deny
                // it on the largest words on the screen. The name is struck and
                // the words are plain, the shape every other place uses.
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: UserText(
                          t.title,
                          maxLines:
                              MediaQuery.sizeOf(context).width <= 320 ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ),
                      // At 360 with 2x text the two pieces are wider than the
                      // screen: the name gives way and the words scale down, so
                      // neither is drawn outside its row.
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            '  ${tr('(file missing)')}',
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : UserText(
                    t?.title ?? tr('Nothing playing'),
                    maxLines:
                        MediaQuery.sizeOf(context).width <= 320 ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: pal.text,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
          if (t?.artist != null || t?.album != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: UserText(
                [
                  if (t?.artist != null) t!.artist!,
                  if (t?.album != null) t!.album!,
                ].join('  \u00b7  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: pal.quietText,
                  fontSize: 13,
                ),
              ),
            ),
          if (widget.library != null && t != null) _trackActions(t),
          // The meter sits where the eye already is - under the title - and it
          // is drawn at the size it is seen at: sixteen bars, sixteen pixels
          // tall, no room for a shape that could pass for a spectrum.
          if (t != null)
            Padding(
              // Equal space above and below, so the strip sits between the
              // metadata and the queue instead of hugging the queue row: at 6
              // above and 0 below it read as a divider belonging to the up-next
              // line, and a divider is decoration where this is a measurement.
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: GxLevelBars(
                key: const ValueKey('np-level'),
                level: e.level,
                bars: 16,
                height: 16,
                gap: 3,
                color: pal.levelBar,
              ),
            ),
          _nextLine(e),
          _skipNotice(e),
          const SizedBox(height: 8),
          // Keyed so a test can measure the band the priority order talks about:
          // the cover gives way first, then this band, and the transport never.
          Expanded(
            child: KeyedSubtree(
              key: const ValueKey('np-lyrics-band'),
              child: _lyricsView(),
            ),
          ),
          _seek(),
          _transport(e),
          // The gap under the transport is the least load-bearing pixel in this
          // column. At 360x480 with 2x text in Arabic the column came out four
          // pixels over - the cover was already zero and the lyrics band already
          // empty - and the transport row is the thing that would have been
          // pushed off the screen. When the window cannot pay for the gap, the
          // gap goes.
          SizedBox(height: _hardHeight() < _lyricsRoom ? 4 : 10),
        ],
      ),
    );
  }

  /// The track the queue walked past because its file was not there.
  ///
  /// The queue moving on is the right behaviour - a missing file should not
  /// stop the music - but doing it silently is not: the screen looks exactly
  /// like a normal one and nothing says a track was passed over. Same words and
  /// the same red strike the queue list already uses for a missing file, so one
  /// idea has one representation.
  Widget _skipNotice(AudioEngine e) {
    final skipped = e.lastSkipped;
    // The slot is always here, empty or not. A line that appears between the
    // queue row and the lyrics pushes the whole lyrics block down and pulls it
    // back when it clears, on a screen whose job is the song. Reserving the
    // row costs the same pixels whether the news is there or not, so nothing
    // moves.
    return SizedBox(
      height: _skipRow(MediaQuery.textScalerOf(context).scale(1.0)),
      child: skipped == null
          ? null
          : Padding(
              key: const ValueKey('np-skip-notice'),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 13,
                    color: Colors.redAccent,
                  ),
                  const SizedBox(width: 4),
                  // The sentence is not cancelled: the track is. The strike
                  // goes on the name, which is the only dead thing in the line.
                  Text(
                    '${tr('Skipped')}: ',
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 11,
                    ),
                  ),
                  Flexible(
                    child: UserText(
                      skipped.display,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 11,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                  Text(
                    '  ${tr('(file missing)')}',
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// "Up next · <title>" under the artist, tappable, so the next track is
  /// visible without opening anything.
  Widget _nextLine(AudioEngine e) {
    final pl = e.playlist;
    final i = pl.index;
    if (i == null || i + 1 >= pl.tracks.length) return const SizedBox.shrink();
    final next = pl.tracks[i + 1];
    // Quiet, but never below 4.5:1 on either surface.
    final quiet = quietTone(pal.text, [pal.windowBg, pal.panelBg]);
    return GxFocusSlot(
      slot: FocusSlots.nowPlayingNextLine,
      child: InkWell(
      key: const ValueKey('np-next-line'),
      onTap: _showUpNext,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Icon(Icons.queue_music, size: 13, color: accentText),
            const SizedBox(width: 4),
            // The label is flexible too: at 2x in a narrow window it alone was
            // wider than the row, and the row overflowed by 77 pixels before the
            // title had a chance to give up anything. A label that can be cut is
            // worse than a title that is cut - but a row that overflows loses
            // both, so both parts can shrink now and the title goes first
            // because it is the longer of the two.
            // One share of five, not half: the label is six characters and the
            // name is the information. Equal shares meant the name only ever saw
            // half the row, so at 420 wide the pair "Alpha Trio · Amber" was
            // refused a 189-pixel box it fits in - the measurement was right and
            // the constraint was wrong. The label keeps a share so it can still
            // give way at 2x in a narrow window, which is what its own comment
            // records.
            Flexible(
              child: Text(
                '${tr('Up next')} · ',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: quiet, fontSize: 11),
              ),
            ),
            Flexible(
              flex: 4,
              child: LayoutBuilder(
                builder: (_, c) {
                  final style = TextStyle(color: pal.text, fontSize: 11);
                  // The artist is named when the line can hold both: the next
                  // track has no cover on this screen, so unlike the playing
                  // one the artist is not already somewhere else.
                  return UserText(
                    fitOneLine(
                      [next.display, next.title],
                      style,
                      c.maxWidth,
                      context,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  /// The tracks after the playing one, with where you are in the list.
  Future<void> _showUpNext() async {
    final e = widget.engine;
    final pl = e.playlist;
    final cur = pl.index;
    final total = pl.tracks.length;
    final upcoming = [for (var i = (cur ?? -1) + 1; i < total; i++) i];
    // Quiet, but never below 4.5:1 on either surface.
    final quiet = quietTone(pal.text, [pal.windowBg, pal.panelBg]);
    // showGxSheet supplies the palette theme and the reading direction: a
    // modal is built by the navigator, above the page that opened it.
    await showGxSheet<void>(
      context: context,
      palette: pal,
      backgroundColor: pal.panelBg,
      showDragHandle: true,
      builder: (ctx) => FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Row(
                children: [
                  Icon(Icons.queue_music, size: 16, color: accentText),
                  const SizedBox(width: 6),
                  Text(
                    tr('Up next'),
                    style: TextStyle(
                      color: pal.text,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  if (cur != null)
                    Text(
                      // Where you are, not only which row is playing: a mark
                      // alone leaves you counting.
                      trOfTotal(cur + 1, total),
                      key: const ValueKey('np-up-next-count'),
                      style: TextStyle(color: quiet, fontSize: 12),
                    ),
                ],
              ),
            ),
            if (upcoming.isEmpty)
              // Scrollable, and Flexible so it gets a bounded height: the
              // sheet is capped at 9/16 of the window, and at 2x on a 600 tall
              // window the icon, the title, the sentence and the repeat button
              // are taller than that cap. Without this the column overflowed and
              // the button was drawn 50px below the sheet - the one control in
              // the empty state, outside it.
              Flexible(
                child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 12),
                child: GxEmptyState(
                  palette: pal,
                  // The sheet hugs its content, so the empty state must not
                  // fill the height it is handed: with fill on, the text sat at
                  // the top of a sheet-sized box and left a blank half below it.
                  fill: false,
                  icon: Icons.queue_music,
                  // Two different empties. With nothing playing at all there is
                  // no track to have anything after, and nothing to repeat: an
                  // empty queue that offers "repeat the list" is offering to
                  // repeat nothing.
                  title: pl.tracks.isEmpty
                      ? tr('Nothing queued yet.')
                      : tr('Nothing queued after this track'),
                  message: pl.tracks.isEmpty
                      ? tr('Add a folder of audio files to fill it.')
                      : tr('Repeat the list and it starts again.'),
                  action: pl.tracks.isEmpty
                      ? null
                      : GxFocusSlot(
                        slot: FocusSlots.upNextRepeat,
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('np-repeat-all'),
                          onPressed: () {
                            pl.repeat = GxRepeat.all;
                            e.onChanged();
                            Navigator.of(ctx).pop();
                          },
                          icon: const Icon(Icons.repeat, size: 18),
                          label: Text(tr('Repeat the list')),
                        )),
                ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: upcoming.length,
                  itemBuilder: (_, k) {
                    final i = upcoming[k];
                    final t = pl.tracks[i];
                      return GxFocusSlot(
                        slot: FocusSlots.upNextRow(i),
                        child: ListTile(
                      key: ValueKey('np-up-$i'),
                      dense: true,
                      leading: SizedBox(
                        width: 22,
                        // The number never wraps: at 2x the monospace digits are
                        // wider than this 22px slot, and a number that wrapped
                        // put its full stop on a second line that the box then
                        // cut - measured at 70 needed against 48 given. Scaling
                        // it down keeps the slot's width, which is what lines the
                        // titles up.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            '${i + 1}.',
                            maxLines: 1,
                            softWrap: false,
                            // Digits read left to right in both languages.
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: quiet,
                            ),
                          ),
                        ),
                      ),
                      // A row that cannot play says so, in the styling the
                      // queue list already uses, and it does not pretend to be
                      // selectable.
                      // Two pieces, not one string: a Latin name and an
                      // Arabic marker in a single Text resolve their own order
                      // and the strike runs through both, so the line reads as
                      // cancelled rather than marked. Name struck, marker
                      // plain - the same shape the notice above uses.
                      title: t.missing
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: UserText(
                                    t.display,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.redAccent,
                                      fontSize: 13,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                Text(
                                  '  ${tr('(file missing)')}',
                                  style: const TextStyle(
                                    color: Colors.redAccent,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            )
                          : UserText(
                              t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: pal.text, fontSize: 13),
                            ),
                      subtitle: t.artist == null
                          ? null
                          : UserText(
                              t.artist!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: quiet, fontSize: 11),
                            ),
                      trailing: Text(
                        t.duration == null ? '' : fmtTime(t.duration!),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: quiet,
                        ),
                      ),
                      enabled: !t.missing,
                      onTap: t.missing
                          ? null
                          : () {
                              Navigator.of(ctx).pop();
                              gxUnawaited(
                                e.playIndex(i),
                                'PLAY from the now playing sheet',
                                onFailed: (_) {
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                          tr('That track could not be played')),
                                    ),
                                  );
                                },
                              );
                            },
                    ));
                  },
                ),
              ),
          ],
        ),
      )),
    );
  }

  Widget _trackActions(GxTrack t) {
    final fav = widget.library!.favorites.contains(t.path);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        GxIconButton(
          tooltip: tr(fav ? 'Remove favorite' : 'Add favorite'),
          visualDensity: gxCompact,
          icon: Icon(
            fav ? Icons.favorite : Icons.favorite_border,
            color: fav ? accentText : pal.text,
            size: 20,
          ),
          onPressed: () {
            widget.library!.toggleFavorite(t.path);
            widget.onLibraryChanged?.call();
            setState(() {});
          },
        ),
        GxIconButton(
          key: const ValueKey('np-add-to-playlist'),
          tooltip: tr('Add to playlist'),
          visualDensity: gxCompact,
          icon: Icon(Icons.playlist_add, color: pal.text, size: 20),
          onPressed: () => GxPlaylistPicker.show(
            context,
            library: widget.library!,
            paths: [t.path],
            palette: pal,
            onChanged: widget.onLibraryChanged,
          ),
        ),
      ],
    );
  }

  /// The cover takes what is left once the lyrics have their three lines.
  ///
  /// The width term alone (80% of the shortest side) took 256 of a 568-high
  /// screen and left the lyrics 93.9px, two and a half lines: this screen is a
  /// lyrics screen on a short phone and was not one. A share of the height did
  /// not work either - solved to give three lines at 320 it also shrank 280,
  /// which was already right. So the rule is subtraction, from two numbers that
  /// were measured rather than guessed: everything above and below the lyrics
  /// costs 281px of the screen (measured identically at 320x568 and 280x700),
  /// and three 38px lyric lines are 114. At 320x568 that leaves the cover 173
  /// and the band exactly 114; at 280x700 it leaves 305, the width term (224)
  /// is smaller, and that layout does not move.
  ///
  /// The level strip added a row, so the number that describes the rows above
  /// and below the lyrics changed with it: 16px of bars and 12px of gap above
  /// and below is 40, and 281 + 40 = 321. The cover gives the 22, not the lyrics, because three
  /// lines of a song is what this screen is for and a smaller cover is not a
  /// broken layout. At 320x568 the cover goes from 173 to 133, still well above
  /// the 80 floor, and the band keeps its 114. At 280x700 and at 393x852 the
  /// width term is smaller, so neither moves.
  static const _lyricsRoom = 114.0;
  /// The reserved height of the skip notice's row at the default text size. It
  /// is part of the fixed rows whether or not there is news, which is what
  /// keeps the lyrics still.
  ///
  /// It is reserved at the size the line is drawn at, so at a larger text
  /// setting it grows with the text like the rows above it. Measured at 2x, the
  /// notice needed 31 pixels and had 20: the line was cut off, and a check for
  /// "inside the row" could not see it because the box was exactly the row. A
  /// row that is reserved has to be big enough for what it reserves.
  static const _skipSlot = 20.0;

  /// That row's height at a text scale: grown, never shrunk. A smaller setting
  /// does not need the pixels back, and a row that moved both ways would make
  /// the lyrics the thing that moves.
  static double _skipRow(double scale) => _skipSlot * (scale > 1 ? scale : 1);

  static const _fixedRows = 341.0;

  /// How much of those rows is text, measured at the default text size: the
  /// title, the artist line and the up-next line at 360 wide are 61px together,
  /// and text at twice the size costs twice as much. The rest of the rows - the
  /// app bar, the level strip, the skip slot, the seek slider, the transport -
  /// do not follow the text.
  ///
  /// This is a budget, not a measurement of the frame being built. What keeps it
  /// honest is test/now_playing_fit_test.dart: if the rows grow faster than this
  /// says, the cover is given height the window does not have and the 2x case
  /// overflows, which is exactly what that test watches.
  static const _textRows = 61.0;

  /// Never let the cover collapse on a very short screen, while the screen can
  /// still pay for it.
  static const _minCover = 80.0;

  /// The height the rows and the cover have to fit into on their own, before the
  /// lyrics band: the window minus everything that does not follow the text, and
  /// minus the text's own growth.
  ///
  /// One place, because two widgets ask the same question: the cover sizes itself
  /// from it, and the column decides from it whether the window can still pay for
  /// its gaps.
  double _hardHeight() {
    final screen = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final fixed =
        _fixedRows + ((_textRows + _skipSlot) * (scale > 1 ? scale - 1 : 0));
    return screen.height - fixed;
  }

  Widget _cover(GxTrack? t) {
    final screen = MediaQuery.sizeOf(context);
    final wanted = screen.shortestSide.clamp(160.0, 300.0) * 0.8;
    // The rows above and below the lyrics are text, so at a larger text setting
    // they cost more than the 341 measured at the default one. A budget that
    // could not see the scale gave the cover its 80px floor on a window that had
    // 19px less than that, and the transport ran off the bottom of the screen.
    // The text rows and the skip notice's own line are what follow the text;
    // the app bar, level strip, seek slider and transport do not. The notice is
    // text, so its growth belongs in the same term: leaving it out would hand
    // the cover 20 pixels the window spent on the notice. The lyrics band yields
    // to zero before the transport may leave the window - it already did at the
    // floor - so it is not part of this number.
    final hard = _hardHeight();
    final room = hard - _lyricsRoom;
    // The smaller of the two terms, then the floor: never the larger. The floor
    // is a preference and the transport is not, so the floor applies only while
    // the window can pay for it. At the 360x480 floor with 2x text it cannot and
    // the cover reaches zero, deliberately: a cover is decoration and a play
    // button is the page.
    var size = wanted < room ? wanted : room;
    if (size < 0) size = 0;
    if (size < _minCover && hard >= _minCover) size = _minCover;
    if (size > hard) size = hard < 0 ? 0 : hard;
    return Container(
      key: const ValueKey('np-cover'),
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: pal.panelBg,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(color: accent.withValues(alpha: 0.35), blurRadius: 28),
        ],
      ),
      child: t?.cover != null
          ? Image.memory(t!.cover!, fit: BoxFit.cover, gaplessPlayback: true)
          : Icon(
              Icons.music_note,
              size: size * 0.4,
              color: pal.quietGlyph,
            ),
    );
  }

  /// Jump to a lyric line, or say why it cannot be jumped to.
  ///
  /// An .lrc can carry a stamp past the end of the track: a last line written
  /// for a longer edit, or an [offset:] that shifted every line later. Seeking
  /// there asks the backend for a position the file does not have, and on the
  /// real backend the track completes - so a tap meant to replay a line ends
  /// the song instead. The line stays readable and the tap says where it points,
  /// which is the one thing the listener cannot see.
  void _seekToLine(Duration at) {
    final dur = widget.duration.value;
    if (dur > Duration.zero && at >= dur) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('That lyric line is past the end of the track')),
        ),
      );
      return;
    }
    widget.engine.seek(at);
  }

  Widget _lyricsView() {
    final l = _lyrics;
    if (l == null) {
      // With nothing playing there is no track to annotate, so an instruction
      // to put an .lrc beside "the track" is about something that is not there.
      // The lyrics area says nothing instead.
      if (widget.engine.playlist.current == null) return const SizedBox.shrink();
      // The hint is two lines, and at the floor with 2x text the band is shorter
      // than that: measured at 360x480, the line was given 47 pixels where it
      // needed 68 in English and 46 where it needed 70 in Arabic, and it was cut
      // with nothing reported. When both lines do not fit, it says the first one
      // and ellipsizes rather than drawing half of each.
      final style = TextStyle(color: pal.quietText, fontSize: 12);
      final scaler = MediaQuery.textScalerOf(context);
      return LayoutBuilder(builder: (context, box) {
        final full = tr('No lyrics found\n(add a .lrc file next to the track)');
        final painter = TextPainter(
          text: TextSpan(text: full, style: style),
          textDirection: Directionality.of(context),
          textAlign: TextAlign.center,
          textScaler: scaler,
        )..layout(maxWidth: box.maxWidth);
        final bothFit = painter.height <= box.maxHeight + 0.5;
        // And when not even one line fits, the band says nothing. Measured on a
        // short window at 2x - 420x480 and 1200x480, with the track actions row
        // on the page - the band is 3 px tall, and the one-line ellipsis below
        // was drawn into it: three pixels of a 34-pixel line, cut with nothing
        // reported, on a screen whose band had already given everything it had.
        // A band that cannot hold a line says nothing, the way it already does
        // when it is zero.
        final one = TextPainter(
          text: TextSpan(text: tr('No lyrics found'), style: style),
          textDirection: Directionality.of(context),
          textAlign: TextAlign.center,
          textScaler: scaler,
        )..layout(maxWidth: box.maxWidth);
        if (one.height > box.maxHeight + 0.5) return const SizedBox.shrink();
        return Center(
          child: Text(
            full,
            textAlign: TextAlign.center,
            maxLines: bothFit ? null : 1,
            overflow: bothFit ? null : TextOverflow.ellipsis,
            style: style,
          ),
        );
      });
    }
    // Both the position and the length decide what the band says: the position
    // picks the line, and the length decides whether a line can ever be reached.
    // A length that arrives after the lyrics would otherwise leave a line past
    // the end looking playable until the next position tick.
    return ListenableBuilder(
      listenable: Listenable.merge([widget.position, widget.duration]),
      builder: (_, _) {
        final pos = widget.position.value;
        final dur = widget.duration.value;
        final cur = l.indexAt(pos);
        // Simultaneous vocals are written as several lines on one stamp, and the
        // last of them is not more current than the first: at that moment the
        // whole group is being sung. Highlighting only the last also scrolled the
        // band to it, which pushed the opening lines of the group off the top -
        // measured, the first of a pair came back not bold while the second did.
        var groupStart = cur;
        while (cur >= 0 &&
            groupStart > 0 &&
            l.lines[groupStart - 1].time == l.lines[cur].time) {
          groupStart--;
        }
        final lineH = _lineHeight(context);
        if (groupStart != _lastLine && l.synced) {
          _lastLine = groupStart;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!_scroll.hasClients) return;
            // The line is centred on the band: its own middle goes to the
            // viewport's middle, which is half a line, not a whole one. With a
            // whole line the band showed the sung line too high, and at the floor
            // at 2x - where the band is 47 tall and a line is 49 - the sung line
            // came out entirely above it, so the band showed the line after the
            // one being sung.
            final target = (groupStart * lineH -
                    _scroll.position.viewportDimension / 2 +
                    lineH / 2)
                    .clamp(0.0, _scroll.position.maxScrollExtent);
            _scroll.animateTo(
              target,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          });
        }
        // A lyric line that comes to rest half out of the viewport reads as a
        // rendering fault: its glyphs are sliced horizontally, hard against the
        // up-next line, and nothing at the edge says the view continues. Fading
        // the first and last few pixels says it. Snapping the scroll to line
        // boundaries would too, but only where the band is a whole number of
        // lines, which it is at 320x568 (114px, exactly three) and is not at
        // 280x700 (195px, 5.13 lines) - so the fade is the one that always holds.
        final list = ListView.builder(
          controller: _scroll,
          itemExtent: lineH,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: l.lines.length,
          itemBuilder: (_, i) {
            final on = cur >= 0 && i >= groupStart && i <= cur;
            // A line the track never reaches is the same kind of fact as a file
            // that is not there, so it reads the same way the queue already
            // shows a missing file: red, struck through. The tap says it in
            // words; this says it before the tap.
            final beyond =
                dur > Duration.zero && l.lines[i].time >= dur;
            return InkWell(
              onTap: l.synced ? () => _seekToLine(l.lines[i].time) : null,
              child: Align(
                alignment: Alignment.center,
                child: Text(
                  l.lines[i].text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: on ? 17 : 14,
                    fontWeight: on ? FontWeight.bold : FontWeight.normal,
                    color: beyond
                        ? Colors.redAccent
                        : on
                        ? accentText
                        : pal.text.withValues(alpha: l.synced ? 0.5 : 0.8),
                    decoration:
                        beyond ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            );
          },
        );
        // A test can take the fade away. A gate that finds the edges dark has
        // not shown that the fade is what made them dark - the page could be
        // dark there for another reason - so the plant runs the same
        // measurement with the mask gone and requires the edges to light up.
        if (!NowPlayingPage.debugLyricsFade) return list;
        return ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Colors.transparent,
            ],
            stops: [0.0, 0.08, 0.92, 1.0],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: list,
        );
      },
    );
  }

  Widget _seek() {
    // A timeline is physical: it runs left to right in both languages, the way
    // a video scrubber does, so a drag towards the right always goes forward.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ValueListenableBuilder<Duration>(
        valueListenable: widget.position,
        builder: (_, pos, _) => ValueListenableBuilder<Duration>(
          valueListenable: widget.duration,
          builder: (_, dur, _) {
            return GxFocusSlot(
              slot: FocusSlots.nowPlayingSeek,
              child: GxSeekSlider(
              sliderKey: const ValueKey('np-seek-slider'),
              position: pos,
              duration: dur,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              // Unknown is not zero, and the slider is where that is decided:
              // it prints --:-- for a length it does not have and the measured
              // position for the left-hand side. This page used to blank both
              // readouts whenever the length was missing, so a track whose
              // length had not arrived showed no time at all on the screen that
              // is all about the track - while the player page, two taps away,
              // showed 0:00 and --:--. One rule, in one place, on both screens.
              label: (text, preview) => Text(
                text,
                style: TextStyle(
                  color: preview
                      ? accentText
                      : pal.text.withValues(alpha: 0.7),
                  fontSize: 12,
                ),
              ),
              onSeek: widget.engine.seek,
            ),
            );
          },
        ),
      ),
    );
  }

  Widget _transport(AudioEngine e) {
    final pl = e.playlist;
    // A transport is reading order, not a timeline: it reads first-to-last, so
    // in Arabic the first control sits at the right edge. This row used to be
    // pinned left-to-right here, on the reasoning that the arrows should keep
    // the meaning they were drawn for - and that pin made the two
    // GxDirectionalIcon wrappers below it dead code, because a glyph that is
    // told to turn cannot turn under a direction that never turns. The player
    // page mirrors this same cluster; two screens disagreeing about one row is
    // the defect, and the reading-order rule wins.
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        GxIconButton(
          traversalOrder: FocusSlots.nowPlayingShuffle,
          // The same wording as the player page's row: colour is not a label,
          // and the screen reader reads this string in every state.
          tooltip: tr(pl.shuffle ? 'Shuffle on (S)' : 'Shuffle off (S)'),
          icon: Icon(
            Icons.shuffle,
            color: pl.shuffle ? accentText : pal.text,
          ),
          onPressed: () {
            pl.shuffle = !pl.shuffle;
            e.onChanged();
          },
        ),
        GxIconButton(
          traversalOrder: FocusSlots.nowPlayingPrevious,
          tooltip: tr('Previous'),
          iconSize: 36,
          icon: const GxDirectionalIcon(Icons.skip_previous),
          onPressed: e.previous,
        ),
        GxIconButton(
          traversalOrder: FocusSlots.nowPlayingPlayPause,
          tooltip: tr(e.playing ? 'Pause' : 'Play'),
          iconSize: 64,
          icon: Icon(
            e.playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
            color: accentText,
          ),
          onPressed: e.toggle,
        ),
        GxIconButton(
          traversalOrder: FocusSlots.nowPlayingNext,
          tooltip: tr('Next'),
          iconSize: 36,
          icon: const GxDirectionalIcon(Icons.skip_next),
          onPressed: e.next,
        ),
        GxIconButton(
          traversalOrder: FocusSlots.nowPlayingRepeat,
          tooltip: tr(switch (pl.repeat) {
            GxRepeat.off => 'Repeat off (R)',
            GxRepeat.all => 'Repeat all (R)',
            GxRepeat.one => 'Repeat one (R)',
          }),
          icon: Icon(
            pl.repeat == GxRepeat.one ? Icons.repeat_one : Icons.repeat,
            color: pl.repeat == GxRepeat.off ? pal.text : accentText,
          ),
          onPressed: () {
            pl.repeat = GxRepeat
                .values[(pl.repeat.index + 1) % GxRepeat.values.length];
            e.onChanged();
          },
        ),
      ],
    );
  }
}
