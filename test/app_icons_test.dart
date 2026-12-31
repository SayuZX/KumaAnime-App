import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/app_icons/app_icons.dart';
import 'package:kumaanime/features/app_icons/widgets/app_icon_card.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class _Account extends IconEntitlementService {
  String? member = 'a';
  final sessions = StreamController<String?>.broadcast(sync: true);
  final payments = StreamController<String>.broadcast(sync: true);
  @override
  String? get uid => member;
  @override
  Stream<String?> get accounts => sessions.stream;
  @override
  Stream<String> get changes => payments.stream;

  void signIn(String? id) {
    member = id;
    sessions.add(id);
  }
}

const _themes = ['onyx', 'sakura', 'jade', 'aurora', 'glacier'];
const _render = bool.fromEnvironment('NOVA_ICON_RENDER');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Account account;
  late AppIconController controller;
  late String selected;
  late bool paid;
  late List<String> applied;
  late GlobalKey boundary;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = LauncherIconService.channel;
  setUpAll(() async {
    if (_render) {
      await (FontLoader('NotoSans')
            ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'))
            ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf')))
          .load();
    }
  });
  setUp(() {
    // loadString caches a Future bound to the previous test's FakeAsync zone.
    rootBundle.evict('assets/launcher_icons/catalog.json');
    account = _Account();
    controller = AppIconController(
      service: AppIconService(entitlements: account),
    );
    selected = 'default';
    paid = false;
    applied = [];
    boundary = GlobalKey();
  });
  tearDown(() {
    controller.dispose();
    account.sessions.close();
    account.payments.close();
    currentUserSettings = null;
    appTheme = AppColors.dark;
  });

  Future<Object?> native(MethodCall call) async {
    switch (call.method) {
      case 'reconcileLocal':
        if ((call.arguments as Map)['uid'] != 'a') selected = 'default';
        return selected;
      case 'getSelection':
        return selected;
      case 'getAccess':
        final active = account.uid == 'a' && paid;
        final restored = !active && selected != 'default';
        if (!active) selected = 'default';
        return {'active': active, 'restored': restored};
      case 'applyIcon':
        selected = (call.arguments as Map)['id'] as String;
        applied.add(selected);
        return selected;
      default:
        throw MissingPluginException();
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(375, 812),
    double scale = 1,
    bool dark = true,
    String lang = 'en',
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    currentUserSettings = SettingsModal(
      darkMode: dark,
      locale: lang,
      reduceMotion: scale > 1,
    );
    appTheme = dark ? AppColors.dark : AppColors.light;
    messenger.setMockMethodCallHandler(channel, native);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(appTheme),
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: scale > 1,
            ),
            child: AppNotificationHost(child: child!),
          ),
          home: AppIconSettingsPage(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (_render) {
      final context = tester.element(find.byType(AppIconSettingsPage));
      await tester.runAsync(
        () => Future.wait(
          controller.icons.map(
            (icon) => precacheImage(AssetImage(icon.asset), context),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!_render) return;
    await tester.runAsync(() async {
      final image =
          await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/icon-qa/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
  }

  testWidgets(
    'locked previews never change the device; payment unlocks all choices without applying',
    (tester) async {
      await show(tester);
      final cards = find.byType(AppIconCard);
      expect(
        tester.widgetList<AppIconCard>(cards).where((card) => card.locked),
        hasLength(5),
      );
      expect(
        tester.getTopLeft(cards.first).dy,
        tester.getTopLeft(cards.at(2)).dy,
      );
      expect(
        tester.getTopLeft(cards.at(3)).dy,
        greaterThan(tester.getTopLeft(cards.first).dy),
      );
      await tap(tester, 'app-icon-nova_premium_onyx');
      expect(find.text('Black & Gold'), findsOneWidget);
      expect(
        find.text(lookupAppLocalizations(const Locale('en')).appIconSubscribe),
        findsOneWidget,
      );
      await capture(tester, 'locked');
      await controller.apply('nova_premium_onyx');
      await tester.pumpAndSettle();
      expect(applied, isEmpty);
      paid = true;
      account.payments.add('a');
      await tester.pumpAndSettle();
      expect(controller.active, isTrue);
      expect(selected, 'default');
      for (final theme in _themes) {
        final id = 'nova_premium_$theme';
        await tap(tester, 'app-icon-$id');
        expect(applied, isNot(contains(id)));
        await tap(tester, 'apply-icon');
        expect(selected, id);
        expect(
          tester
              .widgetList<AppIconCard>(cards)
              .singleWhere((card) => card.applied)
              .icon
              .id,
          id,
        );
        AppNotification.dismiss();
        await tester.pumpAndSettle();
      }
      await capture(tester, 'premium');
      await tap(tester, 'restore-icon');
      expect(selected, 'default');
      await close(tester);
    },
  );

  for (final size in [
    const Size(812, 375),
    const Size(320, 680),
    const Size(1024, 768),
  ]) {
    testWidgets(
      'Indonesian light mode with reduced motion and scaled type at $size',
      (tester) async {
        await show(tester, size: size, scale: 1.6, dark: false, lang: 'id');
        await tap(tester, 'app-icon-nova_premium_aurora');
        expect(find.text('Holographic'), findsOneWidget);
        expect(selected, 'default');
        await capture(tester, 'light-${size.width.toInt()}');
        await close(tester);
      },
    );
  }

  testWidgets(
    'revocation on resume restores once; renewal, logout and switching accounts never reactivate',
    (tester) async {
      paid = true;
      await show(tester);
      await controller.apply('nova_premium_jade');
      await tester.pumpAndSettle();
      AppNotification.dismiss();
      await tester.pumpAndSettle();
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      paid = false;
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(controller.currentId, 'default');
      expect(
        find.textContaining(
          lookupAppLocalizations(const Locale('en')).appIconExpired,
        ),
        findsOneWidget,
      );
      paid = true;
      account.payments.add('a');
      await tester.pumpAndSettle();
      expect(controller.active, isTrue);
      expect(selected, 'default');
      await controller.apply('nova_premium_sakura');
      account.signIn('b');
      await tester.pumpAndSettle();
      expect(selected, 'default');
      expect(controller.active, isFalse);
      account.signIn('a');
      await tester.pumpAndSettle();
      expect(selected, 'default');
      await controller.apply('nova_premium_onyx');
      account.signIn(null);
      await tester.pumpAndSettle();
      expect(selected, 'default');
      expect(controller.active, isFalse);
      await close(tester);
    },
  );

  testWidgets('a late paid response cannot unlock the next account', (
    tester,
  ) async {
    await show(tester);
    final slow = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (account.uid == 'a' && call.method == 'getAccess') return slow.future;
      return native(call);
    });
    final request = controller.refresh();
    await tester.pump();
    account.signIn('b');
    await tester.pump();
    slow.complete({'active': true});
    await request;
    await tester.pumpAndSettle();
    await controller.apply('nova_premium_jade');
    expect(applied, isEmpty);
    expect(controller.active, isFalse);
    await close(tester);
  });
}
