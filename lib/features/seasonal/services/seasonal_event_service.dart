import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/seasonal_calendar.dart';
import '../repositories/seasonal_repository.dart';

/// Load once, then follow the same server-owned config used by the grant
/// transaction. Do not drop a validated cached year during a network outage.
class SeasonalEventService extends ValueNotifier<SeasonalCalendar> {
  SeasonalEventService(this._repository) : super(SeasonalCalendar.bundled);

  final SeasonalRepository _repository;
  StreamSubscription<(String, bool)?>? _sessions;
  StreamSubscription<Map<String, dynamic>?>? _config;
  bool _disposed = false;

  Future<void> start() async {
    final local = await SeasonalCalendar.load();
    if (_disposed) return;
    value = local;
    _sessions = _repository.sessions().listen((session) {
      _config?.cancel();
      _config = null;
      value = local;
      if (session == null) return;
      _config = _repository.updates().listen(
        (data) {
          value = local.configured(data);
        },
        onError: (Object error) {
          // NovaStore reconnects its live stream; the offline snapshot stays valid.
          debugPrint('Seasonal calendar offline: ${error.runtimeType}');
        },
      );
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _sessions?.cancel();
    _config?.cancel();
    super.dispose();
  }
}
