import 'dart:async';

import 'package:kumaanime/core/monetization/novaFunctions.dart';

/// Snapshots are invalidations only. Only a callable result reaches consumers.
Stream<T> billingUpdates<T>({
  required Future<T> Function() load,
  required Stream<void> accountChanges,
  required Duration interval,
  List<Stream<void>> invalidations = const [],
  bool Function(T)? terminal,
  Duration? lifetime,
  Duration Function(T)? refreshAfter,
}) {
  late final StreamController<T> controller;
  final listeners = <StreamSubscription<void>>[];
  Timer? poll;
  Timer? deadline;
  bool busy = false;
  bool dirty = false;
  bool stopped = false;

  Future<void> stop() async {
    if (stopped) return;
    stopped = true;
    poll?.cancel();
    deadline?.cancel();
    await Future.wait(listeners.map((s) => s.cancel()));
  }

  void close() {
    if (stopped) return;
    unawaited(stop());
    unawaited(controller.close());
  }

  void signOut() {
    if (!stopped) controller.addError(accountChanged);
    close();
  }

  Future<void> refresh() async {
    if (stopped) return;
    if (busy || controller.isPaused) {
      dirty = true;
      return;
    }
    dirty = false;
    busy = true;
    poll?.cancel();
    var delay = interval;
    try {
      final result = await load();
      if (stopped) return;
      controller.add(result);
      if (terminal?.call(result) == true) {
        close();
        return;
      }
      delay = refreshAfter?.call(result) ?? interval;
    } catch (error, stack) {
      if (!stopped) controller.addError(error, stack);
    } finally {
      busy = false;
      if (!stopped && !controller.isPaused) {
        poll = Timer(dirty ? Duration.zero : delay, refresh);
      }
    }
  }

  controller = StreamController<T>(
    onListen: () {
      listeners.add(accountChanges.listen((_) => signOut(), onError: (Object _) => signOut()));
      for (final stream in invalidations) {
        // Firestore may be offline; the regular poll remains authoritative.
        listeners.add(stream.listen((_) => refresh(), onError: (Object _) {}));
      }
      if (lifetime != null) deadline = Timer(lifetime, close);
      unawaited(refresh());
    },
    onPause: () => poll?.cancel(),
    onResume: refresh,
    onCancel: stop,
  );
  return controller.stream;
}
