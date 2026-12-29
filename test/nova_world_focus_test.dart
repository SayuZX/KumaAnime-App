import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/features/world/nova_world_page.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _capture = String.fromEnvironment('WORLD_CAPTURE');

void main() {
  testWidgets(
    'entering during a call leaves focus with the call and offers retry',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 360);
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('kumaanime.app/nova_world_window');
      const native = MethodChannel('kumaanime.app/nova_world');
      messenger.setMockMethodCallHandler(native, (call) async {
        expect(call.method, 'available');
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'capture'
            ? {
                'orientations': ['portraitUp'],
                'immersive': false,
                'top': true,
                'bottom': true,
                'sdkInt': 34,
              }
            : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final call = await AudioSessionManager.instance.acquire(AudioUse.call);
      final boundary = GlobalKey();
      if (_capture.isNotEmpty) {
        await tester.runAsync(() async {
          for (final (name, file) in [
            ('PlayfairDisplay', 'PlayfairDisplay'),
            ('NunitoSans', 'NunitoSans_10pt-Medium'),
            ('Roboto', 'Inter-Regular'),
          ]) {
            await (FontLoader(
              name,
            )..addFont(rootBundle.load('lib/assets/fonts/$file.ttf'))).load();
          }
        });
      }
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: const MaterialApp(
            locale: Locale('en'),
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NovaWorldPage(),
          ),
        ),
      );
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
      if (_capture.isNotEmpty) {
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = await File('output/nova-rework/$_capture/world-call.png')
              .create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      final loc = AppLocalizations.of(
        tester.element(find.byType(NovaWorldPage)),
      );
      expect(find.text(loc.ncvBusy), findsOneWidget);
      await tester.tap(find.text(loc.retry));
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
      expect(find.text(loc.ncvBusy), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(call!.isActive, isTrue);
      await call.release();
    },
  );
}
