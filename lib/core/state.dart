import 'equalizer.dart';
import 'playlist.dart';
import 'strings.dart';

/// Visual theme choice.
enum GxThemeMode { modern, classic, ocean, sunset, forest, light }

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

  /// ReplayGain: level each track from the gain in its own tags.
  ///
  /// Off by default and saved, because the feature was withdrawn once for
  /// doing nothing while every test passed. Until it has been measured on a
  /// device, nobody should meet it switched on.
  bool replayGain = false;

  /// Windows: keep the system title bar instead of drawing the app's own.
  /// The app's frame is the default; this is the way back for anyone it does
  /// not suit, and it is saved because a window that changes shape on every
  /// launch would be worse than either choice.
  bool nativeTitleBar = false;
  GxLang lang = GxLang.en;

  /// The notification explanation has been shown and dismissed. Once it has,
  /// the app does not bring the subject up again on its own.
  bool notifNoticeShown = false;
  double speed = 1.0;

  /// The fade at each end of a track, in ms. Zero is off, and off is the
  /// default: the fade is a taste, not a repair, and gapless playback is what
  /// most tracks want.
  int fadeMs = 0;
  final GxEq eq = GxEq();

  /// Saved positions (ms) for long tracks, keyed by path.
  Map<String, int> resume = {};

  /// Windows: the app opens in the tray instead of in front of the person.
  /// The flag the runner takes does the same thing for one launch; this is the
  /// setting, so it survives the next one.
  bool startInTray = false;

  /// The speed every file opens at. The chip beside the seek bar still changes
  /// the speed of the track being heard; this is what the next one opens with.
  double defaultSpeed = 1.0;

  /// The queue a fresh start gets. Saved, because a default nobody can keep is
  /// a default that has to be chosen again every evening.
  GxRepeat defaultRepeat = GxRepeat.off;
  bool defaultShuffle = false;

  /// How big the list's text is drawn, as a factor. One is the size the rest of
  /// the app uses; the two either side are for a person who reads the queue
  /// from further away or wants more rows in the same window.
  double listFontScale = 1.0;

  /// How far the skip buttons jump, in seconds. Zero is off, and off is the
  /// default: two buttons that move the playhead by a number nobody chose are
  /// two buttons that look like they might do anything.
  int skipSeconds = 0;

  /// Open each file where it was left. Off by default: a player that jumps
  /// into the middle of a track nobody has heard is a surprise, and the
  /// long-track rule already covers what people actually resume.
  bool resumePosition = false;

  /// The queue's hand order, as paths, and the sort that was on it. They are
  /// the queue's own, so they are saved beside the tracks: a restart that came
  /// back sorted by artist with the arrangement gone would be the defect he
  /// reported, one launch later.
  List<String> manualOrder = [];
  String? sort;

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
    'replayGain': replayGain,
    'mini': mini,
    'nativeTitleBar': nativeTitleBar,
    'lang': lang.name,
    'notifNoticeShown': notifNoticeShown,
    'speed': speed,
    'fadeMs': fadeMs,
    'eq': eq.toJson(),
    'resume': resume,
    'playlistId': playlistId,
    'manualOrder': manualOrder,
    'sort': sort,
    'startInTray': startInTray,
    'defaultSpeed': defaultSpeed,
    'defaultRepeat': defaultRepeat.name,
    'defaultShuffle': defaultShuffle,
    'resumePosition': resumePosition,
    'skipSeconds': skipSeconds,
    'listFontScale': listFontScale,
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
    s.replayGain = j['replayGain'] == true;
    s.mini = j['mini'] == true;
    s.nativeTitleBar = j['nativeTitleBar'] == true;
    s.notifNoticeShown = j['notifNoticeShown'] == true;
    s.lang = GxLang.values.asNameMap()[j['lang']] ?? GxLang.en;
    final sp = j['speed'];
    if (sp is num) s.speed = sp.toDouble().clamp(0.5, 2.0).toDouble();
    final fm = j['fadeMs'];
    if (fm is int && fm >= 0) s.fadeMs = fm.clamp(0, 15000);
    final r = j['resume'];
    if (r is Map) {
      for (final en in r.entries) {
        if (en.key is String && en.value is int && (en.value as int) > 0) {
          s.resume[en.key as String] = en.value as int;
        }
      }
    }
    s.startInTray = j['startInTray'] == true;
    final ds = j['defaultSpeed'];
    if (ds is num) s.defaultSpeed = ds.toDouble().clamp(0.5, 2.0).toDouble();
    s.defaultRepeat =
        GxRepeat.values.asNameMap()[j['defaultRepeat']] ?? GxRepeat.off;
    s.defaultShuffle = j['defaultShuffle'] == true;
    s.resumePosition = j['resumePosition'] == true;
    final lf = j['listFontScale'];
    if (lf is num) {
      s.listFontScale =
          const [0.9, 1.0, 1.15].contains(lf.toDouble()) ? lf.toDouble() : 1.0;
    }
    final sk = j['skipSeconds'];
    if (sk is int) s.skipSeconds = const [0, 5, 10, 15, 30].contains(sk) ? sk : 0;
    final mo = j['manualOrder'];
    if (mo is List) s.manualOrder = mo.whereType<String>().toList();
    final so = j['sort'];
    if (so is String) s.sort = so;
    final pid = j['playlistId'];
    if (pid is String && pid.isNotEmpty) s.playlistId = pid;
    final e = j['eq'];
    if (e is Map<String, dynamic>) s.eq.loadJson(e);
    return s;
  }
}
