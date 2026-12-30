import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_downlink.dart';
import 'package:kumaanime/features/nova_together/presentation/room_settings/room_settings.dart';
import 'package:kumaanime/features/nova_together/presentation/room_settings/screen_share.dart';
import 'package:kumaanime/features/nova_together/presentation/video_room/room_layout.dart';
import 'package:kumaanime/features/nova_together/presentation/video_room/room_stage.dart';
import 'package:kumaanime/features/nova_together/presentation/voice_room/room_controls.dart';
import 'package:kumaanime/features/nova_together/widgets/stream_preview.dart';
import 'package:kumaanime/features/nova_together/widgets/together_tile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

RoomMember _peer(int feed, {bool speaking = false, bool sharing = false}) =>
    roomMember({
      'feed': feed,
      'uid': '',
      'name': feed == 0 ? 'You' : 'Participant $feed',
      'mic': true,
      'speaking': speaking,
      'sharing': sharing,
      'role': feed == 1 ? 'host' : 'member',
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    currentUserSettings = SettingsModal(
      darkMode: true,
      cardScale: 1,
      locale: 'en',
    );
    appTheme = AppColors.dark;
    final fonts = FontLoader('Inter');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(rootBundle.load('lib/assets/fonts/Inter-$weight.ttf'));
    }
    await fonts.load();
  });

  Widget app(Widget child, {double scale = 1}) => MaterialApp(
    theme: AppTheme.build(AppColors.dark, fontFamily: 'Inter'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(body: SafeArea(child: child)),
      ),
    ),
  );

  test('speaker holds through silence, pin survives spotlight, departure exits full screen', () {
    final layout = RoomLayout()..toggleSpeaker();
    final silent = [_peer(1), _peer(2), _peer(0)];
    layout.update([_peer(1), _peer(2, speaking: true), _peer(0)], null);
    expect(layout.primary, 2);
    layout.update(silent, null);
    expect(layout.primary, 2);
    layout.expand(2);
    layout.update(silent, 1);
    expect(layout.primary, 2);
    layout.update([_peer(1), _peer(0)], 1);
    expect(layout.fullscreen, isFalse);
    expect(layout.primary, 1);
    layout.grid();
    layout.update(silent, 1);
    expect(layout.primary, isNull);
    layout.update(silent, 2);
    expect(layout.primary, 2);
  });

  test('shared screen yields to a personal pin and a new share can take focus again', () {
    final layout = RoomLayout();
    final sharing = [_peer(1, sharing: true), _peer(2), _peer(0)];
    layout.update(sharing, null);
    expect(layout.primary, 1);
    layout.togglePin(2);
    expect(layout.primary, 2);
    layout.grid();
    layout.update(sharing, null);
    expect(layout.primary, isNull);
    layout.update([_peer(1), _peer(2), _peer(0)], null);
    layout.update(sharing, null);
    expect(layout.primary, 1);
  });

  for (final size in [const Size(360, 560), const Size(812, 320)]) {
    testWidgets('pin, swipe, double tap and return to grid at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final capture = GlobalKey();
      final layout = RoomLayout();
      final members = [_peer(1, speaking: true), _peer(2), _peer(3), _peer(0)];
      List<int>? visible;
      await tester.pumpWidget(
        app(
          RepaintBoundary(
            key: capture,
            child: StatefulBuilder(
              builder: (context, setState) {
                layout.update(members, null);
                return RoomStage(
                  members: members,
                  layout: layout,
                  avatars: const {},
                  renderer: (_) => null,
                  mirror: false,
                  premium: true,
                  pip: false,
                  changed: () => setState(() {}),
                  visible: (feeds) => visible = feeds,
                );
              },
            ),
          ),
          scale: 1.65,
        ),
      );
      await tester.pump();
      expect(visible, [1, 2, 3]);
      expect(find.byType(TogetherTile), findsNWidgets(4));
      const directory = String.fromEnvironment('NOVA_ROOM_CAPTURE');
      if (directory.isNotEmpty) {
        for (final element in find.byType(Image).evaluate()) {
          final image = (element.widget as Image).image;
          if (image is AssetImage)
            await tester.runAsync(() => precacheImage(image, element));
        }
        await tester.pump();
        final boundary =
            capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File('$directory/room-${size.width.round()}.png')
              .writeAsBytes(png!.buffer.asUint8List());
        });
      }
      await tester.tap(find.byType(TogetherTile).first);
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pump();
      expect(visible, [1]);
      await tester.fling(find.byType(TogetherTile), const Offset(-160, 0), 750);
      await tester.pump();
      expect(visible, [2]);
      await tester.tap(find.byType(TogetherTile));
      await tester.pump(const Duration(milliseconds: 90));
      await tester.tap(find.byType(TogetherTile));
      await tester.pump();
      expect(layout.fullscreen, isTrue);
      final loc = AppLocalizations.of(tester.element(find.byType(RoomStage)));
      await tester.tap(find.byTooltip(loc.grShowAll));
      await tester.pump(const Duration(milliseconds: 100));
      expect(visible, [1, 2, 3]);
      expect(layout.fullscreen, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'only visible feeds remain subscribed as pages change and people leave',
    (tester) async {
      final layout = RoomLayout();
      final members = [for (var i = 1; i <= 5; i++) _peer(i), _peer(0)];
      List<int>? subscriptions;
      Widget stage() => app(
        SizedBox(
          width: 320,
          height: 200,
          child: StatefulBuilder(
            builder: (context, setState) {
              layout.update(members, null);
              return RoomStage(
                members: members,
                layout: layout,
                avatars: const {},
                renderer: (_) => null,
                mirror: false,
                premium: true,
                pip: false,
                changed: () => setState(() {}),
                visible: (feeds) => subscriptions = feeds,
              );
            },
          ),
        ),
      );
      await tester.pumpWidget(stage());
      expect(subscriptions, [1, 2]);
      await tester.fling(find.byType(RoomStage), const Offset(-130, 0), 600);
      await tester.pumpAndSettle();
      expect(subscriptions, [3, 4]);
      members.removeRange(1, 5);
      await tester.pumpWidget(stage());
      expect(subscriptions, [1]);
      expect(find.byType(TogetherTile), findsNWidgets(2));
    },
  );

  testWidgets(
    'a floating share detaches and resubscribes without replacing a personal pin',
    (tester) async {
      final layout = RoomLayout()..togglePin(2);
      final members = [_peer(1, sharing: true), _peer(2), _peer(0)];
      List<int>? subscriptions;
      await tester.pumpWidget(
        app(
          StatefulBuilder(
            builder: (context, setState) {
              layout.update(members, null);
              return RoomStage(
                members: members,
                layout: layout,
                avatars: const {},
                renderer: (_) => null,
                mirror: false,
                premium: true,
                pip: false,
                changed: () => setState(() {}),
                visible: (feeds) => subscriptions = feeds,
              );
            },
          ),
        ),
      );
      final loc = AppLocalizations.of(tester.element(find.byType(RoomStage)));
      expect(subscriptions, [2, 1]);
      await tester.tap(find.byTooltip(loc.ntRoomHidePreview));
      await tester.pumpAndSettle();
      expect(subscriptions, [2]);
      expect(find.byType(StreamPreview), findsNothing);
      await tester.tap(find.byTooltip(loc.ntRoomShowPreview));
      await tester.pumpAndSettle();
      expect(subscriptions, [2, 1]);
      expect(layout.pin, 2);
    },
  );

  testWidgets(
    'push to talk releases on cancellation without toggling the mic',
    (tester) async {
      var talking = false;
      var toggles = 0;
      await tester.pumpWidget(
        app(
          StatefulBuilder(
            builder: (context, setState) => RoomMicrophone(
              enabled: true,
              muted: !talking,
              talking: talking,
              deafened: false,
              toggle: () => toggles++,
              hold: (active) => setState(() => talking = active),
            ),
          ),
        ),
      );
      final mic = find.byType(RoomMicrophone);
      final hold = await tester.startGesture(tester.getCenter(mic));
      await tester.pump(const Duration(milliseconds: 550));
      expect(talking, isTrue);
      await hold.cancel();
      await tester.pump();
      expect(talking, isFalse);
      expect(toggles, 0);
      await tester.tap(mic);
      await tester.pump();
      expect(toggles, 1);
    },
  );

  testWidgets(
    'share picker respects limits and requires explicit audio opt-in',
    (tester) async {
      ({int quality, bool audio})? choice;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                choice = await chooseTogetherShare(
                  context,
                  maxQuality: 2,
                  initialQuality: 4,
                  canShareAudio: true,
                );
              },
              child: const Text('Choose'),
            ),
          ),
        ),
      );
      final loc = AppLocalizations.of(tester.element(find.text('Choose')));
      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();
      expect(find.text(roomShareQuality(loc, 3)), findsNothing);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      expect(
        tester
            .widget<AppSheetOption>(find.byType(AppSheetOption).last)
            .selected,
        isTrue,
      );
      await tester.tap(find.text(loc.ntRoomAudio));
      await tester.tap(find.text(roomShareQuality(loc, 0)));
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(AppButton, loc.grPresent);
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(choice, (quality: 0, audio: true));
    },
  );

  testWidgets('gain is committed only after the slider is released', (
    tester,
  ) async {
    final changes = <double>[];
    await tester.pumpWidget(
      app(
        RoomGainControl(
          label: 'Volume',
          value: .5,
          apply: (v) async => changes.add(v),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final drag = await tester.startGesture(tester.getCenter(slider));
    await drag.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(changes, isEmpty);
    await drag.up();
    await tester.pump();
    expect(changes.single, greaterThan(.5));
  });
}
