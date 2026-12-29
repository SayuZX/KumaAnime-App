import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kuma_startup');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<void> seed() async {
    final box = await Hive.openBox('startup_probe');
    await box.put('settings', {'darkMode': true, 'locale': 'en'});
    await box.put('userPreferences', {'source': 'otakudesu'});
    await box.put('theme', 1);
    await box.close();
  }

  test('reopening the shared box per read costs more than holding it open',
      () async {
    await seed();

    final closingWatch = Stopwatch()..start();
    for (final key in ['settings', 'userPreferences', 'theme']) {
      final box = await Hive.openBox('startup_probe');
      box.get(key);
      await box.close();
    }
    closingWatch.stop();

    final sharedWatch = Stopwatch()..start();
    final shared = await Hive.openBox('startup_probe');
    for (final key in ['settings', 'userPreferences', 'theme']) {
      shared.get(key);
    }
    sharedWatch.stop();

    expect(shared.isOpen, isTrue);
    expect(
      sharedWatch.elapsedMicroseconds,
      lessThan(closingWatch.elapsedMicroseconds),
      reason: 'holding the box open must beat three open/close cycles',
    );
  });

  test('an already-open box is returned without touching disk again', () async {
    await seed();

    final first = await Hive.openBox('startup_probe');
    final watch = Stopwatch()..start();
    final second = await Hive.openBox('startup_probe');
    watch.stop();

    expect(identical(first, second), isTrue);
    expect(watch.elapsedMilliseconds, lessThan(50));
  });

  test('closing a shared box invalidates handles other startup steps hold',
      () async {
    await seed();

    final holder = await Hive.openBox('startup_probe');
    final other = await Hive.openBox('startup_probe');
    await other.close();

    expect(holder.isOpen, isFalse);
    expect(() => holder.get('settings'), throwsA(isA<HiveError>()));
  });
}
