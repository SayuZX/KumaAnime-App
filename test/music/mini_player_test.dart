import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _tracks = [
  for (final name in ['First', 'Second'])
    MusicTrack.fromStorage({
      'id': name,
      'title': name,
      'artist': 'Studio',
      'path': '/studio/$name',
      'seconds': 100,
    })!,
];

class _Playback implements MusicPlayback {
  final _updates = StreamController<Map>.broadcast(sync: true);
  int index = 0;

  @override
  Stream<Map> get events => _updates.stream;

  void publish(int position, {bool playing = true}) {
    _updates.add({
      'id': _tracks[index].id,
      'index': index,
      'position': position,
      'duration': 100000,
      'playing': playing,
      'loading': false,
      'repeat': 0,
    });
  }

  @override
  Future<void> send(String command, [Object? argument]) async {
    if (command == 'setQueue') {
      index = (argument as Map)['index'] as int;
      publish(0);
    } else if (command == 'next') {
      index = (index + 1) % _tracks.length;
      publish(0);
    }
  }

  @override
  void dispose() => _updates.close();
}

Future<MusicController> _showMini(
  WidgetTester tester, {
  _Playback? playback,
  bool compact = false,
  bool reduced = false,
  double scale = 1,
  double width = 375,
  MusicTrack? video,
}) async {
  final previous = currentUserSettings;
  currentUserSettings = SettingsModal.fromMap({});
  addTearDown(() => currentUserSettings = previous);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 812);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final storage = await Hive.openBox('mini_player_test', bytes: Uint8List(0));
  final music = MusicController(
    storage: storage,
    playback: playback ?? _Playback(),
    catalog: MusicCatalog(
      client: MockClient((_) async => fail('Unexpected network request')),
    ),
  );
  addTearDown(() async {
    music.dispose();
    await storage.close();
  });
  music.preferences
    ..compactMini = compact
    ..dynamicColors = false
    ..animatedBackground = false
    ..haptics = false;
  await music.start(video == null ? _tracks : [video], 0);
  if (video != null) music.hideVideo(music.videoRequest);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: music,
      child: MaterialApp(
        theme: AppTheme.build(appTheme),
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: const Scaffold(bottomNavigationBar: MusicMiniPlayer()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return music;
}

Future<void> _back(
  WidgetTester tester,
  String method, [
  double progress = 0,
]) async {
  const channel = SystemChannels.backGesture;
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(
      MethodCall(method, {
        'touchOffset': [4.0, 280.0],
        'progress': progress,
        'swipeEdge': 0,
      }),
    ),
    null,
  );
}

void main() {
  testWidgets('art follows a pull and returns without stopping on reversal', (
    tester,
  ) async {
    final music = await _showMini(tester);
    final art = find.byType(Hero);
    final before = tester.getRect(art);
    final drag = await tester.startGesture(
      tester.getCenter(find.text('First')),
    );
    await drag.moveBy(const Offset(0, -70));
    await tester.pump();
    final lifted = tester.getRect(art);
    expect(lifted.width, greaterThan(before.width));
    expect(lifted.top, lessThan(before.top));
    await drag.moveBy(const Offset(0, 80));
    await drag.moveBy(const Offset(0, 65));
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(art), before);
    expect(music.current, same(_tracks.first));
    expect(find.byType(MusicFullPlayer), findsNothing);
  });

  testWidgets('cancel beyond stop or skip thresholds never commits', (
    tester,
  ) async {
    final music = await _showMini(tester);
    final target = find.text('First');
    final start = tester.getCenter(target);
    for (final delta in const [
      Offset(0, 95),
      Offset(-105, -5),
      Offset(0, -120),
    ]) {
      final drag = await tester.startGesture(start);
      await drag.moveBy(delta);
      await tester.pump();
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(music.current, same(_tracks.first));
      expect(tester.getCenter(target), start);
      expect(find.byType(MusicFullPlayer), findsNothing);
    }
    await tester.drag(target, const Offset(-110, -5));
    await tester.pumpAndSettle();
    expect(music.current, same(_tracks.last));
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('disabling skip mid-drag resets the dock without advancing', (
    tester,
  ) async {
    final music = await _showMini(tester);
    final title = find.text('First');
    final start = tester.getCenter(title);
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(-110, 0));
    await tester.pump();
    expect(tester.getCenter(title).dx, lessThan(start.dx));
    music.preferences.swipeTracks = false;
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(music.current, same(_tracks.first));
    expect(tester.getCenter(title), start);
  });

  testWidgets(
    'a wobbly tap opens and cancelled sheet gestures restore control',
    (tester) async {
      final music = await _showMini(tester, compact: true);
      final tap = await tester.startGesture(
        tester.getCenter(find.text('First')),
      );
      await tap.moveBy(const Offset(3, -4));
      await tap.up();
      await tester.pumpAndSettle();
      final close = find.byTooltip('Close');
      final atRest = tester.getCenter(close);
      final drag = await tester.startGesture(atRest);
      await drag.moveBy(const Offset(0, 150));
      await tester.pump();
      expect(tester.getCenter(close).dy, greaterThan(atRest.dy));
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(tester.getCenter(close), atRest);
      await _back(tester, 'startBackGesture');
      await _back(tester, 'updateBackGestureProgress', .6);
      await tester.pump();
      expect(tester.getCenter(close).dy, greaterThan(atRest.dy));
      await _back(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getCenter(close), atRest);
      await _back(tester, 'startBackGesture');
      await _back(tester, 'updateBackGestureProgress', .6);
      await _back(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsNothing);
      expect(find.text('First'), findsOneWidget);
      expect(music.playing, isTrue);
    },
  );

  testWidgets('pull and swipe back land on the same track and position', (
    tester,
  ) async {
    final playback = _Playback();
    final music = await _showMini(tester, playback: playback);
    final dock = tester.getRect(find.byType(Hero));
    playback.publish(22000);
    await tester.pump();
    await tester.drag(find.text('First'), const Offset(0, -125));
    await tester.pumpAndSettle();
    expect(find.byType(MusicFullPlayer), findsOneWidget);
    expect(music.position.value, 22000);
    await tester.drag(find.byTooltip('Close'), const Offset(0, 135));
    await tester.pumpAndSettle();
    expect(find.byType(MusicFullPlayer), findsNothing);
    expect(tester.getRect(find.byType(Hero)), dock);
    expect(music.current, same(_tracks.first));
    expect(music.position.value, 22000);
    expect(music.playing, isTrue);
  });

  testWidgets('player mode changes survive queue navigation and time toggles', (
    tester,
  ) async {
    final playback = _Playback();
    final music = await _showMini(tester, playback: playback, reduced: true);
    playback.publish(22000);
    await tester.pump();
    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('−1:18'));
    await tester.pumpAndSettle();
    expect(find.text('1:40'), findsOneWidget);
    await tester.tap(find.byTooltip('Shuffle'));
    await tester.tap(find.byTooltip('Repeat off'));
    await tester.pumpAndSettle();
    expect(music.shuffle, isTrue);
    expect(find.byTooltip('Repeat track'), findsOneWidget);
    await tester.tap(find.byTooltip('Up Next (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Repeat track'));
    await tester.tap(find.byTooltip('Autoplay'));
    await tester.pumpAndSettle();
    expect(music.repeat, 2);
    expect(music.autoplay, isFalse);
    expect(find.byTooltip('Autoplay off'), findsOneWidget);
    await tester.tap(find.byTooltip('Up Next (2)'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Repeat queue'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('normal ticks interpolate while seeks and pauses snap', (
    tester,
  ) async {
    final playback = _Playback();
    await _showMini(tester, playback: playback);
    double progress() => tester
        .widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        )
        .value!;
    playback.publish(1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(progress(), closeTo(.005, .0001));
    playback.publish(75000);
    await tester.pump();
    expect(progress(), .75);
    playback.publish(76000);
    await tester.pump();
    playback.publish(76400, playing: false);
    await tester.pump();
    expect(progress(), .764);
    expect(find.byTooltip('Play'), findsOneWidget);
  });

  testWidgets('large text keeps transport and title tappable at phone width', (
    tester,
  ) async {
    final music = await _showMini(
      tester,
      width: 320,
      scale: 1.8,
      reduced: true,
    );
    final title = tester.getRect(find.text('First'));
    final pause = tester.getRect(find.byTooltip('Pause'));
    final stop = tester.getRect(find.byTooltip('Stop playback'));
    expect(title.width, greaterThanOrEqualTo(48));
    expect(title.right, lessThanOrEqualTo(pause.left));
    expect(pause.right, lessThanOrEqualTo(stop.left));
    expect(stop.right, lessThanOrEqualTo(320));
    await tester.tap(find.byTooltip('Pause'));
    await tester.pumpAndSettle();
    expect(music.playing, isFalse);
    await tester.tap(find.byTooltip('Stop playback'));
    await tester.pumpAndSettle();
    expect(music.current, isNull);
    expect(find.text('First'), findsNothing);
  });

  testWidgets('reduced motion keeps the compact bar still but operable', (
    tester,
  ) async {
    await _showMini(tester, compact: true, reduced: true, width: 285, scale: 2);
    final title = find.text('First');
    final start = tester.getCenter(title);
    for (final label in ['Pause', 'Stop playback']) {
      final button = tester.getSize(find.byTooltip(label));
      expect(button.shortestSide, greaterThanOrEqualTo(48));
    }
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(0, -120));
    await tester.pump();
    expect(tester.getCenter(title), start);
    expect(find.byType(Hero), findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byType(MusicFullPlayer), findsOneWidget);
  });

  testWidgets(
    'a collapsed YouTube track shares only the artwork, never the iframe',
    (tester) async {
      final video = MusicTrack.youtube(
        videoId: 'video000005',
        title: 'Clip',
        artist: 'Studio',
      )!;
      final music = await _showMini(tester, video: video);
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Clip')),
      );
      await drag.moveBy(const Offset(0, -130));
      await tester.pump();
      expect(
        tester.widget<Hero>(find.byType(Hero)).tag,
        'music-cover-${video.id}',
      );
      expect(find.byType(WebViewWidget), findsNothing);
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsNothing);
      expect(music.playing, isFalse);
    },
  );
}
