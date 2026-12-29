import 'dart:math';

import 'track.dart';
import 'text_fold.dart';

enum GxRepeat { off, all, one }

enum GxSort { title, artist, album, fileName, duration }

/// Pure playlist logic (no audio dependency) so it is easy to unit test.
class GxPlaylist {
  final List<GxTrack> tracks = [];
  int? index;
  bool shuffle = false;
  GxRepeat repeat = GxRepeat.off;
  final Random _rng;

  /// The order the person arranged by hand, as paths, and the one thing a sort
  /// never overwrites.
  ///
  /// It is kept from the first track added - with nothing dragged yet it is the
  /// order things were added, which is a real order and the one "my order"
  /// means before anyone has dragged anything. Every drag writes it, and a sort
  /// leaves it alone, so the arrangement is always one tap away however many
  /// sorts are pressed in between.
  final List<String> manualOrder = [];

  /// The sort applied to the queue, or null when what is on screen is the hand
  /// order itself. Saved with the queue: reopening the app on a list that was
  /// sorted by artist and finding it sorted by artist is the honest thing.
  GxSort? sort;

  /// "Play next" queue: consumed before the normal order.
  final List<GxTrack> queue = [];

  /// Tracks already heard in this shuffle round, so shuffle visits every
  /// track once before repeating.
  final Set<GxTrack> _heard = {};

  GxPlaylist({Random? rng}) : _rng = rng ?? Random();

  GxTrack? get current => index == null ? null : tracks[index!];

  void add(Iterable<GxTrack> items) {
    tracks.addAll(items);
    manualOrder.addAll(items.map((t) => t.path));
    index ??= tracks.isEmpty ? null : 0;
  }

  void removeAt(int i) {
    if (i < 0 || i >= tracks.length) return;
    manualOrder.remove(tracks[i].path);
    queue.remove(tracks[i]);
    _heard.remove(tracks[i]);
    tracks.removeAt(i);
    if (tracks.isEmpty) {
      index = null;
    } else if (index != null) {
      if (i < index!) {
        index = index! - 1;
      } else if (i == index!) {
        index = min(index!, tracks.length - 1);
      }
    }
  }

  void clear() {
    queue.clear();
    _heard.clear();
    tracks.clear();
    index = null;
  }

  /// Move the track at [from] to final position [to], keeping the
  /// current selection on the same track.
  void move(int from, int to) {
    if (from == to) return;
    if (from < 0 || from >= tracks.length || to < 0 || to >= tracks.length) {
      return;
    }
    final t = tracks.removeAt(from);
    tracks.insert(to, t);
    // A drag is the person arranging by hand, so it writes the hand order and
    // takes the list out of any sort it was in: leaving a sort marked over an
    // order the person has just changed by hand would be a label that lies.
    manualOrder
      ..clear()
      ..addAll(tracks.map((t) => t.path));
    sort = null;
    if (index == null) return;
    if (index == from) {
      index = to;
    } else if (from < index! && to >= index!) {
      index = index! - 1;
    } else if (from > index! && to <= index!) {
      index = index! + 1;
    }
  }

  /// Insert [t] at [i], keeping the current selection on the same track.
  bool insert(int i, GxTrack t) {
    if (i < 0 || i > tracks.length) return false;
    tracks.insert(i, t);
    if (index == null) {
      index = 0;
    } else if (i <= index!) {
      index = index! + 1;
    }
    return true;
  }

  bool moveUp(int i) {
    if (i <= 0 || i >= tracks.length) return false;
    move(i, i - 1);
    return true;
  }

  bool moveDown(int i) {
    if (i < 0 || i >= tracks.length - 1) return false;
    move(i, i + 1);
    return true;
  }

  bool moveToTop(int i) {
    if (i <= 0 || i >= tracks.length) return false;
    move(i, 0);
    return true;
  }

  bool moveToBottom(int i) {
    if (i < 0 || i >= tracks.length - 1) return false;
    move(i, tracks.length - 1);
    return true;
  }

  /// How many tracks have a known duration.
  ///
  /// A sum of known durations is not the same thing as the length of the list:
  /// before metadata has been read every track's duration is null and the sum
  /// is zero, which the header then printed as "0:00" - a wrong number rather
  /// than an absent one. The count is what lets the interface say which it has.
  int get knownDurations => tracks.where((t) => t.duration != null).length;

  /// Sum of the known durations (tracks whose length is still unknown
  /// contribute nothing).
  Duration get totalDuration {
    var d = Duration.zero;
    for (final t in tracks) {
      final x = t.duration;
      if (x != null) d += x;
    }
    return d;
  }

  /// Time left after [from] (defaults to the current track) up to the end.
  Duration remainingAfter([int? from]) {
    final start = from ?? index;
    if (start == null || start < 0) return totalDuration;
    var d = Duration.zero;
    for (var i = start; i < tracks.length; i++) {
      final x = tracks[i].duration;
      if (x != null) d += x;
    }
    return d;
  }

  void select(int i) {
    if (i >= 0 && i < tracks.length) index = i;
  }

  /// Advance to the next track. [auto] is true when a track ended naturally.
  GxTrack? next({bool auto = false}) {
    if (tracks.isEmpty) return null;
    if (auto && repeat == GxRepeat.one) return current;
    while (queue.isNotEmpty) {
      final q = queue.removeAt(0);
      final qi = tracks.indexOf(q);
      if (qi >= 0) {
        index = qi;
        return current;
      }
    }
    if (shuffle && tracks.length > 1) {
      final cur = current;
      if (cur != null) _heard.add(cur);
      var fresh = [
        for (var i = 0; i < tracks.length; i++)
          if (!_heard.contains(tracks[i])) i,
      ];
      if (fresh.isEmpty) {
        // Round finished: stop on auto-advance unless repeating all.
        if (auto && repeat != GxRepeat.all) return null;
        _heard.clear();
        if (cur != null) _heard.add(cur);
        fresh = [
          for (var i = 0; i < tracks.length; i++)
            if (tracks[i] != cur) i,
        ];
      }
      index = fresh[_rng.nextInt(fresh.length)];
      return current;
    }
    final i = (index ?? -1) + 1;
    if (i >= tracks.length) {
      if (repeat == GxRepeat.all || !auto) {
        index = 0;
        return current;
      }
      return null;
    }
    index = i;
    return current;
  }

  GxTrack? previous() {
    if (tracks.isEmpty) return null;
    index = ((index ?? 0) - 1 + tracks.length) % tracks.length;
    return current;
  }

  /// Queue the track at [i] to play right after the current one.
  void playNext(int i) {
    if (i < 0 || i >= tracks.length) return;
    final t = tracks[i];
    queue.remove(t);
    queue.add(t);
  }

  /// Sort in place, keeping the selection on the same track.
  void sortBy(GxSort key, {bool descending = false}) {
    final cur = current;
    String s(String? v) => (v ?? '').toLowerCase();
    int cmp(GxTrack a, GxTrack b) {
      switch (key) {
        case GxSort.title:
          return s(a.title).compareTo(s(b.title));
        case GxSort.artist:
          final c = s(a.artist).compareTo(s(b.artist));
          return c != 0 ? c : s(a.title).compareTo(s(b.title));
        case GxSort.album:
          final c = s(a.album).compareTo(s(b.album));
          return c != 0
              ? c
              : (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0);
        case GxSort.fileName:
          return s(a.fileName).compareTo(s(b.fileName));
        case GxSort.duration:
          return (a.duration ?? Duration.zero).compareTo(
            b.duration ?? Duration.zero,
          );
      }
    }

    tracks.sort(descending ? (a, b) => cmp(b, a) : cmp);
    sort = key;
    if (cur != null) index = tracks.indexOf(cur);
  }

  /// Put the hand order back, keeping the selection on the same track.
  ///
  /// A track the hand order does not know - added after the last arrangement -
  /// keeps its place at the end rather than vanishing, and a path that is no
  /// longer in the queue is simply not found.
  void restoreManual() {
    final cur = current;
    final at = <String, int>{};
    for (var i = 0; i < manualOrder.length; i++) {
      at.putIfAbsent(manualOrder[i], () => i);
    }
    final ordered = [...tracks]..sort((a, b) {
        final ia = at[a.path], ib = at[b.path];
        if (ia == null && ib == null) return 0;
        if (ia == null) return 1;
        if (ib == null) return -1;
        return ia.compareTo(ib);
      });
    tracks
      ..clear()
      ..addAll(ordered);
    sort = null;
    if (cur != null) index = tracks.indexOf(cur);
  }

  /// Indices of tracks matching [query] (title, artist, album, file name).
  /// An empty query matches everything.
  /// The folded text comes from the track, so a keystroke compares strings
  /// instead of folding the whole playlist again.
  List<int> search(String query) {
    final q = foldQuery(query);
    return [
      for (var i = 0; i < tracks.length; i++)
        if (q.isEmpty || tracks[i].folded.contains(q)) i,
    ];
  }
}
