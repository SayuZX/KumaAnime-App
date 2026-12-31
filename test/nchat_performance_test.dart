import 'dart:typed_data';
import 'dart:ui' show FrameTiming;

import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

FrameTiming frame({int build = 3000, int raster = 3000}) => FrameTiming(
  vsyncStart: 0,
  buildStart: 0,
  buildFinish: build,
  rasterStart: build,
  rasterFinish: build + raster,
  rasterFinishWallTime: build + raster,
);

void main() {
  test('a low RAM ceiling still applies after sustained smooth rendering', () {
    final policy = NChatPerformancePolicy();
    expect(policy.tier, NChatTier.balanced);
    policy.configureMemory(4096);
    policy.sample(List.filled(1200, frame()), refreshRate: 60);
    expect(policy.tier, NChatTier.lite);
  });

  test('slow frames are measured per pipeline stage against the display', () {
    final policy = NChatPerformancePolicy()..configureMemory(8192);
    final slow = frame(build: 12000, raster: 11000);
    policy.sample(List.filled(180, slow), refreshRate: 60);
    expect(policy.tier, NChatTier.high);
    policy.sample(List.filled(120, slow), refreshRate: 120);
    expect(policy.tier, NChatTier.balanced);
    policy.sample(List.filled(120, frame(raster: 22000)), refreshRate: 60);
    expect(policy.tier, NChatTier.lite);
    policy.sample(List.filled(120, frame()), refreshRate: 60);
    expect(policy.tier, NChatTier.lite);
    policy.sample(List.filled(360, frame()), refreshRate: 60);
    expect(policy.tier, NChatTier.balanced);
    policy.sample(List.filled(480, frame()), refreshRate: 60);
    expect(policy.tier, NChatTier.high);
  });

  test('one bad transition cannot accumulate across hidden pages', () {
    final policy = NChatPerformancePolicy()..configureMemory(6000);
    final slow = List.filled(60, frame(build: 23000));
    policy.sample(slow, refreshRate: 60, visibleSince: 1);
    policy.sample(slow, refreshRate: 60);
    expect(policy.tier, NChatTier.balanced);
    policy.resetSamples();
    policy.sample(slow, refreshRate: 60);
    expect(policy.tier, NChatTier.balanced);
    policy.sample(List.filled(60, frame()), refreshRate: 60);
    policy.sample(slow, refreshRate: 60);
    expect(policy.tier, NChatTier.balanced);
  });

  test('pressure beats a late RAM response and charging needs stable frames', () {
    final policy = NChatPerformancePolicy()..memoryPressure();
    policy.configureMemory(8192);
    expect(policy.tier, NChatTier.lite);
    policy.setLowBattery(true);
    policy.sample(List.filled(1000, frame()), refreshRate: 60);
    expect(policy.tier, NChatTier.lite);
    policy.setLowBattery(false);
    expect(policy.tier, NChatTier.lite);
    policy.sample(List.filled(480, frame()), refreshRate: 60);
    expect(policy.tier, NChatTier.balanced);
  });

  testWidgets('changing mode updates only tier consumers and respects visibility', (
    tester,
  ) async {
    final settings = NChatSettings.instance;
    final box = await Hive.openBox('nchat-performance', bytes: Uint8List(0));
    settings.attach(box, null);
    addTearDown(() async {
      settings.detach();
      await box.close();
    });
    await settings.update({'performanceMode': 'high'});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var builds = 0;
    late NChatTier current, outside;
    late bool active;
    final content = Builder(builder: (context) {
      builds++;
      outside = NChatPerformance.effectsTier(context);
      return NChatPerformanceActivity(
        child: Builder(builder: (context) {
          current = NChatPerformance.effectsTier(context);
          active = NChatPerformance.active(context);
          return const SizedBox();
        }),
      );
    });
    Widget root(bool visible) => NChatPerformanceScope(
      child: TickerMode(enabled: visible, child: content),
    );
    await tester.pumpWidget(root(true));
    expect(current, NChatTier.high);
    expect(active, isTrue);
    final system = SystemChannels.system;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      system.name,
      system.codec.encodeMessage({'type': 'memoryPressure'}),
      null,
    );
    await tester.pump();
    expect(current, NChatTier.high);
    await settings.update({'performanceMode': 'automatic'});
    await tester.pump();
    expect(current, NChatTier.lite);
    expect(outside, NChatTier.high);
    expect(builds, 1);
    await settings.update({'performanceMode': 'balanced'});
    await tester.pump();
    expect(current, NChatTier.balanced);
    await tester.pumpWidget(root(false));
    expect(active, isFalse);
    await tester.pumpWidget(root(true));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(active, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(active, isTrue);
    await tester.pumpWidget(const SizedBox());
    await settings.update({'performanceMode': 'high'});
    expect(NChatPerformance.tier.value, NChatTier.balanced);
  });
}
