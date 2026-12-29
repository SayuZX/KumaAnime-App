import 'dart:async';

import 'package:record/record.dart';

/// Recorder controls share the platform queue with metering. Pause the ticker
/// during each read so a slow device never queues samples ahead of pause/stop.
Stream<Amplitude> microphoneLevels(
  Future<Amplitude> Function() read, {
  required Duration interval,
}) => Stream<void>.periodic(interval).asyncMap((_) => read());
