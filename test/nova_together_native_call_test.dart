import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_session_host.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const calls = MethodChannel('nova/nchat/calls');
  const privacy = MethodChannel('nova/nchat/privacy');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final guard = DeviceProtection.instance;
  final loc = lookupAppLocalizations(const Locale('en'));
  final events = <MethodCall>[];
  late NChatNativeCallService service;
  late CallSessionLease lease;
  late bool muted, restricted;

  Future<void> join() async {
    restricted = muted = false;
    lease = CallSessionManager.instance.reserveGroup(
      id: 'room',
      title: 'Evening watch party',
      video: true,
      restore: (_) => const Scaffold(body: Text('Room stage')),
      leave: () async {
        lease.ending();
        await service.stop();
        lease.release();
      },
    )!;
    service = NChatNativeCallService(
      lease: lease,
      controls: () => (muted: muted, canMute: !restricted, nextOutput: null),
      toggleMic: () {
        muted = !muted;
        service.refresh();
      },
      showPeer: () => true,
      videoActive: () => false,
      selectOutput: (_) async => false,
    );
    await service.foreground(camera: false);
    lease.connected();
    lease.minimize();
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    events.clear();
    messenger.setMockMethodCallHandler(calls, (event) async {
      events.add(event);
      return true;
    });
    messenger.setMockMethodCallHandler(privacy, (_) async => true);
    CallNative.bind(loc, () {});
  });

  tearDown(() async {
    await CallSessionManager.instance.current?.leave();
    CallNative.unbind();
    messenger.setMockMethodCallHandler(calls, null);
    messenger.setMockMethodCallHandler(privacy, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('mini mic cannot unmute through host restrictions or a rejoin', () async {
    await join();
    final first = CallNative.miniMic.value!;
    CallNative.setMiniMuted(first.lease, true);
    expect(CallNative.miniMic.value?.muted, isTrue);
    restricted = true;
    service.refresh();
    expect(CallNative.miniMic.value, isNull);
    CallNative.setMiniMuted(first.lease, false);
    expect(muted, isTrue);
    await lease.leave();
    await join();
    CallNative.setMiniMuted(first.lease, true);
    expect(muted, isFalse);
  });

  testWidgets('mini bar stays above navigation and restores the same room', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = null;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        theme: AppTheme.build(AppColors.dark),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: CallSessionHost(navigatorKey: key, child: child!),
        ),
        home: const Scaffold(),
      ),
    );
    await join();
    await tester.pump();
    unawaited(
      key.currentState!.push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Chat'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(loc.ncCallMute));
    await tester.pump();
    expect(muted, isTrue);
    expect(find.bySemanticsLabel(loc.grUnmute), findsOneWidget);
    tester.view.physicalSize = const Size(812, 375);
    await tester.pump();
    await tester.tap(find.text(lease.title));
    await tester.pumpAndSettle();
    expect(find.text('Room stage'), findsOneWidget);
    expect(lease.minimized, isFalse);
    expect(lease.current, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('a sensitive page revokes media and redacts an ongoing room', () async {
    await join();
    Map lastState() =>
        events.lastWhere((e) => e.method == 'update').arguments as Map;
    expect(lastState()['video'], isFalse);
    expect(lastState()['title'], lease.title);
    expect(lastState()['publicTitle'], loc.ntNativeRoom);
    expect(lastState()['end'], loc.grLeave);
    await guard.sensitive(() async {
      expect(lastState()['title'], loc.ntNativeRoom);
      expect(await CallNative.enterPip(), isFalse);
      expect(await service.foreground(camera: false, projection: true), isFalse);
      CallNative.setMiniMuted(lease, true);
      CallNative.setMiniMuted(lease, false);
      expect(muted, isTrue);
      expect(lastState().containsKey('muteLabel'), isFalse);
    });
    expect(lastState()['title'], lease.title);
    expect(lastState()['muteLabel'], loc.ncUnmute);
  });

  test('projection permission racing a secure page downgrades the FGS', () async {
    await join();
    final promoted = Completer<bool>();
    messenger.setMockMethodCallHandler(calls, (event) async {
      events.add(event);
      if (event.method == 'foreground' &&
          event.arguments['projection'] == true) {
        return promoted.future;
      }
      return true;
    });
    final sharing = service.foreground(camera: false, projection: true);
    await guard.sensitive(() async {
      promoted.complete(true);
      expect(await sharing, isFalse);
      final state = events.lastWhere((event) => event.method == 'foreground');
      expect(state.arguments['projection'], isFalse);
      expect(state.arguments['title'], loc.ntNativeRoom);
    });
  });

  test('iOS denies the secret view while capture is active', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    messenger.setMockMethodCallHandler(privacy, (_) async => false);
    var displayed = false;
    await expectLater(
      guard.sensitive(() async => displayed = true),
      throwsA(isA<ScreenCaptureActive>()),
    );
    expect(displayed, isFalse);
    expect(guard.sensitiveActive, isFalse);
  });
}
