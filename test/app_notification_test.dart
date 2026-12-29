import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/kit/globalBusyBar.dart';

Future<void> _mount(
  WidgetTester tester, {
  AppColors? colors,
  Size size = const Size(375, 812),
  double scale = 1,
  bool reduced = false,
  VoidCallback? onTap,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(colors ?? AppColors.dark),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: size.width > size.height
              ? const EdgeInsets.symmetric(horizontal: 48)
              : const EdgeInsets.only(top: 52),
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduced,
        ),
        child: AppNotificationHost(child: child!),
      ),
      home: Scaffold(
        body: Center(
          child: TextButton(onPressed: onTap, child: const Text('Nova')),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => currentUserSettings = SettingsModal(hapticFeedback: true));
  tearDown(() => currentUserSettings = null);

  testWidgets('FIFO, deduplication, upward dismissal, timeout and haptics', (
    tester,
  ) async {
    final feedback = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate')
          feedback.add(call.arguments as String);
        return null;
      },
    );
    var taps = 0;
    await _mount(tester, onTap: () => taps++);
    AppNotification.success('Berhasil disimpan');
    AppNotification.info('  Berhasil disimpan  ');
    AppNotification.error('Terjadi kesalahan');
    AppNotification.error('Terjadi kesalahan');
    AppNotification.warning('Koneksi tidak stabil');
    AppNotification.info('Pembaruan tersedia');
    await tester.pump();
    final first = find.text('Berhasil disimpan');
    final start = tester.getTopLeft(first).dy;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(first).dy, greaterThan(start));
    expect(tester.getTopLeft(first).dy, greaterThan(52));
    expect(find.text('Terjadi kesalahan'), findsNothing);
    await tester.tap(find.text('Nova'));
    expect(taps, 1);
    await tester.drag(first, const Offset(0, 80));
    await tester.pumpAndSettle();
    expect(first, findsOneWidget);
    await tester.drag(first, const Offset(0, -70));
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    expect(find.text('Terjadi kesalahan'), findsOneWidget);
    for (final next in ['Koneksi tidak stabil', 'Pembaruan tersedia']) {
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(next), findsOneWidget);
    }
    expect(feedback, [
      'HapticFeedbackType.successNotification',
      'HapticFeedbackType.errorNotification',
      'HapticFeedbackType.warningNotification',
      'HapticFeedbackType.selectionClick',
    ]);
    AppNotification.dismiss();
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan tersedia'), findsNothing);
  });

  testWidgets(
    'loading ownership, queued progress, completion and cancellation before first frame',
    (tester) async {
      await _mount(tester);
      AppNotification.loading('Cancelled');
      AppNotification.dismiss();
      final finish = AppNotification.loading('Memproses...');
      AppNotification.progress('Unduhan', -.5);
      AppNotification.progress('Unduhan', .25);
      await tester.pump();
      await tester.pump(const Duration(seconds: 8));
      expect(find.byType(AppLoading), findsOneWidget);
      expect(find.text('Cancelled'), findsNothing);
      finish();
      await tester.pumpAndSettle();
      expect(find.text('Unduhan · 25%'), findsOneWidget);
      finish();
      AppNotification.progress('Unduhan', .8);
      await tester.pump();
      expect(find.text('Unduhan · 80%'), findsOneWidget);
      expect(
        tester
            .widget<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            )
            .value,
        .8,
      );
      AppNotification.progress('Unduhan', 1.2);
      await tester.pump();
      expect(find.text('Unduhan · 100%'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'a finished background operation never dismisses another message',
    (tester) async {
      await _mount(tester, reduced: true);
      AppNotification.info('Menunggu');
      final pending = Completer<void>();
      final task = GlobalBusy.run('Loading', () => pending.future);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      pending.complete();
      await task;
      expect(find.text('Menunggu'), findsOneWidget);
      AppNotification.dismiss();
      await tester.pumpAndSettle();
      expect(find.text('Loading'), findsNothing);
      expect(find.text('Menunggu'), findsNothing);
    },
  );

  for (final (colors, size, scale) in [
    (AppColors.light, const Size(375, 812), 1.0),
    (AppColors.dark, const Size(812, 375), 2.0),
    (AppColors.amoled, const Size(320, 640), 2.0),
    (AppColors.dark, const Size(1024, 1366), 1.0),
  ]) {
    testWidgets('safe area, contrast and action with reduced motion at $size', (
      tester,
    ) async {
      await _mount(
        tester,
        colors: colors,
        size: size,
        scale: scale,
        reduced: true,
      );
      var opened = 0;
      AppNotification.success(
        'Pesan berhasil diteruskan',
        actionLabel: 'Buka chat',
        onAction: () => opened++,
      );
      await tester.pump();
      final text = find.text('Pesan berhasil diteruskan');
      final card = find
          .ancestor(
            of: text,
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.decoration is BoxDecoration,
            ),
          )
          .first;
      final rect = tester.getRect(card);
      expect(rect.top, greaterThanOrEqualTo(size.width > size.height ? 8 : 60));
      expect(rect.center.dx, closeTo(size.width / 2, 1));
      expect(rect.width, lessThanOrEqualTo(460));
      final surface =
          (tester.widget<Container>(card).decoration! as BoxDecoration).color!;
      final ink = tester.widget<Text>(text).style!.color!;
      expect(surface, colors == AppColors.amoled ? Colors.black : colors.layer);
      final ratio =
          (ink.computeLuminance() + .05) / (surface.computeLuminance() + .05);
      expect(colors.isDark ? ratio : 1 / ratio, greaterThanOrEqualTo(4.5));
      await tester.tap(find.text('Buka chat'));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(text, findsNothing);
    });
  }
}
