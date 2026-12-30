import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import 'location_copy.dart';
import 'location_repository.dart';

Duration locationInterval(Position previous, Position current) {
  final distance = Geolocator.distanceBetween(
    previous.latitude,
    previous.longitude,
    current.latitude,
    current.longitude,
  );
  final moved = distance > (previous.accuracy + current.accuracy) / 2;
  if (current.speed >= 6 || moved && distance > 80)
    return const Duration(seconds: 6);
  if (current.speed >= 0.8 || moved && distance > 10)
    return const Duration(seconds: 15);
  return const Duration(seconds: 45);
}

bool _transient(String code) => const {
  'unavailable',
  'deadline-exceeded',
  'aborted',
  'resource-exhausted',
}.contains(code);

/// A share belongs to the authenticated installation, not the chat route. A
/// restarted process may inspect/end it but must never resume GPS implicitly.
class NChatLiveLocationService {
  NChatLiveLocationService(this.repository);
  static final instance = NChatLiveLocationService(const NChatLocations());
  final NChatLocations repository;
  _Share? _active;
  bool _starting = false;
  String? get activeId => _active?.id;

  Future<void> start({
    required String owner,
    required String room,
    required List<String> recipients,
    required String label,
    required int minutes,
    required AppLocalizations loc,
  }) async {
    if (_starting || _active != null) throw LocationIssue.busy;
    if (repository.owner != owner ||
        recipients.isEmpty ||
        minutes < 1 ||
        minutes > 480)
      throw LocationIssue.audience;
    _starting = true;
    try {
      await repository.enableNotice();
      if (repository.owner != owner) throw LocationIssue.denied;
      final first = await repository.locate();
      if (repository.owner != owner) throw LocationIssue.denied;
      final id = repository.newId();
      final share = _Share(id, owner, first);
      _active = share;
      final duration = Duration(minutes: minutes);
      share.expiry = Timer(duration, () => _finish(share));
      share.account = repository.accounts.listen((uid) {
        if (uid != owner) _finish(share);
      });
      try {
        await repository.showNotice(
          id,
          DateTime.now().add(duration),
          loc.liveTitle,
          '$label · ${loc.liveMinutes(minutes)}',
          loc.liveStop,
          (_) => _finish(share),
        );
        if (_active != share) throw LocationIssue.denied;
        await repository.check();
        if (_active != share) throw LocationIssue.denied;
        share.publishing = true;
        await repository.command(owner, id, 'start', {
          'room': room,
          'recipients': recipients,
          'minutes': minutes,
          'locale': loc.localeName,
          'point': first.point.toMap(),
        });
        if (_active != share) {
          await _terminate(owner, id);
          throw LocationIssue.denied;
        }
        share.watch = repository
            .watch(id)
            .listen(
              (fix) {
                if (fix == null || !fix.active(DateTime.now())) {
                  _finish(share, notify: false);
                } else {
                  share.lease?.cancel();
                  share.lease = Timer(
                    fix.dueAt.difference(DateTime.now()),
                    () => _finish(share),
                  );
                }
              },
              onError: (Object error) {
                if (error is FirebaseException && _transient(error.code))
                  return;
                _finish(share);
              },
              onDone: () => _finish(share),
            );
        share.lease ??= Timer(const Duration(minutes: 2), () => _finish(share));
        _next(share, const Duration(seconds: 8));
      } on Exception catch (error) {
        _finish(share);
        if (error is NovaMemberException &&
            error.message == 'recipients_changed')
          throw LocationIssue.audience;
        rethrow;
      }
    } finally {
      _starting = false;
    }
  }

  void _next(_Share share, Duration delay) {
    if (_active != share) return;
    share.poll = Timer(
      delay,
      () => _refresh(share, moving: delay.inSeconds < 45),
    );
  }

  Future<void> _refresh(_Share share, {required bool moving}) async {
    try {
      final fix = await repository.locate(moving: moving);
      if (_active != share) return;
      await repository.check();
      if (_active != share || repository.owner != share.owner)
        return _finish(share);
      final result = await repository.command(share.owner, share.id, 'update', {
        'point': fix.point.toMap(),
        'sequence': ++share.sequence,
      });
      if (_active != share) return;
      if (result['updatedAt'] is int) {
        share.lease?.cancel();
        share.lease = Timer(const Duration(minutes: 2), () => _finish(share));
      }
      _next(share, locationInterval(share.previous, fix));
      share.previous = fix;
    } on TimeoutException {
      _next(share, const Duration(seconds: 10));
    } on NovaMemberException catch (error) {
      if (_transient(error.code)) {
        _next(share, const Duration(seconds: 10));
      } else {
        _finish(share);
      }
    } on Exception {
      _finish(share);
    }
  }

  Future<bool> revoke(String owner, String id, String recipient) async {
    final result = await repository.command(owner, id, 'revoke', {
      'recipient': recipient,
    });
    final share = _active;
    final ended = result['stopped'] == true;
    if (ended && share?.id == id) _finish(share!, notify: false);
    return ended;
  }

  Future<bool> stop(String owner, String id) async {
    final share = _active;
    if (share?.id == id && share?.owner == owner)
      _finish(share!, notify: false);
    return _terminate(owner, id);
  }

  void _finish(_Share share, {bool notify = true}) {
    if (_active != share) return;
    _active = null;
    share.poll?.cancel();
    share.expiry?.cancel();
    share.lease?.cancel();
    unawaited(share.watch?.cancel());
    unawaited(share.account?.cancel());
    unawaited(_dismiss(share.id));
    if (notify && share.publishing)
      unawaited(_terminate(share.owner, share.id));
  }

  Future<void> _dismiss(String id) async {
    try {
      await repository.dismissNotice(id);
    } on PlatformException {
      // The host may already have removed the notice during engine teardown.
    } on MissingPluginException {
      // No native notice was created on this host.
    }
  }

  Future<bool> _terminate(String owner, String id) async {
    if (repository.owner != owner) return false;
    try {
      await repository.command(owner, id, 'stop');
      return true;
    } on NovaMemberException {
      // No fixes are queued. The server's short lease also covers process loss.
      return false;
    }
  }
}

class _Share {
  _Share(this.id, this.owner, this.previous);
  final String id, owner;
  Position previous;
  int sequence = 0;
  bool publishing = false;
  Timer? expiry, poll, lease;
  StreamSubscription<LiveFix?>? watch;
  StreamSubscription<String?>? account;
}
