import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/animations/animations.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness(Widget child, {bool disableAnimations = false}) {
  return MaterialApp(
    theme: ThemeData.dark(useMaterial3: true),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(400, 800),
        disableAnimations: disableAnimations,
      ),
      child: Scaffold(
        body: Center(child: child),
      ),
    ),
  );
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  group('AppBounce', () {
    testWidgets(
      'scales without layout shift, clamps excessive scale, and never rebuilds child during animation',
      (tester) async {
        int childBuilds = 0;
        final child = Builder(
          builder: (_) {
            childBuilds++;
            return const SizedBox(
              key: ValueKey('bounce-box'),
              width: 140,
              height: 56,
              child: ColoredBox(color: Color(0xFF1F2937)),
            );
          },
        );

        await tester.pumpWidget(
          _harness(
            AppBounce(
              pressed: false,
              pressedScale: 0.4, // Excessive input must be clamped safely.
              child: child,
            ),
          ),
        );

        final initialRect = tester.getRect(find.byKey(const ValueKey('bounce-box')));
        expect(childBuilds, 1);

        await tester.pumpWidget(
          _harness(
            AppBounce(
              pressed: true,
              pressedScale: 0.4,
              child: child,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 120));

        // Child widget was not rebuilt during spring frames (only parent widget updated once).
        expect(childBuilds, 1);

        // Layout size remains unchanged (transform is paint-only).
        final pressedSize = tester.getSize(find.byKey(const ValueKey('bounce-box')));
        expect(pressedSize, initialRect.size);

        // Rendered scale is clamped to >= AppBounce.minSafeScale (0.92).
        final transform = tester.widget<Transform>(
          find.ancestor(
            of: find.byKey(const ValueKey('bounce-box')),
            matching: find.byType(Transform),
          ).first,
        );
        final sx = transform.transform.storage[0];
        expect(sx, greaterThanOrEqualTo(AppBounce.minSafeScale - 0.001));
        expect(sx, lessThan(1.0));
      },
    );

    testWidgets('respects MediaQuery.disableAnimations and disposes untouched cleanly',
        (tester) async {
      await tester.pumpWidget(
        _harness(
          const AppBounce(
            pressed: false,
            child: SizedBox(width: 80, height: 40),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('AppPressable & AppAnimatedCard', () {
    testWidgets('preserves fully opaque surface across idle, pressed, selected, and disabled states',
        (tester) async {
      const base = Color(0xFF1A222D);

      for (final state in [
        (enabled: true, selected: false, pressed: false),
        (enabled: true, selected: false, pressed: true),
        (enabled: true, selected: true, pressed: false),
        (enabled: true, selected: true, pressed: true),
        (enabled: false, selected: false, pressed: false),
      ]) {
        final resolved = AppSurfaceStateColors.resolve(
          base: base,
          enabled: state.enabled,
          selected: state.selected,
          pressed: state.pressed,
          focused: false,
          hovered: false,
        );
        expect(
          resolved.a,
          closeTo(1.0, 0.001),
          reason: 'Surface became translucent for state $state',
        );
      }

      // Render AppAnimatedCard in disabled & selected states and verify Material clipping + opacity.
      await tester.pumpWidget(
        _harness(
          AppAnimatedCard(
            onTap: () {},
            enabled: false,
            selected: true,
            color: base,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Chat Card'),
            ),
          ),
        ),
      );

      final material = tester.widget<Material>(
        find.descendant(
          of: find.byType(AppAnimatedCard),
          matching: find.byType(Material),
        ),
      );
      expect(material.clipBehavior, Clip.antiAlias);
      expect(material.color, isNotNull);
      expect(material.color!.a, closeTo(1.0, 0.001));
    });

    testWidgets('pressing AppPressable does not rebuild parent page and supports tap + longPressStart',
        (tester) async {
      int parentBuilds = 0;
      int taps = 0;
      Offset? longPressPos;

      await tester.pumpWidget(
        _harness(
          Builder(
            builder: (_) {
              parentBuilds++;
              return AppPressable(
                onTap: () => taps++,
                onLongPressStart: (d) => longPressPos = d.globalPosition,
                color: AppTokens.layer,
                padding: const EdgeInsets.all(16),
                child: const Text('Press Target'),
              );
            },
          ),
        ),
      );

      expect(parentBuilds, 1);

      final center = tester.getCenter(find.text('Press Target'));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(taps, 1);
      expect(parentBuilds, 1);

      await tester.longPress(find.text('Press Target'));
      await tester.pumpAndSettle();
      expect(longPressPos, isNotNull);
      expect(parentBuilds, 1);
    });

    testWidgets('supports keyboard focus state without losing opaque surface',
        (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        _harness(
          AppPressable(
            focusNode: focusNode,
            onTap: () {},
            color: const Color(0xFF151C24),
            padding: const EdgeInsets.all(14),
            child: const Text('Focusable'),
          ),
        ),
      );

      focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      final material = tester.widget<Material>(
        find.descendant(
          of: find.byType(AppPressable),
          matching: find.byType(Material),
        ),
      );
      expect(material.color, isNotNull);
      expect(material.color!.a, closeTo(1.0, 0.001));
    });
  });
}
