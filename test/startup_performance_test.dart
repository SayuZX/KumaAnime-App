import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/version.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Startup critical path', () {
    test('AppVersion build date formatting is non-blocking', () {
      final sw = Stopwatch()..start();
      for (int i = 0; i < 500; i++) {
        expect(AppVersion.formatBuildDate('2026092001'), '2026-09-20');
      }
      sw.stop();
      // Generous bound: this is a smoke check for accidental I/O on the
      // startup path, not a benchmark. Tight wall-clock assertions flake
      // when the suite runs in parallel.
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });
  });
}
