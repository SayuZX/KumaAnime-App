import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import 'forward_models.dart';

typedef ForwardDelivery = Future<void> Function(
  NChatForwardTarget target,
  ChatMessage message,
  String caption,
);

enum ForwardFailure { restricted, throttled, failed }

class ForwardBatch extends ChangeNotifier {
  ForwardBatch({
    required this.targets,
    required this.messages,
    required this.caption,
    required ForwardDelivery deliver,
  }) : _deliver = deliver;

  final List<NChatForwardTarget> targets;
  final List<ChatMessage> messages;
  final String caption;
  final ForwardDelivery _deliver;
  final _cursors = <String, int>{};
  final _failures = <String, ForwardFailure>{};
  final _recent = Queue<Duration>();
  final _clock = Stopwatch()..start();
  bool _disposed = false;
  bool _running = false;
  bool _paused = false;
  int _sent = 0;
  String? _current;

  int get sent => _sent;
  int get total => targets.length * messages.length;
  bool get complete => sent == total;
  bool get running => _running;
  bool get paused => _paused;
  String? get current => _current;
  int sentTo(String id) => _cursors[id] ?? 0;
  ForwardFailure? failureFor(String id) => _failures[id];

  void pause() {
    if (!_running || _paused) return;
    _paused = true;
    notifyListeners();
  }

  // Keep the server's 12-in-5s budget across retries, not per recipient.
  Future<void> _pace() async {
    const window = Duration(seconds: 5);
    if (_recent.length == 12) {
      final remaining = _recent.first + window - _clock.elapsed;
      if (remaining > Duration.zero) await Future<void>.delayed(remaining);
      _recent.removeFirst();
    }
  }

  Future<void> run() => _run();

  Future<void> retry(String conversationId) async {
    if (!_failures.containsKey(conversationId)) return;
    await _run(only: conversationId);
  }

  Future<void> _run({String? only}) async {
    if (_disposed || _running || complete) return;
    _running = true;
    _paused = false;
    try {
      for (final target in targets) {
        if (_disposed || _paused) return;
        final id = target.conversationId;
        if (only != null && id != only) continue;
        var index = sentTo(id);
        if (index == messages.length) continue;
        _current = id;
        _failures.remove(id);
        notifyListeners();
        // Do not deliver later messages out of order after a partial failure.
        while (index < messages.length) {
          if (_disposed || _paused) return;
          await _pace();
          if (_disposed || _paused) return;
          try {
            await _deliver(target, messages[index], index == 0 ? caption : '');
          } on Exception catch (error) {
            _failures[id] = switch (error) {
              ChatAccessDenied() => ForwardFailure.restricted,
              NovaMemberException(code: 'permission-denied' || 'not-found') =>
                ForwardFailure.restricted,
              NovaMemberException(code: 'resource-exhausted') ||
              NovaMemberException(
                message: 'slow_mode',
              ) => ForwardFailure.throttled,
              _ => ForwardFailure.failed,
            };
            break;
          } finally {
            _recent.addLast(_clock.elapsed);
          }
          _cursors[id] = ++index;
          _sent++;
          if (!_disposed) notifyListeners();
        }
      }
    } finally {
      _running = false;
      _current = null;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _clock.stop();
    super.dispose();
  }
}
