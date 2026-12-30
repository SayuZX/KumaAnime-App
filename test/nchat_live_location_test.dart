import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart';
import 'package:kumaanime/features/nchat/location/location.dart';
import 'package:kumaanime/features/nchat/location/location_confirmation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatMiniMap.dart';
import 'package:material_ui/material_ui.dart';

const _session = 'ABCDEFGHIJKLMNOPQRST';
const _pin = NChatLocationData(latitude: -6.22, longitude: 106.81, accuracy: 7);
Position _position({double speed = 0, double lat = -6.22}) => Position(
  latitude: lat,
  longitude: 106.81,
  timestamp: DateTime.now(),
  accuracy: 7,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: 0,
);

class _LocationDevice extends NChatLocations {
  @override
  bool get supported => true;
  @override
  String? owner = 'alice';
  final users = StreamController<String?>.broadcast();
  final events = StreamController<LiveFix?>.broadcast();
  final calls = <String>[];
  bool granted = true;
  bool notifications = true;
  void Function(String)? interrupt;
  Completer<Position>? pending;

  @override
  String newId() => _session;
  @override
  Stream<String?> get accounts => users.stream;
  @override
  Future<void> check({bool request = false}) async {
    if (!granted) throw LocationIssue.denied;
  }

  @override
  Future<Position> locate({bool request = false, bool moving = true}) async {
    await check(request: request);
    return pending?.future ?? Future.value(_position());
  }

  @override
  Future<void> enableNotice() async {
    if (!notifications) throw LocationIssue.notifications;
  }

  @override
  Future<void> showNotice(
    String id,
    DateTime until,
    String title,
    String body,
    String stop,
    void Function(String) stopped,
  ) async {
    interrupt = stopped;
    calls.add('notice');
  }

  @override
  Future<void> dismissNotice(String id) async {
    calls.add('dismiss');
  }

  @override
  Stream<LiveFix?> watch(String id) => events.stream;
  @override
  Future<Map<String, dynamic>> command(
    String owner,
    String id,
    String action, [
    Map<String, dynamic> body = const {},
  ]) async {
    calls.add(action);
    return {'updatedAt': DateTime.now().millisecondsSinceEpoch};
  }

  Future<void> close() async {
    await users.close();
    await events.close();
  }
}

Widget _page(Widget child, {bool dark = false, double scale = 1}) {
  appTheme = dark ? AppColors.dark : AppColors.light;
  currentUserSettings = SettingsModal(darkMode: dark, cardScale: 1);
  return MaterialApp(
    locale: Locale(dark ? 'id' : 'en'),
    theme: AppTheme.build(appTheme),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: MediaQuery(
      data: MediaQueryData(
        textScaler: TextScaler.linear(scale),
        disableAnimations: true,
      ),
      child: child,
    ),
  );
}

void main() {
  late _LocationDevice device;
  late NChatLiveLocationService service;
  setUp(() {
    device = _LocationDevice();
    service = NChatLiveLocationService(device);
  });
  tearDown(() => device.close());

  Future<void> start() async => service.start(
    owner: 'alice',
    room: 'room',
    recipients: const ['bob'],
    label: 'Bob',
    minutes: 1,
    loc: await AppLocalizations.delegate.load(const Locale('en')),
  );

  test('invalid coordinates are never interpreted as Null Island; date line wraps both ways', () async {
    expect(NChatLocationData.fromRaw({'lat': '?', 'lng': 0}), isNull);
    expect(NChatLocationData.fromRaw({'lat': 'NaN', 'lng': 0}), isNull);
    final picked = await device.places('-6.22, 106.81', 'en');
    expect(picked.single.coordinateLabel, _pin.coordinateLabel);
    expect(await device.places('999,182', 'en'), isEmpty);
    const point = NChatLocationData(latitude: 85, longitude: 179.999);
    final moved = panLocation(point, 16, const Offset(-128, 0));
    expect(moved.longitude, isNegative);
    expect(
      panLocation(moved, 16, const Offset(128, 0)).longitude,
      closeTo(point.longitude, 1e-8),
    );
    expect(
      projectLocation(
        const NChatLocationData(latitude: 90, longitude: 180),
        19,
      ).dy.isFinite,
      true,
    );
  });

  test(
    'ignore GPS jitter but accelerate for real displacement or high speed',
    () {
      final stationary = locationInterval(
        _position(),
        _position(lat: -6.220001),
      );
      final walking = locationInterval(_position(), _position(lat: -6.2203));
      final travelling = locationInterval(_position(), _position(speed: 12));
      expect(stationary, greaterThan(walking));
      expect(walking, greaterThan(travelling));
    },
  );

  testWidgets(
    'permission or notification denial never publishes an initial coordinate',
    (tester) async {
      device.notifications = false;
      await expectLater(start(), throwsA(LocationIssue.notifications));
      device.notifications = true;
      device.granted = false;
      await expectLater(start(), throwsA(LocationIssue.denied));
      expect(device.calls, isEmpty);
    },
  );

  testWidgets('revoked permission stops the sender, notice and timers', (
    tester,
  ) async {
    await start();
    expect(device.calls, ['notice', 'start']);
    device.granted = false;
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(minutes: 3));
    expect(service.activeId, isNull);
    expect(device.calls, ['notice', 'start', 'dismiss', 'stop']);
  });

  testWidgets('stop action wins against a pending GPS sample', (tester) async {
    await start();
    device.pending = Completer<Position>();
    await tester.pump(const Duration(seconds: 8));
    device.interrupt!(_session);
    device.pending!.complete(_position(lat: -6.23));
    await tester.pump(const Duration(seconds: 60));
    expect(device.calls, ['notice', 'start', 'dismiss', 'stop']);
  });

  testWidgets(
    'account replacement cannot transmit under another user; expiry is final',
    (tester) async {
      await start();
      device.owner = 'bob';
      device.users.add('bob');
      await tester.pump();
      expect(service.activeId, isNull);
      expect(device.calls, ['notice', 'start', 'dismiss']);
      device.owner = 'alice';
      await start();
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(minutes: 1));
      expect(service.activeId, isNull);
      expect(device.calls.last, 'stop');
      final sent = device.calls.where((item) => item == 'update').length;
      await tester.pump(const Duration(minutes: 5));
      expect(device.calls.where((item) => item == 'update').length, sent);
    },
  );

  testWidgets(
    'a remote stop or permission rejection cancels polling even outside the room',
    (tester) async {
      await start();
      device.events.add(null);
      await tester.pump();
      expect(service.activeId, isNull);
      expect(device.calls, ['notice', 'start', 'dismiss']);
      await start();
      device.events.addError(
        FirebaseException(plugin: 'nova_store', code: 'permission-denied'),
      );
      await tester.pump();
      await tester.pump(const Duration(minutes: 3));
      expect(device.calls.where((action) => action == 'update'), isEmpty);
      expect(device.calls.last, 'stop');
    },
  );

  testWidgets(
    'manual coordinate choice works when location access was denied and requires confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(375, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      device.granted = false;
      await tester.pumpWidget(
        _page(
          NChatLocationPicker(
            owner: 'alice',
            room: 'room',
            audience: 'Bob',
            recipients: const ['bob'],
            service: service,
          ),
        ),
      );
      await tester.pump();
      await tester.enterText(find.byType(TextField), '-6.22,106.81');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.tap(find.text(_pin.coordinateLabel));
      await tester.pump();
      await tester.tap(find.text('Send selected pin'));
      await tester.pump();
      expect(find.textContaining('One pin only'), findsOneWidget);
      expect(find.textContaining('To Bob'), findsWidgets);
      expect(device.calls, isEmpty);
    },
  );

  testWidgets(
    'custom duration bounds prevent confirmation, valid minutes are delivered once',
    (tester) async {
      int? chosen;
      await tester.pumpWidget(
        _page(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await confirmLiveLocation(
                    context,
                    'Friends · 3 recipients',
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Friends · 3 recipients'), findsOneWidget);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '481');
      await tester.pump();
      expect(
        tester.widgetList<AppButton>(find.byType(AppButton)).first.onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), '37');
      await tester.pump();
      await tester.tap(find.textContaining('37 min'));
      await tester.pumpAndSettle();
      expect(chosen, 37);
    },
  );

  testWidgets(
    'a pin opens a zoomable fullscreen map, removed pins close their controls',
    (tester) async {
      final now = DateTime.now();
      final expiry = now.add(const Duration(minutes: 15));
      final message = ChatMessage(
        id: 'pin',
        senderId: 'alice',
        extras: {
          'subtype': 'location',
          'location': {
            'session': _session,
            'expiresAt': expiry.millisecondsSinceEpoch,
          },
        },
      );
      await tester.pumpWidget(
        _page(
          Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 300,
                child: NChatLiveLocationBubble(
                  message: message,
                  room: 'room',
                  viewer: 'alice',
                  name: 'Alice',
                  avatar: '',
                  service: service,
                ),
              ),
            ),
          ),
        ),
      );
      void publish() => device.events.add(
        LiveFix(
          point: _pin,
          room: 'room',
          message: 'pin',
          sender: 'alice',
          updatedAt: now,
          expiresAt: expiry,
          dueAt: now.add(const Duration(minutes: 2)),
          offline: false,
          recipients: const ['bob', 'cy'],
        ),
      );
      publish();
      await tester.pump();
      await tester.tap(find.byType(NChatMapPin));
      await tester.pump();
      publish();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      final map = find.byType(NChatMiniMap);
      final before = tester.widget<NChatMiniMap>(map).zoom;
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(tester.widget<NChatMiniMap>(map).zoom, before + 1);
      expect(find.text('Who can view'), findsOneWidget);
      device.events.add(null);
      await tester.pump();
      expect(map, findsNothing);
      expect(find.text('Stop sharing'), findsNothing);
      expect(find.text('Open in Maps'), findsNothing);
    },
  );

  testWidgets(
    'disconnected viewers see last known, then lose the pin on access revocation',
    (tester) async {
      final now = DateTime.now();
      final expiry = now.add(const Duration(minutes: 15));
      final message = ChatMessage(
        id: 'pin',
        senderId: 'alice',
        extras: {
          'subtype': 'location',
          'location': {
            'session': _session,
            'expiresAt': expiry.millisecondsSinceEpoch,
          },
        },
      );
      expect(canForwardMessage(message, 'bob'), false);
      await tester.pumpWidget(
        _page(
          Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 260,
                child: NChatLiveLocationBubble(
                  message: message,
                  room: 'room',
                  viewer: 'bob',
                  name: 'Alice',
                  avatar: '',
                  service: service,
                ),
              ),
            ),
          ),
          dark: true,
          scale: 2,
        ),
      );
      device.events.add(
        LiveFix(
          point: _pin,
          room: 'room',
          message: 'pin',
          sender: 'alice',
          updatedAt: now,
          expiresAt: expiry,
          dueAt: now.add(const Duration(minutes: 2)),
          offline: true,
          recipients: const [],
        ),
      );
      await tester.pump();
      expect(find.text('Lokasi terakhir diketahui'), findsOneWidget);
      expect(find.text('Berhenti berbagi'), findsNothing);
      device.events.addError(
        FirebaseException(plugin: 'nova_store', code: 'permission-denied'),
      );
      await tester.pump();
      expect(find.byType(NChatMiniMap), findsNothing);
      expect(find.textContaining(_pin.coordinateLabel), findsNothing);
      expect(find.text('Berbagi lokasi selesai'), findsOneWidget);
    },
  );
}
