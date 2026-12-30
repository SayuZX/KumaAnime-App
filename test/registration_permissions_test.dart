import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/deviceMediaService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/features/registration/privacy_setup.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart' show PermissionState;

Widget _screen(Widget widget, {String language = 'en'}) {
  final palette = language == 'id' ? AppColors.dark : AppColors.light;
  currentUserSettings = SettingsModal(
    darkMode: palette.isDark,
    cardScale: 1,
    locale: language,
  );
  appTheme = palette;
  return MaterialApp(
    locale: Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: AppTheme.build(palette),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: true,
        textScaler: const TextScaler.linear(1.5),
      ),
      child: NovaEventScope(child: child!),
    ),
    home: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.cardInsets,
          child: widget,
        ),
      ),
    ),
  );
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.pumpAndSettle();
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  testWidgets(
    'notification startup configures local channels without asking for access',
    (tester) async {
      const channel = MethodChannel('awesome_notifications');
      final messenger = tester.binding.defaultBinaryMessenger;
      var initialized = false;
      var prompts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'initialize':
            initialized = true;
            return true;
          case 'getUtcTimeZoneIdentifier':
          case 'getLocalTimeZoneIdentifier':
            return 'UTC';
          case 'isNotificationAllowed':
            return false;
          case 'requestNotifications':
            prompts++;
            return <String>[];
          default:
            fail('Unexpected notification operation: ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await NotificationService().init();
      expect(initialized, isTrue);
      expect(prompts, 0);
    },
  );

  for (final locale in ['en', 'id']) {
    testWidgets(
      'optional alerts never prompt on appearance or skip ($locale)',
      (tester) async {
        final loc = lookupAppLocalizations(Locale(locale));
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = locale == 'id'
            ? const Size(375, 667)
            : const Size(812, 375);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        var requests = 0;
        var continuations = 0;
        final status = Completer<bool>();
        await tester.pumpWidget(
          _screen(
            NChatPermissionStep(
              onContinue: () => continuations++,
              readPermission: () => status.future,
              requestPermission: () async {
                requests++;
                return true;
              },
            ),
            language: locale,
          ),
        );
        await tester.pumpAndSettle();
        await _tap(tester, loc.setupSkip);
        status.complete(true);
        await tester.pumpAndSettle();
        expect(requests, 0);
        expect(continuations, 1);
      },
    );
  }

  testWidgets(
    'denial leaves a working continue action instead of a permission loop',
    (tester) async {
      var requests = 0;
      var completed = 0;
      await tester.pumpWidget(
        _screen(
          NChatPermissionStep(
            onContinue: () => completed++,
            readPermission: () async => false,
            requestPermission: () async {
              requests++;
              return false;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 0);
      await _tap(tester, en.nsNotifications);
      expect(find.text(en.setupPermissionDenied), findsOneWidget);
      expect(find.text(en.nsNotifications), findsNothing);
      await _tap(tester, en.cbContinue);
      expect(requests, 1);
      expect(completed, 1);
    },
  );

  testWidgets('explicit opt-in completes once and does not ask again', (
    tester,
  ) async {
    var requests = 0;
    var completions = 0;
    await tester.pumpWidget(
      _screen(
        NChatPermissionStep(
          onContinue: () => completions++,
          readPermission: () async => false,
          requestPermission: () async {
            requests++;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(completions, 0);
    await _tap(tester, en.nsNotifications);
    expect(requests, 1);
    expect(completions, 1);
    expect(find.text(en.nsNotifications), findsNothing);
  });

  testWidgets(
    'saving to Photos asks for add-only access without granting the attachment grid',
    (tester) async {
      const channel = MethodChannel('com.fluttercandies/photo_manager');
      final messenger = tester.binding.defaultBinaryMessenger;
      var requests = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'requestPermissionExtend') {
          requests++;
          expect((call.arguments as Map)['iosAccessLevel'], 1);
          return PermissionState.authorized.index;
        }
        return PermissionState.notDetermined.index;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final media = DeviceMediaService.instance;
      expect(await media.galleryAccess(), isFalse);
      expect(await media.canSave(), isFalse);
      expect(requests, 0);
      expect(await media.canSave(request: true), isTrue);
      expect(media.granted, isFalse);
      expect(requests, 1);
    },
  );

  testWidgets('existing permission is retained without a second request', (
    tester,
  ) async {
    var completed = false;
    await tester.pumpWidget(
      _screen(
        NChatPermissionStep(
          onContinue: () => completed = true,
          readPermission: () async => true,
          requestPermission: () async => fail('Unexpected permission request'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(en.setupPermissionEnabled), findsOneWidget);
    await _tap(tester, en.cbContinue);
    expect(completed, isTrue);
  });

  testWidgets(
    'camera cancellation never calls the OS, picker needs no library permission',
    (tester) async {
      const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
      final requests = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'checkPermissionStatus') return 0;
        if (call.method == 'requestPermissions') {
          requests.add(call.arguments);
          return {for (final id in call.arguments as List) id: 1};
        }
        fail('Unexpected permission operation: ${call.method}');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final results = <bool>[];
      await tester.pumpWidget(
        _screen(
          Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () async =>
                      results.add(await NChatPermissionSheet.camera(context)),
                  child: const Text('capture'),
                ),
                TextButton(
                  onPressed: () async => results.add(
                    await NChatPermissionSheet.choosePhotos(context),
                  ),
                  child: const Text('picker'),
                ),
              ],
            ),
          ),
        ),
      );
      await _tap(tester, 'capture');
      expect(find.text(en.setupCameraBody), findsOneWidget);
      await _tap(tester, en.setupSkip);
      await _tap(tester, 'picker');
      await _tap(tester, en.cbContinue);
      expect(requests, isEmpty);
      await _tap(tester, 'capture');
      await _tap(tester, en.cbContinue);
      expect(requests.single, [1]);
      expect(results, [false, true, true]);
    },
  );

  testWidgets(
    'opening the attachment menu only checks access and honors a limited library',
    (tester) async {
      const channel = MethodChannel('com.fluttercandies/photo_manager');
      final messenger = tester.binding.defaultBinaryMessenger;
      var requests = 0;
      var current = PermissionState.notDetermined;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'requestPermissionExtend') {
          requests++;
          current = PermissionState.limited;
        } else if (call.method != 'getPermissionState') {
          fail('Unexpected gallery operation: ${call.method}');
        }
        return current.index;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final media = DeviceMediaService.instance;
      expect(await media.galleryAccess(), isFalse);
      expect(requests, 0);
      expect(await media.galleryAccess(request: true), isTrue);
      expect(media.limited, isTrue);
      current = PermissionState.denied;
      expect(await media.galleryAccess(), isFalse);
      expect(requests, 1);
      expect(media.granted, isFalse);
    },
  );
}
