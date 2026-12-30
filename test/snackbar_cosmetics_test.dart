import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/profile/nova_default_avatar.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileEffects.dart';

Widget _host(Widget child, {bool reducedMotion = false, bool ticking = true}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reducedMotion),
        child: TickerMode(
          enabled: ticking,
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );

Future<List<int>> _pixels(GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage();
  final bytes = await image.toByteData();
  image.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  testWidgets(
      'selected avatar effects animate within a small tappable footprint',
      (tester) async {
    final key = GlobalKey();
    var taps = 0;
    await tester.pumpWidget(_host(RepaintBoundary(
      key: key,
      child: GestureDetector(
        onTap: () => taps++,
        child: const FluentAvatar(
          avatar: '',
          name: 'Nova',
          size: 28,
          decorationId: 'ring',
        ),
      ),
    )));
    final before = await tester.runAsync(() => _pixels(key));
    await tester.pump(const Duration(milliseconds: 1100));
    final after = await tester.runAsync(() => _pixels(key));
    expect(listEquals(before, after), false);
    expect(tester.getSize(find.byType(FluentAvatar)), const Size(28, 28));
    await tester.tap(find.text('N'));
    expect(taps, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
      'frame motion pauses for accessibility, hidden routes and background',
      (tester) async {
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    final key = GlobalKey();
    final avatar = RepaintBoundary(
      key: key,
      child: const FluentAvatar(avatar: '', name: 'Nova', frameId: 'neon'),
    );
    await tester.pumpWidget(_host(avatar, reducedMotion: true));
    final before = await tester.runAsync(() => _pixels(key));
    await tester.pump(const Duration(seconds: 1));
    expect(listEquals(before, await tester.runAsync(() => _pixels(key))), true);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(_host(avatar));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(_host(avatar, ticking: false));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(_host(avatar));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'hydrated none selection clears a stale effect without granting one',
      (tester) async {
    final social = SocialService.instance;
    const uid = 'avatar-cache-contract';
    social.rememberUserProfile(uid, {
      'displayName': 'Nova',
      'avatarDecorationId': 'ring',
    });
    await tester.pumpWidget(_host(const FluentAvatar(
      avatar: '',
      name: 'Fallback',
      userId: uid,
      decorationId: 'ring',
    )));
    expect(find.byType(NovaDefaultAvatar), findsOneWidget);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    social.rememberUserProfile(uid, {
      'displayName': 'Nova',
      'avatarDecorationId': 'none',
      'avatarFrameId': 'default',
    });
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    expect(find.byType(NovaDefaultAvatar), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('disabled profile overlay does not keep scheduling frames',
      (tester) async {
    await tester.pumpWidget(_host(
      const ProfileEffectOverlay(
        uid: null,
        child: SizedBox(width: 10, height: 10),
      ),
    ));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });
}
