import 'dart:async';
import 'dart:math' as math;

import '../core/app_log.dart';
import '../core/async_guard.dart';
import '../core/folder_pick.dart';
import '../core/metadata.dart';
import '../core/strings.dart';
import '../core/tag_overrides.dart';

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/audio_engine.dart';
import '../core/play_count.dart';
import '../core/frame.dart';
import '../core/audio_focus.dart';
import '../core/backend.dart';
import '../core/library.dart';
import '../core/media_keys.dart';
import '../core/media_session.dart';
import '../core/notification_permission.dart';
import 'bidi_text.dart';
import 'about_dialog.dart';
import 'cover_cache.dart';
import 'empty_state.dart';
import 'library_page.dart';
import 'now_playing_page.dart';

import 'package:path_provider/path_provider.dart';

import '../core/m3u.dart';
import '../core/playlist.dart';
import 'playlist_picker.dart';
import 'shortcuts_sheet.dart';
import '../core/saved_playlist.dart';
import '../core/state.dart';
import '../core/state_store.dart';
import '../core/track.dart';
import '../core/tray.dart';
import 'eq_sheet.dart';
import 'drag_area.dart';
import 'window_mode.dart';
import 'seek_slider.dart';
import 'name_fit.dart';
import 'theme.dart';
import 'gx_button.dart';
import '../core/text_fold.dart';
import '../core/hit_list.dart';
import 'focus_ring.dart';

/// A playlist row's path folded once, keyed by the path, for a row the library
/// no longer has. Rows the library knows are matched on the entry's own folded
/// text, so the picker folds nothing per keystroke.
final GxFoldCache _pathFolds = GxFoldCache();

bool _rowMatches(GxEntry? entry, String path, String q) =>
    (entry?.folded ?? _pathFolds.of(path)).contains(q);

/// What the page gives the queue and the strip, given the room it has.
///
/// The whole of the rule, as arithmetic rather than as a picture: the queue's
/// floor is reserved first, then the strip is offered the whole block, then the
/// tap row, and if neither fits it is not drawn. Top level and pure so its cases
/// can hand it a body one pixel short of a row without needing a window the app
/// cannot be - the window manager holds the app to 360x480, so a render-level
/// case of that state would be asserting something that cannot happen.
({bool full, bool tapRow}) gxQueueShare({
  required double room,
  required double queueFloor,
  required double stripFloor,
  required double stripTapFloor,
}) {
  final stripRoom = room - queueFloor;
  if (stripRoom >= stripFloor) return (full: true, tapRow: false);
  if (stripRoom >= stripTapFloor) return (full: false, tapRow: true);
  return (full: false, tapRow: false);
}

class PlayerPage extends StatefulWidget {
  /// Inject a backend (tests, screenshots) and turn persistence off.
  final AudioBackend? backend;
  final bool persist;
  final GxThemeMode? initialTheme;

  /// Pre-filled playlist for tests and screenshots (skips the file pickers).
  final List<GxTrack>? initialTracks;
  final GxLibrary? initialLibrary;

  /// Where the library is saved. Defaults to the app's support folder; a test
  /// injects one to watch what reaches disk without turning all persistence on.
  final GxLibraryStore? libraryStore;

  /// Where the queue snapshot is saved. Same reason.
  final StateStore? stateStore;

  /// OS media session (notification, lock screen, headset buttons).
  final MediaSessionPort? sessionPort;

  /// The phone's own audio events - a call, the headphones coming out. Null in
  /// tests and on desktop, where there is no such thing to listen to.
  final AudioFocusSource? audioFocus;

  /// The notification permission, asked for at the first start of playback.
  /// Null where there is nothing to ask (desktop, tests).
  final NotificationPermissionPort? notificationPermission;

  /// The tray icon, on a desktop that has one. Null everywhere else, and the
  /// page then behaves exactly as it did before.
  final GxTrayController? tray;

  /// The window, when the app draws its own title bar. Null on every platform
  /// that keeps the native one, and the page then draws no caption at all.
  final FramePort? frame;

  /// The frame the window came up with, which the settings can change later.
  final GxFrameMode frameMode;

  /// Files passed on the command line / "Open with": play them now.
  final List<String> launchFiles;

  /// Where the tag edits are stored. Null means the app's own location, which
  /// is the only thing the shipped build ever passes; a test injects a path it
  /// controls, and the fallback is the platform directory rather than anything
  /// pointing at a user file.
  final File? tagsFile;

  /// Whether a track's file is checked before it is opened. Null means the
  /// app's own rule: check when the real backend is the one playing. A test sets
  /// it to true with a fake backend to reach the skip the app does without
  /// waiting for an error.
  final bool? checkFiles;

  /// Asks the platform for files to add. Same reason as the folder picker: a
  /// test passes its own so the path a person takes can be driven.
  final Future<List<String>> Function()? pickFiles;

  /// Asks the platform for a folder to scan. A constructor argument for the
  /// same reason as the tag write below: a test passes its own so the scan's
  /// sentences can be read off the screen, and the app passes nothing and gets
  /// the real picker.
  final Future<GxFolderPick?> Function()? pickFolder;

  /// How the tag edits are written. It is a constructor argument rather than a
  /// static override so there is nothing on the shipping class that can be
  /// called to replace file IO: a test passes its own, the app passes nothing
  /// and gets the real write.
  final Future<String?> Function(File file)? saveTags;
  const PlayerPage({
    super.key,
    this.backend,
    this.persist = true,
    this.initialTheme,
    this.initialTracks,
    this.initialLibrary,
    this.libraryStore,
    this.stateStore,
    this.sessionPort,
    this.audioFocus,
    this.notificationPermission,
    this.tray,
    this.frame,
    this.frameMode = GxFrameMode.native,
    this.launchFiles = const [],
    this.tagsFile,
    this.saveTags,
    this.pickFolder,
    this.checkFiles,
    this.pickFiles,
  });
  /// A test can take the confirm away, so the case that proves cancelling
  /// leaves the queue intact has something to fail against. It sits on the
  /// widget rather than the state because the test reaches it from outside,
  /// and the state class is private.
  @visibleForTesting
  static bool debugClearConfirm = true;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with WidgetsBindingObserver {
  late final AudioEngine engine = AudioEngine(
    backend: widget.backend,
    checkFiles: widget.checkFiles ?? widget.backend == null,
    onChanged: () {
      if (mounted) setState(() {});
      _tick.value++;
      _binder?.sync();
      final t = widget.tray;
      if (t != null) gxUnawaited(t.refresh(), 'TRAY menu refresh');
      _reportPlaybackError();
      _syncMissingMarks();
      _syncWindowTitle();
    },
  );
  GxSessionBinder? _binder;

  /// Media keys decide through the rules layer, so the in-app keys and any OS
  /// adapter that ever lands answer a key the same way.
  late final GxMediaKeyRouter _mediaKeys = GxMediaKeyRouter(engine);
  GxAudioFocus? _focus;
  late final GxNotificationAsk? _notifAsk = widget.notificationPermission ==
          null
      ? null
      : GxNotificationAsk(widget.notificationPermission!);
  bool _notifNoticeShown = false;
  StreamSubscription<bool>? _playSub;

  /// The page's own two subscriptions to the engine. They are cancelled in
  /// dispose, before the notifiers they write to: a position tick that lands
  /// after the page is gone used to write a disposed ValueNotifier, which is an
  /// assertion in debug and nothing at all in release - the shape of defect
  /// that reaches a person as "sometimes it crashes when I close it".
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  final ValueNotifier<int> _tick = ValueNotifier(0);
  final ValueNotifier<Duration> _posN = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _durN = ValueNotifier(Duration.zero);
  final TextEditingController _searchCtl = gxTextController();
  final FocusNode _searchFocus = FocusNode();
  final FocusNode _rootFocus = FocusNode();

  /// The queue is one Tab stop, and its own node is the one that holds focus -
  /// forwards and backwards. The rows never take focus: the cursor is an int.
  /// Handing focus to a row was tried and it trapped Shift-Tab inside the list,
  /// because a focused node the traversal policy has excluded is where the two
  /// directions stop agreeing.
  final FocusNode _queueFocus = FocusNode(debugLabel: 'gx-queue');
  final Map<String, FocusNode> _rowTabNodes = {};
  final Map<String, MenuController> _rowMenus = {};
  int _queueAt = 0;
  bool _searching = false;
  String _query = '';

  /// Where the playing row sits in the queue list. Until now the list had no
  /// controller, so a track change left the listener looking at rows that had
  /// stopped playing.
  final ScrollController _queueScroll = ScrollController();
  int? _revealedIndex;
  bool _revealQueued = false;

  /// False while the user's hands are on the queue: the reveal waits for him
  /// to stop rather than pulling the list out from under him.
  bool _scrollQuiet = true;
  Timer? _quietTimer;

  /// The first queue row, so the pitch can be measured from what was drawn
  /// rather than declared. A declared 40 was right at the default text size and
  /// wrong at a large one: at 2x a row is 55, and the reveal that centres the
  /// playing row was computed against a pitch that no longer existed.
  final GlobalKey _firstQueueRow = GlobalKey();

  /// The height of a queue row as drawn. Falls back to the declared 44 only
  /// before the first frame has laid a row out.
  ///
  /// 44 rather than the 40 this used to say, because the row itself now carries
  /// a 44 floor: a dense compact tile drew 40, and 40 is under the smallest a
  /// thumb target may be. The fallback and the row agree, which is what the
  /// pitch test asks.
  double get _queueRowHeight {
    final box = _firstQueueRow.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) return box.size.height;
    return 44;
  }

  /// The pitch the reveal used, for the test that asks whether it matches what
  /// was drawn.
  @visibleForTesting
  double get queuePitchForTest => _queueRowHeight;

  /// The same cover pipeline the album grid reads through, so a queue row and
  /// an album tile share one read and one cache.
  final GxCoverCache _coverCache = GxCoverCache();
  final Set<String> _artPending = {};

  /// Multi-select for bulk queue edits. Keyed by track, not index, so a
  /// reorder cannot move the selection onto another track.
  final Set<GxTrack> _sel = {};
  bool _selecting = false;
  late final StateStore _store = widget.stateStore ?? StateStore();
  late GxLibrary library = widget.initialLibrary ?? GxLibrary();
  late final GxLibraryStore _libStore =
      widget.libraryStore ??
      GxLibraryStore(() async {
        final dir = await getApplicationSupportDirectory();
        return File(p.join(dir.path, 'gexoplayer_library.json'));
      });

  /// The library is written when the app persists, or when a store was handed
  /// in on purpose.
  bool get _savesLibrary => widget.persist || widget.libraryStore != null;

  /// The library load started at launch. The queue restore waits on it: the
  /// saved queue is a list of paths, and the index is the only thing that
  /// knows how long those files are, so restoring the queue before the index
  /// is in memory rebuilds it blind.
  Future<GxLibrary>? _libLoad;
  Timer? _libSaveTimer;
  Future<File> _tagsFile() async {
    final injected = widget.tagsFile;
    if (injected != null) return injected;
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'gexoplayer_tags.json'));
  }

  Future<void> _loadTagEdits() async {
    if (!widget.persist) return;
    GxTagOverrides.instance = await GxTagOverrides.load(await _tagsFile());
    for (final t in engine.playlist.tracks) {
      GxTagOverrides.instance.applyTo(t);
    }
    if (mounted) setState(() {});
  }

  Future<void> _editTags(int i) => _editTagsFor(engine.playlist.tracks[i]);

  /// The tag editor for one track, wherever it was opened from.
  Future<void> _editTagsFor(GxTrack t) async {
    final cur = GxTagOverrides.instance.of(t.path);
    final ctl = {
      'title': gxTextController(t.title),
      'artist': gxTextController(t.artist ?? ''),
      'album': gxTextController(t.album ?? ''),
      'genre': gxTextController(t.genre ?? ''),
      'year': gxTextController(t.year?.toString() ?? ''),
      'track': gxTextController(t.trackNumber?.toString() ?? ''),
    };
    final labels = {
      'title': 'Title',
      'artist': 'Artist',
      'album': 'Album',
      'genre': 'Genre',
      'year': 'Year',
      'track': 'Track number',
    };
    // The dialog stays open while the save is being decided: a change that
    // did not reach the disk must not be presented as if it had.
    String? saveError;
    while (true) {
    if (!mounted) return;
    final action = await showGxDialog<String>(
      context: context,
      palette: palette,
      builder: (ctx) => Directionality(
        textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: GxDialogFrame(
          palette: palette,
          // Pinned: with the keyboard up the fields scroll, and the line that
          // says which track Save writes to used to scroll off the top with
          // them - leaving a clipped field label where it had been.
          pinnedTitle: true,
          // The title names the track, because Save writes to the track this
          // dialog was opened for and nothing else on screen says which one that
          // is. The name is the only answer to "which file am I about to edit",
          // and it is the difference between editing the track you meant and
          // editing the one next to it.
          title: Text(
            tr('Edit tags: {}').replaceFirst('{}', t.title),
            key: const ValueKey('tag-dialog-title'),
          ),
          body: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (n, k) in ctl.keys.indexed)
                GxFocusSlot(
                  slot: FocusSlots.tagField(n),
                  child: TextField(
                  key: ValueKey('tag-$k'),
                  controller: ctl[k],
                  style: TextStyle(color: palette.text),
                  decoration: InputDecoration(labelText: tr(labels[k]!)),
                )),
              const SizedBox(height: 8),
              Text(
                tr('Saved in GexoPlayer only; the audio file is not changed.'),
                style: TextStyle(
                  color: palette.quietText,
                  fontSize: 11,
                ),
              ),
              if (saveError != null) ...[
                const SizedBox(height: 8),
                Text(
                  tr('Could not save the tags'),
                  key: const ValueKey('tag-save-error'),
                  style: TextStyle(
                    color: Colors.amber.shade700,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          )),
          actions: [
            if (cur != null)
              GxFocusSlot(
                slot: FocusSlots.tagReset,
                child: TextButton(
                key: const ValueKey('tag-reset'),
                onPressed: () => Navigator.pop(ctx, 'reset'),
                child: Text(tr('Reset to file tags')),
              )),
            GxFocusSlot(
              slot: FocusSlots.tagCancel,
              child: TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Cancel')),
            )),
            GxFocusSlot(
              slot: FocusSlots.tagSave,
              child: TextButton(
              key: const ValueKey('tag-save'),
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: Text(tr('Save')),
            )),
          ],
        ),
      ),
    );
    String? v(String k) {
      final x = ctl[k]!.text.trim();
      return x.isEmpty ? null : x;
    }

    if (action == 'save') {
      GxTagOverrides.instance.set(
        t.path,
        GxTagEdit(
          title: v('title'),
          artist: v('artist'),
          album: v('album'),
          genre: v('genre'),
          year: int.tryParse(v('year') ?? ''),
          trackNumber: int.tryParse(v('track') ?? ''),
        ),
      );
      GxTagOverrides.instance.applyTo(t);
      library.applyEdit(t.path, GxTagOverrides.instance.of(t.path));
      _libChanged();
    } else if (action == 'reset') {
      // Everything the reset replaces, so the undo restores the track whole
      // rather than the handful of fields the dialog showed.
      final prev = GxTagOverrides.instance.of(t.path);
      GxTagOverrides.instance.clear(t.path);
      t.metaLoaded = false;
      // Offered before the file is read back: the undo does not depend on how
      // long the read takes, and waiting for it would leave the reset silent
      // whenever a file is slow or missing.
      if (prev != null && mounted) {
        gxToast(
          context,
          gxActionSnackBar(
            context,
            content: Text(tr('Tags reset to the file')),
            action: SnackBarAction(
              label: tr('Undo'),
              onPressed: () {
                GxTagOverrides.instance.set(t.path, prev);
                GxTagOverrides.instance.applyTo(t);
                library.applyEdit(t.path, prev);
                _libChanged();
                if (mounted) setState(() {});
                // The same seam the editor uses: an injected tags file is a
                // request to exercise the write.
                if (widget.persist || widget.tagsFile != null) {
                  gxUnawaited(
                    _tagsFile().then((f) async {
                      final save = widget.saveTags ?? GxTagOverrides.instance.save;
                      final err = await save(f);
                      // save() reports a failed write by returning the error
                      // rather than throwing, so awaiting it and dropping the
                      // value is how this undo lost edits with nothing said.
                      if (err != null) throw StateError(err);
                    }),
                    'TAGS save (undo of a reset)',
                    onFailed: (_) =>
                        _notice(tr('Your tag edits could not be saved')),
                  );
                }
              },
            ),
          ),
        );
      }
      await GxMetadata.load(t);
    } else {
      return;
    }
    // An injected tags file is a request to exercise the write: the page's own
    // path comes from the platform, so a test that wants the failure path has
    // no other way in.
    if (widget.persist || widget.tagsFile != null) {
      final tags = await _tagsFile();
      final save = widget.saveTags ?? GxTagOverrides.instance.save;
      final err = await save(tags);
      if (err != null) {
        // Put the track back to what is actually stored, say so in the dialog
        // the person is still in, and let them try again or cancel.
        GxTagOverrides.instance.set(t.path, cur ?? const GxTagEdit());
        GxTagOverrides.instance.applyTo(t);
        library.applyEdit(t.path, GxTagOverrides.instance.of(t.path));
        _libChanged();
        saveError = err;
        if (mounted) setState(() {});
        continue;
      }
    }
    break;
    }
    if (mounted) setState(() {});
  }

  /// Set when the saved queue or library could not be read. The banner says
  /// so, names the file that was kept, and offers the two ways out.
  bool _loadFailed = false;

  /// True only when the saved queue is the thing that could not be read: the
  /// decorative blocks give way for that, not for a library file alone.
  bool _queueUnreadable = false;
  String? _asidePath;

  /// True from an edit until the library has been written. A flush with
  /// nothing dirty writes nothing.
  bool _libDirty = false;

  /// How many edits this session has made, and what the count was when the
  /// running load started. A load that lands after the count moved is older
  /// than what is on screen, and replacing the session's copy with it would
  /// throw those edits away. Counted rather than read off [_libDirty] because a
  /// flush clears that flag while the edit itself is still the newer state.
  int _libEdits = 0;
  int _libEditsAtLoad = 0;
  bool _snapDirty = false;

  /// Write what is pending now. Android can kill a backgrounded app without
  /// running dispose, so leaving the foreground must not wait for the debounce.
  /// Idempotent: a clean state writes nothing, and a state that is not ready
  /// (still restoring) writes nothing rather than a partial one.
  void _flushNow() {
    if (_savesLibrary && _libDirty) {
      _libSaveTimer?.cancel();
      _writeLibrary();
    }
    if (widget.persist && _snapDirty) {
      _saveTimer?.cancel();
      _snapDirty = false;
      _writeSnapshot();
    }
  }

  /// The saved library, or the session's own copy when the live file cannot be
  /// touched: a load that never finished must not cost him the session too.
  void _writeLibrary() {
    if (!_savesLibrary) return;
    if (_libStore.open) {
      // Pending only until the bytes land: _saveLibrary puts the flag back when
      // they do not.
      _libDirty = false;
      // _saveLibrary shows the notice when a save fails.
      unawaited(_saveLibrary());
    } else if (_loadFailed) {
      _libDirty = false;
      // saveRecovery logs its own failure; the live file is the record.
      unawaited(_libStore.saveRecovery(library));
    } else {
      // The gate is holding, so nothing was attempted and the edit is still
      // only in memory. This used to be cleared before the write was known to
      // happen, and a write refused while a load was in flight was never
      // retried: the edit was then on screen and on the disk nowhere. Keeping
      // it pending is what lets the load's own completion write it out.
      _libDirty = true;
    }
  }

  /// Save the library and say so when it does not land.
  ///
  /// A library that fails to write loses playlists, tags and ratings at the
  /// next launch, and the person has no way to tell it apart from the app
  /// having kept them. The notice is shown once per failing streak rather than
  /// on every debounce, because a notice that appears every second is the same
  /// as no notice at all.
  /// One line on screen, in the same shape as the library save notice. Used
  /// only where the person pressed something and it did not happen.
  /// Take the rows whose files are gone out of the queue.
  ///
  /// Only ever from a tap: the queue is the person's, and this is the one place
  /// the app offers to tidy it. What is left is what can play, and if that is
  /// nothing the queue is empty and says so.
  void _dropMissingFromQueue() {
    final gone = engine.playlist.tracks.where((t) => t.missing).toList();
    if (gone.isEmpty) return;
    setState(() {
      for (final t in gone) {
        engine.playlist.removeAt(engine.playlist.tracks.indexOf(t));
      }
    });
    engine.onChanged();
    _persistSoon();
    _notice(
      trRemovedUnplayable(gone.length),
    );
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _saveLibrary() async {
    final result = await _libStore.save(library);
    if (result == GxSaveResult.saved) {
      _libSaveNoticeShown = false;
      return;
    }
    // The bytes did not land, so the edit is in memory only: pending again, and
    // the next flush or lifecycle change tries it once more.
    _libDirty = true;
    // A refused write was never attempted - routine while a load is holding
    // the gate - so it is not something to put on screen. Only a write that
    // tried and failed is.
    if (result == GxSaveResult.refused) return;
    if (!mounted || _libSaveNoticeShown) return;
    _libSaveNoticeShown = true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Your library could not be saved'))),
    );
  }

  void _writeSnapshot() {
    if (!widget.persist) return;
    if (_store.open) {
      // A save that does not land is said once per streak: the settings on
      // screen are not the ones that will come back, and a person is entitled
      // to know that before they close the app. The next success re-arms it.
      unawaited(_store.save(_snapshot()).then((_) {
        _stateSaveFailed = false;
      }).catchError((Object e) {
        if (_stateSaveFailed) return;
        _stateSaveFailed = true;
        _notice(tr('Your settings could not be saved'));
      }));
    } else if (_loadFailed) {
      // saveRecovery logs its own failure; the live file is the record.
    unawaited(_store.saveRecovery(_snapshot()));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // inactive arrives first and detached is not guaranteed, so all three.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _flushNow();
    }
  }

  void _libChanged() {
    if (!_savesLibrary) return;
    _libEdits++;
    _libDirty = true;
    _libSaveTimer?.cancel();
    _libSaveTimer = Timer(
      const Duration(seconds: 1),
      _writeLibrary,
    );
  }

  Duration pos = Duration.zero, dur = Duration.zero;
  GxThemeMode themeMode = GxThemeMode.modern;
  int? accentColor;
  /// The window shape in force. Mini and full are the two that exist as
  /// layouts today; medium is the narrow tall column, which is the layout the
  /// app already draws below 1000 wide.
  GxWindowMode _mode = GxWindowMode.full;
  bool get mini => _mode == GxWindowMode.mini;
  bool showRemaining = false;

  /// ReplayGain: level each track from the gain in its own tags. Off by
  /// default, and saved, because the feature was withdrawn once for doing
  /// nothing while every test passed. Nothing switches it on but a person.
  bool replayGain = false;

  /// A failed settings save has been reported this streak, so the next
  /// debounce does not say it again.
  bool _stateSaveFailed = false;

  /// A failed library save has been reported this streak, so the next debounce
  /// does not say it again.
  bool _libSaveNoticeShown = false;

  /// The language this page is showing.
  ///
  /// GxL10n.lang is process-wide and the widgets read it, but the saved state
  /// is this page's, so the page keeps its own copy and writes the global from
  /// it. The other direction - the snapshot reading the global - meant a
  /// dispose that fired after anything else reset the global saved that value
  /// instead of the one the user chose. Today nothing else writes it; that is a
  /// property of the current callers, not of the code.
  GxLang _lang = GxL10n.lang;

  /// The fade at each end of a track, in ms. Off unless someone chooses it.
  int fadeMs = 0;

  /// Off, and two to eight seconds: a fade longer than that turns a queue into
  /// a series of swells, and shorter than two is not heard as a fade at all.
  static const List<int> fadeChoices = [0, 2000, 4000, 6000, 8000];

  /// The speeds a file may open at. The same five the chip offers.
  static const List<double> defaultSpeedChoices = [0.75, 1.0, 1.25, 1.5, 2.0];

  /// The steps the skip buttons offer. Off, then four a person can tell apart.
  static const List<int> skipChoices = [0, 5, 10, 15, 30];

  /// The three sizes the list may be drawn at, as factors of the app's own.
  static const List<double> listFontChoices = [0.9, 1.0, 1.15];

  /// The frame on the window now, and the saved choice behind it.
  late GxFrameMode _frameMode = widget.frameMode;
  bool _nativeTitleBar = false;

  /// The settings that shape the next launch rather than this one: where the
  /// window opens, at what speed, in which repeat and shuffle, and whether a
  /// file opens where it was left. Each of them is applied the moment it is
  /// chosen as well as saved, so the switch is never a promise about later.
  bool startInTray = false;

  /// Whether the header had room for the quick add on the last build. The
  /// three-dot menu asks, because it carries the same two flows whenever the
  /// button is not drawn: one clear way to add, never none and never two.
  bool _quickAddInHeader = true;

  /// The colours the tray menu was last told about. The menu is drawn by the
  /// runner, so it has to be told again whenever the theme or the accent
  /// changes - and only then: a channel call on every frame is a call nobody
  /// needs.
  GxTrayLook? _trayLook;
  double defaultSpeed = 1.0;
  GxRepeat defaultRepeat = GxRepeat.off;
  bool defaultShuffle = false;
  bool resumePosition = false;
  int skipSeconds = 0;
  double listFontScale = 1.0;
  bool _restored = false;

  Timer? _saveTimer;
  Timer? _posTimer;

  /// Stall detection: a file that opens and then stops delivering position
  /// while the engine still says it is playing.
  ///
  /// Counted in position events rather than compared against a clock, so the
  /// check is the same in a test as on a machine: two consecutive one-second
  /// checks with no position event between them means two seconds of silence,
  /// and mpv emits several events a second, so that is not a slow tick - it is
  /// a stall.
  int _posEvents = 0;
  int _posEventsAtLastCheck = 0;
  int _quietChecks = 0;
  bool _stalled = false;
  Timer? _stallTimer;

  GxPalette get palette => paletteFor(themeMode, accent: accentColor);

  @override
  void initState() {
    super.initState();
    // A quit from the X or the tray stops the music before the window goes.
    widget.tray?.beforeQuit = _beforeQuit;
    super.initState();
    gxUnawaited(
      _loadTagEdits(),
      'TAGS load',
      onFailed: (_) => _notice(tr('Your tag edits could not be loaded')),
    );
    _posSub = engine.position.listen((d) {
      if (!mounted) return;
      _posN.value = d;
      _posEvents++;
      setState(() => pos = d);
    });
    _durSub = engine.duration.listen((d) {
      if (!mounted) return;
      _durN.value = d;
      setState(() => dur = d);
    });
    if (widget.sessionPort != null) {
      _binder = GxSessionBinder(engine, widget.sessionPort!);
    }
    final tray = widget.tray;
    if (tray != null) {
      tray.attach(engine);
      _trayLook = _lookFor(palette);
      tray.setLook(_trayLook!);
      // Nothing to report: a tray icon that does not start leaves the window
    // and its menu exactly as they were, and there is nobody to act on it.
    unawaited(tray.start());
    }
    _playSub = engine.backend.playingStream.listen((playing) {
      if (playing) _askForNotifications();
    });
    if (widget.audioFocus != null) {
      _focus = GxAudioFocus(
        source: widget.audioFocus!,
        isPlaying: () => engine.playing,
        // The engine only has a toggle, which is what pause and resume are
        // when the rules have already checked the state they are called in.
        pause: engine.toggle,
        resume: engine.toggle,
      )..attach();
    }
    // A play is not a start: see docs/PLAY_COUNTS.md. The rule and the wiring
    // live in play_count.dart so they can be tested without a widget.
    bindPlayCounting(engine, () => library, _plays, onChanged: _libChanged);
    // A length read from a file goes into the index as well. The index is what
    // the playlist editor, the album lengths and every list outside the player
    // read, and only a scan ever wrote to it - so the player knew 56:46:16 and
    // the editor for the same queue showed 0:00.
    engine.onDurationLearned = (t) {
      if (library.noteDuration(t.path, t.duration?.inMilliseconds)) {
        _libChanged();
      }
    };
    WidgetsBinding.instance.addObserver(this);
    engine.onSkipRunEnded = _reportSkip;
    if (widget.persist) {
      _libEditsAtLoad = _libEdits;
      _libLoad = _libStore.load();
      _libLoad!.then((l) {
        if (!mounted) return;
        // The search text is folded lazily, once, and at fifty thousand tracks
        // that fold is about 116 ms - measured - which used to land on the
        // first keystroke. After the frame it costs the same work on an idle
        // turn, and the first search then costs what every later one does.
        WidgetsBinding.instance
            .addPostFrameCallback((_) => library.warmSearch());
        // A load that lands after the person has edited must not throw the edit
        // away: the session's copy is the newer one, the same rule the recovery
        // file follows when a load fails. The write then catches the file up
        // with what is on screen.
        final keepSession = _libEdits != _libEditsAtLoad;
        setState(() {
          if (!keepSession) library = l;
          if (_libStore.loadError != null) {
            _loadFailed = true;
            _asidePath = _libStore.asidePath ?? _asidePath;
          }
        });
        if (keepSession) _flushNow();
      });
    }
    if (widget.initialTheme != null) themeMode = widget.initialTheme!;
    _posTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _persistSoon(),
    );
    _stallTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final playing = engine.playing;
      if (!playing) {
        _quietChecks = 0;
        _posEventsAtLastCheck = _posEvents;
        if (_stalled) setState(() => _stalled = false);
        return;
      }
      if (_posEvents == _posEventsAtLastCheck) {
        _quietChecks++;
      } else {
        _quietChecks = 0;
        _posEventsAtLastCheck = _posEvents;
      }
      // Two checks with nothing in between: two seconds of a player that says
      // it is playing and is not moving.
      final stalled = _quietChecks >= 2;
      if (stalled != _stalled) {
        setState(() => _stalled = stalled);
        // write() is the log; it swallows its own failure.
        unawaited(GxAppLog.write(
          stalled
              ? 'STALL the position stopped moving while the engine said it was '
                  'playing, after $_posEvents position events'
              : 'STALL the position moved again after a stall',
        ));
      }
    });
    if (widget.persist) {
      _restore();
    } else if (widget.initialTracks != null) {
      engine.playlist.add(widget.initialTracks!);
      // A queue handed in at construction is not a change the engine signals,
      // so the caption is set here as well as on every signal.
      _syncWindowTitle();
    }
  }

  /// Whether the saved queue is different from the one on screen.
  bool _savedQueueDiffers(GxPlayerState s) {
    final live = engine.playlist.tracks.map((t) => t.path).toList();
    if (live.isEmpty) return false;
    if (s.tracks.length != live.length) return true;
    for (var i = 0; i < live.length; i++) {
      if (s.tracks[i] != live[i]) return true;
    }
    return false;
  }

  Future<void> _restore({bool askAboutQueue = false}) async {
    _store.hold('restoring');
    try {
      final s = await _store.load();
      if (!mounted) return;
      // Retry means "try that again", not "discard what I built since it
      // failed". The queue is the collateral: the saved state replaces it, so a
      // queue the person made after the failure is asked about first. Settings
      // and the library are what the saved state is for, and go through.
      if (askAboutQueue && _savedQueueDiffers(s)) {
        final replace = await showGxDialog<bool>(
          context: context,
          palette: palette,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Replace the queue you have now?')),
            content: Text(
              tr(
                'The saved file has a different queue. Loading it replaces the '
                'one on screen, and this session\'s queue is not saved '
                'anywhere else.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(tr('Keep mine')),
              ),
              FilledButton(
                key: const ValueKey('retry-replace-queue'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(tr('Replace it')),
              ),
            ],
          ),
        );
        if (replace != true) {
          _store.release('restoring');
      _syncWindowTitle();
          if (mounted) setState(() => _loadFailed = false);
          _notice(tr('Kept the queue you have now.'));
          return;
        }
      }
      themeMode = s.theme;
      accentColor = s.accent;
      _mode = s.mini ? GxWindowMode.mini : GxWindowMode.full;
      // Nothing to report: a floor the window did not take changes no state,
    // and the next mode change sets it again.
    unawaited(widget.frame?.setMinimumSize(_mode.minimumSize) ??
          Future<void>.value());
      _lang = s.lang;
      GxL10n.lang = _lang;
      showRemaining = s.showRemaining;
      replayGain = s.replayGain;
      gxUnawaited(engine.setReplayGain(replayGain), 'REPLAYGAIN setting');
      fadeMs = s.fadeMs;
      gxUnawaited(engine.setTrackFade(Duration(milliseconds: s.fadeMs)),
          'FADE setting');
      _nativeTitleBar = s.nativeTitleBar;
      startInTray = s.startInTray;
      defaultSpeed = s.defaultSpeed;
      defaultRepeat = s.defaultRepeat;
      defaultShuffle = s.defaultShuffle;
      resumePosition = s.resumePosition;
      skipSeconds = s.skipSeconds;
      listFontScale = s.listFontScale;
      // The default speed is the one every file opens at, so it outranks the
      // speed the chip was left on. A file that is already playing is left
      // alone: this is a default, not a correction.
      engine.resumeFloor =
          resumePosition ? Duration.zero : AudioEngine.resumeMinLength;
      if (defaultSpeed != 1.0) {
        gxUnawaited(engine.setSpeed(defaultSpeed), 'DEFAULT speed');
      }
      _notifNoticeShown = s.notifNoticeShown;
      _playlistId = s.playlistId;
      // Wait for the index before rebuilding the queue: a track the index
      // knows comes back with its tags and its length, one it does not know
      // comes back as a path and nothing else.
      if (_savesLibrary) {
        final pending = _libLoad;
        if (pending != null) {
          final l = await pending;
          // Same rule as the load handler: an edit already made outranks the
          // bytes the load started with.
          if (mounted && _libEdits == _libEditsAtLoad) library = l;
        }
      }
      await engine.restore(
        s,
        resumeAt: Duration(milliseconds: s.positionMs),
        resolve: (path) =>
            library.entries[path]?.toTrack() ?? GxTrack.fromPath(path),
      );
      if (!mounted) return;
      // A fresh start has no queue of its own, so it takes the defaults he
      // chose. A restored queue keeps the mode it was left in: those are two
      // different questions, and the saved queue is the answer to the other
      // one.
      if (engine.playlist.tracks.isEmpty) {
        engine.playlist
          ..shuffle = defaultShuffle
          ..repeat = defaultRepeat;
      }
      // What the restored queue actually knows, in one line: the length of a
      // queue rebuilt from paths is the thing that went wrong, and a number
      // here beats a screenshot of the header.
      final restored = engine.playlist.tracks;
      unawaited(GxAppLog.write(
        'RESTORE queue=${restored.length} '
        'fromIndex=${restored.where((t) => t.metaLoaded).length} '
        'withDuration=${restored.where((t) => t.duration != null).length}',
      ));
      // Nothing has opened a file yet, so the queue has come back drawn as it
      // was the last time it played. Look at the disk, without playing anything
      // and without waiting for the answer: a row whose file went while the
      // window was closed is marked rather than offered as playable and skipped
      // the moment play is pressed. Not awaited, because a queue on a network
      // path answers slowly and the window must not open late for it.
      unawaited(engine.markMissingFiles().then((n) {
        unawaited(GxAppLog.write(
          'RESTORE notOnDisk=$n of ${restored.length}',
        ));
        // The index learns from _syncMissingMarks, which runs on the engine's
        // own change signal: the launch's marks reach the library's rows and
        // every playlist's count the same way a mark found during playback
        // does, so there is one place that writes them and no second copy.
      }));
      _store.release('restoring');
      // A file that existed but could not be read is a load failure even
      // though the restore itself went through: without the banner an empty
      // queue looks exactly like the data being gone.
      final unreadable = _store.loadError;
      setState(() {
        _restored = true;
        _loadFailed = unreadable != null;
        _queueUnreadable = unreadable != null;
        _asidePath = _store.asidePath;
      });
      if (unreadable != null) {
        // The banner offers the log's path as the one thing to send. A reason
        // that only reached debugPrint is a reason that is not in that file, so
        // the person would send an empty answer.
        gxUnawaited(GxAppLog.write('LOAD problem: $unreadable'),
            'LOAD problem line');
      }
    } catch (e) {
      // The hold stays: while the saved state is unknown, the live files are
      // not this session's to overwrite.
      // Same rule as the line above: this is the reason behind the banner, and
      // the banner sends the person to the log.
      gxUnawaited(GxAppLog.write('RESTORE failed: $e'), 'RESTORE failure line');
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _queueUnreadable = true;
        _asidePath = _store.asidePath ?? _asidePath;
      });
      return;
    }
    if (widget.launchFiles.isNotEmpty) {
      await engine.replaceAndPlay(
        widget.launchFiles.map(GxTrack.fromPath).toList(),
        0,
      );
      _persistSoon();
    }
  }

  /// Try the load again. The gate opens only if it really succeeds.
  ///
  /// The banner stays up while the retry runs: clearing it first made it blink
  /// out and back on a file that is still unreadable, which reads as the button
  /// having done nothing. It comes down when the load reports success.
  Future<void> _retryRestore() async {
    final wasFailing = _loadFailed;
    if (_savesLibrary) {
      final editsAtLoad = _libEdits;
      final l = await _libStore.load();
      if (!mounted) return;
      // An edit made while the retry was reading is the newer state: it stays,
      // and the flush after this writes it.
      final keepSession = _libEdits != editsAtLoad;
      setState(() {
        if (!keepSession) library = l;
        if (_libStore.loadError != null) {
          _loadFailed = true;
          _asidePath = _libStore.asidePath ?? _asidePath;
        }
      });
      if (keepSession) _flushNow();
    }
    if (widget.persist) await _restore(askAboutQueue: true);
    if (!mounted) return;
    setState(() {});
    // A second failure is news: the person pressed the button and the banner
    // is still there, and the words have to say the try happened.
    if (wasFailing && _loadFailed) {
      _notice(tr('Still could not read it. The copy that was kept is still '
          'there.'));
    }
  }

  /// Start from nothing, on purpose. The files that could not be read stay on
  /// disk, so this is a choice he makes, not one a throw makes for him.
  Future<void> _startFresh() async {
    final ok = await showGxDialog<bool>(
      context: context,
      palette: palette,
      builder: (ctx) => GxDialogFrame(
        palette: palette,
        title: Text(tr('Start fresh')),
        body: Text(
          tr('The queue and the library start empty. The saved file that could not be read stays on disk.'),
          style: TextStyle(color: palette.text.withValues(alpha: 0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('load-start-fresh-confirm'),
            style: dangerFilledStyle(palette),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Start fresh')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _store.release('restoring');
    setState(() {
      _loadFailed = false;
      _queueUnreadable = false;
      _asidePath = null;
      _restored = true;
    });
    _libDirty = true;
    _snapDirty = true;
    _flushNow();
  }

  /// The aside file's name on one line: the part before the last dash flexes
  /// and ellipsizes, the milliseconds stay whole.
  Widget _asideName(String path) {
    final name = p.basename(path);
    final cut = name.lastIndexOf('-');
    final head = cut > 0 ? name.substring(0, cut) : name;
    final tail = cut > 0 ? name.substring(cut) : '';
    final style = TextStyle(
      color: palette.text.withValues(alpha: 0.8),
      fontSize: 12,
    );
    // A file name is a Latin token: laid out left to right even inside an
    // Arabic line, or the milliseconds render before the name they belong to.
    return Directionality(
      textDirection: TextDirection.ltr,
      // The prefix takes whatever is left after the suffix, so the milliseconds
      // stay whole and the row does not overflow. Checked where it can be
      // checked: load_failure_test renders this row at the narrowest width the
      // window mode allows, with a name long enough that the prefix has to
      // ellipsize, and fails if the suffix is clipped or the row overflows. The
      // claim is about that width because the window cannot be narrower - below
      // the suffix's own width the tail would win the space and the row would
      // overflow by construction, which is why the floor is the bound.
      child: Row(
        children: [
          Flexible(
            child: Text(
              head,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          Text(tail, maxLines: 1, softWrap: false, style: style),
        ],
      ),
    );
  }

  /// Puts the log's path on the clipboard, which is what a person needs to
  /// send it. Nothing about the file is read or shown: the path is the whole
  /// answer, and the log can be large.
  Future<void> _copyLogPath() async {
    String path;
    try {
      path = (await GxAppLog.target()).path;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('LOG path unavailable: $e'));
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(tr('The log path is not available on this build')),
        ),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: path));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(tr('Copied the log path'))),
    );
  }

  Widget _loadBanner() {
    final aside = _asidePath;
    return Container(
      key: const ValueKey('load-banner'),
      width: double.infinity,
      margin: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 4),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: palette.panelBg,
        border: Border.all(color: palette.dangerText.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Your saved data could not be read'),
            style: TextStyle(
              color: palette.dangerText,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (aside != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('The saved file was kept as'),
                    style: TextStyle(
                      color: palette.text.withValues(alpha: 0.8),
                      fontSize: 12,
                    ),
                  ),
                  // The name on one line at every width, always ending in the
                  // milliseconds that tell one aside from another. Tapping it
                  // copies the whole path: thirty-odd characters will not be
                  // retyped from a phone screen.
                  InkWell(
                    key: const ValueKey('load-copy-aside'),
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: aside));
                      if (!mounted) return;
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        SnackBar(content: Text(tr('Copied the file name'))),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: palette.text.withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: 6),
                          Expanded(child: _asideName(aside)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          // Two Arabic labels do not fit side by side on a very narrow
          // screen: they wrap instead of running off the edge.
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                key: const ValueKey('load-retry'),
                onPressed: _retryRestore,
                child: Text(tr('Retry')),
              ),
              TextButton(
                key: const ValueKey('load-start-fresh'),
                onPressed: _startFresh,
                child: Text(tr('Start fresh')),
              ),
              // The banner is where someone asks "what happened to my data",
              // and the log is the only answer the app can give. The path is
              // not something to retype from a screen, so it is copied.
              TextButton(
                key: const ValueKey('load-copy-log'),
                onPressed: _copyLogPath,
                child: Text(tr('Copy the log path')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _libSaveTimer?.cancel();
    _binder?.dispose();
    _focus?.dispose();
    _playSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _tick.dispose();
    _posN.dispose();
    _durN.dispose();
    if (_savesLibrary) _writeLibrary();
    _posTimer?.cancel();
    _stallTimer?.cancel();
    _quietTimer?.cancel();
    _queueScroll.dispose();
    _searchCtl.dispose();
    _searchFocus.dispose();
    _rootFocus.dispose();
    if (widget.persist) _writeSnapshot();
    if (!_engineDisposed) engine.dispose();
    super.dispose();
  }

  GxPlayerState _snapshot() {
    final pl = engine.playlist;
    final s = GxPlayerState()
      ..tracks = pl.tracks.map((t) => t.path).toList()
      ..index = pl.index
      ..shuffle = pl.shuffle
      ..repeat = pl.repeat
      ..positionMs = pos.inMilliseconds
      ..volume = engine.volume
      ..speed = engine.speed
      ..theme = themeMode
      ..accent = accentColor
      ..mini = mini
      ..lang = _lang
      ..showRemaining = showRemaining
      ..replayGain = replayGain
      ..fadeMs = fadeMs
      ..nativeTitleBar = _nativeTitleBar
      ..startInTray = startInTray
      ..defaultSpeed = defaultSpeed
      ..defaultRepeat = defaultRepeat
      ..defaultShuffle = defaultShuffle
      ..resumePosition = resumePosition
      ..skipSeconds = skipSeconds
      ..listFontScale = listFontScale
      ..notifNoticeShown = _notifNoticeShown
      ..playlistId = _playlistId
      ..manualOrder = List.of(pl.manualOrder)
      ..sort = pl.sort?.name;
    engine.noteProgress();
    s.resume = Map.of(engine.resume);
    s.eq.copyFrom(engine.eq);
    return s;
  }

  /// What the window says it is playing.
  ///
  /// The taskbar is where a person looks when the window is behind something
  /// else, and it said the app's name whatever was playing. Written only when
  /// the words change: the engine signals on every position tick, and a title
  /// set ten times a second is a window manager call nobody needs.
  String _windowTitle = '';

  void _syncWindowTitle() {
    final frame = widget.frame;
    if (frame == null) return;
    final t = engine.playlist.current;
    final want = gxWindowTitle(
      title: t?.title,
      artist: t?.artist,
      app: 'GexoPlayer',
    );
    if (want == _windowTitle) return;
    _windowTitle = want;
    gxUnawaited(frame.setTitle(want), 'WINDOW title');
  }

  void _persistSoon() {
    // Not gated on the restore any more: when the restore failed the edits
    // still belong to this session, and _writeSnapshot sends them to the
    // recovery file instead of dropping them.
    if (!_restored && !_loadFailed) return;
    _snapDirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      _snapDirty = false;
      _writeSnapshot();
    });
  }

  // --- Library actions -----------------------------------------------------

  Future<void> _addFiles() async {
    final messenger = ScaffoldMessenger.of(context);
    final paths = widget.pickFiles != null
        ? await widget.pickFiles!()
        : (await FilePicker.pickFiles(type: FileType.audio))
              .map((f) => f.path)
              .whereType<String>()
              .toList();
    if (paths.isEmpty) return;
    final tracks = paths.map(GxTrack.fromPath).toList();
    if (tracks.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('No files selected'))));
      return;
    }
    await engine.addTracks(tracks);
    _persistSoon();
    // Opening an empty playlist and adding files means "fill this playlist":
    // without this the tracks land in the queue and the playlist stays empty,
    // and the only way to save them is a row inside another sheet.
    final p = _currentPlaylist;
    if (p != null && p.paths.isEmpty) {
      library.setPlaylistTracks(
        p.id,
        engine.playlist.tracks.map((t) => t.path),
      );
      _libChanged();
      setState(() {});
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${trTracks(tracks.length)} ${tr('added to')} "${p.name}"',
          ),
        ),
      );
    }
  }


  Future<void> _addFolder() async {
    final messenger = ScaffoldMessenger.of(context);
    // The same folder source the scan uses: one answer to "which folder" and
    // "what is in it", so a test can drive this route without a disk.
    GxFolderPick? picked;
    try {
      picked = await (widget.pickFolder ?? gxPickFolder)();
    } on GxFolderUnwalkable {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('That folder cannot be opened from here. '
            'Choose one on this device.'))),
      );
      return;
    }
    // Cancelled: nothing was chosen, so nothing was added and nothing is wrong.
    if (picked == null) return;
    final found = [for (final f in picked.files) GxTrack.fromPath(f)];
    if (found.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('No audio files found in that folder'))),
      );
      return;
    }
    found.sort((a, b) => a.path.compareTo(b.path));
    await engine.addTracks(found);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          trAddedFromFolder(found.length),
        ),
      ),
    );
    _persistSoon();
  }

  Future<void> _importM3u() async {
    final messenger = ScaffoldMessenger.of(context);
    final r = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8'],
    );
    if (r.isEmpty) return;
    final path = r.first.path;
    if (path == null) return;
    try {
      final bytes = await File(path).readAsBytes();
      final read = GxM3u.decodeBytes(bytes);
      if (!read.utf8) {
        // Not a failure: the file was read, in the reading its own letters
        // pointed at. The line names the file and the reading, so a name that
        // still looks wrong has an explanation somewhere.
        // l10n-exempt: a code page name in a log line, never drawn on screen.
        final reading = read.cp1256 ? 'cp1256' : 'latin-1';
        // write() is the log; it swallows its own failure.
        unawaited(GxAppLog.write('PLAYLIST $path is not UTF-8, read as '
            '$reading'));
      }
      final read2 = GxM3u.decodeReport(read.text, baseDir: p.dirname(path));
      final paths = read2.paths;
      if (paths.isEmpty) {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('That playlist file is empty'))),
        );
        return;
      }
      await engine.addTracks(paths.map(GxTrack.fromPath));
      var said = trImported(paths.length);
      if (read2.unreadable > 0) {
        // Seven of ten is not the whole file: the sentence names the lines it
        // could not use, or the person believes the playlist was imported.
        final lost = trUnreadableLines(read2.unreadable);
        said = '$said $lost';
      }
      messenger.showSnackBar(SnackBar(content: Text(said)));
      _persistSoon();
    } catch (e) {
      // write() is the log; it swallows its own failure. The sentence on screen
      // says the file could not be read; the log says why.
      gxUnawaited(GxAppLog.write('PLAYLIST $path could not be read: $e'),
          'PLAYLIST import');
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Could not read that playlist file'))),
      );
    }
  }

  Future<void> _exportM3u() async {
    final messenger = ScaffoldMessenger.of(context);
    final tracks = engine.playlist.tracks;
    if (tracks.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Playlist is empty'))));
      return;
    }
    try {
      final written = GxM3u.encodeReport(tracks);
      final bytes = Uint8List.fromList(utf8.encode(written.text));
      final out = await FilePicker.saveFile(
        dialogTitle: tr('Save playlist'),
        fileName: 'playlist.m3u',
        bytes: bytes,
      );
      if (out != null) {
        var said = tr('Playlist saved: {}').replaceFirst('{}', '$out');
        if (written.unwritable > 0) {
          // A file that goes out short and says nothing is the import defect
          // the other way round.
          final lost = trNotWritten(written.unwritable);
          said = '$said $lost';
          // write() is the log; it swallows its own failure.
          gxUnawaited(
              GxAppLog.write('PLAYLIST export left out '
                  '${written.unwritable} of ${tracks.length} tracks'),
              'PLAYLIST export');
        }
        messenger.showSnackBar(SnackBar(content: Text(said)));
      }
    } catch (e) {
      gxUnawaited(GxAppLog.write('PLAYLIST could not be saved: $e'),
          'PLAYLIST export');
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Could not save the playlist'))),
      );
    }
  }

  /// The media notification is the app's face on the lock screen, and on
  /// Android 13 it does not appear until the permission is allowed. The ask
  /// goes out when playback starts, because that is when the reason for it is
  /// on screen; a refusal gets one line saying what is missing, once, and the
  /// choice is his.
  void _askForNotifications() {
    if (!mounted) return;
    final ask = _notifAsk;
    if (ask == null || ask.asked) return;
    gxUnawaited(
      ask.maybeAsk().then((refused) {
        if (!mounted || !refused || _notifNoticeShown) return;
        final messenger = ScaffoldMessenger.of(context);
        messenger
            .showSnackBar(
              SnackBar(
                key: const ValueKey('notif-notice'),
                content: Text(
                  tr(
                    'Lock-screen controls need the notification permission. '
                    'Turn it on in Settings.',
                  ),
                ),
                duration: const Duration(seconds: 8),
                action: SnackBarAction(
                  label: tr('Got it'),
                  onPressed: () => messenger.hideCurrentSnackBar(),
                ),
              ),
            )
            .closed
            .then((_) {
          if (!mounted) return;
          _notifNoticeShown = true;
          if (widget.persist) _persistSoon();
        });
      }),
      'NOTIF ask',
    );
  }

  Future<void> _clearPlaylistConfirmed() async {
    if (!PlayerPage.debugClearConfirm) {
      _clearPlaylist();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('clear-confirm'),
        title: Text(tr('Clear playlist')),
        content: Text(
          tr('Every track leaves the queue. You can undo this once.'),
        ),
        actions: [
          TextButton(
            key: const ValueKey('clear-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            key: const ValueKey('clear-yes'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: palette.dangerText),
            child: Text(tr('Clear')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _clearPlaylist();
  }

  void _clearPlaylist() {
    final messenger = ScaffoldMessenger.of(context);
    final pl = engine.playlist;
    final old = List<GxTrack>.of(pl.tracks);
    final oldIndex = pl.index;
    gxUnawaited(engine.clearPlaylist().then((_) => _persistSoon()),
        'QUEUE clear');
    setState(() {});
    messenger.showSnackBar(
      gxActionSnackBar(
        context,
        content: Text(tr('Playlist cleared')),
        action: SnackBarAction(
          label: tr('Undo'),
          onPressed: () {
            setState(() {
              pl.add(old);
              pl.index = oldIndex;
            });
            _persistSoon();
          },
        ),
      ),
    );
  }

  void _removeAt(int i) {
    final pl = engine.playlist;
    if (i < 0 || i >= pl.tracks.length) return;
    final t = pl.tracks[i];
    final at = i;
    final messenger = ScaffoldMessenger.of(context);
    gxUnawaited(engine.removeTrack(i).then((_) => _persistSoon()),
        'QUEUE remove one');
    setState(() {});
    messenger.showSnackBar(
      gxActionSnackBar(
        context,
        // The other removal toast names its object; this one did not.
        content: Text(tr('Removed "{}"').replaceFirst('{}', t.title)),
        action: SnackBarAction(
          label: tr('Undo'),
          onPressed: () {
            setState(() {
              pl.insert(at.clamp(0, pl.tracks.length), t);
            });
            _persistSoon();
          },
        ),
      ),
    );
  }

  void _toggleSel(GxTrack t) {
    setState(() {
      if (!_sel.remove(t)) _sel.add(t);
    });
  }

  void _startSelect(GxTrack? t) {
    setState(() {
      _selecting = true;
      if (t != null) _sel.add(t);
    });
  }

  void _exitSelect() {
    setState(() {
      _selecting = false;
      _sel.clear();
    });
  }

  /// Remove every selected track in one go, with one undo that puts them all
  /// back where they were.
  void _removeSelected() {
    final pl = engine.playlist;
    if (_sel.isEmpty) return;
    final idx = <int>[];
    final saved = <int, GxTrack>{};
    for (var i = 0; i < pl.tracks.length; i++) {
      if (_sel.contains(pl.tracks[i])) {
        idx.add(i);
        saved[i] = pl.tracks[i];
      }
    }
    if (idx.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final n = idx.length;
    gxUnawaited(engine.removeTracks(idx).then((_) => _persistSoon()),
        'QUEUE remove many');
    _exitSelect();
    messenger.showSnackBar(
      gxActionSnackBar(
        context,
        content: Text('$n ${tr('removed')}'),
        action: SnackBarAction(
          label: tr('Undo'),
          onPressed: () {
            setState(() {
              final keys = saved.keys.toList()..sort();
              for (final k in keys) {
                pl.insert(k.clamp(0, pl.tracks.length), saved[k]!);
              }
            });
            _persistSoon();
          },
        ),
      ),
    );
  }

  void _moveSelectedTop() {
    final pl = engine.playlist;
    if (_sel.isEmpty) return;
    final picked = [
      for (final t in pl.tracks)
        if (_sel.contains(t)) t,
    ];
    setState(() {
      pl.tracks.removeWhere(_sel.contains);
      pl.tracks.insertAll(0, picked);
      final cur = pl.current;
      pl.index = cur == null ? null : pl.tracks.indexOf(cur);
    });
    _persistSoon();
  }

  /// Keyboard reorder: move the playing track up or down the list.
  void _moveCurrent(int delta) {
    final pl = engine.playlist;
    final i = pl.index;
    if (i == null) return;
    final ok = delta < 0 ? pl.moveUp(i) : pl.moveDown(i);
    if (!ok) return;
    setState(() {});
    _persistSoon();
  }

  // --- Appearance ------------------------------------------------------------

  /// The last playback failure the interface has already said out loud.
  String? _reportedError;

  /// A track that will not play stops the player and says so. It is not a
  /// missing file, so nothing about the queue is marked.
  /// The queue's own marks, carried into the index.
  ///
  /// The row the engine marked and the count the library shows have to be the
  /// same fact, or the two disagree until a rescan. This looks at the track
  /// that just changed hands - not at the queue, which can be forty thousand
  /// rows - and only writes when the flag actually changes.
  final Set<String> _flagged = {};

  /// Write the queue's marks into the index.
  ///
  /// Every track in the queue, not just the current one and the last one walked
  /// past. The index is what the library's rows and every playlist's missing
  /// count are drawn from, and a track marked in the queue that the index never
  /// hears about is a row that says it can play in one place and not in the
  /// other - the fault this pass has closed five times. Guarded by the engine's
  /// own version so a position tick does not walk a forty thousand track queue.
  int _missingSeen = 0;

  void _syncMissingMarks() {
    if (_missingSeen == engine.missingVersion) return;
    _missingSeen = engine.missingVersion;
    var changed = false;
    for (final t in engine.playlist.tracks) {
      final want = t.missing;
      if (want == _flagged.contains(t.path)) continue;
      want ? _flagged.add(t.path) : _flagged.remove(t.path);
      library.noteMissing(t.path, missing: want);
      changed = true;
    }
    if (changed) _persistSoon();
  }

  /// The play counter for the track that is playing. One per page, because a
  /// play belongs to the session, not to a widget rebuild.
  final GxPlayCounter _plays = GxPlayCounter();

  /// The queue walked past tracks because their files are not there.
  ///
  /// Skipping is right - a missing file must not stop the music - but this is
  /// the screen most people are on, and it used to say nothing at all: the queue
  /// moved on and only the row's strike said anything. The engine calls this
  /// once per run, so one run is one line, and the line counts the run: a
  /// playlist that opens with five missing files is five tracks, not the first
  /// one and a silence.
  void _reportSkip(int skipped, GxTrack? first, bool exhausted) {
    if (skipped <= 0) return;
    if (exhausted) {
      // Nothing played. "Skipped" is the word for a queue that walked past a
      // track and carried on; this one stopped, and a sentence describing a
      // skip that never happened leaves the person at a wall with no
      // explanation of the wall. The wall gets the one action it has: the rows
      // cannot play, and the app offers to take them out - from a tap, never on
      // its own, because the queue is the person's.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        gxActionSnackBar(
          context,
          content: Text(
            trNoneCanPlay(skipped),
          ),
          action: SnackBarAction(
            label: tr('Remove them'),
            onPressed: _dropMissingFromQueue,
          ),
        ),
      );
      return;
    }
    _notice(
      skipped == 1
          ? tr('Skipped «{}»: the file is not where the library says it is.')
                .replaceFirst('{}', first?.title ?? '')
          : trSkippedMissing(skipped),
    );
  }

  void _reportPlaybackError() {
    final err = engine.playbackError;
    if (err == null || err == _reportedError) return;
    _reportedError = err;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(tr('Could not play this track'))),
      );
    });
  }

  /// What a quit has to do before the window goes: stop the music, and save
  /// what there is to save.
  Future<void> _beforeQuit() async {
    if (engine.playing) await engine.toggle();
    // Saved and waited for, because the exit after this is immediate: a write
    // left in flight would be cut off by it, and losing the queue to make the
    // close fast is not a trade worth making. One small file, timed with the
    // rest of this phase so a slow disk shows up as a number rather than as a
    // mystery.
    if (widget.persist) {
      try {
        await _store.save(_snapshot());
      } catch (_) {
        // Nothing on the way out may stop the exit itself.
      }
    }
    _persistSoon();
    // The engine's teardown is the one candidate for a slow exit that nothing
    // else can time: it normally runs inside the window's own teardown, where
    // the process is already going. Here it is timed and written down, and the
    // number is the answer to whether the audio device owns the seconds.
    final watch = Stopwatch()..start();
    try {
      await engine.dispose();
    } catch (_) {
      // Nothing on the way out may stop the exit itself.
    }
    watch.stop();
    _engineDisposed = true;
    GxAppLog.writeSync('QUIT audio engine ${watch.elapsedMilliseconds} ms');
  }

  /// Set once the quit path has torn the engine down, so dispose() does not do
  /// it a second time on the way out.
  bool _engineDisposed = false;

  /// Switch frames without a restart.
  ///
  /// The window manager reports which frame it actually put on, so a refusal
  /// shows as the native bar rather than as a caption bar drawn over a window
  /// that still has its own.
  Future<void> _setNativeTitleBar(bool native) async {
    final f = widget.frame;
    if (f == null) return;
    final mode = await f.applyMode(
      native ? GxFrameMode.native : GxFrameMode.custom,
    );
    if (mounted) setState(() => _frameMode = mode);
  }

  void _settings() {
    showGxSheet<void>(
      context: context,
      palette: palette,
      // The body is a plain scroll view, so it swallows a drag: without a
      // handle there is nothing to pull the sheet down by, and the panel is
      // taller than the window it opens in once it carries every setting.
      showDragHandle: true,
      // Tall enough that most of the panel is in view at once, with the top of
      // the window left as the scrim a person taps to close it: a sheet at the
      // window's full height has no outside left to tap.
      isScrollControlled: true,
      backgroundColor: palette.panelBg,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void apply(VoidCallback f) {
            setState(f);
            setSheet(() {});
            _persistSoon();
          }

          return Directionality(
            textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
              ),
              child: Material(
              color: palette.panelBg,
              child: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Language'),
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final l in GxLang.values)
                            ChoiceChip(
                              key: ValueKey('lang-${l.name}'),
                              label: Text(
                                // l10n-exempt: a language is named in itself.
                                l == GxLang.en ? 'English' : 'العربية',
                                style: TextStyle(color: palette.text),
                              ),
                              backgroundColor: palette.panelBg,
                              selectedColor: palette.playlistSelectedBg,
                              // The check is the only thing saying which one
                              // is chosen, so it has to read on the disc it
                              // sits on. Flutter's default draws it in the
                              // scheme's on-colour, which measured 2.56:1 on
                              // this disc: black on purple.
                              checkmarkColor: GxPalette.onColor(
                                palette.playlistSelectedBg,
                              ),
                              selected: _lang == l,
                              onSelected: (_) => apply(() {
                                _lang = l;
                                GxL10n.lang = _lang;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SwitchListTile(
                        key: const ValueKey('show-remaining'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr('Show remaining time'),
                          style: TextStyle(color: palette.text),
                        ),
                        value: showRemaining,
                        onChanged: (v) => apply(() => showRemaining = v),
                      ),
                      SwitchListTile(
                        key: const ValueKey('replay-gain'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr('ReplayGain (from the file tags)'),
                          style: TextStyle(color: palette.text),
                        ),
                        value: replayGain,
                        onChanged: (v) {
                          apply(() => replayGain = v);
                          // The engine applies or drops the gain at once; a
                          // switch that only took effect on the next track
                          // would look broken on the track it was pressed on.
                          gxUnawaited(engine.setReplayGain(v),
                              'REPLAYGAIN switch');
                        },
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tr('Track fade'),
                        style: TextStyle(color: palette.text),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final ms in fadeChoices)
                            ChoiceChip(
                              key: ValueKey('fade-$ms'),
                              label: Text(
                                ms == 0
                                    ? tr('Off')
                                    : tr('{} s').replaceFirst(
                                        '{}',
                                        '${ms ~/ 1000}',
                                      ),
                                style: TextStyle(color: palette.text),
                              ),
                              backgroundColor: palette.panelBg,
                              selectedColor: palette.playlistSelectedBg,
                              checkmarkColor: GxPalette.onColor(
                                palette.playlistSelectedBg,
                              ),
                              selected: fadeMs == ms,
                              onSelected: (_) => apply(() {
                                fadeMs = ms;
                                // The engine owns the envelope; the page only
                                // says how long it is. Nothing downstream
                                // re-derives it from the position.
                                unawaited(
                                  engine.setTrackFade(
                                    Duration(milliseconds: ms),
                                  ),
                                );
                              }),
                            ),
                        ],
                      ),
                      // Only where the app draws its own bar, which is where
                      // the choice exists at all.
                      if (widget.frame != null)
                        SwitchListTile(
                          key: const ValueKey('native-title-bar'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tr('System title bar'),
                            style: TextStyle(color: palette.text),
                          ),
                          subtitle: Text(
                            tr(
                              "Use the Windows title bar instead of the app's own",
                            ),
                            style: TextStyle(
                              color: palette.quietText,
                              fontSize: 11,
                            ),
                          ),
                          value: _nativeTitleBar,
                          onChanged: (v) => apply(() {
                            _nativeTitleBar = v;
                            // Nothing to report: the frame keeps the style it had, and the setting
    // is applied again on the next launch.
    unawaited(_setNativeTitleBar(v));
                          }),
                        ),
                      // The tray, as a switch. The row that used to sit here
                      // told a person to add --start-hidden to a shortcut by
                      // hand, which is not a setting: it did nothing on its
                      // own, and the flag it named was the runner's. The app
                      // has a real tray - it hides to it and comes back from
                      // it - so this is the setting, and the launch reads it.
                      if (widget.frame != null)
                        SwitchListTile(
                          key: const ValueKey('start-in-tray'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tr('Open in the tray'),
                            style: TextStyle(color: palette.text),
                          ),
                          subtitle: Text(
                            tr(
                              'The window starts hidden, and the tray icon '
                              'brings it back',
                            ),
                            style: TextStyle(
                              color: palette.quietText,
                              fontSize: 11,
                            ),
                          ),
                          value: startInTray,
                          onChanged: (v) => apply(() => startInTray = v),
                        ),
                      // Every file opens at this speed. The chip under the seek
                      // bar still changes the track being heard; this is what
                      // the next one opens with, and the two are not the same
                      // question.
                      Text(
                        tr('Default speed'),
                        style: TextStyle(color: palette.text),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final v in defaultSpeedChoices)
                            ChoiceChip(
                              key: ValueKey('default-speed-$v'),
                              label: Text(
                                _speedLabel(v),
                                style: TextStyle(color: palette.text),
                              ),
                              backgroundColor: palette.panelBg,
                              selectedColor: palette.playlistSelectedBg,
                              checkmarkColor: GxPalette.onColor(
                                palette.playlistSelectedBg,
                              ),
                              selected: defaultSpeed == v,
                              onSelected: (_) => apply(() {
                                defaultSpeed = v;
                                // The track being heard takes it too: a default
                                // that only arrives with the next file looks
                                // like a setting that did nothing.
                                gxUnawaited(engine.setSpeed(v), 'DEFAULT speed');
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr('Skip duration'),
                        style: TextStyle(color: palette.text),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final sec in skipChoices)
                            ChoiceChip(
                              key: ValueKey('skip-$sec'),
                              label: Text(
                                sec == 0
                                    ? tr('Off')
                                    : tr('{} s').replaceFirst('{}', '$sec'),
                                style: TextStyle(color: palette.text),
                              ),
                              backgroundColor: palette.panelBg,
                              selectedColor: palette.playlistSelectedBg,
                              checkmarkColor: GxPalette.onColor(
                                palette.playlistSelectedBg,
                              ),
                              selected: skipSeconds == sec,
                              onSelected: (_) => apply(() => skipSeconds = sec),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        key: const ValueKey('resume-position'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr('Resume where you left off'),
                          style: TextStyle(color: palette.text),
                        ),
                        subtitle: Text(
                          tr(
                            'Each file opens at the point it was last left, '
                            'not only the long ones',
                          ),
                          style: TextStyle(
                            color: palette.quietText,
                            fontSize: 11,
                          ),
                        ),
                        value: resumePosition,
                        onChanged: (v) => apply(() {
                          resumePosition = v;
                          engine.resumeFloor = v
                              ? Duration.zero
                              : AudioEngine.resumeMinLength;
                        }),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr('Default repeat'),
                        style: TextStyle(color: palette.text),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final r in GxRepeat.values)
                            ChoiceChip(
                              key: ValueKey('default-repeat-${r.name}'),
                              label: Text(
                                tr(switch (r) {
                                  GxRepeat.off => 'Repeat off (R)',
                                  GxRepeat.all => 'Repeat all (R)',
                                  GxRepeat.one => 'Repeat one (R)',
                                }),
                                style: TextStyle(color: palette.text),
                              ),
                              backgroundColor: palette.panelBg,
                              selectedColor: palette.playlistSelectedBg,
                              checkmarkColor: GxPalette.onColor(
                                palette.playlistSelectedBg,
                              ),
                              selected: defaultRepeat == r,
                              onSelected: (_) => apply(() {
                                defaultRepeat = r;
                                engine.playlist.repeat = r;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr('List font size'),
                        style: TextStyle(color: palette.text),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final f in listFontChoices)
                            ChoiceChip(
                              key: ValueKey('list-font-$f'),
                              label: Text(
                                switch (f) {
                                  0.9 => tr('Small'),
                                  1.0 => tr('Normal'),
                                  _ => tr('Large'),
                                },
                                style: TextStyle(color: palette.text),
                              ),
                              backgroundColor: palette.panelBg,
                              selectedColor: palette.playlistSelectedBg,
                              checkmarkColor: GxPalette.onColor(
                                palette.playlistSelectedBg,
                              ),
                              selected: listFontScale == f,
                              onSelected: (_) => apply(() => listFontScale = f),
                            ),
                        ],
                      ),
                      SwitchListTile(
                        key: const ValueKey('default-shuffle'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr('Default shuffle'),
                          style: TextStyle(color: palette.text),
                        ),
                        value: defaultShuffle,
                        onChanged: (v) => apply(() {
                          defaultShuffle = v;
                          engine.playlist.shuffle = v;
                        }),
                      ),
                      const Divider(height: 24),
                      // Last, and drawn as the one row that takes things away:
                      // every other control in this sheet is a preference, and
                      // this one throws them all out. It asks first, and the
                      // question names what it does rather than saying "are you
                      // sure".
                      ListTile(
                        key: const ValueKey('reset-settings'),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.restart_alt,
                          size: 20,
                          color: palette.dangerText,
                        ),
                        title: Text(
                          tr('Reset all settings'),
                          style: TextStyle(color: palette.dangerText),
                        ),
                        subtitle: Text(
                          tr('Back to the app as it was installed. Your files, '
                              'playlists and queue are not touched.'),
                          style: TextStyle(
                            color: palette.quietText,
                            fontSize: 11,
                          ),
                        ),
                        onTap: () => _confirmResetSettings(apply),
                      ),
                    ],
                  ),
                ),
              ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// A colour swatch: a 32px circle with a 44px tap target around it.
  ///
  /// The circle is what the eye picks; the box is what the thumb has to hit. At
  /// 2x every other control in this sheet grows and the circle does not, so the
  /// target is held to the same 44 as the transport buttons and the library's
  /// favourite button, and the circle stays 32 and centred. Nothing is drawn in
  /// the extra space. Measured before this: every swatch was 32x32 at 1x and 2x
  /// in both languages.
  Widget _swatch({
    required Key key,
    required VoidCallback onTap,
    required Widget child,
  }) => GestureDetector(
    key: key,
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(
      width: 44,
      height: 44,
      child: Center(child: child),
    ),
  );

  void _appearance() {
    showGxSheet<void>(
      context: context,
      palette: palette,
      backgroundColor: palette.panelBg,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void apply(VoidCallback f) {
            setState(f);
            setSheet(() {});
            _persistSoon();
          }

          return Container(
            color: palette.panelBg,
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Theme'),
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in GxThemeMode.values)
                          ChoiceChip(
                            key: ValueKey('theme-${m.name}'),
                            label: Text(
                              tr(paletteFor(m).name),
                              style: TextStyle(color: palette.text),
                            ),
                            backgroundColor: palette.panelBg,
                            selectedColor: palette.playlistSelectedBg,
                            checkmarkColor: GxPalette.onColor(
                              palette.playlistSelectedBg,
                            ),
                            avatar: CircleAvatar(
                              backgroundColor: paletteFor(m).accent,
                              radius: 6,
                            ),
                            selected: themeMode == m,
                            onSelected: (_) => apply(() => themeMode = m),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr('Accent colour'),
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Spacing is zero because each swatch's own 44px tap box
                    // already leaves 12px of clear space around its 32px
                    // circle, which is the gap the circles had at 10.
                    Wrap(
                      spacing: 0,
                      runSpacing: 0,
                      children: [
                        _swatch(
                          key: const ValueKey('accent-default'),
                          onTap: () => apply(() => accentColor = null),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: accentColor == null
                                    ? palette.text
                                    : palette.border,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              Icons.auto_awesome,
                              size: 16,
                              color: palette.text,
                            ),
                          ),
                        ),
                        for (final c in accentChoices)
                          _swatch(
                            key: ValueKey('accent-$c'),
                            onTap: () => apply(() => accentColor = c),
                            // A ring alone on a 32px circle reads as an edge,
                            // not as "this one is chosen". The theme chips
                            // answer the same question with a check, so the
                            // swatches do too, in the tone that reads on the
                            // swatch's own colour.
                            child: Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: accentColor == c
                                      ? palette.text
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: accentColor == c
                                  ? Icon(
                                      Icons.check,
                                      size: 18,
                                      color: GxPalette.onColor(Color(c)),
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // --- Library ---------------------------------------------------------------

  Future<String?> _scanFolder() async {
    GxFolderPick? picked;
    try {
      picked = await (widget.pickFolder ?? gxPickFolder)();
    } on GxFolderUnwalkable {
      return tr('That folder cannot be opened from here. Choose one on this '
          'device.');
    }
    // Cancelled. The person chose nothing, so nothing went wrong and there is
    // nothing to say; a sentence here would report a failure that did not
    // happen.
    if (picked == null) return null;
    final dir = picked.path;
    try {
      // The source already walked the folder, so the scan does not walk it
      // again: the files it found are the answer to both halves of the one
      // question the person asked.
      final r = await library.scan(Directory(dir),
          listed: picked.files, listedError: picked.error);
      if (r.error == null) {
        // The scan looked at the disk; the queue did not. A file that came back
        // is on disk now and the queue still has it struck, and that older flag
        // would be written over the newer truth the next time anything in the
        // queue changed. The queue adopts what the scan found.
        engine.clearMarksWhere(library.isPresent);
        _libChanged();
      }
      return trScanReport(
        added: r.added,
        updated: r.updated,
        removed: r.removed,
        failed: r.failed,
        unreadable: r.unreadable,
        rootGone: r.rootGone,
        found: r.found,
        error: r.error,
      );
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('SCAN of "$dir" failed, that folder was not '
          'scanned: $e'));
      return tr('Could not scan that folder');
    }
  }

  void _openLibrary({GxSavedPlaylist? forPlaylist}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LibraryPage(
          library: library,
          palette: palette,
          // Opened from an empty playlist: carry it, so the destination is
          // answered before the first tap.
          targetPlaylist: forPlaylist,
          onScan: widget.persist ? _scanFolder : null,
          onChanged: _libChanged,
          onPlay: (tracks, start) async {
            await engine.replaceAndPlay(tracks, start);
            _persistSoon();
          },
          onAdd: (tracks) async {
            await engine.addTracks(tracks);
            _persistSoon();
          },
          onPlayNext: (tracks) async {
            await engine.addNext(tracks);
            _persistSoon();
          },
        ),
      ),
    );
  }

  Future<void> _savePlaylist() async {
    final messenger = ScaffoldMessenger.of(context);
    if (engine.playlist.tracks.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Playlist is empty'))));
      return;
    }
    final ctl = TextEditingController();
    final name = await showGxDialog<String>(
      context: context,
      palette: palette,
      builder: (ctx) => GxDialogFrame(
        palette: palette,
        title: Text(tr('Save playlist')),
        body: TextField(
          controller: ctl,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('Name')),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctl.text),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final p = library.savePlaylist(
      name,
      engine.playlist.tracks.map((t) => t.path),
    );
    if (p != null) setState(() => _playlistId = p.id);
    _libChanged();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr('Saved playlist "{}"').replaceFirst('{}', name.trim()),
        ),
      ),
    );
  }

  // --- Saved playlists -----------------------------------------------------

  String? _playlistId;

  GxSavedPlaylist? get _currentPlaylist => library.playlistById(_playlistId);

  /// True when the queue no longer matches the playlist it belongs to.
  bool get _queueDirty {
    final p = _currentPlaylist;
    if (p == null) return false;
    final q = engine.playlist.tracks;
    if (q.length != p.paths.length) return true;
    for (var i = 0; i < q.length; i++) {
      if (q[i].path != p.paths[i]) return true;
    }
    return false;
  }

  List<GxTrack> _tracksFor(GxSavedPlaylist p) => [
    for (final path in p.paths)
      library.entries[path]?.toTrack() ?? GxTrack.fromPath(path),
  ];

  Future<void> _openPlaylist(GxSavedPlaylist p, {int start = 0}) async {
    setState(() => _playlistId = p.id);
    await engine.replaceAndPlay(_tracksFor(p), start);
    _persistSoon();
  }

  void _saveCurrentQueue() {
    final p = _currentPlaylist;
    if (p == null) return;
    final before = p.paths.length;
    library.setPlaylistTracks(p.id, engine.playlist.tracks.map((t) => t.path));
    _libChanged();
    setState(() {});
    // A save can shorten the saved playlist - the wall's "Remove them" leaves an
    // empty queue, and saving that empties the playlist it came from. The screen
    // said nothing about it, so the person's list got smaller and the only word
    // was the one about the queue. A save says what it did to the list.
    final after = engine.playlist.tracks.length;
    // The save's word replaces whatever was on screen rather than queueing
    // behind it: a notice about the queue sitting in front of the notice about
    // the list is how the smaller list stays unannounced for four seconds.
    if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _notice(
      after < before
          ? trSavedShorter(p.name, before - after)
          : trSavedPlaylist(p.name, after),
    );
  }

  /// Ask what to do with unsaved queue edits. Returns false when the caller
  /// should stay where it is.
  Future<bool> _keepOrDrop() async {
    if (!_queueDirty) return true;
    final p = _currentPlaylist;
    final r = await showGxDialog<String>(
      context: context,
      palette: palette,
      builder: (ctx) => GxDialogFrame(
        palette: palette,
        title: Text(tr('Unsaved changes')),
        body: Text('${tr('Save changes to')} "${p?.name ?? ''}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            style: dangerButtonStyle(palette),
            onPressed: () => Navigator.of(ctx).pop('discard'),
            child: Text(tr('Discard')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    if (r == 'save') {
      _saveCurrentQueue();
      return true;
    }
    return r == 'discard';
  }

  Future<String?> _nameDialog(
    String title, {
    String initial = '',
    bool Function(String name)? taken,
  }) async {
    final ctl = gxTextController(initial);
    String? error;
    final v = await showGxDialog<String>(
      context: context,
      palette: palette,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void submit() {
            final x = ctl.text.trim();
            if (taken != null && taken(x)) {
              setD(() => error = tr('That name is already used'));
              return;
            }
            Navigator.of(ctx).pop(x);
          }

          return GxDialogFrame(
            palette: palette,
            title: Text(title),
            body: TextField(
              controller: ctl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr('Name'),
                errorText: error,
              ),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('Cancel')),
              ),
              FilledButton(onPressed: submit, child: Text(tr('Save'))),
            ],
          );
        },
      ),
    );
    final n = v?.trim();
    return (n == null || n.isEmpty) ? null : n;
  }

  Future<void> _exportPlaylistM3u(GxSavedPlaylist p) async {
    final messenger = ScaffoldMessenger.of(context);
    final tracks = _tracksFor(p);
    try {
      final written = GxM3u.encodeReport(tracks);
      final bytes = Uint8List.fromList(utf8.encode(written.text));
      final out = await FilePicker.saveFile(
        dialogTitle: tr('Save playlist'),
        fileName: '${p.name}.m3u',
        bytes: bytes,
      );
      if (out != null) {
        var said = tr('Playlist saved: {}').replaceFirst('{}', '$out');
        if (written.unwritable > 0) {
          // Same rule as the queue export: a short file that says nothing is
          // the import defect the other way round.
          final lost = trNotWritten(written.unwritable);
          said = '$said $lost';
          // write() is the log; it swallows its own failure.
          gxUnawaited(
              GxAppLog.write('PLAYLIST "${p.name}" export left out '
                  '${written.unwritable} of ${tracks.length} tracks'),
              'PLAYLIST export');
        }
        messenger.showSnackBar(SnackBar(content: Text(said)));
      }
    } catch (e) {
      gxUnawaited(
          GxAppLog.write('PLAYLIST "${p.name}" could not be saved: $e'),
          'PLAYLIST export');
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Could not save the playlist'))),
      );
    }
  }

  /// Play a smart list: it replaces the queue but belongs to no playlist, so
  /// nothing is offered to save back.
  Future<void> _playSmart(GxSmart s) async {
    final entries = library.smart(s);
    if (entries.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('That list is empty'))));
      return;
    }
    final go = await _keepOrDrop();
    if (!go) return;
    setState(() => _playlistId = null);
    await engine.replaceAndPlay([for (final e in entries) e.toTrack()], 0);
    _persistSoon();
  }

  /// Edit a saved playlist's tracks without loading it into the queue:
  /// drag to reorder, remove with an undo, and clear missing or duplicate
  /// entries. Changes go straight to the stored playlist.
  Future<void> _editTracks(GxSavedPlaylist p) async {
    final removed = <MapEntry<int, String>>[];
    // The order the session opened with, kept only if a drag changes it.
    final opened = List<String>.from(p.paths);
    var reordered = false;
    var query = '';
    // Row the keyboard acts on; the queue uses the playing track instead,
    // but an editor has no playing track.
    int? sel;
    await showGxSheet<void>(
      context: context,
      palette: palette,
      isScrollControlled: true,
      backgroundColor: palette.windowBg,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void save() {
            library.setPlaylistTracks(p.id, p.paths);
            _libChanged();
            if (ctx.mounted) setSheet(() {});
            if (mounted) setState(() {});
          }

          void moveSel(int delta) {
            final i = sel;
            if (i == null) return;
            final j = i + delta;
            if (j < 0 || j >= p.paths.length) return;
            p.move(i, j);
            sel = j;
            save();
          }

          final miss = library.missingCountIn(p);
          final dupes = library.duplicateCount(p);
          final filtering = query.trim().isNotEmpty;
          final q = foldQuery(query);
          final hits = GxHitList(
            p.paths.length,
            (i) => !filtering ||
                _rowMatches(library.entries[p.paths[i]], p.paths[i], q),
          );
          return SafeArea(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(
                  LogicalKeyboardKey.arrowUp,
                  control: true,
                ): () =>
                    moveSel(-1),
                const SingleActivator(
                  LogicalKeyboardKey.arrowDown,
                  control: true,
                ): () =>
                    moveSel(1),
                const SingleActivator(LogicalKeyboardKey.delete): () {
                  final i = sel;
                  if (i == null) return;
                  removed.add(MapEntry(i, p.paths[i]));
                  p.removePathAt(i);
                  sel = i.clamp(0, p.paths.length - 1);
                  save();
                },
              },
              child: Focus(
                autofocus: true,
                child: SizedBox(
                  height: MediaQuery.of(ctx).size.height * 0.8,
                  child: Column(
                    children: [
                      ListTile(
                        title: UserText(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.text,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          () {
                            // The index first, then the live queue: a length
                            // the player has read but not yet saved still
                            // counts, so the editor cannot disagree with the
                            // header about the same list.
                            final liveMs = <String, int>{
                              for (final t in engine.playlist.tracks)
                                if (t.duration != null)
                                  t.path: t.duration!.inMilliseconds,
                            };
                            int msAt(int i) {
                              final path = p.paths[i];
                              return library.entries[path]?.durationMs ??
                                  liveMs[path] ??
                                  0;
                            }

                            int ms(Iterable<int> idx) =>
                                idx.fold<int>(0, (a, i) {
                                  final path = p.paths[i];
                                  return a +
                                      (library.entries[path]?.durationMs ??
                                          liveMs[path] ??
                                          0);
                                });
                            final total = ms(
                              Iterable<int>.generate(p.paths.length),
                            );
                            // How many of these lengths are actually known.
                            // A playlist of twelve whose files have not been
                            // indexed yet summed to the two that had and called
                            // that the playlist's length, which is a wrong
                            // number rather than a short one - the same rule as
                            // the queue header.
                            final known = [
                              for (final path in p.paths)
                                if ((library.entries[path]?.durationMs ??
                                        liveMs[path]) !=
                                    null)
                                  path,
                            ].length;
                            if (!filtering) {
                              if (known < p.length) return trTracks(p.length);
                              return '${trTracks(p.length)} · '
                                  '${_fmt(Duration(milliseconds: total))}';
                            }
                            // Follows the filter, so it never disagrees with
                            // the count in the search field beside it.
                            var hitsKnown = 0;
                            for (var i = 0; i < hits.rows; i++) {
                              if (!hits.matches(i)) continue;
                              if ((library.entries[p.paths[i]]?.durationMs ??
                                      liveMs[p.paths[i]]) !=
                                  null) {
                                hitsKnown++;
                              }
                            }
                            if (hitsKnown < hits.length) {
                              return '${trTracks(hits.length)} ${tr('of')} '
                                  '${p.length}';
                            }
                            return '${trTracks(hits.length)} ${tr('of')} '
                                '${p.length} · '
                                '${_fmt(Duration(milliseconds: hits.weightTotal(msAt)))}';
                          }(),
                          style: TextStyle(
                            color: palette.quietText,
                            fontSize: 12,
                          ),
                        ),
                        trailing: GxIconButton(
                          tooltip: tr('Close'),
                          icon: Icon(Icons.close, color: palette.text),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                        child: TextField(
                          key: const ValueKey('edit-search'),
                          style: TextStyle(color: palette.text, fontSize: 14),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: Icon(
                              Icons.search,
                              size: 18,
                              color: palette.quietText,
                            ),
                            hintText: tr('Find in this playlist'),
                            hintStyle: TextStyle(
                              color: palette.quietText,
                              fontSize: 13,
                            ),
                            suffixText: filtering
                                ? '${hits.length}/${p.length}'
                                : null,
                          ),
                          onChanged: (v) => setSheet(() => query = v),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (removed.isNotEmpty)
                            TextButton.icon(
                              key: const ValueKey('edit-undo'),
                              onPressed: () {
                                final e = removed.removeLast();
                                p.insertPath(
                                  e.key.clamp(0, p.paths.length),
                                  e.value,
                                );
                                save();
                              },
                              icon: const Icon(Icons.undo, size: 18),
                              label: Text(tr('Undo remove')),
                            ),
                          // Both act on the whole playlist, so while a filter
                          // hides rows they stay on screen but off: a control
                          // that vanishes reads as a bug, and a count over rows
                          // the user cannot see would misdescribe what one tap
                          // touches. A line under them says why.
                          if (miss > 0)
                            TextButton(
                              onPressed: filtering
                                  ? null
                                  : () {
                                      library.removeMissingFrom(p.id);
                                      _libChanged();
                                      setSheet(() {});
                                      if (mounted) setState(() {});
                                    },
                              child: Text('${tr('Remove missing')} ($miss)'),
                            ),
                          if (dupes > 0)
                            TextButton(
                              onPressed: filtering
                                  ? null
                                  : () {
                                      library.dedupePlaylist(p.id);
                                      _libChanged();
                                      setSheet(() {});
                                      if (mounted) setState(() {});
                                    },
                              child: Text(
                                '${tr('Remove duplicates')} ($dupes)',
                              ),
                            ),
                        ],
                      ),
                      if (filtering && (miss > 0 || dupes > 0))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                          child: Text(
                            tr(
                              'Not available while a filter is active. '
                              'Both act on the whole playlist.',
                            ),
                            style: TextStyle(
                              color: palette.quietText,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      if (hasHardwareKeyboard(ctx))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                          child: Text(
                            tr(
                              'Ctrl + \u2191\u2193 move \u00b7 Delete removes',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.quietText,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      Expanded(
                        child: p.paths.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      tr('Playlist is empty'),
                                      style: TextStyle(
                                        color: palette.text.withValues(
                                          alpha: 0.7,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    FilledButton.icon(
                                      key: const ValueKey('empty-add'),
                                      onPressed: () {
                                        Navigator.of(ctx).pop();
                                        _openLibrary();
                                      },
                                      icon: const Icon(Icons.library_music),
                                      label: Text(tr('Add from the library')),
                                    ),
                                    const SizedBox(height: 6),
                                    TextButton.icon(
                                      key: const ValueKey('empty-delete'),
                                      style: dangerButtonStyle(palette),
                                      onPressed: () async {
                                        // Same promise as the sheet's delete:
                                        // the list goes, the tracks and files
                                        // stay. It asks first because this
                                        // entrance cannot offer the undo the
                                        // sheet offers: a snackbar raised while
                                        // a sheet is current trips gxToast's own
                                        // assert, and one raised in the same
                                        // frame as the pop that closes the sheet
                                        // is swallowed, so the user would be
                                        // told nothing and offered nothing.
                                        // Confirm-first is the honest shape here
                                        // - an undo can be missed and then the
                                        // delete stands, a question cannot. Do
                                        // not "fix" this by adding a snackbar
                                        // back: that is how the silence returns.
                                        final ok = await showGxDialog<bool>(
                                          context: ctx,
                                          palette: palette,
                                          builder: (d) => GxDialogFrame(
                                            palette: palette,
                                            title: Text(tr('Delete playlist')),
                                            body: Text(
                                              tr(
                                                'Deleting a playlist removes '
                                                'the list, not the tracks or '
                                                'the files.',
                                              ),
                                              style: TextStyle(
                                                color: palette.text.withValues(
                                                  alpha: 0.8,
                                                ),
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.of(d).pop(false),
                                                child: Text(tr('Cancel')),
                                              ),
                                              FilledButton(
                                                key: const ValueKey(
                                                  'empty-delete-confirm',
                                                ),
                                                style: dangerFilledStyle(
                                                  palette,
                                                ),
                                                onPressed: () =>
                                                    Navigator.of(d).pop(true),
                                                child: Text(tr('Delete')),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (ok != true || !mounted) return;
                                        library.deletePlaylist(p.id);
                                        _libChanged();
                                        if (_playlistId == p.id) {
                                          setState(() => _playlistId = null);
                                        }
                                        if (ctx.mounted) Navigator.of(ctx).pop();
                                      },
                                      icon: const Icon(Icons.delete_outline),
                                      label: Text(tr('Delete playlist')),
                                    ),
                                  ],
                                ),
                              )
                            : ReorderableListView.builder(
                                buildDefaultDragHandles: false,
                                proxyDecorator: (child, index, animation) =>
                                    _dragProxy(child, animation),
                                itemCount: hits.length,
                                // Reordering a filtered list would move rows
                                // the user cannot see, so a drag does nothing
                                // until the filter is cleared.
                                // onReorderItem hands over the index the item
                                // ends at, already adjusted for its removal, so
                                // there is no decrement to apply here.
                                onReorderItem: (oldIndex, newIndex) {
                                  if (filtering) return;
                                  p.move(oldIndex, newIndex);
                                  reordered = true;
                                  save();
                                },
                                itemBuilder: (_, k) {
                                  final i = hits[k];
                                  final path = p.paths[i];
                                  final e = library.entries[path];
                                  final gone = !File(path).existsSync();
                                  return ListTile(
                                    key: ValueKey('edit-$i-$path'),
                                    dense: true,
                                    selected: i == sel,
                                    tileColor: i == sel
                                        ? palette.playlistSelectedBg
                                        : null,
                                    onTap: () => setSheet(() => sel = i),
                                    leading: filtering
                                        ? Icon(
                                            Icons.drag_handle,
                                            color: palette.text.withValues(
                                              alpha: 0.25,
                                            ),
                                          )
                                        : ReorderableDragStartListener(
                                            index: k,
                                            child: Icon(
                                              Icons.drag_handle,
                                              color: palette.text.withValues(
                                                alpha: 0.7,
                                              ),
                                            ),
                                          ),
                                    title: UserText(
                                      e == null
                                          ? path.split('/').last
                                          : (e.artist == null
                                                ? e.title
                                                : '${e.artist} \u00b7 ${e.title}'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: gone
                                            ? Colors.redAccent
                                            : palette.text,
                                        decoration: gone
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        GxIconButton(
                                          key: ValueKey('edit-tags-$i'),
                                          tooltip: tr('Edit tags'),
                                          icon: Icon(
                                            Icons.edit_outlined,
                                            size: 18,
                                            color: palette.text,
                                          ),
                                          onPressed: () {
                                            // The tag dialog opens from the
                                            // page, so this sheet closes
                                            // first: a toast raised over a
                                            // sheet would be hidden by it.
                                            Navigator.of(ctx).pop();
                                            final entry = library.entries[path];
                                            _editTagsFor(
                                              entry?.toTrack() ??
                                                  GxTrack.fromPath(path),
                                            );
                                          },
                                        ),
                                        GxIconButton(
                                          tooltip: tr('Remove from playlist'),
                                          icon: Icon(
                                            Icons.remove_circle_outline,
                                            size: 18,
                                            color: palette.text,
                                          ),
                                          onPressed: () {
                                            removed.add(MapEntry(i, path));
                                            p.removePathAt(i);
                                            save();
                                          },
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    // The editor writes through, so closing it keeps the edits - but the undo
    // history used to die with the sheet. The batch is carried out to the
    // playlists sheet, which shows one toast once that sheet is gone too: a
    // toast behind a sheet cannot be tapped.
    if (removed.isNotEmpty) {
      _undoRemovals.addAll(removed);
      _undoPlaylist = p;
    }
    if (reordered) {
      _undoOrder = opened;
      _undoPlaylist = p;
    }
    // The editor's Close can pop the playlists sheet underneath it too, in
    // which case that sheet's own close handler has already run and will never
    // see this batch. Whichever one runs last shows the toast.
    _endEditSession();
  }

  /// Removals made in a playlist edit session, kept until the playlists sheet
  /// closes so the undo toast can sit on the player instead of behind a sheet.
  final List<MapEntry<int, String>> _undoRemovals = [];
  GxSavedPlaylist? _undoPlaylist;

  /// The order the edited playlist had before the session, when a drag changed
  /// it. Restored by reconciling against what the playlist holds at Undo time.
  List<String>? _undoOrder;

  /// The loaded playlist, when it is empty and the queue is showing its empty
  /// state - the copy then names the playlist instead of talking about a queue.
  String? get _emptyPlaylistName {
    final p = _currentPlaylist;
    if (p == null || p.paths.isNotEmpty) return null;
    return p.name;
  }

  Future<void> _playlistSheet() async {
    await showGxSheet<void>(
      context: context,
      palette: palette,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: palette.windowBg,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void refresh() {
            // The sheet may already be gone: the editor opens on top of it
            // and can close both.
            if (ctx.mounted) setSheet(() {});
            if (mounted) setState(() {});
          }

          final current = _currentPlaylist;
          final list = library.playlistsByName();
          final dirty = _queueDirty;
          return SafeArea(
            // A plain sized list rather than a DraggableScrollableSheet: the
            // sheet's own drag handle takes the top of the sheet, and a
            // draggable scroll sheet under it lays its rows out at the bottom,
            // leaving a gap between the handle and the first row.
            child: SizedBox(
              // Measured, twice. At 0.62 of a 568px screen the list had 255px:
              // two whole playlist rows and a third peeking with thirty
              // playlists, and with none, the empty state filled the list and
              // the chip row was sliced in half by the clip at its bottom
              // edge. At 0.78 the same list shows three whole rows and a
              // fourth peeking, and the empty state, the chips and both
              // make-one rows fit with room to spare.
              height: MediaQuery.sizeOf(ctx).height * 0.78,
              child: Column(
                children: [
                  Expanded(
                    child: CustomScrollView(
                      key: const ValueKey('sheet-list'),
                      slivers: [
                        SliverToBoxAdapter(
                          child: ListTile(
                                   title: Text(
                                     tr('Playlists'),
                                     style: TextStyle(
                                       color: palette.text,
                                       fontWeight: FontWeight.bold,
                                     ),
                                   ),
                                   subtitle: Text(
                                     tr('Tap a playlist to play it'),
                                     style: TextStyle(
                                       color: palette.quietText,
                                       fontSize: 12,
                                     ),
                                   ),
                                 ),
                        ),
                        // The smart lists are filters over the playlists, not
                        // playlists: four full-width rows gave them the weight
                        // of the content and left no room for it. Measured at
                        // 320x568, four rows cost 256 of the 303px the list had
                        // and the playlists began below the sheet's bottom edge.
                        // One chip row costs 44.
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _GxChipBar(
                            height: 52,
                            background: palette.windowBg,
                            border: palette.text.withValues(alpha: 0.12),
                            // The wrapper here is a passthrough: the height it
                            // used to declare (44) never took effect, because
                            // this header hands its child a tight height and a
                            // tight constraint wins. Measured: setting that 44
                            // to 20 changed nothing and the row stayed 51 tall,
                            // which is the header's own height minus its border.
                            // The number is gone so nobody tunes it expecting a
                            // change; the header's height is the one that
                            // decides, and test/smart_chips_text_test.dart fails
                            // if a label no longer fits in it.
                            child: SizedBox(
                                     child: ListView.separated(
                                       key: const ValueKey('smart-chips'),
                                       scrollDirection: Axis.horizontal,
                                       padding: const EdgeInsets.symmetric(horizontal: 12),
                                       itemCount: GxSmart.values.length,
                                       separatorBuilder: (_, _) => const SizedBox(width: 8),
                                       itemBuilder: (_, i) {
                                         final s = GxSmart.values[i];
                                         final n = library.smart(s).length;
                                         return Center(
                                           child: InkWell(
                                             key: ValueKey('smart-${s.name}'),
                                             borderRadius: BorderRadius.circular(16),
                                             onTap: () async {
                                               if (ctx.mounted) Navigator.of(ctx).pop();
                                               await _playSmart(s);
                                               refresh();
                                             },
                                             child: Container(
                                               padding: const EdgeInsets.symmetric(
                                                 horizontal: 12,
                                                 vertical: 6,
                                               ),
                                               decoration: BoxDecoration(
                                                 color: palette.panelBg,
                                                 borderRadius: BorderRadius.circular(16),
                                                 border: Border.all(
                                                   color: palette.text.withValues(
                                                     alpha: 0.16,
                                                   ),
                                                 ),
                                               ),
                                               child: Row(
                                                 mainAxisSize: MainAxisSize.min,
                                                 children: [
                                                   Icon(
                                                     smartIcon(s),
                                                     size: 15,
                                                     color: palette.text.withValues(
                                                       alpha: 0.8,
                                                     ),
                                                   ),
                                                   const SizedBox(width: 6),
                                                   Text(
                                                     '${smartLabel(s)} · $n',
                                                     style: TextStyle(
                                                       color: palette.text,
                                                       fontSize: 12,
                                                     ),
                                                   ),
                                                 ],
                                               ),
                                             ),
                                           ),
                                         );
                                       },
                                     ),
                                   ),
                          ),
                        ),
                        if (list.isEmpty)
                          // SliverFillRemaining asks its child for intrinsic
                          // dimensions, which a LayoutBuilder cannot answer, so
                          // the empty state is placed with fill: false inside a
                          // Center rather than filling the space itself.
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: GxEmptyState(
                                fill: false,
                                palette: palette,
                                icon: Icons.queue_music,
                                title: tr('No playlists yet'),
                                message: tr(
                                  'Make one from the queue, or start an empty one.',
                                ),
                              ),
                            ),
                          )
                        else ...[
                          if (current != null && dirty)
                            SliverToBoxAdapter(
                              child:   ListTile(
                                         key: const ValueKey('save-current'),
                                         dense: true,
                                         leading: Icon(Icons.save, color: palette.accentText),
                                         title: Text(
                                           '${tr('Save changes to')} "${current.name}"',
                                           style: TextStyle(
                                             color: palette.accentText,
                                             fontSize: 13,
                                           ),
                                         ),
                                         onTap: () {
                                           _saveCurrentQueue();
                                           refresh();
                                         },
                                       ),
                            ),
                          SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (_, i) {
                                final p = list[i];
                                final miss = library.missingCountIn(p);
                                final dupes = library.duplicateCount(p);
                                return ListTile(
                                  key: ValueKey('pl-${p.id}'),
                                  dense: true,
                                  selected: p.id == _playlistId,
                                  leading: Icon(
                                    p.id == _playlistId
                                        ? Icons.playlist_play
                                        : Icons.queue_music,
                                    color: p.id == _playlistId
                                        ? palette.accentText
                                        : palette.text,
                                  ),
                                  title: UserText(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.text,
                                      fontWeight: p.id == _playlistId
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                  subtitle: Text(
                                    // "0 tracks" reads as a count of nothing; an empty
                                    // playlist is a state that wants an action. A row
                                    // with missing files says so in words: the amber
                                    // mark alone is a mystery on a phone, where a
                                    // tooltip needs a long press.
                                    p.length == 0
                                        ? tr('Empty playlist')
                                        : miss > 0
                                        ? '${trTracks(p.length)} · $miss ${tr('missing')}'
                                        : trTracks(p.length),
                                    style: TextStyle(
                                      color: p.length == 0
                                          ? palette.text.withValues(alpha: 0.75)
                                          : palette.quietText,
                                      fontSize: 12,
                                    ),
                                  ),
                                  onTap: () async {
                                    if (p.id == _playlistId) {
                                      Navigator.of(ctx).pop();
                                      return;
                                    }
                                    final go = await _keepOrDrop();
                                    if (!go) return;
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                    await _openPlaylist(p);
                                  },
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (miss > 0)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 2),
                                          child: Tooltip(
                                            message: '$miss ${tr('missing')}',
                                            child: Icon(
                                              Icons.error_outline,
                                              size: 16,
                                              color: Colors.amber.shade600,
                                            ),
                                          ),
                                        ),
                                      PopupMenuButton<String>(
                                        tooltip: tr('Playlist actions'),
                                        onSelected: (v) async {
                                          switch (v) {
                                            case 'edit':
                                              if (ctx.mounted) Navigator.of(ctx).pop();
                                              await _editTracks(p);
                                              refresh();
                                            case 'rename':
                                              final n = await _nameDialog(
                                                tr('Rename playlist'),
                                                initial: p.name,
                                                taken: (x) => library.playlistNameTaken(
                                                  x,
                                                  exceptId: p.id,
                                                ),
                                              );
                                              if (n != null) {
                                                library.renamePlaylist(p.id, n);
                                              }
                                              refresh();
                                            case 'duplicate':
                                              library.duplicatePlaylist(p.id);
                                              _libChanged();
                                              refresh();
                                            case 'export':
                                              await _exportPlaylistM3u(p);
                                            case 'missing':
                                              library.removeMissingFrom(p.id);
                                              _libChanged();
                                              refresh();
                                            case 'dupes':
                                              library.dedupePlaylist(p.id);
                                              _libChanged();
                                              refresh();
                                            case 'delete':
                                              final backup = p.copy();
                                              library.deletePlaylist(p.id);
                                              if (_playlistId == p.id) {
                                                setState(() => _playlistId = null);
                                              }
                                              _libChanged();
                                              refresh();
                                              // Close the sheet first: a snackbar
                                              // behind it cannot be tapped.
                                              if (ctx.mounted) Navigator.of(ctx).pop();
                                              if (mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  gxActionSnackBar(
                                                    context,
                                                    content: Text(
                                                      '${tr('Deleted')} "${backup.name}"',
                                                    ),
                                                    action: SnackBarAction(
                                                      label: tr('Undo'),
                                                      onPressed: () {
                                                        library.restorePlaylist(backup);
                                                        _libChanged();
                                                        if (mounted) setState(() {});
                                                      },
                                                    ),
                                                  ),
                                                );
                                              }
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          PopupMenuItem(
                                            value: 'rename',
                                            child: Text(tr('Rename')),
                                          ),
                                          PopupMenuItem(
                                            value: 'edit',
                                            child: Text(tr('Edit tracks')),
                                          ),
                                          PopupMenuItem(
                                            value: 'duplicate',
                                            child: Text(tr('Duplicate')),
                                          ),
                                          PopupMenuItem(
                                            value: 'export',
                                            child: Text(tr('Export as M3U')),
                                          ),
                                          if (miss > 0 || dupes > 0) ...[
                                            const PopupMenuDivider(),
                                            if (miss > 0)
                                              PopupMenuItem(
                                                value: 'missing',
                                                child: Text(
                                                  '${tr('Remove missing')} ($miss)',
                                                ),
                                              ),
                                            if (dupes > 0)
                                              PopupMenuItem(
                                                value: 'dupes',
                                                child: Text(
                                                  '${tr('Remove duplicates')} ($dupes)',
                                                ),
                                              ),
                                          ],
                                          const PopupMenuDivider(),
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.delete_outline,
                                                  size: 18,
                                                  color: palette.dangerText,
                                                ),
                                                const SizedBox(width: 10),
                                                Text(
                                                  tr('Delete'),
                                                  style: TextStyle(
                                                    color: palette.dangerText,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                              childCount: list.length,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('new-from-queue'),
                    dense: true,
                    leading: Icon(Icons.playlist_add, color: palette.text),
                    title: Text(
                      tr('New playlist from the queue'),
                      style: TextStyle(color: palette.text),
                    ),
                    onTap: () async {
                      final n = await _nameDialog(
                        tr('New playlist'),
                        taken: library.playlistNameTaken,
                      );
                      if (n == null) return;
                      final p = library.createPlaylist(
                        n,
                        paths: engine.playlist.tracks.map((t) => t.path),
                      );
                      if (p == null) return;
                      setState(() => _playlistId = p.id);
                      _libChanged();
                      refresh();
                    },
                  ),
                  ListTile(
                    key: const ValueKey('new-empty'),
                    dense: true,
                    leading: Icon(Icons.add, color: palette.text),
                    title: Text(
                      tr('New empty playlist'),
                      style: TextStyle(color: palette.text),
                    ),
                    onTap: () async {
                      final n = await _nameDialog(
                        tr('New playlist'),
                        taken: library.playlistNameTaken,
                      );
                      if (n == null) return;
                      final p = library.createPlaylist(n);
                      if (p == null) return;
                      final go = await _keepOrDrop();
                      if (!go) return;
                      _libChanged();
                      setState(() => _playlistId = p.id);
                      await engine.clearPlaylist();
                      _persistSoon();
                      refresh();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    _endEditSession();
  }

  /// Hand the batch of removals to the user exactly once.
  ///
  /// Both the editor and the sheet it sits on can close first, and a third
  /// route may close it later still, so this is idempotent rather than
  /// "whichever runs last wins": the batch is taken and cleared here, and a
  /// second call finds nothing to do.
  ///
  /// observed, not enforced: what would enforce it is two closes of the same
  /// session, asserting the batch is handed to the user once. Nothing here can,
  /// because the closes come from the navigator's route machinery - the editor,
  /// the sheet under it and a third route later still - and no widget test
  /// stages two of them; what is left is the state being cleared before the
  /// call returns, which the reader can see but no test can.
  void _endEditSession() {
    final undoPaths = _undoPlaylist;
    final order = _undoOrder;
    if (undoPaths == null || !mounted) return;
    if (_undoRemovals.isEmpty && order == null) return;
    final batch = List<MapEntry<int, String>>.from(_undoRemovals);
    _undoRemovals.clear();
    _undoOrder = null;
    _undoPlaylist = null;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      gxActionSnackBar(
        context,
        content: Text(
          batch.isEmpty ? tr('Playlist reordered') : trRemoved(batch.length),
        ),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: tr('Undo'),
          onPressed: () {
            // One batch, restored in order, so the playlist comes back
            // exactly as it was before the session.
            final restore = batch.toList()
              ..sort((a, b) => a.key.compareTo(b.key));
            for (final e in restore) {
              undoPaths.insertPath(
                e.key.clamp(0, undoPaths.paths.length),
                e.value,
              );
            }
            if (order != null) {
              _restoreOrder(undoPaths, order);
            }
            library.setPlaylistTracks(undoPaths.id, undoPaths.paths);
            _libChanged();
            if (mounted) setState(() {});
          },
        ),
      ),
    );
  }

  /// Put [order] back without overwriting what changed since the drag.
  ///
  /// The snapshot is a list of paths, so it is reconciled against what the
  /// playlist holds now rather than assigned: a track removed elsewhere stays
  /// removed, a track added elsewhere keeps its place at the end, and repeated
  /// paths keep their count.
  void _restoreOrder(GxSavedPlaylist p, List<String> order) {
    final left = <String, int>{};
    for (final path in p.paths) {
      left[path] = (left[path] ?? 0) + 1;
    }
    final next = <String>[];
    for (final path in order) {
      final n = left[path] ?? 0;
      if (n == 0) continue;
      next.add(path);
      left[path] = n - 1;
    }
    for (final path in p.paths) {
      final n = left[path] ?? 0;
      if (n == 0) continue;
      next.add(path);
      left[path] = n - 1;
    }
    p.setPaths(next);
  }

  Widget _favButton(GxTrack? t) {
    final fav = t != null && library.favorites.contains(t.path);
    return GxIconButton(
      traversalOrder: FocusSlots.playerControlFavorite,
      tooltip: tr(fav ? 'Remove favorite' : 'Add favorite'),
      visualDensity: gxCompact,
      icon: Icon(
        fav ? Icons.favorite : Icons.favorite_border,
        color: fav ? palette.accent : palette.lcdText.withValues(alpha: 0.6),
      ),
      onPressed: t == null
          ? null
          : () {
              setState(() => library.toggleFavorite(t.path));
              _libChanged();
            },
    );
  }

  // --- Formatting ----------------------------------------------------------

  static String _fmt(Duration d) {
    final sign = d.isNegative ? '-' : '';
    final a = d.abs();
    final h = a.inHours;
    final m = a.inMinutes % 60;
    final sec = (a.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0
        ? '$sign$h:${m.toString().padLeft(2, '0')}:$sec'
        : '$sign$m:$sec';
  }

  // --- Keyboard ------------------------------------------------------------

  bool get _typing => _searchFocus.hasFocus;

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    void guard(VoidCallback f) {
      if (!_typing) f();
    }

    void seekBy(int sec) {
      final t = pos + Duration(seconds: sec);
      final max = dur == Duration.zero ? t : dur;
      engine.seek(t < Duration.zero ? Duration.zero : (t > max ? max : t));
    }

    void vol(double d) {
      engine.setVolume(engine.volume + d);
      setState(() {});
      _persistSoon();
    }

    return {
      const SingleActivator(LogicalKeyboardKey.space): () =>
          guard(engine.toggle),
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () =>
          _mediaKeys.handle(MediaKey.playPause),
      const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
          _mediaKeys.handle(MediaKey.next),
      const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
          _mediaKeys.handle(MediaKey.previous),
      const SingleActivator(LogicalKeyboardKey.mediaStop): () =>
          _mediaKeys.handle(MediaKey.stop),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          guard(() => seekBy(5)),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          guard(() => seekBy(-5)),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
          guard(() => seekBy(30)),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
          guard(() => seekBy(-30)),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
          guard(() => vol(0.05)),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
          guard(() => vol(-0.05)),
      const SingleActivator(LogicalKeyboardKey.keyN): () =>
          guard(() => engine.next()),
      const SingleActivator(LogicalKeyboardKey.keyP): () =>
          guard(() => engine.previous()),
      const SingleActivator(LogicalKeyboardKey.keyM): () =>
          guard(engine.toggleMute),
      const SingleActivator(LogicalKeyboardKey.keyS): () => guard(() {
        setState(() => engine.playlist.shuffle = !engine.playlist.shuffle);
        _persistSoon();
      }),
      const SingleActivator(LogicalKeyboardKey.keyR): () => guard(() {
        final pl = engine.playlist;
        setState(
          () => pl.repeat =
              GxRepeat.values[(pl.repeat.index + 1) % GxRepeat.values.length],
        );
        _persistSoon();
      }),
      SingleActivator(LogicalKeyboardKey.keyF, control: true): _toggleSearch,
      const SingleActivator(LogicalKeyboardKey.slash, shift: true): () =>
          GxShortcutsSheet.show(context, palette),
      const SingleActivator(LogicalKeyboardKey.arrowUp, control: true): () =>
          guard(() => _moveCurrent(-1)),
      const SingleActivator(LogicalKeyboardKey.arrowDown, control: true): () =>
          guard(() => _moveCurrent(1)),
      SingleActivator(LogicalKeyboardKey.delete): () => guard(() {
        final i = engine.playlist.index;
        if (i != null) _removeAt(i);
      }),
      SingleActivator(LogicalKeyboardKey.slash): () => guard(_toggleSearch),
      SingleActivator(LogicalKeyboardKey.escape): () {
        if (_searching) _toggleSearch();
      },
    };
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _query = '';
        _searchCtl.clear();
        _rootFocus.requestFocus();
      }
    });
    if (_searching) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _searchFocus.requestFocus(),
      );
    }
  }

  Widget _searchBar() {
    final n = engine.playlist.search(_query).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      // Its own group so the number is what puts it here: the search bar sits
      // between the top bar and the queue, and that is the order the design
      // reads, not an accident of where the widget sits in the tree.
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: GxFocusSlot(
          slot: FocusSlots.searchSortSearch,
          child: TextField(
            controller: _searchCtl,
            focusNode: _searchFocus,
            style: TextStyle(color: palette.text, fontSize: 14),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 18, color: palette.text),
              suffixText: _query.isEmpty ? null : trFound(n),
              hintText: tr('Search title, artist, album'),
              border: OutlineInputBorder(
                borderSide: BorderSide(color: palette.border),
              ),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
      ),
    );
  }

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  String _speedLabel(double s) => s == s.roundToDouble()
      ? '${s.toInt()}x' // l10n-exempt: a rate; "x" is the same in both.
      : '${s}x'; // l10n-exempt: a rate; "x" is the same in both.

  Future<void> _sleepMenu(BuildContext anchorContext) async {
    final anchor = anchorContext.findRenderObject();
    final overlay = Navigator.of(anchorContext).overlay?.context.findRenderObject();
    if (anchor is! RenderBox || overlay is! RenderBox ||
        !anchor.hasSize || !overlay.hasSize) {
      return;
    }
    final rect =
        anchor.localToGlobal(Offset.zero, ancestor: overlay) & anchor.size;
    final r = await showMenu<int>(
      context: anchorContext,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      items: [
        for (final m in [5, 10, 15, 30, 45, 60, 90])
          PopupMenuItem(
            value: m,
            child: Text(trSleepDelay(m)),
          ),
        if (engine.sleep.active)
          PopupMenuItem(value: -1, child: Text(tr('Cancel sleep timer'))),
      ],
    );
    if (!mounted || r == null) return;
    if (r < 0) {
      engine.sleep.cancel();
    } else {
      engine.sleep.start(Duration(minutes: r));
    }
    setState(() {});
  }

  // --- UI ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // Cheap when nothing changed, and the only place that knows both the
    // palette and the tray.
    _syncTrayLook();
    final pl = engine.playlist;
    if (mini) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitMiniWindow());
    }
    // Read the keyboard inset above the Scaffold: the Scaffold consumes it for
    // its body, so inside it the value is always zero.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return GxDirectionTheme(
      rtl: GxL10n.rtl,
      child: Directionality(
      textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Theme(
        data: palette.material(),
        child: GxFocusRing(
          palette: palette,
          child: CallbackShortcuts(
          bindings: _shortcuts(),
          child: Focus(
            focusNode: _rootFocus,
            autofocus: true,
            // Holds the shortcuts, but is not a stop: a focus node the size of
            // the window gives a keyboard user somewhere to land with nothing
            // to act on and no ring to see. With it skipped, Tab wraps from the
            // last control back to the first, which is what a single-window
            // player should do.
            skipTraversal: true,
            child: Scaffold(
              // The transport is the Scaffold's own bottom bar, not the last
              // child of the body. A snackbar is laid out by the Scaffold at
              // the bottom edge of the body, so a transport inside the body is
              // covered by every toast the app raises - he photographed one
              // sitting on the play button. As the bottom bar, the Scaffold
              // lays it out below the snackbar and nothing can land on it.
              bottomNavigationBar: SafeArea(
                key: _miniBarKey,
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _seekCluster(),
                    if (!mini && !keyboardOpen && !_queueUnreadable) _toolsRow(),
                    _transport(pl),
                  ],
                ),
              ),
              body: SafeArea(
                child: Builder(
                  builder: (context) {
                    final wide =
                        !mini && MediaQuery.sizeOf(context).width >= 1000;
                    // With the software keyboard up the viewport can lose half
                    // its height, and the load banner takes its own share.
                    // The decorative blocks (cover art, tool row) give way so
                    // the queue, the seek row and the transport still fit
                    // instead of overflowing.
                    final typing = keyboardOpen || _queueUnreadable;
                    // The queue's own floor: its header plus one row, both at
                    // the scale in force. The strip above it is the block that
                    // gives way - at 360x480 with 2x text the strip and the page
                    // header took all but 12 pixels, the queue fell below its own
                    // header and drew no row at all, so every row action went
                    // with it. Space runs out here in a fixed order, and the
                    // cover is not the thing that keeps a track reachable.
                    final queueFloor =
                        _queueHeaderFloor + _queueRowFloor(context);
                    final stripFloor = _stripFloor(context);
                    final stripTapFloor = _stripTapFloor(context);
                    final main = LayoutBuilder(builder: (context, box) {
                      // The queue's floor is reserved first, then the strip is
                      // asked whether it fits in what is left. Reserving rather
                      // than hoping is the difference between a row with room to
                      // spare and a row that exactly fills its viewport.
                      // When the whole strip does not fit, the row that opens the
                      // now-playing page still has to: it is the only pointer way
                      // in at the floor, so the strip shrinks to a tap row before
                      // it gives up entirely. Its height is fixed to the floor it
                      // was reserved at, so the queue keeps what it was promised.
                      final share = gxQueueShare(
                        room: box.maxHeight,
                        queueFloor: queueFloor,
                        stripFloor: stripFloor,
                        stripTapFloor: stripTapFloor,
                      );
                      return Column(
                      children: [
                        // Selecting is a mode with its own actions at the bottom
                        // of this column, and at 360x480 with 2x text the strip
                        // and the bar together need 38 pixels more than the body
                        // has: the queue was squeezed to nothing and the column
                        // still overflowed. The bar is the mode the person is in
                        // and the strip is the block that gives way, the same
                        // order the cover follows on the now-playing page.
                        // The strip gives way in two cases, both deterministic:
                        // while selecting, because the bar is the mode the person
                        // is in; and when the queue is empty, because there is
                        // nothing playing for it to show and the queue panel needs
                        // the room - at 360x480 with 2x text in English the panel
                        // had less than its own header, so the empty state and the
                        // chip that reaches another playlist were both clipped.
                        if (!wide &&
                            !typing &&
                            !mini &&
                            !_selecting &&
                            pl.tracks.isNotEmpty &&
                            (share.full || share.tapRow))
                          if (share.full) _nowPlaying() else _nowPlayingSlim(),
                        if (!mini && _searching) _searchBar(),
                        if (mini)
                          // Flexible and scrollable for the same reason the
                          // now-playing cover gives way: the transport is the
                          // page and this strip is not. At mini's own minimum
                          // (560x300) with 2x text the strip is 26px taller than
                          // the body has, and without this the column overflows.
                          Flexible(
                            child: SingleChildScrollView(
                              child: KeyedSubtree(
                                  key: _miniRowKey, child: _nowPlaying()),
                            ),
                          )
                        else
                          Expanded(child: _playlistView(pl)),
                        if (!mini && _selecting) _selectionBar(),
                      ],
                      );
                    });
                    final page = Column(
                      children: [
                        if (_loadFailed) _loadBanner(),
                        _header(),
                        Expanded(
                          child: wide
                              ? Row(
                                  children: [
                                    SizedBox(width: 380, child: _widePane()),
                                    Expanded(child: main),
                                  ],
                                )
                              : main,
                        ),
                      ],
                    );
                    // The background drags the window: the layer sits behind
                    // the page, so every control keeps its own presses and an
                    // empty patch of background moves the window.
                    return widget.frame != null && _frameMode == GxFrameMode.custom
                        ? GxDragArea(port: widget.frame!, child: page)
                        : page;
                  },
                ),
              ),
            ),
          ),
        ),
        ),
      ),
      ),
    );
  }

  /// What the two kinds of control in this row measure, as the render tree
  /// reports them: an icon button is 44 wide, because the app's own density
  /// stops four short of Material's 48 rather than eight, and the menu buttons
  /// are 48. Both were guessed wrong once - 40 for everything, then 48 for
  /// everything - and the guess drifted a third time: 40 for the icon buttons
  /// left the row four pixels short per control, and at 2x text the header
  /// overflowed by 9 at 640 wide. The value is the one the fit test measures.
  static const double _iconControl = 44.0;

  /// The hairline and its two gaps that separate the window controls from the
  /// app's own, counted in [chrome] so the name gives way for it like anything
  /// else in the row.
  static const double _windowClusterGap = 17.0;
  static const double _menuControl = 48.0;

  /// The width a single line of [s] takes in [style], measured with the same
  /// style the widget paints it with, so the answer is the real one.
  static double _textWidth(String s, TextStyle style, TextScaler scaler) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w;
  }

  /// Mini's parts, measured so the window can be sized from the layout instead
  /// of from a constant that has to be kept in step with it by hand.
  final GlobalKey _miniHeaderKey = GlobalKey();
  final GlobalKey _miniRowKey = GlobalKey();
  final GlobalKey _miniBarKey = GlobalKey();
  double? _miniHeightApplied;

  /// Ask the window for the height mini actually draws.
  void _fitMiniWindow() {
    if (!mini) return;
    final head = _miniHeaderKey.currentContext?.findRenderObject() as RenderBox?;
    final row = _miniRowKey.currentContext?.findRenderObject() as RenderBox?;
    final bar = _miniBarKey.currentContext?.findRenderObject() as RenderBox?;
    if (head == null || row == null || bar == null) return;
    if (!head.hasSize || !row.hasSize || !bar.hasSize) return;
    final want = head.size.height + row.size.height + bar.size.height;
    if (want <= 0) return;
    if (_miniHeightApplied != null && (_miniHeightApplied! - want).abs() < 1) {
      return;
    }
    _miniHeightApplied = want;
    widget.frame?.setSize(Size(MediaQuery.sizeOf(context).width, want));
  }

  Widget _header() => KeyedSubtree(key: _miniHeaderKey, child: _headerBody());

  Widget _headerBody() {
    // Narrow phones keep only the essentials in the header so the product
    // name is never truncated; the rest moves into the overflow menu.
    final compact = MediaQuery.sizeOf(context).width < 520;
    final nameStyle = TextStyle(
      color: palette.text,
      fontSize: compact ? 14.5 : 16,
      fontWeight: FontWeight.bold,
      letterSpacing: compact ? 0.2 : 0.5,
    );
    final subStyle = TextStyle(
      color: palette.quietText,
      fontSize: 11,
    );
    // The wordmark is painted at its own size or not at all. It used to sit in
    // a FittedBox, which scaled it to whatever was left: one more control in
    // this row took the app's own name to 7.18px at 280 wide, measured in
    // frames/load_banner_frames_test, under the 9px floor the frames assert.
    // So the row changes strategy instead of shrinking type - the name goes and
    // the brand mark stays - and the space it needs is measured rather than
    // assumed, so a longer name, another control or another locale moves the
    // switch instead of pushing type under the floor.
    final scaler = MediaQuery.textScalerOf(context);
    final nameWidth = _textWidth(
      // l10n-exempt: the app's own name.
      'GexoPlayer',
      nameStyle,
      scaler,
    );
    // The name in the person's language, measured as it is drawn: the header
    // said "Modern" in Arabic while the appearance sheet two taps away said
    // «حديث», and a width taken from the English word would have sized the
    // Arabic one wrongly anyway.
    final paletteName = tr(palette.name);
    final subWidth = _textWidth(paletteName, subStyle, scaler);
    final avail = MediaQuery.sizeOf(context).width -
        24 /* the container's horizontal padding */;
    // The row gives things up in order when it runs out of width: the name
    // first, then the search button, then the brand mark. Each step is a
    // strategy change, never a smaller type size, and 200px wide - the frames'
    // stress width, below any phone - is where the last two are needed: four
    // controls there take 176 of 176 pixels and the mark would overflow by 28.
    var showMark = true;
    var showSearch = !mini;
    // The quick add is the primary way to add, and the first thing the row
    // gives up when there is no room for it - because the three-dot menu
    // carries the same two flows whenever it is dropped, so the row losing the
    // button never costs a person the action. At 360 wide, the app's own floor,
    // the four window buttons and the two menus already take the row.
    var showQuickAdd = !mini;
    double chrome() =>
        (showMark ? 20 + 8 : 0.0) +
        _iconControl /* the mini toggle */ +
        (showSearch ? _iconControl : 0.0) +
        (showQuickAdd ? _menuControl : 0.0) +
        2 * _menuControl +
        (compact ? 0.0 : 2 * _iconControl) +
        // Four window buttons, not two: the dash, the tray button, the square
        // and the X. Counted as four full icon controls, which is wider than
        // the 32 they actually take, so the row gives things up a little early
        // rather than overflowing at a floor.
        (widget.frame == null ? 0.0 : 4 * _iconControl + _windowClusterGap);
    if (chrome() > avail) showQuickAdd = false;
    if (chrome() > avail) showSearch = false;
    if (chrome() > avail) showMark = false;
    _quickAddInHeader = showQuickAdd;
    final space = avail - chrome();
    final showName = showMark && space >= nameWidth;
    final showPalette = showName && space >= nameWidth + 8 + subWidth;
    return Container(
      key: const ValueKey('player-header'),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: palette.panelBg,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      // The top bar's stops in the order the row reads, not in the order the
      // tree happens to hold them. The numbers are constants in
      // FocusSlots in lib/ui/gx_button.dart, so test/focus_slots_test.dart asserts the
      // order the code declares rather than measuring boxes.
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Row(
        children: [
          if (showMark) ...[
            Icon(Icons.graphic_eq, color: palette.accentText, size: 20),
            SizedBox(width: 8),
          ],
          if (showName)
            Text(
              // l10n-exempt: the app's own name.
              'GexoPlayer',
              maxLines: 1,
              softWrap: false,
              style: nameStyle,
            ),
          if (showPalette) ...[
            SizedBox(width: 8),
            Text(paletteName, maxLines: 1, softWrap: false, style: subStyle),
          ],
          const Spacer(flex: 1),
          GxIconButton(
            key: const ValueKey('mini-toggle'),
            traversalOrder: FocusSlots.topBarMiniToggle,
            tooltip: tr(mini ? 'Full player' : 'Mini player'),
            visualDensity: gxCompact,
            icon: Icon(
              mini ? Icons.open_in_full : Icons.close_fullscreen,
              color: mini ? palette.accentText : palette.text,
            ),
            onPressed: () {
              // The mode is the window, not just the arrangement inside it. He
              // found the half-implemented version: the layout changed and the
              // window did not, which reads as a toggle that does nothing.
              // The cycle is mini -> medium -> full and stops at full, so the
              // control never wraps without saying so.
              final mode = _mode.next;
              setState(() => _mode = mode);
              // The floor comes down before the window does: going from full
              // to mini means shrinking below full's floor, and a minimum set
              // after the resize would refuse it.
              unawaited(() async {
                await widget.frame?.setMinimumSize(mode.minimumSize);
                await widget.frame?.setSize(mode.defaultSize);
              }());
              _persistSoon();
            },
          ),
          if (showSearch)
            GxIconButton(
              tooltip: tr('Search (Ctrl+F)'),
              traversalOrder: FocusSlots.topBarSearch,
              visualDensity: gxCompact,
              icon: Icon(
                Icons.search,
                color: _searching ? palette.accentText : palette.text,
              ),
              onPressed: _toggleSearch,
            ),
          if (!compact)
            GxIconButton(
              tooltip: tr('Equalizer'),
              traversalOrder: FocusSlots.topBarEqualizer,
              visualDensity: gxCompact,
              icon: Icon(
                Icons.tune,
                color: engine.eq.enabled ? palette.accentText : palette.text,
              ),
              onPressed: () => GxEqSheet.show(
                context,
                engine: engine,
                palette: palette,
                onChanged: _persistSoon,
              ),
            ),
          if (!compact)
            GxIconButton(
              tooltip: tr('Appearance'),
              traversalOrder: FocusSlots.topBarAppearance,
              visualDensity: gxCompact,
              icon: Icon(Icons.palette, color: palette.text),
              onPressed: _appearance,
            ),
          // One door to the playlists from the top of the player. The first
          // item opens the library sheet the chip opens - the same room, not a
          // second implementation of it - and the names under it are the saved
          // playlists, where choosing one replaces the queue through the same
          // keep-or-drop guard the sheet uses.
          MenuAnchor(
            // The window, not the menu: MenuAnchor does not clamp itself to the
            // screen the way PopupMenuButton does, and in RTL a menu opened from
            // a top-bar button hangs off the left edge - measured at x=-316 with
            // a width of 580 in a 280-wide window. Held to the window's width
            // here, and asserted by test/menu_clamp.dart.
            style: MenuStyle(
              // The minimum makes the menu as wide as the window. The maximum
              // that used to sit beside it is gone: it did nothing. The width
              // the items actually take is the maxWidth handed to
              // _playlistMenuChildren, which every item's container constrains
              // itself to, so raising this maximum to 2000 left every item
              // inside the window - a second knob claiming a cap it did not
              // hold. test/menu_clamp.dart and test/playlist_menu_fit_test.dart
              // are what hold the real one.
              minimumSize: WidgetStatePropertyAll(
                Size(MediaQuery.sizeOf(context).width - 16, 0),
              ),
            ),
            builder: (context, controller, child) => GxIconButton(
              key: const ValueKey('playlist-menu-button'),
              traversalOrder: FocusSlots.topBarPlaylists,
              tooltip: tr('Playlists'),
              // 48, not the 40 a compact icon button takes: the header layout
              // is measured against this width and the wordmark moves with it.
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: Icon(Icons.queue_music, color: palette.text),
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
            ),
            menuChildren: _playlistMenuChildren(
              MediaQuery.sizeOf(context).width - 16,
            ),
          ),
          if (showQuickAdd)
            MenuAnchor(
            // One way to add music, in every mode and on every screen that has
            // this bar: the same place, the same glyph, the same two flows. It
            // replaced the two rows that used to sit in the three-dot menu, so
            // there is one way to add and not two.
            // The panel hugs its two rows and hangs under the button that
            // opened it. A window-wide minimum, copied from the playlists menu,
            // made the panel as wide as the window and pushed its rows to the
            // far end: in Arabic the menu landed at the right edge of the
            // header, 634px from the plus that opened it, which reads as a menu
            // belonging to nothing. The maximum keeps a long Arabic label
            // inside the window; MenuAnchor clamps the rest.
            style: MenuStyle(
              maximumSize: WidgetStatePropertyAll(
                Size(MediaQuery.sizeOf(context).width - 16, double.infinity),
              ),
            ),
            builder: (context, controller, child) => GxIconButton(
              key: const ValueKey('quick-add-button'),
              traversalOrder: FocusSlots.topBarQuickAdd,
              tooltip: tr('Add music'),
              // 48, the width the header layout was measured against.
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: Icon(Icons.add, color: palette.text),
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
            ),
            menuChildren: [
              MenuItemButton(
                key: const ValueKey('quick-add-files'),
                onPressed: _addFiles,
                leadingIcon: Icon(Icons.library_add_outlined,
                    size: 18, color: palette.text),
                child: Text(tr('Add files')),
              ),
              MenuItemButton(
                key: const ValueKey('quick-add-folder'),
                onPressed: _addFolder,
                leadingIcon:
                    Icon(Icons.create_new_folder_outlined, size: 18, color: palette.text),
                child: Text(tr('Add folder')),
              ),
            ],
          ),
          MenuAnchor(
            // The same rule the quick add menu was fixed with, and the same
            // fault it fixed: a window-wide minimum made the panel as wide as
            // the window, so in Arabic its rows sat at the far end of it. The
            // button is on the left of this header in Arabic, and the menu was
            // photographed at x=830..984 in a 984-wide window, 640px from the
            // button that opened it, with every row running off the right edge.
            //
            // What caps the width is the maxWidth handed to _moreMenuChildren,
            // which each item's container holds itself to, so the panel hugs
            // its own rows and hangs under its button. The maximum keeps a long
            // Arabic label inside the window; MenuAnchor clamps the rest.
            // test/more_menu_anchor_test.dart measures where it lands.
            style: MenuStyle(
              maximumSize: WidgetStatePropertyAll(
                Size(
                  MediaQuery.sizeOf(context).width - 16,
                  MediaQuery.sizeOf(context).height - 16,
                ),
              ),
            ),
            builder: (context, controller, child) => GxIconButton(
              key: const ValueKey('more-menu-button'),
              traversalOrder: FocusSlots.topBarMore,
              tooltip: tr('Menu'),
              // 48, the width the header layout was measured against.
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: Icon(Icons.more_vert, color: palette.text),
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
            ),
            menuChildren: _moreMenuChildren(
              MediaQuery.sizeOf(context).width - 16,
              compact,
            ),
          ),
          // The window's own controls, at the trailing edge where a Windows
          // hand looks for them, in the order a caption reads: the dash, the
          // tray button, the square, the X. Each is a different answer - the
          // dash puts the window in the taskbar, the tray button takes it out
          // of the taskbar and leaves only the tray icon, the square maximises
          // and restores - so each is a button of its own with its own glyph
          // and its own label, which is what he asked for. All of them exist
          // only when the app draws its own frame: with the system title bar
          // these would be a second set of the same buttons.
          // The window's own controls are chrome, not app controls, so they
          // sit apart from the rest of the row behind a hairline: the eye
          // should read "these end the window" before it reads four more
          // icons.
          if (widget.frame != null) ...[
            const SizedBox(width: 8),
            Container(width: 1, height: 20, color: palette.border),
            const SizedBox(width: 8),
            GxFocusSlot(
              slot: FocusSlots.topBarWindowMinimize,
              child: _WindowButton(
                key: const ValueKey('window-minimize'),
                button: GxWindowButton.minimize,
                palette: palette,
                // Down to the taskbar, which is what Windows' own dash does:
                // the window is still there, one click away.
                // Nothing to report: a minimise the OS refused leaves the
                // window where it was.
                onTap: () => unawaited(widget.frame!.minimize()),
              ),
            ),
            GxFocusSlot(
              slot: FocusSlots.topBarWindowMinimizeToTray,
              child: _WindowButton(
                key: const ValueKey('window-minimize-to-tray'),
                button: GxWindowButton.minimizeToTray,
                palette: palette,
                // Out of the taskbar altogether. The tray icon is the way back
                // - its left click and its show line - and the menu it carries
                // is refreshed by hideToTray.
                onTap: () {
                  final t = widget.tray;
                  // Nothing to report: a hide the OS refused leaves the window
                  // visible, which is the state it was already in.
                  if (t != null) unawaited(t.hideToTray());
                },
              ),
            ),
            // A window that cannot be resized has no square on its caption
            // either, so the button follows the window rather than being drawn
            // to do nothing.
            if (widget.frame!.resizable)
              ValueListenableBuilder<bool>(
                valueListenable: widget.frame!.maximized,
                builder: (context, maximized, _) => GxFocusSlot(
                  slot: FocusSlots.topBarWindowMaximize,
                  child: _WindowButton(
                    key: const ValueKey('window-maximize'),
                    button: GxWindowButton.maximize,
                    palette: palette,
                    maximized: maximized,
                    // The toggle every other window's square is: maximise, and
                    // restore from there. The glyph and the label come from the
                    // window's state, so a snap or a double click moves them
                    // too.
                    onTap: () => unawaited(widget.frame!.toggleMaximize()),
                  ),
                ),
              ),
            GxFocusSlot(
              slot: FocusSlots.topBarWindowClose,
              child: _WindowButton(
                key: const ValueKey('window-close'),
                button: GxWindowButton.close,
                palette: palette,
                // Nothing to report: a close the frame refused leaves the window open.
                onTap: () => unawaited(widget.frame!.close()),
              ),
            ),
          ],
        ],

        ),
      ),
    );
  }

  Widget _cover(GxTrack? t, double size) {
    final box = BoxDecoration(
      color: palette.panelBg,
      border: Border.all(color: palette.border),
      borderRadius: BorderRadius.circular(4),
    );
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: box,
      child: t?.cover != null
          ? Image.memory(
              t!.cover!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _noArt(size),
            )
          : _noArt(size),
    );
  }

  /// Cover bytes for a queue row: what the track already carries, else the
  /// shared cache, which reads each path at most once.
  static const double _rowArtSize = 28;

  Uint8List? _rowArt(GxTrack t) {
    if (t.cover != null) return t.cover;
    if (_coverCache.knows(t.path)) return _coverCache.peek(t.path);
    if (_artPending.add(t.path)) {
      gxUnawaited(
        _coverCache.read(t.path).then((_) {
          _artPending.remove(t.path);
          if (mounted) setState(() {});
        }),
        'ART read',
      );
    }
    return null;
  }

  /// The same note tile the now-playing cover falls back to: panel fill, a
  /// note at 0.4 of the box, 0.3 alpha. One fallback, not a fourth one.
  Widget _noArt(double size) => Icon(
    Icons.music_note,
    size: size * 0.4,
    // A graphic that says "no artwork", so it clears 3:1 on the tile; at 0.3
    // alpha it measured 2.5:1 and read as an empty box.
    color: quietTone(palette.text, [palette.panelBg], min: 3.0),
  );

  void _openNowPlaying() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NowPlayingPage(
          engine: engine,
          changes: _tick,
          position: _posN,
          duration: _durN,
          palette: palette,
          library: library,
          onLibraryChanged: () {
            _libChanged();
            setState(() {});
          },
        ),
      ),
    );
  }

  Widget _widePane() {
    // The track whose file is actually open, not whichever row was walked
    // last: after a run of skips gives up there is nothing loaded, and the
    // strip has to say what it says when nothing has played.
    final t = engine.loadedTrack;
    final sub = [
      if (t?.artist != null) t!.artist!,
      if (t?.album != null) t!.album!,
    ].join('  \u00b7  ');
    return GestureDetector(
      onTap: _openNowPlaying,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: LayoutBuilder(
          builder: (context, c) {
            final size = (c.maxWidth - 8).clamp(120.0, 340.0);
            // The cover's width budget is not a height budget, and this pane is
            // where that showed: at 1200x480 with 2x text the pane is 456 tall
            // and the rows under the cover come to about 200, so a 340 cover put
            // the favourite button at 564..608 - 84 px below a 480-tall window.
            // The pane scrolls, so it was reachable, but a control that needs a
            // scroll on the main surface is a control that is not there, and
            // nothing reported it: no overflow, no cut line, just a button
            // outside the window.
            //
            // So the cover is the flexible part, by construction rather than by
            // a share or a painted estimate - both of which I tried, and both of
            // which left the button 7 to 19 px below the pane. The rows under it
            // keep their natural height and the cover scales down to what is
            // left, keeping its square. On a tall window there is more room than
            // the width budget asks for, so nothing changes there.
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  // And when what is left cannot hold a cover worth the name,
                  // there is no cover: at 1200x480 with 2x text the rows take
                  // 183 of the 194 the pane has, and a scaled-down cover came
                  // out 3 px square. A 3 px square is not a smaller cover, it is
                  // a speck - the same rule the lyrics band follows when it says
                  // nothing rather than drawing a slice of a line.
                  child: LayoutBuilder(builder: (context, box) {
                    if (box.maxHeight < 40) return const SizedBox.shrink();
                    return FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _cover(t, size),
                    );
                  }),
                ),
                const SizedBox(height: 16),
                Text(
                  t == null ? tr('GexoPlayer ready') : t.title,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: lcdStyle(palette, size: 18),
                ),
                if (t != null && sub.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _metaLine(
                      t,
                      c.maxWidth,
                      lcdStyle(palette, size: 13).copyWith(
                        // 0.7 of lcdText measured 3.91:1 on the light
                        // palette's LCD fill. Text holds 4.5; quietTone finds
                        // the alpha that does.
                        color: quietTone(palette.lcdText, [palette.lcdBg]),
                      ),
                    ),
                  ),
                _favButton(t),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Artist and album, broken at the separator and never inside a name.
  ///
  /// The line was one string with a two-line budget, so a narrow pane split it
  /// wherever the width ran out: at 1280x720 the panel is 280 wide and "Tone
  /// Poems" came out as "Tone" / "Poems", an album name broken in half under
  /// the track's own name. A break is allowed; a break inside a name is not.
  ///
  /// So the joined line is measured at the width it has. If it fits, it is one
  /// line, exactly as before. If it does not, it is two: the artist, then the
  /// album, each on its own line and each truncated at its own end. The height
  /// budget is unchanged - two lines either way - so the cover still gives way
  /// first, and nothing below moves.
  Widget _metaLine(GxTrack t, double width, TextStyle style) {
    final artist = t.artist;
    final album = t.album;
    final one = [?artist, ?album].join('  \u00b7  ');
    final painter = TextPainter(
      text: TextSpan(text: one, style: style),
      maxLines: 1,
      textAlign: TextAlign.center,
      textDirection: userTextDirection(one),
      // The scaler the text is drawn with, or the measurement is of a smaller
      // string than the one on screen: without it a 1.6x window measured as if
      // it were 1.0x, said the line fitted, and the line then wrapped.
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    if (fits) {
      return UserText(
        one,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: style,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (artist != null)
          UserText(
            artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: style,
          ),
        if (album != null)
          Padding(
            padding: EdgeInsets.only(top: artist == null ? 0 : 2),
            child: UserText(
              album,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
      ],
    );
  }

  /// A queue row's name: "artist \u00b7 title", or the title alone in a row too
  /// narrow to hold both.
  ///
  /// At 320 wide with 1.6x text the joined name was cut to "Gexo..." - the
  /// artist's first word, and nothing that names the track. A whole title is
  /// worth more than an artist beside a cut title.
  ///
  /// The boundary is written down, not judged: below 360 wide, or above 1.3x
  /// text, the artist steps aside. Outside those two numbers nothing changes,
  /// because on an ordinary phone the artist is what tells two recordings of
  /// the same song apart, and there the joined name fits. docs/MEASUREMENT_NOTES
  /// carries the same two numbers.
  static const double queueNarrowWidth = 360;
  static const double queueBigText = 1.3;

  String _queueName(
    GxTrack t,
    BuildContext ctx, {
    double? width,
    TextStyle? style,
  }) {
    final narrow = MediaQuery.sizeOf(ctx).width < queueNarrowWidth;
    // The scaler is read at the row's own size, so a non-linear scaler is
    // measured where the text is drawn rather than at an arbitrary 1.
    final big = MediaQuery.textScalerOf(ctx).scale(13) / 13 > queueBigText;
    if (narrow || big) return t.title;
    // Above those two numbers the joined name is offered first - but "there
    // the joined name fits" was an assumption, and a measurement says
    // otherwise: at 420 the row's name box is 191 wide, "Gexo Quartet · Blue
    // Hour" needs 188 and fits, while "Neon Harbor · Night Drive" needs 240
    // and was cut to "Neon Harbor · Night Dri..." - the artist whole, the
    // title cut. So the row asks the strip's question with the strip's
    // instrument: the longest form that fits, and the title is the form that
    // must always be there.
    if (width != null && style != null) {
      return fitOneLine([t.display, t.title], style, width, ctx);
    }
    return t.display;
  }

  /// The strip's second line: the artist and the album when the pair fits, the
  /// artist alone when it does not.
  ///
  /// Drawn as one string with a one-line budget, the pair was cut to
  /// "Gexo Quartet \u00b7 ..." - a separator with nothing after it, which reads
  /// as a line that was never finished. A separator is only worth drawing when
  /// both sides of it are on the screen.
  String _stripMeta(
    GxTrack t,
    double width,
    TextStyle style,
    BuildContext ctx,
  ) {
    final artist = t.artist ?? '';
    final album = t.album ?? '';
    if (artist.isEmpty) return album;
    if (album.isEmpty) return artist;
    // One question, one place: fitOneLine measures with the scaler the text is
    // drawn with and returns the longest form that fits.
    return fitOneLine(['$artist  \u00b7  $album', artist], style, width, ctx);
  }

  /// The loaded track's name, with the mark when its file is gone.
  ///
  /// The queue row below says "(file missing)"; a strip that named the same
  /// track as if it could play would deny it on the largest line of the screen,
  /// and the strip is what a person reads first. The name is struck and the
  /// words are plain - the shape the queue row and the now-playing notice
  /// already use, so one fact looks the same wherever it is said.
  Widget _trackName(GxTrack t, TextStyle style) {
    if (!t.missing) {
      return UserText(
        t.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: UserText(
            t.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(
              color: Colors.redAccent,
              decoration: TextDecoration.lineThrough,
            ),
          ),
        ),
        // The words shrink with the name rather than overflow it: at 360 with
        // 2x text both pieces together are wider than the strip.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              '  ${tr('(file missing)')}',
              style: const TextStyle(color: Colors.redAccent, fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }

  Widget _nowPlaying() {
    // Mini is a strip: a wide, short frame left at the edge of a screen while
    // something else is in front, so it shows the compact row and nothing more.
    // This used to be a height threshold (under 400), which fought the window:
    // the window was sized from the row, the row changed shape at the size the
    // window chose, and the two settled 37 pixels apart with a band between
    // them. A decision that depends on the height cannot size the height.
    final compact = mini;
    // The track whose file is actually open, not whichever row was walked
    // last: after a run of skips gives up there is nothing loaded, and the
    // strip has to say what it says when nothing has played.
    final t = engine.loadedTrack;
    // Nothing loaded and nothing that could be: the queue is full of files that
    // are not there. "GexoPlayer ready" is what the strip says before anything
    // has played, and in this state it is the least useful sentence in the app,
    // in the place a person goes to find out what happened.
    final dead = t == null && engine.nothingCanPlay;
    final sub = [
      if (t?.artist != null) t!.artist!,
      if (t?.album != null) t!.album!,
    ].join('  \u00b7  ');
    return GestureDetector(
      onTap: _openNowPlaying,
      child: Container(
        // Named so a test can say whether this block is on the page: it is the
        // block that gives way when the queue would drop below one row.
        key: const ValueKey('now-playing-strip'),
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: palette.lcdBg,
          border: Border.all(color: palette.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            _cover(t, compact ? 40 : 64),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  t == null
                      ? UserText(
                          dead
                              ? tr('None of these files can play')
                              : tr('GexoPlayer ready'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dead
                              ? lcdStyle(palette, size: 15).copyWith(
                                  color: Colors.redAccent,
                                )
                              : lcdStyle(palette, size: 15),
                        )
                      : _trackName(t, lcdStyle(palette, size: 15)),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: LayoutBuilder(
                        builder: (_, c) {
                          final style = lcdStyle(palette, size: 12).copyWith(
                            color: quietTone(palette.lcdText, [
                              palette.lcdBg,
                            ]),
                          );
                          return UserText(
                            _stripMeta(t!, c.maxWidth, style, context),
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
            // Nothing playing means nothing to favourite.
            if (t != null) _favButton(t),
          ],
        ),
      ),
    );
  }

  /// The now-playing block reduced to the one thing it must never lose: a row a
  /// thumb can hit that opens the now-playing page.
  ///
  /// The full strip is the block that gives way when the queue would drop below
  /// its floor - but giving it up entirely took the only pointer way into the
  /// now-playing page with it at 360x480 with 2x text. The keyboard's N still
  /// worked, and a player whose main page is only reachable from a keyboard is
  /// not reachable. So the strip has three sizes now: whole, this row, and gone.
  Widget _nowPlayingSlim() {
    // The track whose file is actually open, not whichever row was walked
    // last: after a run of skips gives up there is nothing loaded, and the
    // strip has to say what it says when nothing has played.
    final t = engine.loadedTrack;
    final dead = t == null && engine.nothingCanPlay;
    final title = t?.title ??
        (dead ? tr('None of these files can play') : tr('Nothing playing'));
    return GestureDetector(
      onTap: _openNowPlaying,
      child: Container(
        key: const ValueKey('now-playing-slim'),
        width: double.infinity,
        // The height is the whole row, margins included: the decision above
        // reserved exactly this much for it, and a margin outside the height
        // would quietly take the difference back from the queue.
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        height: _stripTapFloor(context),
        decoration: BoxDecoration(
          color: palette.lcdBg,
          border: Border.all(color: palette.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            _cover(t, 24),
            const SizedBox(width: 8),
            Expanded(
              child: t == null
                  ? UserText(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: lcdStyle(palette, size: 12)
                          .copyWith(color: palette.lcdText),
                    )
                  : _trackName(
                      t,
                      lcdStyle(palette, size: 12)
                          .copyWith(color: palette.lcdText),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// The three-dot menu's actions, kept as one switch so the menu itself is
  /// only a list of items.
  void _moreMenuAction(String v) {
    switch (v) {
      case 'equalizer':
        GxEqSheet.show(
          context,
          engine: engine,
          palette: palette,
          onChanged: _persistSoon,
        );
      case 'appearance':
        _appearance();
      case 'settings':
        _settings();
      case 'shortcuts':
        GxShortcutsSheet.show(context, palette);
      case 'about':
        // One card, one place the app's own facts live (lib/ui/about_dialog.dart).
        showGxAbout(context, palette);
      case 'files':
        _addFiles();
      case 'folder':
        _addFolder();
      case 'library':
        // A route to the library that does not depend on the queue being empty.
        // It was reachable only from the two empty states, so a person whose
        // files had moved had to empty their queue to get at it.
        _openLibrary();
      default:
        if (v.startsWith('sort:')) {
          final name = v.substring(5);
          final pl = engine.playlist;
          setState(() {
            if (name == 'manual') {
              pl.restoreManual();
            } else {
              pl.sortBy(GxSort.values.byName(name));
            }
          });
          _persistSoon();
          _orderBar(pl);
        }
    }
  }

  /// Move the playhead by [seconds], held inside the track.
  ///
  /// The shortcut keys seek by five and thirty; this is the same arithmetic
  /// with the number the person chose, and it stops at both ends instead of
  /// running past them.
  void _skipBy(int seconds) {
    final by = Duration(seconds: seconds);
    var to = pos + by;
    if (to < Duration.zero) to = Duration.zero;
    if (dur > Duration.zero && to > dur) to = dur;
    engine.seek(to);
  }

  /// Put every setting back to what the app ships with, after asking.
  ///
  /// The queue, the playlists and the library are not settings and are left
  /// alone: a person who wants the app fresh is not asking for their music to
  /// be forgotten. The language is left alone for the same kind of reason -
  /// resetting someone into a language they do not read is a trap, not a
  /// default - and the sheet is told to redraw so the chips show the defaults
  /// they have just been put back to.
  Future<void> _confirmResetSettings(void Function(VoidCallback) apply) async {
    final ok = await showGxDialog<bool>(
      context: context,
      palette: palette,
      builder: (d) => GxDialogFrame(
        palette: palette,
        title: Text(tr('Reset all settings')),
        body: Text(
          tr('Every setting goes back to how the app was installed. Your '
              'files, playlists and queue stay.'),
          style: TextStyle(color: palette.text.withValues(alpha: 0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('reset-settings-confirm'),
            style: dangerFilledStyle(palette),
            onPressed: () => Navigator.of(d).pop(true),
            child: Text(tr('Reset')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    apply(() {
      themeMode = GxThemeMode.modern;
      accentColor = null;
      showRemaining = false;
      replayGain = false;
      gxUnawaited(engine.setReplayGain(false), 'REPLAYGAIN reset');
      fadeMs = 0;
      gxUnawaited(engine.setTrackFade(Duration.zero), 'FADE reset');
      _nativeTitleBar = false;
      gxUnawaited(_setNativeTitleBar(false), 'TITLEBAR reset');
      startInTray = false;
      defaultSpeed = 1.0;
      gxUnawaited(engine.setSpeed(1.0), 'DEFAULT speed reset');
      defaultRepeat = GxRepeat.off;
      defaultShuffle = false;
      resumePosition = false;
      engine.resumeFloor = AudioEngine.resumeMinLength;
      skipSeconds = 0;
      listFontScale = 1.0;
    });
  }

  /// The palette as the tray menu needs it: the colours it draws with, and
  /// nothing else.
  GxTrayLook _lookFor(GxPalette p) => GxTrayLook(
    background: p.panelBg.toARGB32(),
    text: p.text.toARGB32(),
    hover: Color.alphaBlend(p.accent.withValues(alpha: 0.28), p.panelBg)
        .toARGB32(),
    divider: p.border.toARGB32(),
    quiet: p.quietText.toARGB32(),
  );

  /// Tells the tray menu about a new palette, if it is new.
  void _syncTrayLook() {
    final tray = widget.tray;
    if (tray == null) return;
    final look = _lookFor(palette);
    if (_trayLook != null &&
        _trayLook!.background == look.background &&
        _trayLook!.text == look.text &&
        _trayLook!.hover == look.hover &&
        _trayLook!.divider == look.divider) {
      return;
    }
    _trayLook = look;
    tray.setLook(look);
  }

  /// The bar a sort change raises: which order is on now, and the one tap back
  /// to the person's own.
  ///
  /// A sort is one press away from losing an arrangement that took a while to
  /// build, and the press that does it is a menu row beside four others. So the
  /// way back sits in the same bar as the change, for as long as the change is
  /// worth mentioning, and the bar says which order it applied rather than
  /// leaving the list to be read.
  void _orderBar(GxPlaylist pl) {
    final manual = pl.sort == null;
    final said = switch (pl.sort) {
      GxSort.title => tr('Sorted by title'),
      GxSort.artist => tr('Sorted by artist'),
      GxSort.album => tr('Sorted by album'),
      GxSort.fileName => tr('Sorted by file name'),
      GxSort.duration => tr('Sorted by length'),
      null => tr('Back to your own order'),
    };
    if (manual) {
      gxToast(context, SnackBar(content: Text(said)));
      return;
    }
    gxToast(
      context,
      gxActionSnackBar(
        context,
        content: Text(said),
        action: SnackBarAction(
          label: tr('My order'),
          onPressed: () {
            setState(() => pl.restoreManual());
            _persistSoon();
            gxToast(context, SnackBar(content: Text(tr('Back to your own order'))));
          },
        ),
      ),
    );
  }

  List<Widget> _moreMenuChildren(double maxWidth, bool compact) {
    // The label arrives already translated: tr() is called at each call site
    // with a literal, which is what the l10n scan can read and check against
    // the Arabic catalogue. A tr(label) here translated a value nothing could
    // verify, and the scan caught it.
    // The check is what says which order is on now. A menu that lists five
    // sorts and no answer to "which one am I looking at" makes a person press
    // one to find out, which is the press that loses their arrangement.
    MenuItemButton item(String value, String label, {bool checked = false}) =>
        MenuItemButton(
          // Named so a test can measure where a row lands, the way the quick
          // add menu's rows are measured.
          key: ValueKey('more-menu-$value'),
          onPressed: () => _moreMenuAction(value),
          leadingIcon: checked
              ? Icon(Icons.check, size: 16, color: palette.accentText)
              : null,
          child: Text(label),
        );
    final items = <Widget>[
      if (compact) ...[
        item('equalizer', tr('Equalizer')),
        item('appearance', tr('Appearance')),
        const Divider(height: 1),
      ],
      item('settings', tr('Settings')),
      item('shortcuts', tr('Keyboard shortcuts')),
      const Divider(height: 1),
      item('library', tr('Open the library')),
      if (!_quickAddInHeader) ...[
        item('files', tr('Add files')),
        item('folder', tr('Add folder')),
      ],
      const Divider(height: 1),
      // First, because it is the default and because it is the way back from
      // everything under it. It is always selectable: before anything has been
      // dragged it means the order the tracks were added in, which is a real
      // order and not an empty promise.
      item('sort:manual', tr('My order'), checked: engine.playlist.sort == null),
      item('sort:title', tr('Sort by title'),
          checked: engine.playlist.sort == GxSort.title),
      item('sort:artist', tr('Sort by artist'),
          checked: engine.playlist.sort == GxSort.artist),
      item('sort:album', tr('Sort by album'),
          checked: engine.playlist.sort == GxSort.album),
      item('sort:fileName', tr('Sort by file name'),
          checked: engine.playlist.sort == GxSort.fileName),
      item('sort:duration', tr('Sort by length'),
          checked: engine.playlist.sort == GxSort.duration),
      const Divider(height: 1),
      // Last, where an About belongs: it is not part of the player's work.
      item('about', tr('About GexoPlayer')),
    ];
    // Each row held to the window's width: the same clamp the playlists menu
    // needs, so a long translation cannot push the menu off the edge.
    return [
      for (final w in items)
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: w,
        ),
    ];
  }

  /// The playlists menu's actions, kept as one switch so the menu itself is
  /// only a list of items.
  Future<void> _playlistMenuAction(String v) async {
              if (v.startsWith('pl:')) {
                final p = library.playlistById(v.substring(3));
                if (p == null || p.id == _playlistId) return;
                final go = await _keepOrDrop();
                if (!go) return;
                await _openPlaylist(p);
                return;
              }
              switch (v) {
                case 'library':
                  await _playlistSheet();
                case 'save':
                  await _savePlaylist();
                case 'import':
                  await _importM3u();
                case 'export':
                  await _exportM3u();
                case 'clear':
                  // Ask first, then undo as well. Clearing empties the queue
                  // the user is listening to, and the undo that follows lives
                  // in a snackbar a thumb can miss - so the confirm is the
                  // guard and the undo is the second chance, not one standing
                  // in for the other.
                  await _clearPlaylistConfirmed();
              }
  }

  List<Widget> _playlistMenuChildren(double maxWidth) {
    final list = library.playlistsByName();
    final items = <Widget>[
      GxFocusSlot(
        slot: FocusSlots.plMenuItem(0),
        child: MenuItemButton(
        key: const ValueKey('plmenu-library'),
        onPressed: () => _playlistMenuAction('library'),
        child: Row(
          children: [
            Icon(Icons.library_music, size: 18, color: palette.accentText),
            const SizedBox(width: 10),
            Text(tr('Playlist library')),
          ],
        ),
      )),
      // No placeholder and no disabled row when nothing is saved: the menu is
      // the four actions and nothing else, which is what a fresh install shows.
      if (list.isNotEmpty) const Divider(height: 1),
      for (final p in list)
        GxFocusSlot(
          slot: FocusSlots.plMenuItem(1),
          child: MenuItemButton(
          key: ValueKey('plmenu-${p.id}'),
          onPressed: () => _playlistMenuAction('pl:${p.id}'),
          child: UserText(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.text,
              fontWeight: p.id == _playlistId
                  ? FontWeight.bold
                  : FontWeight.normal,
            ),
          ),
        )),
      if (list.isNotEmpty) const Divider(height: 1),
      GxFocusSlot(
        slot: FocusSlots.plMenuItem(2),
        child: MenuItemButton(
        key: const ValueKey('plmenu-save'),
        onPressed: () => _playlistMenuAction('save'),
        child: Text(tr('Save current playlist')),
      )),
      GxFocusSlot(
        slot: FocusSlots.plMenuItem(3),
        child: MenuItemButton(
        key: const ValueKey('plmenu-import'),
        onPressed: () => _playlistMenuAction('import'),
        child: Text(tr('Import M3U playlist')),
      )),
      GxFocusSlot(
        slot: FocusSlots.plMenuItem(4),
        child: MenuItemButton(
        key: const ValueKey('plmenu-export'),
        onPressed: () => _playlistMenuAction('export'),
        child: Text(tr('Export as M3U')),
      )),
      // Destructive, so it sits apart from the benign actions and asks first: a
      // thumb reaching for Export must not land on this, and the undo snackbar
      // that follows is not a substitute for a confirm on a menu item.
      const Divider(height: 1),
      GxFocusSlot(
        slot: FocusSlots.plMenuItem(5),
        child: MenuItemButton(
        key: const ValueKey('plmenu-clear'),
        onPressed: () => _playlistMenuAction('clear'),
        child: Row(
          children: [
            Icon(
              Icons.delete_sweep_outlined,
              size: 18,
              color: palette.dangerText,
            ),
            const SizedBox(width: 10),
            Text(
              tr('Clear playlist'),
              style: TextStyle(color: palette.dangerText),
            ),
          ],
        ),
      )),
    ];
    // Each row is held to the window's width: a saved playlist's name can be
    // longer than a narrow window, and a menu that sizes itself to its longest
    // row hangs off the edge in RTL.
    return [
      for (final w in items)
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: w,
        ),
    ];
  }

  /// One queue row's actions, in the order the menu reads them.
  ///
  /// Each row is held to the window's width for the same reason the playlists
  /// menu is: MenuAnchor does not clamp itself, and an Arabic item longer than
  /// a narrow window would hang off the edge.
  List<Widget> _rowMenuChildren(GxPlaylist pl, int i, double maxWidth) {
    MenuItemButton item(
      String value,
      Widget child, {
      bool enabled = true,
      Widget? leadingIcon,
    }) => MenuItemButton(
      onPressed: enabled ? () => _rowMenuAction(pl, i, value) : null,
      leadingIcon: leadingIcon,
      child: child,
    );
    final items = <Widget>[
      item('next', Text(tr('Play next'))),
      item('edit', Text(tr('Edit tags'))),
      item('select', Text(tr('Select tracks'))),
      const Divider(height: 1),
      item('up', Text(tr('Move up')), enabled: i > 0),
      item('down', Text(tr('Move down')), enabled: i < pl.tracks.length - 1),
      item('top', Text(tr('Move to top')), enabled: i > 0),
      item(
        'bottom',
        Text(tr('Move to bottom')),
        enabled: i < pl.tracks.length - 1,
      ),
      const Divider(height: 1),
      // Destructive and iconic, as it was before the menu changed shape:
      // destructive_ui_test asserts both, and a shape change is no reason to
      // lose either.
      item(
        'remove',
        Text(tr('Remove'), style: TextStyle(color: palette.dangerText)),
        leadingIcon: Icon(
          Icons.remove_circle_outline,
          size: 18,
          color: palette.dangerText,
        ),
      ),
    ];
    return [
      for (final w in items)
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: w,
        ),
    ];
  }

  /// What each row action does, kept as one switch so the menu is only a list.
  void _rowMenuAction(GxPlaylist pl, int i, String v) {
    switch (v) {
      case 'next':
        setState(() => pl.playNext(i));
      case 'edit':
        _editTags(i);
      case 'select':
        _startSelect(pl.tracks[i]);
      case 'up':
        if (pl.moveUp(i)) setState(() {});
        _persistSoon();
      case 'down':
        if (pl.moveDown(i)) setState(() {});
        _persistSoon();
      case 'top':
        if (pl.moveToTop(i)) setState(() {});
        _persistSoon();
      case 'bottom':
        if (pl.moveToBottom(i)) setState(() {});
        _persistSoon();
      case 'remove':
        _removeAt(i);
    }
  }

  /// A node for a row that keeps it out of the Tab order and never holds
  /// focus. ListTile and the overflow button want a node; the queue's own node
  /// is the stop, so these exist only to be skipped.
  FocusNode _rowTabNode(String path) => _rowTabNodes.putIfAbsent(
    path,
    () => FocusNode(debugLabel: 'gx-queue-row', skipTraversal: true),
  );

  /// The keys the queue answers while its node has focus. Down and up walk the
  /// cursor, Enter plays it, the arrow that points at the trailing edge opens
  /// that row's menu and the other arrow - or Escape - closes it.
  KeyEventResult _queueKey(GxPlaylist pl, KeyEvent event) {
    if (event is! KeyDownEvent || pl.tracks.isEmpty) {
      return KeyEventResult.ignored;
    }
    final at = _queueAt.clamp(0, pl.tracks.length - 1);
    final menu = _rowMenus[pl.tracks[at].path];
    final into = GxL10n.rtl
        ? LogicalKeyboardKey.arrowLeft
        : LogicalKeyboardKey.arrowRight;
    final out = GxL10n.rtl
        ? LogicalKeyboardKey.arrowRight
        : LogicalKeyboardKey.arrowLeft;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() => _queueAt = (at + 1).clamp(0, pl.tracks.length - 1));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() => _queueAt = (at - 1).clamp(0, pl.tracks.length - 1));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      setState(() => _queueAt = 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      setState(() => _queueAt = pl.tracks.length - 1);
      return KeyEventResult.handled;
    }
    if (key == into) {
      menu?.open();
      return KeyEventResult.handled;
    }
    if (key == out || key == LogicalKeyboardKey.escape) {
      menu?.close();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      gxUnawaited(
        engine.playIndex(at).then((_) => _persistSoon()),
        'PLAY from the keyboard',
        onFailed: (_) => _notice(tr('That track could not be played')),
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _row(GxPlaylist pl, int i, {Key? key}) {
    // The list's own size, applied where the list is drawn rather than to the
    // whole page: the settings sheet that changes it is not the list, and a
    // person reading one at 2x should not have the other shrink under them.
    if (listFontScale == 1.0) return _rowAt(pl, i, key: key);
    final ambient = MediaQuery.textScalerOf(context).scale(13) / 13;
    // The key stays on the outside: a reorderable list identifies its items by
    // the key of the widget it is handed, and a wrapper without one is a list
    // that will not build.
    return KeyedSubtree(
      key: key,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(ambient * listFontScale),
        ),
        child: _rowAt(pl, i),
      ),
    );
  }

  Widget _rowAt(GxPlaylist pl, int i, {Key? key}) {
    final t = pl.tracks[i];
    final selected = i == pl.index;
    final queued = pl.queue.indexOf(t);
    final fg = selected ? palette.playlistSelectedText : palette.playlistText;
    return KeyedSubtree(
      key: key,
      // The cursor is marked with an outline, not only a wash: the row under it
      // may be the playing row, which already carries the solid highlight, and
      // a cursor you cannot see on one row is not a cursor.
      child: DecoratedBox(
        key: i == _queueAt ? const ValueKey('queue-cursor') : null,
        // Foreground, so the outline paints over the row rather than insetting
        // it. A Container's border pads its child by the border width, and that
        // one pixel per row breaks the fixed pitch the reveal math is written
        // against: the row under the cursor came out 41 tall against a declared
        // 40, and the CI pitch test is what caught it.
        position: DecorationPosition.foreground,
        decoration: i == _queueAt
            ? BoxDecoration(
                border: Border.all(
                  color: palette.accent.withValues(
                    alpha: _queueFocus.hasFocus ? 0.9 : 0.3,
                  ),
                ),
              )
            : const BoxDecoration(),
        child: ConstrainedBox(
        // 44 is the smallest a row may be and still be a thumb target, and the
        // dense compact tile drew 40 - measured at the window's floor, where
        // the row is the same 40 whatever the text size. The row keeps its
        // dense look and gains the four pixels the guideline asks for.
        constraints: const BoxConstraints(minHeight: 44),
        child: ListTile(
        // A stable handle for tests and for anything that needs to point at a
        // row: the name drawn on it changes with the width (the artist steps
        // aside below 360 or above 1.3x text), so the name is not an identity.
        key: ValueKey('queue-row-${t.path}'),
        // Out of the Tab order and never focused: the queue's own node is the
        // stop, and the row under the cursor is drawn from _queueAt.
        focusNode: _rowTabNode(t.path),
        tileColor: selected
            ? palette.playlistSelectedBg
            : i == _queueAt
            // The cursor carries the full highlight while the queue has focus,
            // and a quieter one after it leaves - a cursor that vanishes makes
            // the person hunt for their place.
            ? palette.accent.withValues(
                alpha: _queueFocus.hasFocus ? 0.18 : 0.06,
              )
            : null,
        dense: true,
        visualDensity: gxCompact,
        leading: _selecting
            ? Checkbox(
                value: _sel.contains(t),
                visualDensity: VisualDensity.compact,
                onChanged: (_) => _toggleSel(t),
              )
            : SizedBox(
                width: 60,
                child: Row(
                  children: [
                    // The art takes the leading edge in both directions; the
                    // number (or the play glyph) sits between it and the title,
                    // in a slot of its own so a row does not shift when it
                    // starts playing.
                    Container(
                      width: _rowArtSize,
                      height: _rowArtSize,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: palette.panelBg,
                        border: Border.all(
                          color: palette.border.withValues(alpha: 0.6),
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: _rowArt(t) != null
                          ? Image.memory(
                              _rowArt(t)!,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) => _noArt(_rowArtSize),
                            )
                          : _noArt(_rowArtSize),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 22,
                      child: selected
                          ? Icon(
                              Icons.play_arrow,
                              size: 16,
                              color: palette.playlistSelectedText,
                            )
                          // The number never wraps: at 2x the monospace digits are
                          // wider than this 22px slot, and a number that wrapped
                          // put its full stop on a second line that the box then
                          // cut. Scaling it down keeps the slot's width, which is
                          // what lines the titles up.
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                '${i + 1}.',
                                maxLines: 1,
                                softWrap: false,
                                // Digits and their full stop read left to
                                // right even in Arabic, or it renders as ".2".
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  // 0.6 of playlistText measured 4.10:1 on the
                                  // light palette - under the 4.5 small text
                                  // holds. quietTone walks the alpha up until
                                  // the tone clears it on the row's surfaces.
                                  color: quietTone(palette.playlistText, [
                                    palette.playlistBg,
                                    palette.playlistSelectedBg,
                                  ]),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
        // Two pieces, not one string. A Latin name and an Arabic marker in a
        // single Text resolve their own order and one strike runs through both,
        // so the row reads as cancelled rather than marked. The name is the
        // dead thing; the words that say why are not.
        //
        // Two marks share that shape because they are one thing to the person -
        // this row will not play - and two things to the library: a file that is
        // gone, which a rescan can bring back, and a file that is there and will
        // not play, which it cannot. The words are the difference.
        title: (t.missing || t.failed)
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: UserText(
                      t.display,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        decoration: TextDecoration.lineThrough,
                        color: Colors.redAccent,
                        fontWeight: selected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                  // At 360 with 2x text the two pieces together are wider than
                  // the row: the name ellipsizes and the words scale down,
                  // rather than the row drawing its overflow stripes.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        '  ${tr(t.missing ? '(file missing)' : '(playback failed)')}',
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final style = TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: fg,
                    fontWeight:
                        selected ? FontWeight.bold : FontWeight.normal,
                  );
                  return UserText(
                    _queueName(
                      t,
                      context,
                      width: constraints.maxWidth,
                      style: style,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  );
                },
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (queued >= 0)
              Padding(
                // Directional, not "right": the queue badge sits at the row's
                // start, and in Arabic that start is the right edge, so a
                // physical right inset lands on the badge's outer side and
                // crowds the duration instead of separating them. Identical in
                // English. No test reaches this: the badge only appears on a
                // track that is also queued, and no fixture builds that yet.
                padding: EdgeInsetsDirectional.only(end: 6),
                child: Text(
                  'Q${queued + 1}',
                  style: TextStyle(
                    color: palette.accentText,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            if (t.duration != null)
              Text(
                _fmt(t.duration!),
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: palette.playlistText.withValues(alpha: 0.7),
                ),
              ),
            if (!_selecting)
              MenuAnchor(
                // The same clamp every converted menu carries: MenuAnchor does
                // not hold itself to the window the way PopupMenuButton does,
                // and a long Arabic item in a narrow window hung off the edge.
                style: MenuStyle(
                  minimumSize: WidgetStatePropertyAll(
                    Size(MediaQuery.sizeOf(context).width - 16, 0),
                  ),
                  maximumSize: WidgetStatePropertyAll(
                    Size(
                      MediaQuery.sizeOf(context).width - 16,
                      MediaQuery.sizeOf(context).height - 16,
                    ),
                  ),
                ),
                // The name reaches the button's own node through GxIconButton,
                // which is the whole reason this is not a PopupMenuButton in a
                // Semantics(container: true) any more: a container's name is
                // not the button's name, and a screen reader said "button".
                builder: (context, controller, child) {
                  // Kept so the keyboard can open this row's menu from the
                  // queue's own node: the button is not a Tab stop.
                  _rowMenus[t.path] = controller;
                  return GxIconButton(
                  key: ValueKey('track-actions-$i'),
                  focusNode: _rowTabNode('menu:${t.path}'),
                  tooltip: tr('Track actions'),
                  visualDensity: gxCompact,
                  icon: Icon(
                    Icons.more_horiz,
                    size: 18,
                    color: palette.playlistText.withValues(alpha: 0.7),
                  ),
                  onPressed: () =>
                      controller.isOpen ? controller.close() : controller.open(),
                  );
                },
                menuChildren: _rowMenuChildren(
                  pl,
                  i,
                  MediaQuery.sizeOf(context).width - 16,
                ),
              ),
          ],
        ),
        onLongPress: () => _startSelect(t),
        onTap: () {
          if (_selecting) {
            _toggleSel(t);
            return;
          }
          gxUnawaited(
            engine.playIndex(i).then((_) => _persistSoon()),
            'PLAY from the queue',
            onFailed: (_) => _notice(tr('That track could not be played')),
          );
        },
        ),
        ),
      ),
    );
  }

  /// Bring the playing row into view - but only when it is actually out of
  /// view, and never while the user is scrolling the queue himself: motion he
  /// did not ask for takes away the row he was reading.
  void _revealCurrent(GxPlaylist pl) {
    if (_query.trim().isNotEmpty) return;
    final i = pl.index ?? -1;
    if (i < 0 || _revealedIndex == i || _revealQueued) return;
    if (!_scrollQuiet) return;
    _revealQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealQueued = false;
      if (!mounted || !_queueScroll.hasClients) return;
      final pos = _queueScroll.position;
      final top = i * _queueRowHeight;
      final bottom = top + _queueRowHeight;
      final visible = pos.pixels;
      final visibleTo = visible + pos.viewportDimension;
      if (top >= visible && bottom <= visibleTo) {
        _revealedIndex = i;
        return;
      }
      _revealedIndex = i;
      // Land it in the middle of the panel, not at an edge where it reads as
      // the last row the list happened to stop on.
      final target = (top - (pos.viewportDimension - _queueRowHeight) / 2)
          .clamp(0.0, pos.maxScrollExtent);
      _queueScroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  /// The user has the queue under his thumb. Suspend the reveal until he has
  /// been still for a moment, then let it run if the row is still out of view.
  void _noteManualScroll() {
    _scrollQuiet = false;
    _quietTimer?.cancel();
    _quietTimer = Timer(const Duration(seconds: 4), () {
      _scrollQuiet = true;
      if (mounted) setState(() {});
    });
  }

  /// The chip's declared 44 for a thumb plus the 2 above it: what the queue
  /// header cannot go below, because every part of it is a target or a line.
  static const double _queueHeaderFloor = 46.0;

  /// One queue row at the scale in force, plus the margin the floor keeps above
  /// it. Measured: the row is 44 at 1x, where the tile's declared minimum
  /// decides, and 55 at 2x, where its own lines do - so the row is
  /// max(44, 28 scaled), and the floor is that plus [_queueRowMargin]. A floor
  /// equal to the row itself passes today and clips by a pixel the first time a
  /// scale lands between two integers or a font renders a hair taller.
  static double _queueRowFloor(BuildContext context) =>
      math.max(44.0, MediaQuery.textScalerOf(context).scale(28.0)) +
      _queueRowMargin;

  static const double _queueRowMargin = 4.0;

  /// The smallest the now-playing row may be and still be a thumb target: the
  /// 44 the rest of the app holds to, or its own line when the text is larger.
  static double _stripTapFloor(BuildContext context) =>
      math.max(44.0, MediaQuery.textScalerOf(context).scale(28.0)) +
      _queueRowMargin;

  /// The now-playing strip at the scale in force: its cover is a declared 64,
  /// its padding 16 and its margins 14, and its lines are what grow with the
  /// text. 96 at 1x is that block's own minimum, and a strip given less than it
  /// is a strip with its text cut.
  static double _stripFloor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(96);

  /// What the page gives the queue and the strip, given the room it has.
  ///
  /// This is the whole of the rule, as arithmetic rather than as a picture: the
  /// queue's floor is reserved first, then the strip is offered the whole block,
  /// then the tap row, and if neither fits it is not drawn. Kept pure so its
  /// cases can hand it a body one pixel short of a row without needing a window
  /// the app cannot be - the window manager will not make one, so a render-level
  /// test of that state would be asserting something that cannot happen.


  Widget _playlistView(GxPlaylist pl) {
    // The page gives this panel whatever the now-playing block leaves, and at
    // 360x480 with 2x text that was 24 pixels - less than the header alone, so
    // the column overflowed by 22 and drew its stripes. The header is the fixed
    // part here, the way the actions are in a dialog: when the room left is
    // shorter than the header, the header is what is shown and it scrolls,
    // instead of a body that has no room and a header cut by the edge.
    return LayoutBuilder(
      builder: (_, c) {
        if (c.maxHeight < _queueHeaderFloor) {
          // Not even the header fits. The header keeps its own scroll, and when
          // the queue is empty the empty state scrolls with it: that state is the
          // only thing on the screen saying how to add tracks, and at 360x480
          // with 2x text in English it was not drawn at all - the panel was
          // shorter than the header and the body had no room, with no overflow
          // warning anywhere. The empty body has no list in it, so it can sit in
          // a scroll view; the non-empty one is a list and cannot.
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _queueHeader(pl),
                if (pl.tracks.isEmpty) _queueBody(pl),
              ],
            ),
          );
        }
        return Column(
          children: [
            _queueHeader(pl),
            Expanded(child: _queueBody(pl)),
          ],
        );
      },
    );
  }

  Widget _queueHeader(GxPlaylist pl) {
    final total = pl.totalDuration;
    final n = pl.tracks.length;
    final missing = pl.tracks.where((t) => t.missing).length;
    final filtering = _query.trim().isNotEmpty;
    final found = filtering ? pl.search(_query).length : 0;
    // The count and the summed length, exactly as the queue has them. An
    // unknown length is being removed at its source - the queue is rebuilt
    // from the index now - rather than hidden here.
    //
    // A total that leaves the rows that cannot play out of it is the same lie in
    // a smaller font: a queue of three files that are gone summed to 0:00, which
    // reads as three zero-length tracks rather than three unknown ones, and the
    // header is the first thing read. So a queue with anything missing says how
    // many are missing and gives no duration at all.
    // A sum of the lengths that are known, printed as the queue's length, is a
    // wrong number in the first second of every launch: the tags are still
    // being read, so a queue of twelve summed 4:10 and said so. The count is
    // shown alone until every length is known - the same rule as a queue with
    // rows that cannot play, and it fills in as the lengths arrive.
    final known = pl.knownDurations;
    final label = filtering
        ? '$found / $n'
        : missing > 0
        ? '${trTracks(n)}  ·  $missing ${tr('missing')}'
        : known < n
        ? trTracks(n)
        : '${trTracks(n)}  ·  ${_fmt(total)}';
    final current = _currentPlaylist;
    final dirty = _queueDirty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 4, 0),
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Row(
        children: [
          Flexible(
            flex: 5,
            child: GxFocusSlot(
              slot: FocusSlots.queueChip,
              child: InkWell(
              key: const ValueKey('playlist-chip'),
              onTap: _playlistSheet,
              borderRadius: BorderRadius.circular(12),
              // The chip was sized to its text and came out 23 tall. A thumb cannot be
              // asked to hit that: the tap area is held to 44 and the text sits
              // centred inside it. Nothing is drawn in the extra space - the chip
              // has no fill - so the row looks the same.
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      current == null ? Icons.queue_music : Icons.playlist_play,
                      size: 14,
                      color: palette.accentText,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: UserText(
                        current?.name ?? tr('Queue'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 12,
                          fontWeight: current == null
                              ? FontWeight.normal
                              : FontWeight.bold,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.arrow_drop_down,
                      size: 16,
                      color: palette.quietText,
                    ),
                  ],
                ),
              )),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // An empty queue has no count to report, and a count of nothing is a
          // line of room the empty state could use. The chip stays: it is the only
          // in-place way to another playlist, and taking it away from an empty
          // queue would make the app worse while fixing a sliver.
          if (n > 0)
            Flexible(
              flex: 4,
              child: Text(
                label,
                key: const ValueKey('queue-total'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.quietText,
                  fontSize: 11,
                ),
              ),
            ),
          if (dirty)
            GxFocusSlot(
              slot: FocusSlots.queueSave,
              child: GxIconButton(
              key: const ValueKey('queue-save'),
              tooltip: tr('Save changes'),
              visualDensity: gxCompact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 24),
              iconSize: 15,
              icon: Icon(Icons.save, color: palette.accentText),
              onPressed: () {
                _saveCurrentQueue();
                setState(() {});
              },
              ),
            ),
          GxFocusSlot(
            slot: FocusSlots.queueSelect,
            child: GxIconButton(
            key: const ValueKey('queue-select'),
            tooltip: tr(_selecting ? 'Done' : 'Select tracks'),
            visualDensity: gxCompact,
            padding: EdgeInsets.zero,
            // 44 square, not 28x24: the small box was sized to fit the strip and
            // left a target a thumb cannot hit. The glyph inside is still 16.
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            iconSize: 16,
            icon: Icon(
              _selecting ? Icons.close : Icons.checklist,
              color: _selecting ? palette.accentText : palette.text,
            ),
            onPressed: () {
              if (_selecting) {
                _exitSelect();
              } else {
                _startSelect(null);
              }
            },
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _selectionBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: palette.panelBg,
        border: Border.all(color: palette.accent),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${tr('Selected')}: ${_sel.length}',
            style: TextStyle(color: palette.text, fontSize: 12),
          ),
          // 44 tall, not 40: these are the actions a thumb uses again and again
          // while the mode is open, and gxCompact is the density that leaves a
          // target at 44 instead of Material's compact 40. The glyphs are
          // unchanged - the box grows around them.
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: gxCompact,
              minimumSize: const Size(0, 44),
            ),
            onPressed: _sel.isEmpty ? null : _moveSelectedTop,
            child: Text(tr('Move to top')),
          ),
          TextButton.icon(
            style: dangerButtonStyle(palette).copyWith(
              visualDensity: gxCompact,
              minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
            ),
            onPressed: _sel.isEmpty ? null : _removeSelected,
            icon: const Icon(Icons.remove_circle_outline, size: 16),
            label: Text(tr('Remove')),
          ),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: gxCompact,
              minimumSize: const Size(0, 44),
            ),
            onPressed: _exitSelect,
            child: Text(tr('Done')),
          ),
        ],
      ),
    );
  }

  Widget _queueBody(GxPlaylist pl) {
    _revealCurrent(pl);
    final matches = pl.search(_query);
    final filtering = _query.trim().isNotEmpty;
    final playingHidden =
        filtering && pl.index != null && !matches.contains(pl.index);
    // One Tab stop for the whole queue. The queue's own node holds focus in
    // both directions; the rows are drawn from the cursor and never take it.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: GxFocusSlot(
        slot: FocusSlots.queueList,
        child: Focus(
          focusNode: _queueFocus,
          onFocusChange: (_) => setState(() {}),
          onKeyEvent: (node, event) => _queueKey(pl, event),
          child: Container(
      key: const ValueKey('queue-body'),
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Material(
        color: palette.playlistBg,
        child: pl.tracks.isEmpty
            // The shared empty-state shape, like every other empty list in the
            // app: an icon, the name of what is empty, and the way out. This
            // panel used to be a bare line of text and a button.
            ? GxEmptyState(
                palette: palette,
                icon: Icons.queue_music,
                title: _emptyPlaylistName == null
                    ? tr('Nothing queued yet.')
                    : tr('This playlist is empty.'),
                action: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Two first-run paths: files straight into the queue, or a
                    // folder into the library, which is what a new user wants
                    // when the library is still empty. With an empty playlist
                    // loaded, files added to the queue would fill the queue and
                    // leave the playlist empty, so the action is the one that
                    // fills the playlist.
                    if (_emptyPlaylistName != null)
                      FilledButton.icon(
                        key: const ValueKey('empty-add-library'),
                        onPressed: () => _openLibrary(
                          forPlaylist: library.playlistById(_playlistId),
                        ),
                        icon: const Icon(Icons.library_music),
                        label: Text(tr('Add from the library')),
                      )
                    else
                      FilledButton.icon(
                        key: const ValueKey('empty-add-files'),
                        onPressed: _addFiles,
                        icon: const Icon(Icons.library_music),
                        label: Text(tr('Add files')),
                      ),
                    if (widget.persist && _emptyPlaylistName == null) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        key: const ValueKey('empty-scan-folder'),
                        // The scan returns its sentence and this row used to
                        // drop it: a scan started from the empty queue said
                        // nothing at all, whatever happened.
                        onPressed: () async {
                          final msg = await _scanFolder();
                          if (msg != null) _notice(msg);
                        },
                        icon: const Icon(Icons.create_new_folder),
                        label: Text(tr('Scan a folder')),
                      ),
                    ],
                  ],
                ),
              )
            : filtering
            ? Column(
                children: [
                  // A filtered list with no playing row and no word about it
                  // reads as a bug: the track is playing, it is simply not
                  // matching. Say so, and give one tap out.
                  if (playingHidden)
                    Container(
                      key: const ValueKey('queue-playing-hidden'),
                      width: double.infinity,
                      color: palette.panelBg,
                      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.play_arrow,
                            size: 14,
                            color: palette.accentText,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: UserText(
                              tr('The playing track is hidden by the search'),
                              maxLines: 2,
                              style: TextStyle(
                                color: palette.text,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const ValueKey('queue-show-playing'),
                            onPressed: () => setState(() {
                              _query = '';
                              _searchCtl.clear();
                            }),
                            child: Text(tr('Clear search')),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: matches.isEmpty
                        ? GxEmptyState(
                            palette: palette,
                            icon: Icons.search_off,
                            title: tr('Nothing matches that'),
                            message: tr('Try a shorter word.'),
                            // Sized to its text it came out 23 tall, which a thumb cannot hit; the
                            // tap area is held to 44 with nothing drawn in the extra space.
                            action: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: TextButton.icon(
                              key: const ValueKey('queue-clear-search'),
                              onPressed: () => setState(() {
                                _query = '';
                                _searchCtl.clear();
                              }),
                              icon: const Icon(Icons.close, size: 18),
                              label: Text(tr('Clear search')),
                            )),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (_, k) =>
                                _row(pl, matches[k], key: ValueKey(matches[k])),
                          ),
                  ),
                ],
              )
            : NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  // A drag is the user's own doing. Our own animation and the
                  // position ticking are not, so only a drag suspends the
                  // reveal.
                  final dragged =
                      (n is ScrollStartNotification && n.dragDetails != null) ||
                      (n is ScrollUpdateNotification && n.dragDetails != null);
                  if (dragged) _noteManualScroll();
                  return false;
                },
                child: ReorderableListView.builder(
                  scrollController: _queueScroll,
                  buildDefaultDragHandles: true,
                  proxyDecorator: (child, index, animation) =>
                      _dragProxy(child, animation),
                  itemCount: pl.tracks.length,
                  // The same contract as above: onReorderItem reports the
                  // final index, so the old "-1 when moving down" adjustment is
                  // exactly what must not be here any more.
                  onReorderItem: (oldIndex, newIndex) {
                    setState(() {
                      pl.move(oldIndex, newIndex);
                    });
                    _persistSoon();
                  },
                  itemBuilder: (_, i) =>
                      _row(pl, i,
                          key: i == 0
                              ? _firstQueueRow
                              : ObjectKey(pl.tracks[i])),
                ),
              ),
      ),
          ),
        ),
      ),
    );
  }

  /// The row that is being dragged, in the direction the list is laid out in.
  ///
  /// A drag proxy is built in the app's Overlay, which sits above the page and
  /// above any sheet it opened, and the Overlay's own direction is the root's -
  /// left to right - whatever the list was reading. So a row dragged in an
  /// Arabic list came out mirrored for as long as it was in the air: the handle
  /// jumped to the other edge, the edit and remove buttons went with it and the
  /// name changed sides, while every row around it stayed where it was. He
  /// photographed exactly that, in the playlist editor.
  ///
  /// The direction is read where the list lives and handed to the proxy, which
  /// is the one place the tree cannot supply it: a row rebuilt in the list after
  /// the drop takes the list's own direction again. The elevation is the one the
  /// framework's default decorator draws, kept so a lifted row still reads as
  /// lifted.
  Widget _dragProxy(Widget child, Animation<double> animation) {
    return Directionality(
      // The language, not the tree: the tree the proxy is built in is the
      // Overlay's, and the Overlay sits above the page's own Directionality, so
      // asking it there answers left-to-right whatever the list is reading.
      // The rows are rebuilt on a language change, so the flag is read again
      // rather than kept from the build that first drew them.
      textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: AnimatedBuilder(
        animation: animation,
        builder: (_, inner) => Material(
          elevation: Tween<double>(begin: 0, end: 6).evaluate(animation),
          child: inner,
        ),
        child: child,
      ),
    );
  }

  Widget _chip({
    required Widget child,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    bool active = false,
    String? tooltip,
    String? semanticsLabel,
    String? semanticsValue,
  }) {
    // The tap area is held to 44 even though the pill drawn inside it is 29 tall
    // at the default size: 29 is half of what the app asks of a target, and these
    // are the controls a thumb reaches for mid-song. Nothing extra is drawn - the
    // pill keeps its size and sits centred in the taller box, the same way the
    // playlist chip does it.
    final pill = InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
        // 44 square, not 44 tall: the A-B chip's pill is 41 wide, and a target
        // narrower than the app's floor is the same defect whichever way it is
        // short.
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              border: Border.all(color: active ? palette.accent : palette.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: child,
          ),
        ),
      ),
    );
    if (semanticsLabel == null) return pill;
    // The tooltip sits inside the name node: it is where a pointer asks the
    // chip what it is, and it says the same thing the node's value says to a
    // screen reader, so the two cannot drift apart. It is wrapped around the
    // pill rather than drawn by it, so nothing about the chip's size changes.
    final body = tooltip == null ? pill : Tooltip(message: tooltip, child: pill);
    // The name is the chip's own node and the pill's subtree is excluded: left
    // to merge, the chip kept its label in English and lost it in Arabic, where
    // the words are drawn inside the chip and the merge took the text - which
    // sits under an ignoring pointer and has no semantics of its own. One node
    // with one label reads the same in both languages.
    return Semantics(
      label: semanticsLabel,
      value: semanticsValue,
      button: true,
      // Excluding the pill also excludes its InkWell tap action.
      onTap: onTap,
      onLongPress: onLongPress,
      excludeSemantics: true,
      child: body,
    );
  }

  Widget _toolsRow() {
    final rem = engine.sleep.remaining;
    // Three chips, and at 2x their words do not fit in one run: English wrapped
    // onto a second run and took 50 pixels the queue needed, while Arabic - with
    // shorter words - stayed on one. The row gives up its words before it wraps:
    // when the labels do not fit, the chips keep their icons and their tap areas
    // and each one keeps its name for a screen reader, so nothing is hidden and
    // nothing has to be scrolled to be found. At 1x and on a wider window the
    // words stay, because a word beats a glyph and there is room for it.
    final scaler = MediaQuery.textScalerOf(context);
    final labelStyle = TextStyle(color: palette.text, fontSize: 12);
    final speedLabel = _speedLabel(engine.speed);
    final sleepLabel = rem == null ? tr('Sleep') : _fmt(rem);
    // The two states had English literals on a screen that speaks Arabic. The
    // feature's own name stays a symbol - "A-B" reads the same either way - but
    // what it is doing is said in the person's language.
    final abLabel = engine.looping
        ? tr('A-B on')
        : engine.loopA != null
        ? tr('A set')
        : 'A-B';
    // What the next press will do, in the person's language: three sentences for
    // the three states - what the control is for, what is still missing, and how
    // to stop it. This is the sentence a pointer gets before it presses, and the
    // press repeats it as a notice for a thumb.
    final abTooltip = engine.looping
        ? tr('Press to cancel the loop')
        : engine.loopA != null
        ? tr('Press to set the end of the loop. Long-press to cancel.')
        : tr('Loop a section of the track: press to set the start');
    double chipWidth(String? label, {required bool hasIcon}) {
      final inner = (hasIcon ? 14 + 4 : 0.0) +
          (label == null ? 0.0 : _textWidth(label, labelStyle, scaler));
      return math.max(44.0, 20.0 + inner);
    }

    final abWidth = chipWidth(abLabel, hasIcon: false);
    final iconWidth = chipWidth(null, hasIcon: true);
    final withLabels = chipWidth(speedLabel, hasIcon: true) +
        chipWidth(sleepLabel, hasIcon: true) +
        abWidth +
        16 /* the two gaps between three chips */;
    final avail = MediaQuery.sizeOf(context).width - 24 /* padding */ - 8;
    final showLabels = withLabels <= avail;
    // A running timer's word is its state, not decoration. Dropping it with the
    // other words left the countdown nowhere on screen, and the chip's colour
    // alone cannot say how long is left. So when the row cannot hold every
    // word, the speed value gives way first: the countdown keeps its place as
    // long as the row still stays in one run, which is what the words were
    // dropped to avoid.
    final showSleepWord = rem == null
        ? showLabels
        : iconWidth + chipWidth(sleepLabel, hasIcon: true) + abWidth + 16 <=
              avail;
    // The tools row does not mirror either: speed, sleep and A-B read left
    // to right in both languages, the same order the seek bar and the
    // transport keep. Mirrored, the A-B chip sat at the far end of a row he
    // reads as part of the transport - the same defect as a mirrored
    // transport, one row up.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
        child: Row(
          children: [
            Expanded(
              // The row is a traversal group of its own with a declared order,
              // because it sits in the scaffold's bottom bar: outside a group the
              // policy that sorts this page has nothing to say about these chips,
              // and they were unreachable from the keyboard.
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  GxFocusSlot(
                    slot: FocusSlots.playerControlSpeed,
                    child: PopupMenuButton<double>(
                    tooltip: tr('Playback speed'),
                    initialValue: engine.speed,
                    onSelected: (v) {
                      engine.setSpeed(v);
                      _persistSoon();
                    },
                    itemBuilder: (_) => [
                      for (final v in _speeds)
                        CheckedPopupMenuItem(
                          value: v,
                          checked: v == engine.speed,
                          child: Text(_speedLabel(v)),
                        ),
                    ],
                    child: IgnorePointer(
                        child: _chip(
                          active: engine.speed != 1.0,
                          semanticsLabel: tr('Playback speed'),
                          semanticsValue: speedLabel,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.speed, size: 14, color: palette.text),
                              if (showLabels) ...[
                                const SizedBox(width: 4),
                                Text(speedLabel, style: labelStyle),
                              ],
                            ],
                          ),
                        ),
                    ),
                  ),
                  ),
                  GxFocusSlot(
                    slot: FocusSlots.playerControlSleep,
                    child: Builder(
                      builder: (anchor) => _chip(
                        active: engine.sleep.active,
                        onTap: () => _sleepMenu(anchor),
                        semanticsLabel: tr('Sleep'),
                        semanticsValue: rem == null
                            ? null
                            : tr('Time remaining: {}').replaceFirst('{}', sleepLabel),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bedtime, size: 14, color: palette.text),
                            if (showSleepWord) ...[
                              const SizedBox(width: 4),
                              Text(sleepLabel, style: labelStyle),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  GxFocusSlot(
                    slot: FocusSlots.playerControlLoop,
                    child: _chip(
                    active: engine.loopA != null,
                    // The chip's own word is the feature's name, which every player
                    // writes as A-B. The words that explain it are the tooltip, and
                    // the press says the same thing out loud in a notice.
                    tooltip: abTooltip,
                    semanticsLabel: tr('A-B loop'),
                    semanticsValue: engine.loopA == null ? tr('Off') : abLabel,
                    onTap: _cycleLoop,
                    onLongPress: _clearLoop,
                    child: Text(abLabel, style: labelStyle),
                  ),
                  ),
                ],
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }

  /// One press of the A-B chip, and the sentence the press earns.
  ///
  /// The chip's own word changes on two of the three steps, and for a long time
  /// that word was all a press did. "A-B" becoming "من A" is not something a
  /// person can read as "the start is set", and a press at a point that cannot
  /// be an end did nothing whatsoever - which is exactly what he reported from
  /// the real window: he pressed it, and it did nothing he could see or hear.
  /// So every step now answers: the points it set, what is left to do, and how
  /// to stop it. The same sentences are the chip's tooltip, so the control
  /// explains itself before it is pressed as well as after.
  Future<void> _cycleLoop() async {
    final at = pos;
    final step = await engine.cycleLoop(at);
    if (!mounted) return;
    setState(() {});
    final a = engine.loopA;
    final b = engine.loopB;
    switch (step) {
      case GxLoopStep.startSet:
        _notice(tr('Loop starts at {} - play on, then press A-B at the end of the section').replaceFirst('{}', _fmt(a ?? at)));
      case GxLoopStep.looping:
        _notice(tr('Looping from {} to {} - press A-B to cancel').replaceFirst('{}', _fmt(a ?? at)).replaceFirst('{}', _fmt(b ?? at)));
      case GxLoopStep.cleared:
        _notice(tr('Loop cleared'));
      case GxLoopStep.refused:
        _notice(tr('B has to come after A - play on a little, then press again'));
    }
  }

  /// A long press cancels the loop from any of the three states.
  ///
  /// Without it the armed state had no way out but the one it was waiting for:
  /// with A set and the playhead not past it, every press was refused, so a
  /// person who changed their mind had to play the track on to a point they
  /// never wanted and then press twice to get back to nothing. The tooltip says
  /// it is there while the chip is armed, which is the one state where it is the
  /// way out.
  void _clearLoop() {
    if (engine.loopA == null) return;
    engine.clearLoop();
    setState(() {});
    _notice(tr('Loop cleared'));
  }

  Widget _seekCluster() {
    return Column(
      children: [
        FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: GxFocusSlot(
            slot: FocusSlots.playerControlSeek,
            child: GxSeekSlider(
              sliderKey: const ValueKey('seek-slider'),
              trackPath: engine.playlist.current?.path,
              position: pos,
              duration: dur,
              showRemaining: showRemaining,
              onToggleRemaining: () {
                setState(() => showRemaining = !showRemaining);
                _persistSoon();
              },
              label: _lcd,
              onSeek: (d) {
                engine.seek(d);
                _persistSoon();
              },
            ),
          ),
        ),
      ],
    );
  }

  /// [preview] is the drag destination rather than the engine's position, so
  /// it is tinted: the audio has not moved yet.
  Widget _lcd(String text, bool preview) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: palette.lcdBg,
        border: Border.all(
          color: preview ? palette.accentText : palette.border,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: lcdStyle(palette)
            .copyWith(color: preview ? palette.accentText : null),
      ),
    );
  }

  Widget _transport(GxPlaylist pl) {
    final narrow = MediaQuery.sizeOf(context).width < 460;
    final buttons = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GxIconButton(
            // The colour of the glyph is not a label: a screen reader reads the
            // tooltip, and "Shuffle (S)" said the same thing whether the queue
            // was being shuffled or not.
            tooltip: tr(pl.shuffle ? 'Shuffle on (S)' : 'Shuffle off (S)'),
            traversalOrder: FocusSlots.transportShuffle,
            visualDensity: gxCompact,
            icon: Icon(
              Icons.shuffle,
              size: 20,
              color: pl.shuffle ? palette.accentText : palette.text,
            ),
            onPressed: () {
              setState(() => pl.shuffle = !pl.shuffle);
              _persistSoon();
            },
          ),
          GxIconButton(
            tooltip: tr('Previous'),
            traversalOrder: FocusSlots.transportPrevious,
            iconSize: 34,
            icon: const GxDirectionalIcon(Icons.skip_previous),
            onPressed: () async {
              await engine.previous();
              _persistSoon();
            },
          ),
          if (skipSeconds > 0)
            GxIconButton(
              tooltip: tr('Skip back {} seconds')
                  .replaceFirst('{}', '$skipSeconds'),
              traversalOrder: FocusSlots.transportSkipBack,
              visualDensity: gxCompact,
              icon: Icon(Icons.replay_10, size: 20, color: palette.text),
              onPressed: () => _skipBy(-skipSeconds),
            ),
          GxIconButton(
            // A player that keeps saying "playing" through a stall is telling
            // the person something it cannot know. The glyph becomes a spinner
            // while the position is not moving, and the tooltip says which
            // state it is in rather than only what the button would do.
            tooltip: tr(_stalled ? 'Stalled' : (engine.playing ? 'Pause' : 'Play')),
            traversalOrder: FocusSlots.transportPlayPause,
            iconSize: 52,
            // A still glyph rather than a spinner: an indicator that animates
            // for as long as the stall lasts is a frame every tick for a screen
            // that is not changing, and in a test it is a widget that never
            // settles - which is how this first broke four unrelated cases that
            // call pumpAndSettle.
            icon: _stalled
                ? Icon(
                    Icons.hourglass_top,
                    key: const ValueKey('transport-stalled'),
                    color: palette.accentText,
                  )
                : Icon(
                    engine.playing
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_fill,
                    color: palette.accentText,
                  ),
            onPressed: () async {
              await engine.toggle();
              _persistSoon();
            },
          ),
          if (skipSeconds > 0)
            GxIconButton(
              tooltip: tr('Skip forward {} seconds')
                  .replaceFirst('{}', '$skipSeconds'),
              traversalOrder: FocusSlots.transportSkipForward,
              visualDensity: gxCompact,
              icon: Icon(Icons.forward_10, size: 20, color: palette.text),
              onPressed: () => _skipBy(skipSeconds),
            ),
          GxIconButton(
            tooltip: tr('Next'),
            traversalOrder: FocusSlots.transportNext,
            iconSize: 34,
            icon: const GxDirectionalIcon(Icons.skip_next),
            onPressed: () async {
              await engine.next();
              _persistSoon();
            },
          ),
          GxIconButton(
            // Three states and one word: the glyph tells "one" apart from the
            // rest, and nothing but the colour told "all" from "off".
            tooltip: tr(switch (pl.repeat) {
              GxRepeat.off => 'Repeat off (R)',
              GxRepeat.all => 'Repeat all (R)',
              GxRepeat.one => 'Repeat one (R)',
            }),
            traversalOrder: FocusSlots.transportRepeat,
            visualDensity: gxCompact,
            icon: Icon(
              pl.repeat == GxRepeat.one ? Icons.repeat_one : Icons.repeat,
              size: 20,
              color: pl.repeat == GxRepeat.off
                  ? palette.text
                  : palette.accentText,
            ),
            onPressed: () {
              setState(
                () => pl.repeat = GxRepeat
                    .values[(pl.repeat.index + 1) % GxRepeat.values.length],
              );
              _persistSoon();
            },
          ),
          if (!narrow) const SizedBox(width: 4),
          if (!narrow) ...volume(),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
      // The transport's stops in the order the row reads, from FocusSlots, so
      // the narrow layout - which moves the volume under the buttons - keeps
      // the same keyboard order as the wide one.
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        // The transport does not mirror. He said it in as many words:
        // previous stays on the left and next on the right, the same as any
        // English player, in Arabic too - a rewind triangle where a thumb
        // expects forward is a control that lies about what it does. Pinned
        // here, the row and the two GxDirectionalIcon wrappers inside it agree
        // in both languages instead of one turning what the other placed. The
        // seek and volume sliders are pinned for the same reason: a timeline
        // and an axis are physical.
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: narrow
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buttons,
                    Row(children: [...volume(narrow: true)]),
                  ],
                )
              : buttons,
        ),
      ),
    );
  }

  List<Widget> volume({bool narrow = false}) => [
    GxIconButton(
      // A button that says "Mute" while it would unmute is a small lie the
      // person meets on the first hover and every screen reader announcement.
      tooltip: engine.muted ? tr('Unmute (M)') : tr('Mute (M)'),
      traversalOrder: FocusSlots.transportMute,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 30, height: 40),
      icon: Icon(
        engine.muted ? Icons.volume_off : Icons.volume_up,
        size: 18,
        color: engine.muted
            ? palette.accentText
            : palette.text.withValues(alpha: 0.8),
      ),
      onPressed: engine.toggleMute,
    ),
    narrow
        ? Expanded(child: _volumeSlider())
        : SizedBox(width: 96, child: _volumeSlider()),
  ];

  // Loud is to the right in every language: volume is a physical quantity, so
  // the slider does not mirror with the reading direction.
  Widget _volumeSlider() => Directionality(
    textDirection: TextDirection.ltr,
    child: GxFocusSlot(
      slot: FocusSlots.transportVolume,
      child: Slider(
        key: const ValueKey('volume-slider'),
        semanticFormatterCallback: (v) =>
            '${tr('Volume')} ${(v * 100).round()}%',
        value: engine.volume,
        onChanged: (v) {
          engine.setVolume(v);
          setState(() {});
          _persistSoon();
        },
      ),
    ),
  );
}

/// A pinned strip inside the sheet's scroll view. The filter chips stay where
/// they are while the playlists scroll under them, and because the strip is a
/// sliver in the scrollable rather than a sibling of it, a vertical drag that
/// starts on a chip still flicks the list: pinning it outside the scroll view
/// would leave a dead strip where the list refuses to move.
class _GxChipBar extends SliverPersistentHeaderDelegate {
  _GxChipBar({
    required this.child,
    required this.height,
    required this.background,
    required this.border,
  });

  final Widget child;
  final double height;
  final Color background;
  final Color border;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double scrollOffset, bool overlaps) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: background,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: child,
    );
  }

  @override
  bool shouldRebuild(covariant _GxChipBar oldDelegate) =>
      oldDelegate.height != height ||
      oldDelegate.background != background ||
      oldDelegate.border != border ||
      oldDelegate.child != child;
}

/// One of the window's toolbar buttons.
///
/// Close is red and stays red: it is the only control in the row that ends the
/// app, and it should not look like the others. All of them fill on hover,
/// which is what makes a small icon read as a button at all.
///
/// The glyph is the button's own: a dash for the taskbar, a down arrow for the
/// tray, a square for maximise and two overlapping squares for restore, an X
/// for close. The dash and the tray arrow are the pair that has to be told
/// apart at a glance, which is why they are not the same shape at different
/// sizes.
class _WindowButton extends StatefulWidget {
  final GxWindowButton button;
  final GxPalette palette;
  final VoidCallback onTap;

  /// Whether the window is maximised, which the square reads: it draws the
  /// restore glyph and says Restore while the window fills the screen.
  final bool maximized;

  const _WindowButton({
    super.key,
    required this.button,
    required this.palette,
    required this.onTap,
    this.maximized = false,
  });

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hover = false;

  static const double _size = 32;
  static const Color _closeRed = Color(0xFFE5484D);

  bool get _isClose => widget.button == GxWindowButton.close;

  IconData get _glyph => switch (widget.button) {
    GxWindowButton.minimize => Icons.remove,
    GxWindowButton.minimizeToTray => Icons.arrow_downward,
    GxWindowButton.maximize =>
      widget.maximized ? Icons.filter_none : Icons.crop_square,
    GxWindowButton.close => Icons.close,
  };

  @override
  Widget build(BuildContext context) {
    final base = _isClose ? _closeRed : widget.palette.text;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: windowButtonTooltip(
          widget.button,
          maximized: widget.maximized,
        ),
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          // Focusable and Enter/Space-activatable: a window's own buttons were
          // mouse-only, which is the wrong answer in a player whose whole
          // keyboard story is the point.
          child: GxTapTarget(
            onTap: widget.onTap,
            child: Container(
              width: _size,
              height: _size,
              decoration: BoxDecoration(
                color: _hover
                    ? (_isClose
                          ? _closeRed
                          : widget.palette.text.withValues(alpha: 0.10))
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _glyph,
                size: 16,
                color: _hover && _isClose ? Colors.white : base,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
