import 'equalizer.dart';
import 'playlist.dart';
import 'strings.dart';

/// Visual theme choice.
enum GxThemeMode { modern, classic, ocean, sunset, forest, light }

/// ReplayGain mode (volume normalisation from file tags).
enum GxReplayGain { off, track, album }

/// Everything that survives an app restart. Pure Dart, unit tested;
/// [StateStore] handles the file I/O.
class GxPlayerState {
  List<String> tracks = [];
  int? index;
  bool shuffle = false;
  GxRepeat repeat = GxRepeat.off;
  int positionMs = 0;
  double volume = 0.8;
  GxThemeMode theme = GxThemeMode.modern;

  /// Custom accent colour (0xAARRGGBB) or null for the theme's own.
  int? accent;
  bool showRemaining = false;

  /// Compact player: now playing, seek bar and transport only.
  bool mini = false;

  /// Windows: keep the system title bar instead of drawing the app's own.
  /// The app's frame is the default; this is the way back for anyone it does
  /// not suit, and it is saved because a window that changes shape on every
  /// launch would be worse than either choice.
  bool nativeTitleBar = false;
  GxLang lang = GxLang.en;

  /// Experimental loudness meter (needs a live audio probe).
  bool meter = false;

  /// The notification explanation has been shown and dismissed. Once it has,
  /// the app does not bring the subject up again on its own.
  bool notifNoticeShown = false;
  double speed = 1.0;
  GxReplayGain replayGain = GxReplayGain.off;
  final GxEq eq = GxEq();

  /// Saved positions (ms) for long tracks, keyed by path.
  Map<String, int> resume = {};

  /// The saved playlist this queue belongs to, if any. Edits to the queue are
  /// offered back to that playlist instead of silently forking a new one.
  String? playlistId;

  static const schemaVersion = 3;

  Map<String, dynamic> toJson() => {
    'version': schemaVersion,
    'tracks': tracks,
    'index': index,
    'shuffle': shuffle,
    'repeat': repeat.name,
    'positionMs': positionMs,
    'volume': volume,
    'theme': theme.name,
    'accent': accent,
    'showRemaining': showRemaining,
    'mini': mini,
    'nativeTitleBar': nativeTitleBar,
    'lang': lang.name,
    'meter': meter,
    'notifNoticeShown': notifNoticeShown,
    'speed': speed,
    'replayGain': replayGain.name,
    'eq': eq.toJson(),
    'resume': resume,
    'playlistId': playlistId,
  };

  /// Tolerant parse: any missing or malformed field falls back to default.
  static GxPlayerState fromJson(Map<String, dynamic> j) {
    final s = GxPlayerState();
    final t = j['tracks'];
    if (t is List) s.tracks = t.whereType<String>().toList();
    final i = j['index'];
    if (i is int && i >= 0 && i < s.tracks.length) s.index = i;
    s.shuffle = j['shuffle'] == true;
    s.repeat = GxRepeat.values.asNameMap()[j['repeat']] ?? GxRepeat.off;
    final pm = j['positionMs'];
    if (pm is int && pm >= 0) s.positionMs = pm;
    final v = j['volume'];
    if (v is num) s.volume = v.toDouble().clamp(0.0, 1.0).toDouble();
    s.theme = GxThemeMode.values.asNameMap()[j['theme']] ?? GxThemeMode.modern;
    final ac = j['accent'];
    if (ac is int) s.accent = ac & 0xFFFFFFFF | 0xFF000000;
    s.showRemaining = j['showRemaining'] == true;
    s.mini = j['mini'] == true;
    s.nativeTitleBar = j['nativeTitleBar'] == true;
    s.meter = j['meter'] == true;
    s.notifNoticeShown = j['notifNoticeShown'] == true;
    s.lang = GxLang.values.asNameMap()[j['lang']] ?? GxLang.en;
    final sp = j['speed'];
    if (sp is num) s.speed = sp.toDouble().clamp(0.5, 2.0).toDouble();
    s.replayGain =
        GxReplayGain.values.asNameMap()[j['replayGain']] ?? GxReplayGain.off;
    final r = j['resume'];
    if (r is Map) {
      for (final en in r.entries) {
        if (en.key is String && en.value is int && (en.value as int) > 0) {
          s.resume[en.key as String] = en.value as int;
        }
      }
    }
    final pid = j['playlistId'];
    if (pid is String && pid.isNotEmpty) s.playlistId = pid;
    final e = j['eq'];
    if (e is Map<String, dynamic>) s.eq.loadJson(e);
    return s;
  }
}
