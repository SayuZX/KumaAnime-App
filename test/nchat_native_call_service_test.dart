import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('nova/nchat/calls');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final manager = CallSessionManager.instance;
  final loc = lookupAppLocalizations(const Locale('en'));
  final events = <MethodCall>[];
  late CallSessionLease lease;
  late NChatNativeCallService service;
  late bool muted, restricted, visible;
  late int stops, restores, answers;
  late String route;

  Future<bool> invoke(String command, {String? id}) async {
    final result = Completer<bool>();
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(command, id ?? lease.nativeId)),
      (data) => result.complete(channel.codec.decodeEnvelope(data!) as bool),
    );
    return result.future;
  }

  void reserve({bool room = false, bool incoming = false}) {
    Future<void> leave() async {
      stops++;
      lease.ending();
      await service.stop(CallEndReason.ended);
      lease.release();
    }

    lease = room
        ? manager.reserveGroup(
            id: 'channel',
            title: 'Workspace',
            video: true,
            restore: (_) => const SizedBox(),
            leave: leave,
          )!
        : manager.reserveDirect(
            id: incoming ? 'incoming' : 'outgoing',
            title: 'Private name',
            video: true,
            preparing: !incoming,
            restore: () => restores++,
            leave: leave,
          )!;
    service = NChatNativeCallService(
      lease: lease,
      showPeer: () => visible,
      controls: () => (
        muted: muted,
        canMute: !restricted,
        nextOutput: route == 'speaker' ? 'bluetooth' : 'speaker',
      ),
      toggleMic: () {
        muted = !muted;
        service.refresh();
      },
      selectOutput: (value) async {
        route = value;
        service.refresh();
        return true;
      },
      answer: incoming
          ? () async {
              answers++;
              lease.connecting();
              return true;
            }
          : null,
    );
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    muted = restricted = visible = false;
    stops = restores = answers = 0;
    route = 'earpiece';
    events.clear();
    messenger.setMockMethodCallHandler(channel, (event) async {
      events.add(event);
      return true;
    });
    CallNative.bind(loc, () => restores++);
  });
  tearDown(() async {
    await manager.current?.leave();
    CallNative.unbind();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('call duration starts on WebRTC connection, not dialing, and survives reconnects', () async {
    reserve();
    expect(await service.foreground(camera: false), isTrue);
    Map state() => events.last.arguments as Map;
    expect(state()['title'], loc.ncCall);
    expect(state()['showAvatar'], isFalse);
    expect(state()['camera'], isFalse);
    expect(state()['video'], isTrue);
    expect(state().toString(), isNot(contains('Private name')));
    lease.ringing();
    expect(state()['body'], contains(loc.ncCallCalling));
    lease.acknowledgeRing();
    expect(state()['body'], contains('Ringing…'));
    lease.connecting();
    expect(state()['body'], contains(loc.ncCallConnecting));
    expect(state().containsKey('connectedAt'), isFalse);
    lease.connected();
    final began = state()['connectedAt'];
    expect(began, isA<int>());
    lease.reconnecting();
    expect(state()['body'], contains(loc.directReconnect));
    expect(state()['connectedAt'], began);
    lease.connected();
    expect(state()['connectedAt'], began);
    final count = events.length;
    service.refresh();
    lease.minimize();
    expect(events, hasLength(count));
    expect(await invoke('restore'), isTrue);
    expect(restores, 1);
    expect(await invoke('hangUp'), isTrue);
    expect(await invoke('mute'), isFalse);
    expect(events.last.method, 'stop');
    expect(manager.busy, isFalse);
    expect(stops, 1);
  });

  test('late room controls cannot reverse mute, override host restrictions, or affect a rejoin', () async {
    reserve(room: true);
    visible = true;
    await service.foreground(camera: true);
    lease.connected();
    final original = lease.nativeId;
    expect(await invoke('mute'), isTrue);
    expect(await invoke('mute'), isTrue);
    expect(muted, isTrue);
    expect((events.last.arguments as Map)['muteLabel'], loc.ncUnmute);
    restricted = true;
    service.refresh();
    expect((events.last.arguments as Map).containsKey('muteLabel'), isFalse);
    expect(await invoke('unmute'), isFalse);
    expect(muted, isTrue);
    expect(await invoke('speaker'), isTrue);
    expect(route, 'speaker');
    expect((events.last.arguments as Map)['outputLabel'], loc.directBluetooth);
    expect(await invoke('speaker'), isFalse);
    expect(await invoke('bluetooth'), isTrue);
    expect(route, 'bluetooth');
    await lease.leave();
    reserve(room: true);
    await service.foreground(camera: true);
    expect(await invoke('hangUp', id: original), isFalse);
    expect(await invoke('restore', id: original), isFalse);
    expect(stops, 1);
    expect(restores, 0);
    expect(manager.current, same(lease));
  });

  test('CallKit answer targets only a live incoming ring and all subsequent changes use that lease', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    reserve(incoming: true);
    visible = true;
    expect(await service.reportIncoming(), isTrue);
    expect((events.last.arguments as Map)['title'], 'Private name');
    expect(await invoke('answer', id: 'stale'), isFalse);
    expect(await invoke('answer'), isTrue);
    expect(await invoke('answer'), isFalse);
    expect(answers, 1);
    expect(await service.foreground(camera: false), isTrue);
    lease.connected();
    visible = false;
    service.refresh();
    expect((events.last.arguments as Map)['title'], loc.ncCall);
    expect(await invoke('mute'), isTrue);
    expect(muted, isTrue);
    expect(await invoke('hangUp'), isTrue);
    expect((events.last.arguments as Map)['reason'], 'ended');
  });
}
