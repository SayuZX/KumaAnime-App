import 'dart:collection';
import 'dart:math';

import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/repositories/music_library_store.dart';

/// A queue item represents an occurrence, not a video ID. A playlist may
/// legitimately contain the same video twice, even as the same Dart object.
final class MusicQueueController {
  final _items = <MusicTrack>[];
  late final List<MusicTrack> items = UnmodifiableListView(_items);
  final _played = <MusicTrack>[];
  final _remaining = <MusicTrack>[];
  final _automatic = Set<MusicTrack>.identity();
  final _random = Random();
  Map<String, Object>? _order;
  int _index = -1;
  bool _shuffle = false;
  int _repeat = 0;
  bool clearedUpcoming = false;

  int get index => _index;
  MusicTrack? get current => _index < 0 ? null : _items[_index];
  bool get shuffle => _shuffle;
  int get repeat => _repeat;
  bool get hasUpcoming =>
      shuffle ? _remaining.isNotEmpty : index + 1 < _items.length;

  /// Position checkpoints are frequent. Only rebuild the index snapshot after
  /// an actual change in selection, order or recommendation ownership.
  Map<String, Object> get order => _order ??= _encodeOrder();

  Map<String, Object> _encodeOrder() {
    if (!shuffle && _automatic.isEmpty) {
      var savedIndex = index;
      for (var i = 0; i < index; i++) {
        if (_items[i].madeForKids) savedIndex--;
      }
      return {'index': savedIndex};
    }
    final indices = Map<MusicTrack, int>.identity();
    for (final track in _items) {
      if (!track.madeForKids) indices[track] = indices.length;
    }
    List<int> saved(Iterable<MusicTrack> order) => [
      for (final t in order)
        if (indices[t] case final i?) i,
    ];
    return {
      'index': indices[current]!,
      if (shuffle) 'played': saved(_played),
      if (shuffle) 'remaining': saved(_remaining),
      if (_automatic.isNotEmpty) 'autoQueued': saved(_automatic),
    };
  }

  void restore(List<MusicTrack> tracks, MusicSession session) {
    _items.addAll(tracks);
    _index = session.index;
    _shuffle = session.shuffle;
    _repeat = session.repeat;
    clearedUpcoming = session.clearedUpcoming;
    bool valid(int i) => i >= 0 && i < _items.length && i != index;
    if (shuffle) {
      final seen = <int>{};
      bool available(int i) => valid(i) && seen.add(i);
      if (session.played.every(available) &&
          session.remaining.every(available) &&
          seen.length == _items.length - 1) {
        _played.addAll(session.played.map(_items.elementAt));
        _remaining.addAll(session.remaining.map(_items.elementAt));
      } else if (clearedUpcoming) {
        _played.addAll(_items.where((t) => !identical(t, current)));
      } else {
        _resetOrder();
      }
    }
    if (_repeat == 0 && !clearedUpcoming && session.autoQueued.every(valid)) {
      _automatic.addAll(session.autoQueued.map(_items.elementAt));
    }
  }

  /// An explicit, unavailable selection must not silently play its neighbour.
  /// Play-all instead chooses from the playable entries only.
  bool replace(List<MusicTrack> tracks, {int? at, bool shuffled = false}) {
    if (at != null &&
        (at < 0 || at >= tracks.length || !tracks[at].isYouTube)) {
      return false;
    }
    final selected = <MusicTrack>[];
    final seen = Set<MusicTrack>.identity();
    var first = 0;
    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      if (!track.isYouTube) continue;
      if (i == at) first = selected.length;
      selected.add(seen.add(track) ? track : track.withAddedAt(track.addedAt));
    }
    if (selected.isEmpty) return false;
    _items
      ..clear()
      ..addAll(selected);
    _automatic.clear();
    clearedUpcoming = false;
    _shuffle = shuffled && _items.length > 1;
    _index = shuffle ? _random.nextInt(_items.length) : first;
    _resetOrder();
    return true;
  }

  void clear() {
    _index = -1;
    _items.clear();
    _automatic.clear();
    clearedUpcoming = false;
    _resetOrder();
  }

  void _resetOrder() {
    _order = null;
    _played.clear();
    _remaining.clear();
    if (!shuffle) return;
    for (var i = 0; i < _items.length; i++) {
      if (i != index) _remaining.add(_items[i]);
    }
    _remaining.shuffle(_random);
  }

  void toggleShuffle() {
    _shuffle = !shuffle;
    _resetOrder();
  }

  bool cycleRepeat() {
    _repeat = (repeat + 1) % 3;
    return repeat != 0 && removeAutoplay();
  }

  void _select(int at) {
    _index = at;
    _automatic.remove(current);
    _order = null;
  }

  bool skipTo(int at) {
    if (at < 0 || at >= _items.length) return false;
    if (at != index && shuffle) {
      final selected = _items[at];
      _played.remove(selected);
      _remaining.remove(selected);
      _played.add(current!);
    }
    _select(at);
    return true;
  }

  void next() {
    if (shuffle && _items.length > 1) {
      if (_remaining.isEmpty) {
        // A new cycle contains every occurrence, including the previous
        // cycle's last item. It just cannot start with that same occurrence.
        final first = _random.nextInt(_items.length - 1);
        _select(first >= index ? first + 1 : first);
        _resetOrder();
        return;
      }
      _played.add(current!);
      _select(_items.indexOf(_remaining.removeLast()));
    } else {
      _select((index + 1) % _items.length);
    }
  }

  void previous() {
    if (!shuffle) {
      _select((index - 1) % _items.length);
    } else if (_played.isNotEmpty) {
      _remaining.add(current!);
      _select(_items.indexOf(_played.removeLast()));
    }
  }

  /// Manual additions promote an existing recommendation rather than losing
  /// it when autoplay is disabled. Queue appends, unlike playlists, dedupe.
  bool appendAll(Iterable<MusicTrack> tracks, {bool automatic = false}) {
    final ids = {for (final t in _items) t.id};
    var changed = false;
    for (final track in tracks) {
      if (!track.isYouTube) continue;
      if (!ids.add(track.id)) {
        if (!automatic && _automatic.isNotEmpty) {
          final item = _items.firstWhere((t) => t.id == track.id);
          if (_automatic.remove(item)) changed = true;
        }
        continue;
      }
      _items.add(track);
      if (automatic) _automatic.add(track);
      if (shuffle) {
        _remaining.insert(_random.nextInt(_remaining.length + 1), track);
      }
      changed = true;
    }
    if (changed) _order = null;
    return changed;
  }

  bool playNext(MusicTrack track) {
    if (!track.isYouTube || current?.id == track.id) return false;
    final existing = _items.indexWhere((t) => t.id == track.id);
    final item = existing < 0 ? track : _items.removeAt(existing);
    if (existing >= 0 && existing < index) _index--;
    _items.insert(index + 1, item);
    _automatic.remove(item);
    if (shuffle) {
      _played.remove(item);
      _remaining
        ..remove(item)
        ..add(item);
    }
    _order = null;
    return true;
  }

  bool reorder(int from, int to) {
    if (from < 0 || from >= _items.length || to < 0 || to > _items.length) {
      return false;
    }
    final target = from < to ? to - 1 : to;
    if (from == target) return false;
    final selected = current!;
    final moved = _items.removeAt(from);
    _automatic.remove(moved);
    _items.insert(target, moved);
    _select(_items.indexOf(selected));
    return true;
  }

  bool remove(int at) {
    if (at < 0 || at >= _items.length || at == index) return false;
    final removed = _items.removeAt(at);
    _automatic.remove(removed);
    _remaining.remove(removed);
    _played.remove(removed);
    if (at < index) _index--;
    _order = null;
    return true;
  }

  bool clearUpcoming() {
    if (current == null || (clearedUpcoming && !hasUpcoming)) return false;
    clearedUpcoming = true;
    if (shuffle) {
      final selected = current!;
      final keep = _played.toSet()..add(selected);
      _items.retainWhere(keep.contains);
      _remaining.clear();
      _index = _items.indexOf(selected);
    } else {
      _items.removeRange(index + 1, _items.length);
    }
    _automatic.clear();
    _order = null;
    return true;
  }

  bool removeAutoplay() {
    if (_automatic.isEmpty) return false;
    final selected = current!;
    _items.removeWhere(_automatic.contains);
    _played.removeWhere(_automatic.contains);
    _remaining.removeWhere(_automatic.contains);
    _automatic.clear();
    _select(_items.indexOf(selected));
    return true;
  }
}
