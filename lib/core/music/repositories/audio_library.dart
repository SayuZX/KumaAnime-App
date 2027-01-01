import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/providers/playback_provider.dart';
import 'package:kumaanime/core/music/repositories/music_library_store.dart';

/// Imported documents stay in their provider. A forgotten entry may still be
/// in a playlist, a restored queue, or history, so never revoke its grant early.
final class AudioLibrary {
  AudioLibrary(this._store, this._provider, this._references, this._onChange)
    : _items = List.unmodifiable(
        _store.readTracks('audio').where((t) => t.isNative),
      );

  final MusicLibraryStore _store;
  final PlaybackProvider? _provider;
  final Iterable<MusicTrack> Function() _references;
  final void Function() _onChange;
  List<MusicTrack> _items;
  List<MusicTrack> get items => _items;
  Future<void> _pending = Future.value();
  final _unused = <String, Uri>{};
  bool _closed = false;

  Future<T> _serialize<T>(Future<T> Function() action) {
    final request = _pending.then((_) {
      if (_closed) throw const FileSystemException('Audio library closed');
      return action();
    });
    _pending = request.then<void>((_) {}, onError: (Object _) {});
    return request;
  }

  Future<void> _storeItems(Iterable<MusicTrack> tracks) async {
    final snapshot = List<MusicTrack>.unmodifiable(tracks);
    try {
      await _store.save('audio', MusicLibraryStore.encodeTracks(snapshot));
    } on HiveError {
      throw const FileSystemException('Unable to save audio library');
    }
    _items = snapshot;
    if (!_closed) _onChange();
  }

  Future<void> _add(List<MusicTrack> tracks) async {
    if (tracks.isEmpty) return;
    final byId = {for (final track in _items) track.id: track};
    for (final track in tracks) {
      byId[track.id] = track.withAddedAt(
        byId[track.id]?.addedAt ?? DateTime.now().toUtc(),
      );
      _unused.remove(track.id);
    }
    await _storeItems(byId.values);
  }

  Future<List<MusicTrack>> pick() => _serialize(() async {
    final provider = _provider;
    if (provider == null) throw PlatformException(code: 'music_picker');
    final tracks = await provider.pickAudio();
    await _add(tracks);
    return tracks;
  });

  Future<MusicTrack> addStream(String url, String title) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.isScheme('https'))
      throw const FormatException('Expected HTTPS audio');
    final track = MusicTrack.audio(uri: uri, title: title);
    await _serialize(() => _add([track]));
    return track;
  }

  Future<void> forget(MusicTrack track) => _serialize(() async {
    if (!_items.any((item) => item.id == track.id)) return;
    await _storeItems(_items.where((item) => item.id != track.id));
    final uri = track.audioUri;
    if (uri == null || !uri.isScheme('content')) return;
    _unused[track.id] = uri;
    await _collect();
  });

  void referencesChanged() {
    if (_unused.isNotEmpty && !_closed) {
      _pending = _pending.then((_) async {
        if (!_closed && _unused.isNotEmpty) await _collect();
      });
    }
  }

  Future<void> _collect() async {
    for (final id in _unused.keys.toList()) {
      if (_closed || _references().any((track) => track.id == id)) continue;
      try {
        await _provider?.releaseAudio(_unused[id]!);
        _unused.remove(id);
      } on PlatformException {
        // Android may be revoking the same grant after a provider removal.
        // Keep it pending for the next library mutation.
      }
    }
  }

  void dispose() => _closed = true;
}
