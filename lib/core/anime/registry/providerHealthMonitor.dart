import 'dart:math';

enum ProviderHealthStatus { healthy, degraded, unhealthy, circuitOpen }

class ProviderHealthSnapshot {
  final String providerId;
  final int successCount;
  final int failureCount;
  final int consecutiveFailures;
  final double avgLatencyMs;
  final DateTime? lastSuccessAt;
  final DateTime? lastFailureAt;
  final String? lastError;
  final DateTime? cooldownUntil;

  const ProviderHealthSnapshot({
    required this.providerId,
    required this.successCount,
    required this.failureCount,
    required this.consecutiveFailures,
    required this.avgLatencyMs,
    this.lastSuccessAt,
    this.lastFailureAt,
    this.lastError,
    this.cooldownUntil,
  });

  bool get isCircuitOpen =>
      cooldownUntil != null && DateTime.now().isBefore(cooldownUntil!);

  int get totalCalls => successCount + failureCount;

  double get successRate =>
      totalCalls == 0 ? 1.0 : successCount / totalCalls;

  ProviderHealthStatus get status {
    if (isCircuitOpen) return ProviderHealthStatus.circuitOpen;
    if (consecutiveFailures >= 2 || (totalCalls >= 3 && successRate < 0.4)) {
      return ProviderHealthStatus.unhealthy;
    }
    if (consecutiveFailures == 1 ||
        avgLatencyMs > 4500 ||
        (totalCalls >= 3 && successRate < 0.75)) {
      return ProviderHealthStatus.degraded;
    }
    return ProviderHealthStatus.healthy;
  }

  /// Higher score = preferred provider for routing & fallback ordering.
  double get healthScore {
    if (isCircuitOpen) return -1000.0;
    final latencyPenalty = min(avgLatencyMs / 6000.0, 1.0) * 25.0;
    final failurePenalty = consecutiveFailures * 20.0;
    final reliabilityBonus = successRate * 100.0;
    return reliabilityBonus - latencyPenalty - failurePenalty;
  }

  Map<String, dynamic> toMap() => {
        'providerId': providerId,
        'status': status.name,
        'successCount': successCount,
        'failureCount': failureCount,
        'consecutiveFailures': consecutiveFailures,
        'avgLatencyMs': avgLatencyMs.round(),
        'successRate': double.parse(successRate.toStringAsFixed(3)),
        'lastSuccessAt': lastSuccessAt?.toIso8601String(),
        'lastFailureAt': lastFailureAt?.toIso8601String(),
        'lastError': lastError,
        'cooldownUntil': cooldownUntil?.toIso8601String(),
        'healthScore': double.parse(healthScore.toStringAsFixed(2)),
      };
}

class _MutableProviderStats {
  int successCount = 0;
  int failureCount = 0;
  int consecutiveFailures = 0;
  double avgLatencyMs = 0;
  DateTime? lastSuccessAt;
  DateTime? lastFailureAt;
  String? lastError;
  DateTime? cooldownUntil;

  void recordLatency(Duration latency) {
    final ms = latency.inMilliseconds.toDouble();
    avgLatencyMs = avgLatencyMs == 0 ? ms : (avgLatencyMs * 0.7) + (ms * 0.3);
  }

  ProviderHealthSnapshot toSnapshot(String providerId) =>
      ProviderHealthSnapshot(
        providerId: providerId,
        successCount: successCount,
        failureCount: failureCount,
        consecutiveFailures: consecutiveFailures,
        avgLatencyMs: avgLatencyMs,
        lastSuccessAt: lastSuccessAt,
        lastFailureAt: lastFailureAt,
        lastError: lastError,
        cooldownUntil: cooldownUntil,
      );
}

/// Tracks per-provider latency, reliability, and circuit-breaker cooldowns so
/// dead or blocked scrapers are automatically deprioritized without hanging UI.
class ProviderHealthMonitor {
  ProviderHealthMonitor._();

  static final ProviderHealthMonitor instance = ProviderHealthMonitor._();

  final Map<String, _MutableProviderStats> _stats =
      <String, _MutableProviderStats>{};

  static const int _circuitBreakerThreshold = 3;

  _MutableProviderStats _entry(String providerId) =>
      _stats.putIfAbsent(_norm(providerId), () => _MutableProviderStats());

  static String _norm(String id) =>
      id.trim().toLowerCase().replaceAll('_inbuilt', '');

  void recordSuccess(String providerId, Duration latency) {
    final s = _entry(providerId);
    s.successCount++;
    s.consecutiveFailures = 0;
    s.cooldownUntil = null;
    s.lastError = null;
    s.lastSuccessAt = DateTime.now();
    s.recordLatency(latency);
  }

  void recordFailure(String providerId, Object error, {Duration? latency}) {
    final s = _entry(providerId);
    s.failureCount++;
    s.consecutiveFailures++;
    s.lastFailureAt = DateTime.now();
    s.lastError = error.toString();
    if (latency != null) s.recordLatency(latency);
    if (s.consecutiveFailures >= _circuitBreakerThreshold) {
      // Exponential backoff: 45s -> 180s -> 600s
      final tier = min(s.consecutiveFailures - _circuitBreakerThreshold, 2);
      final seconds = switch (tier) {
        0 => 45,
        1 => 180,
        _ => 600,
      };
      s.cooldownUntil = DateTime.now().add(Duration(seconds: seconds));
    }
  }

  bool isCircuitOpen(String providerId) {
    final s = _stats[_norm(providerId)];
    if (s == null || s.cooldownUntil == null) return false;
    if (DateTime.now().isAfter(s.cooldownUntil!)) {
      // Half-open recovery window
      s.cooldownUntil = null;
      return false;
    }
    return true;
  }

  ProviderHealthSnapshot snapshot(String providerId) {
    final key = _norm(providerId);
    return (_stats[key] ?? _MutableProviderStats()).toSnapshot(key);
  }

  Map<String, ProviderHealthSnapshot> allSnapshots() => {
        for (final entry in _stats.entries)
          entry.key: entry.value.toSnapshot(entry.key),
      };

  /// Orders [providerIds] by health score (healthy & fast first, circuit-open last),
  /// preserving [basePriority] as a tie-breaker.
  List<String> rank(
    Iterable<String> providerIds, {
    int Function(String id)? basePriority,
    bool excludeCircuitOpen = false,
  }) {
    final ranked = <({String id, double score})>[];
    for (final id in providerIds) {
      if (excludeCircuitOpen && isCircuitOpen(id)) continue;
      final priority = basePriority?.call(id) ?? 0;
      ranked.add((id: id, score: snapshot(id).healthScore + priority * 2.0));
    }
    ranked.sort((a, b) => b.score.compareTo(a.score));
    return [for (final entry in ranked) entry.id];
  }

  /// Measures execution time and updates health stats automatically.
  Future<T> track<T>(String providerId, Future<T> Function() action) async {
    final sw = Stopwatch()..start();
    try {
      final result = await action();
      sw.stop();
      recordSuccess(providerId, sw.elapsed);
      return result;
    } catch (e) {
      sw.stop();
      recordFailure(providerId, e, latency: sw.elapsed);
      rethrow;
    }
  }

  void reset([String? providerId]) {
    if (providerId == null) {
      _stats.clear();
    } else {
      _stats.remove(_norm(providerId));
    }
  }
}
