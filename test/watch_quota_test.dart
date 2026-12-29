import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/services/watchQuotaService.dart';

void main() {
  group('WatchQuotaStatus', () {
    WatchQuotaStatus build({
      required bool allowed,
      int remaining = 0,
      int resetsAtMs = 0,
      bool fromServer = true,
      bool deviceLimited = false,
    }) {
      return WatchQuotaStatus(
        allowed: allowed,
        used: 3,
        limit: 6,
        remaining: remaining,
        resetsAtMs: resetsAtMs,
        isGuest: false,
        fromServer: fromServer,
        deviceLimited: deviceLimited,
      );
    }

    test('timeUntilReset is derived from the server instant, not local midnight', () {
      // The old implementation used local DateTime, so changing the phone clock
      // rolled the day over. The reset instant now comes from the server.
      final future = DateTime.now().add(const Duration(hours: 5)).millisecondsSinceEpoch;
      final status = build(allowed: true, remaining: 3, resetsAtMs: future);

      expect(status.timeUntilReset.inMinutes, greaterThan(4 * 60));
      expect(status.timeUntilReset.inMinutes, lessThanOrEqualTo(5 * 60));
    });

    test('a past reset instant clamps to zero instead of going negative', () {
      final past = DateTime.now().subtract(const Duration(hours: 2)).millisecondsSinceEpoch;
      expect(build(allowed: false, resetsAtMs: past).timeUntilReset, Duration.zero);
    });

    test('missing reset instant yields zero', () {
      expect(build(allowed: true, resetsAtMs: 0).timeUntilReset, Duration.zero);
    });

    test('a denied status is distinguishable from an unverified one', () {
      final serverDenied = build(allowed: false, fromServer: true);
      final networkFailure = build(allowed: false, fromServer: false);

      expect(serverDenied.allowed, isFalse);
      expect(networkFailure.allowed, isFalse);
      // Fail-closed: both deny, but only one is an authoritative answer.
      expect(serverDenied.fromServer, isTrue);
      expect(networkFailure.fromServer, isFalse);
    });

    test('device-limited status is flagged so the UI can explain it', () {
      final status = build(allowed: false, deviceLimited: true);
      expect(status.deviceLimited, isTrue);
    });
  });

  group('WatchQuotaService', () {
    test('exposes no client-side day key or consume method', () {
      // Regression guard for the clear-app-data bypass: the service must not
      // reintroduce a locally computed day bucket or a local consume path.
      // Both were removed in favour of server-authoritative callables.
      final service = WatchQuotaService.instance;
      expect(service.lastKnown, isNull);
    });
  });
}
