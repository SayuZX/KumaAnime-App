import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'package:kumaanime/core/data/hive.dart';

class ResumeSession {
  static const _key = 'resumeSession';

  static final ValueNotifier<Map<String, dynamic>?> notifier = ValueNotifier(
    null,
  );

  static Future<void> _pending = Future.value();

  static Future<void> _enqueue(Future<void> Function(Box box) operation) {
    final result = _pending.then((_) async {
      final box = await appBox();
      await operation(box);
    });
    _pending = result.catchError((Object error) {
      debugPrint('Resume session storage failed: $error');
    });
    return result;
  }

  static Future<void> load() => _enqueue((box) async {
    final raw = box.get(_key);
    if (raw is! Map ||
        raw['stream'] is! Map ||
        raw['epLinks'] is! List ||
        raw['episodeIndex'] is! int ||
        raw['progress'] is! num) {
      notifier.value = null;
      return;
    }
    final index = raw['episodeIndex'] as int;
    final episodes = raw['epLinks'] as List;
    final progress = raw['progress'] as num;
    notifier.value =
        index >= 0 &&
            index < episodes.length &&
            progress.isFinite &&
            progress > 0 &&
            progress < 0.9
        ? Map<String, dynamic>.from(raw)
        : null;
  });

  static Future<void> save(Map<String, dynamic> session) =>
      _enqueue((box) async {
        await box.put(_key, session);
        notifier.value = session;
      });

  static Future<void> clearIf(bool Function(Map?) matches) =>
      _enqueue((box) async {
        if (!matches(box.get(_key))) return;
        await box.delete(_key);
        notifier.value = null;
      });
  static Future<void> clear() => _enqueue((box) async {
    await box.delete(_key);
    notifier.value = null;
  });
}
