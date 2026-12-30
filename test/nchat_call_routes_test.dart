import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart'
    show InternalUserInfo;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/pages/calls_home.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_page.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nchat/calls/session/call_controller.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCallPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidIncomingCallPage.dart';
import 'package:material_ui/material_ui.dart';

class _FixtureHost extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async {
    final apps = await super.initializeCore();
    final user = InternalUserInfo(
      uid: 'fixture',
      isAnonymous: false,
      isEmailVerified: true,
    );
    apps.single.pluginConstants['plugins.flutter.io/firebase_auth'] = {
      'APP_CURRENT_USER': [user.encode(), <Object?>[]],
    };
    return apps;
  }
}

class _OfflineAuth extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => null;
  @override
  Stream<User?> userChanges() => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const capture = String.fromEnvironment('NOVA_CALLS_CAPTURE');
  setUpAll(() async {
    TestFirebaseCoreHostApi.setUp(_FixtureHost());
    await Firebase.initializeApp();
    FlutterSecureStorage.setMockInitialValues({});
    final fonts = FontLoader('NotoSans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(rootBundle.load('lib/assets/fonts/NotoSans-$weight.ttf'));
    }
    await fonts.load();
  });
  for (final (name, colors, size, scale, locale) in [
    ('compact', AppColors.dark, const Size(360, 800), 1.3, 'id'),
    ('phone', AppColors.light, const Size(412, 915), 1.0, 'en'),
    ('large', AppColors.dark, const Size(375, 812), 2.0, 'id'),
    ('landscape', AppColors.light, const Size(812, 375), 1.3, 'en'),
  ]) {
    testWidgets('incoming, outgoing, history and group lobby controls at $name', (
      tester,
    ) async {
      currentUserSettings = SettingsModal(
        darkMode: colors.isDark,
        cardScale: 1,
        locale: locale,
      );
      appTheme = colors;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const toggle =
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';
      tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        toggle,
        (_) async => const StandardMessageCodec().encodeMessage([null]),
      );
      final key = GlobalKey();
      final loc = lookupAppLocalizations(Locale(locale));
      final store = NovaStore(auth: _OfflineAuth());
      addTearDown(store.close);
      Widget app(Widget page) => RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(locale),
          theme: AppTheme.build(colors),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(scale),
            ),
            child: NovaEventScope(child: child!),
          ),
          home: page,
        ),
      );
      Future<void> render(Widget page, String label) async {
        await tester.pumpWidget(app(page));
        await tester.pump(const Duration(milliseconds: 320));
        if (capture != 'before' && capture != 'after') return;
        for (final element in find.byType(Image).evaluate()) {
          final image = (element.widget as Image).image;
          if (image is AssetImage) {
            await tester.runAsync(() => precacheImage(image, element));
          }
        }
        await tester.pump();
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = File(
            'output/nova-rework/$capture/calls-$label-$name.png',
          );
          await file.parent.create(recursive: true);
          await file.writeAsBytes(png!.buffer.asUint8List());
        });
      }

      CallController controller(bool outgoing) {
        final sessions = CallSessionManager();
        final lease = sessions.reserveDirect(
          id: 'fixture',
          title: 'Nara Andini Pratama',
          video: true,
          restore: () {},
          leave: () async {},
        )!;
        return CallController(
          doc: store.doc('calls/fixture'),
          chatId: 'chat',
          type: CallType.video,
          isCaller: outgoing,
          peer: const {},
          selfUid: 'test',
          lease: lease,
          onFinished: (_) {},
        );
      }

      final incoming = controller(false);
      await render(AndroidIncomingCallPage(call: incoming), 'incoming');
      expect(find.text(loc.ncCallAccept), findsOneWidget);
      expect(find.text(loc.ncCallDecline), findsOneWidget);
      expect(find.text(loc.directAnswerAudio), findsOneWidget);
      final mute = find.byWidgetPredicate(
        (w) => w is CallAction && w.label == loc.directSilence,
      );
      expect(mute, findsOneWidget);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('awesome_notifications'),
        (call) async => true,
      );
      await tester.tap(mute);
      await tester.pump();
      expect(incoming.silenced, isTrue);
      expect(incoming.phase, CallPhase.ringing);
      expect(
        find.byWidgetPredicate(
          (w) => w is CallAction && w.label == loc.directSilenced,
        ),
        findsOneWidget,
      );
      expect(find.text('00:00'), findsNothing);
      incoming.lease.release();
      final outgoing = controller(true);
      await render(AndroidCallPage(controller: outgoing), 'outgoing');
      expect(
        find.byWidgetPredicate(
          (w) => w is CallAction && w.label == loc.ncCancel,
        ),
        findsOneWidget,
      );
      expect(find.text(loc.ncCallCalling), findsOneWidget);
      expect(find.text('00:00'), findsNothing);
      outgoing.lease.acknowledgeRing();
      await render(AndroidCallPage(controller: outgoing), 'ringing');
      expect(
        find.text(locale == 'id' ? 'Berdering…' : 'Ringing…'),
        findsOneWidget,
      );
      expect(find.text('00:00'), findsNothing);
      outgoing.lease.release();
      await render(const CallsHome(owner: 'fixture'), 'history');
      expect(find.text(loc.chHistoryTitle), findsOneWidget);
      expect(find.text(loc.chHistorySignIn), findsOneWidget);
      final room = RoomCall(
        RoomRepository('fixture'),
        RoomInfo.fromMap({
          'id': 'fixture',
          'convId': 'chat',
          'title': 'Klub Animasi Nusantara',
          'count': 0,
        }),
        mic: false,
        camera: false,
      );
      expect(room.reserve((_) => RoomPage(room)), isTrue);
      final permission = Completer<int>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (_) => permission.future,
      );
      await render(RoomPage(room), 'group');
      expect(
        find.byWidgetPredicate(
          (w) => w is CallAction && w.label == loc.grLeave,
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      permission.complete(0);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(room.lease.phase, CallPhase.ended);
      expect(CallSessionManager.instance.busy, isFalse);
    });
  }
}
