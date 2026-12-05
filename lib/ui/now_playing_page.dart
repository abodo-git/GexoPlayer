import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/strings.dart';

import '../core/audio_engine.dart';
import '../core/cover_color.dart';
import '../core/lyrics.dart';
import '../core/library.dart';
import 'playlist_picker.dart';
import '../core/playlist.dart';
import '../core/track.dart';
import 'bidi_text.dart';
import 'theme.dart';

/// Full-screen now playing: big cover, accent colour from the art,
/// synced lyrics (.lrc next to the file) and transport.
class NowPlayingPage extends StatefulWidget {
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
  static const _lineH = 38.0;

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

  String _fmt(Duration d) {
    final m = d.inMinutes, s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: pal.material().copyWith(
        colorScheme: pal.material().colorScheme.copyWith(
          primary: accentText,
          secondary: accentText,
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            tr('Now playing'),
            style: TextStyle(color: pal.text, fontSize: 14),
          ),
        ),
        body: ListenableBuilder(
          listenable: widget.changes,
          builder: (_, _) => _body(),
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
          UserText(
            t?.title ?? 'Nothing playing',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: pal.text,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (t?.artist != null || t?.album != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: UserText(
                [
                  if (t?.artist != null) t!.artist!,
                  if (t?.album != null) t!.album!,
                ].join('  \u2022  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: pal.text.withValues(alpha: 0.65),
                  fontSize: 13,
                ),
              ),
            ),
          if (widget.library != null && t != null) _trackActions(t),
          const SizedBox(height: 8),
          Expanded(child: _lyricsView()),
          _seek(),
          _transport(e),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _trackActions(GxTrack t) {
    final fav = widget.library!.favorites.contains(t.path);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: tr(fav ? 'Remove favorite' : 'Add favorite'),
          visualDensity: VisualDensity.compact,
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
        IconButton(
          key: const ValueKey('np-add-to-playlist'),
          tooltip: tr('Add to playlist'),
          visualDensity: VisualDensity.compact,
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

  Widget _cover(GxTrack? t) {
    final size =
        MediaQuery.sizeOf(context).shortestSide.clamp(160.0, 300.0) * 0.8;
    return Container(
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
              color: pal.text.withValues(alpha: 0.3),
            ),
    );
  }

  Widget _lyricsView() {
    final l = _lyrics;
    if (l == null) {
      return Center(
        child: Text(
          tr('No lyrics found\n(add a .lrc file next to the track)'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: pal.text.withValues(alpha: 0.4),
            fontSize: 12,
          ),
        ),
      );
    }
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.position,
      builder: (_, pos, _) {
        final cur = l.indexAt(pos);
        if (cur != _lastLine && l.synced) {
          _lastLine = cur;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!_scroll.hasClients) return;
            final target =
                (cur * _lineH - _scroll.position.viewportDimension / 2 + _lineH)
                    .clamp(0.0, _scroll.position.maxScrollExtent);
            _scroll.animateTo(
              target,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          });
        }
        return ListView.builder(
          controller: _scroll,
          itemExtent: _lineH,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: l.lines.length,
          itemBuilder: (_, i) {
            final on = i == cur;
            return InkWell(
              onTap: l.synced
                  ? () => widget.engine.seek(l.lines[i].time)
                  : null,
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
                    color: on
                        ? accentText
                        : pal.text.withValues(alpha: l.synced ? 0.5 : 0.8),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _seek() {
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.position,
      builder: (_, pos, _) => ValueListenableBuilder<Duration>(
        valueListenable: widget.duration,
        builder: (_, dur, _) {
          final max = dur.inMilliseconds == 0 ? 1 : dur.inMilliseconds;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                Slider(
                  value: pos.inMilliseconds.clamp(0, max).toDouble(),
                  max: max.toDouble(),
                  onChanged: (v) =>
                      widget.engine.seek(Duration(milliseconds: v.toInt())),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _fmt(pos),
                      style: TextStyle(
                        color: pal.text.withValues(alpha: 0.7),
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      _fmt(dur),
                      style: TextStyle(
                        color: pal.text.withValues(alpha: 0.7),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _transport(AudioEngine e) {
    final pl = e.playlist;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: tr('Shuffle'),
          icon: Icon(Icons.shuffle, color: pl.shuffle ? accentText : pal.text),
          onPressed: () {
            pl.shuffle = !pl.shuffle;
            e.onChanged();
          },
        ),
        IconButton(
          tooltip: tr('Previous'),
          iconSize: 36,
          icon: const Icon(Icons.skip_previous),
          onPressed: e.previous,
        ),
        IconButton(
          tooltip: tr(e.playing ? 'Pause' : 'Play'),
          iconSize: 64,
          icon: Icon(
            e.playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
            color: accentText,
          ),
          onPressed: e.toggle,
        ),
        IconButton(
          tooltip: tr('Next'),
          iconSize: 36,
          icon: const Icon(Icons.skip_next),
          onPressed: e.next,
        ),
        IconButton(
          tooltip: tr('Repeat'),
          icon: Icon(
            pl.repeat == GxRepeat.one ? Icons.repeat_one : Icons.repeat,
            color: pl.repeat == GxRepeat.off ? pal.text : accentText,
          ),
          onPressed: () {
            pl.repeat =
                GxRepeat.values[(pl.repeat.index + 1) % GxRepeat.values.length];
            e.onChanged();
          },
        ),
      ],
    );
  }
}
