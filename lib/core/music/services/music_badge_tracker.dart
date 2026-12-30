import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/music/catalog.dart';

String _digest(String input) => sha256.convert(utf8.encode(input)).toString();

String? _owner() {
  if (!FirebaseBootstrap.initialized || !FirebaseBootstrap.supportsMobile) {
    return null;
  }
  final user = FirebaseAuth.instance.currentUser;
  return user == null || user.isAnonymous ? null : user.uid;
}

Future<Map<String, dynamic>> _send(String owner, Map media) => novaMemberCall(
  'novaProgression',
  const Duration(seconds: 10),
  {'owner': owner, 'action': 'badgeMedia', 'media': media},
);

/// Only position samples from a confirmed transport can extend a server ticket.
/// A seek, pause, rate change or interruption starts a new clock interval, not
/// a new play. Library edits have their own durable, account-scoped outbox.
final class MusicBadgeTracker {
  MusicBadgeTracker(this._storage) {
    if (FirebaseBootstrap.initialized && FirebaseBootstrap.supportsMobile) {
      _auth = FirebaseAuth.instance.authStateChanges().listen((_) {
        interrupt();
        _drain();
      });
    }
  }

  final Box _storage;
  final _clock = Stopwatch()..start();
  StreamSubscription<User?>? _auth;
  _Play? _play;
  int _sentAt = 0;
  int _lastPosition = 0;
  int _lastSample = 0;
  bool _draining = false;
  bool _disposed = false;
  Timer? _retry;

  void sample(MusicTrack? track, int context, int position, double speed) {
    if (_disposed || track == null || !track.isYouTube || track.madeForKids) {
      interrupt();
      return;
    }
    final owner = _owner();
    if (owner == null) {
      _play = null;
      return;
    }
    final now = _clock.elapsedMilliseconds;
    var play = _play;
    final rate = (speed * 1000).round().clamp(250, 2000);
    if (play == null || play.context != context || play.owner != owner ||
        play.track != track.id) {
      interrupt();
      final random = Random.secure();
      play = _play = _Play(owner, context, track.id,
          sha256.convert(List.generate(16, (_) => random.nextInt(256))).toString());
    } else if (play.active && (play.rate != rate || position < _lastPosition ||
        position - _lastPosition > (now - _lastSample) * speed + 1500 ||
        now - _lastSample > 6000)) {
      interrupt();
    }
    _lastPosition = position;
    _lastSample = now;
    if (!play.active || now - _sentAt >= 15000) {
      _sentAt = now;
      play.enqueue(position, rate, start: !play.active);
    }
  }

  void interrupt() {
    final play = _play;
    if (play == null || !play.active) return;
    if (_lastSample - _sentAt >= 500 && _owner() == play.owner) {
      play.enqueue(_lastPosition, play.rate, start: false);
    }
    play.active = false;
  }

  String _outbox(String owner) => 'music.badges.pending.$owner';
  String _alias(String owner, String name) =>
      'music.badges.playlist.$owner.${_digest(name)}';

  void favorite(MusicTrack track) {
    final owner = _owner();
    if (owner == null || !track.isYouTube || track.madeForKids) return;
    _queue(owner, 'f:${track.id}', {'op': 'favorite', 'track': track.id});
  }

  void rename(String before, String after) {
    final owner = _owner();
    if (owner == null || !_storage.isOpen) return;
    final old = _alias(owner, before);
    final next = _alias(owner, after);
    unawaited(_save(next, _storage.get(old) ?? _digest(old)));
  }

  void playlist(String name, List<MusicTrack> songs) {
    final owner = _owner();
    if (owner == null || !_storage.isOpen || songs.isEmpty) return;
    final alias = _alias(owner, name);
    final id = _storage.get(alias) ?? _digest(alias);
    final tracks = <String>{};
    for (final song in songs) {
      if (song.isYouTube && !song.madeForKids) tracks.add(song.id);
      if (tracks.length == 500) break;
    }
    if (tracks.isEmpty) return;
    _queue(owner, 'p:$id', {
      'op': 'playlist', 'playlist': id, 'tracks': tracks.toList(growable: false),
    });
  }

  Map<String, dynamic> _pending(String owner) => Map<String, dynamic>.from(
      _storage.get(_outbox(owner)) as Map? ?? const {});

  Future<bool> _save(String key, Object value) async {
    try {
      if (!_storage.isOpen) return false;
      await _storage.put(key, value);
      return true;
    } on HiveError {
      // The enclosing library can be closing during sign-out.
    } on IOException {
      // A failed optional outbox must not interrupt the audio session.
    }
    return false;
  }

  void _queue(String owner, String id, Map<String, Object> operation) {
    if (_disposed || !_storage.isOpen) return;
    final edits = _pending(owner)..[id] = operation;
    unawaited(_save(_outbox(owner), edits));
    _drain();
  }

  Future<void> _drain() async {
    if (_draining || _disposed || !_storage.isOpen) return;
    _draining = true;
    _retry?.cancel();
    try {
      while (!_disposed && _storage.isOpen) {
        final owner = _owner();
        if (owner == null) return;
        final edits = _pending(owner);
        if (edits.isEmpty) return;
        final id = edits.keys.first;
        final operation = edits[id] as Map;
        try {
          await _send(owner, operation);
        } on NovaMemberException catch (error) {
          if (_disposed) return;
          if (_owner() != owner) continue;
          if (error.code != 'invalid-argument') {
            _retry = Timer(const Duration(minutes: 1), _drain);
            return;
          }
        }
        if (!_storage.isOpen) return;
        final current = _pending(owner);
        if (jsonEncode(current[id]) == jsonEncode(operation)) {
          current.remove(id);
          if (!await _save(_outbox(owner), current)) return;
        }
      }
    } finally {
      _draining = false;
    }
  }

  void dispose() {
    interrupt();
    _disposed = true;
    _retry?.cancel();
    unawaited(_auth?.cancel());
  }
}

final class _Play {
  _Play(this.owner, this.context, this.track, this.session);
  final String owner;
  final int context;
  final String track;
  final String session;
  String? _ticket;
  bool active = false;
  int rate = 1000;
  Future<void> _tail = Future.value();

  void enqueue(int position, int speed, {required bool start}) {
    active = true;
    rate = speed;
    _tail = _tail.then((_) async {
      if (_owner() != owner) return;
      final open = start || _ticket == null;
      try {
        final reply = await _send(owner, {
          'op': open ? 'start' : 'pulse',
          'position': position,
          'rate': speed,
          if (open) ...{'track': track, 'session': session} else 'ticket': _ticket,
        });
        _ticket = reply['ticket'] as String?;
      } on NovaMemberException {
        // An expired or ambiguous ticket cannot be played back offline.
        _ticket = null;
      }
    });
  }
}
