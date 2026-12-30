import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/settings/music_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart'
    show JavaScriptChannelParams;

import 'music_fixtures.dart';

class _Platform extends AndroidWebViewPlatform {
  final frames = <_Frame>[];

  @override
  AndroidWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final frame = _Frame();
    frames.add(frame);
    return frame;
  }

  @override
  AndroidNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Navigation();

  @override
  AndroidWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _Surface();
}

class _Navigation extends Fake
    with MockPlatformInterfaceMixin
    implements AndroidNavigationDelegate {
  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}
}

class _Frame extends Fake
    with MockPlatformInterfaceMixin
    implements AndroidWebViewController {
  late JavaScriptChannelParams channel;
  final commands = <String>[];
  bool closed = false;
  String? origin;

  void send(String message) =>
      channel.onMessageReceived(JavaScriptMessage(message: message));

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async =>
      channel = params;
  @override
  Future<void> setPlatformNavigationDelegate(
    AndroidNavigationDelegate handler,
  ) async {}
  @override
  Future<void> setMediaPlaybackRequiresUserGesture(bool require) async {}
  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {
    origin = baseUrl;
    closed = baseUrl == null;
  }

  @override
  Future<void> runJavaScript(String javaScript) async =>
      commands.add(javaScript);
}

class _Surface extends Fake
    with MockPlatformInterfaceMixin
    implements AndroidWebViewWidget {
  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Colors.black,
    child: Center(
      child: Text(
        'WebView · offline fixture',
        style: TextStyle(color: Colors.white, fontSize: 12),
      ),
    ),
  );
}

void main() {
  testWidgets('only a visible, foreground player may run the YouTube iframe', (
    tester,
  ) async {
    const phase = String.fromEnvironment('NOVA_MUSIC_CAPTURE');
    final boundary = GlobalKey();
    final temp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('nova-youtube-surface'),
    );
    addTearDown(() => temp!.delete(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temp!.path,
    );
    final previous = WebViewPlatform.instance;
    final platform = _Platform();
    WebViewPlatform.instance = platform;
    if (previous != null)
      addTearDown(() => WebViewPlatform.instance = previous);
    PackageInfo.setMockInitialValues(
      appName: 'Nova',
      packageName: 'app.Nova.test',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    if (phase.isNotEmpty) {
      await tester.runAsync(() async {
        for (final family in ['NotoSans', 'Inter']) {
          await (FontLoader(family)
                ..addFont(
                  rootBundle.load('lib/assets/fonts/$family-Regular.ttf'),
                )
                ..addFont(rootBundle.load('lib/assets/fonts/$family-Bold.ttf')))
              .load();
        }
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final oldSettings = currentUserSettings;
    final oldTheme = appTheme;
    currentUserSettings = SettingsModal.fromMap({});
    appTheme = AppColors.dark;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final box = await Hive.openBox('youtube_surface', bytes: Uint8List(0));
    final focus = FocusBridge();
    final music = MusicController(
      storage: box,
      playback: focus,
      repository: FixtureRepository(),
    );
    music.preferences
      ..dynamicColors = false
      ..animatedBackground = false
      ..haptics = false;
    addTearDown(() async {
      currentUserSettings = oldSettings;
      appTheme = oldTheme;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      music.dispose();
      await box.close();
    });
    Future<void> render(double scale, {bool reduced = true}) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ChangeNotifierProvider.value(
            value: music,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(appTheme),
              locale: const Locale('id'),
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
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      if (phase.isEmpty) return;
      await tester.runAsync(() async {
        final surface =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await surface.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File('output/nova-rework/$phase/music-$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await render(1);
    openMusicSettings(tester.element(find.byType(MusicMiniPlayer)), music);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audio & pemutaran'));
    await tester.pumpAndSettle();
    await capture('settings');
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.textContaining('Biarkan pemutar ini terbuka'), findsOneWidget);
    final resume = find.text('Lanjutkan sesi terakhir');
    await tester.ensureVisible(resume);
    await tester.tap(resume);
    await tester.pumpAndSettle();
    expect(music.preferences.resumeSession, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final clip = MusicTrack.youtube(
      videoId: 'video000001',
      title: 'Senja di Stasiun',
      artist: 'Studio Utara',
      seconds: 210,
    )!;
    await music.start([clip], 0);
    await tester.pumpAndSettle();
    final frame = platform.frames.single;
    expect(frame.origin, 'https://app.nova.test/');
    frame.send('rates:0.5,1,1.5,2');
    frame.send('ready');
    expect(music.history, isEmpty);
    frame.send('1:26500:210000');
    await tester.pumpAndSettle();
    expect(find.byType(MusicFullPlayer), findsOneWidget);
    await capture('360-dark');
    await render(1, reduced: false);
    double elapsed() => tester.widget<Slider>(find.byType(Slider)).value;
    frame.send('1:27500:210000');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(elapsed(), closeTo(27000, 1));
    frame.send('1:75000:210000');
    await tester.pump();
    expect(elapsed(), 75000);
    frame.send('2:26500:210000');
    await tester.pump();
    expect(elapsed(), 26500);
    final beforeResume = frame.commands.length;
    frame.send('1:26500:210000');
    frame.send('1:26800:210000');
    await render(1);
    expect(music.position.value, 26800);
    expect(frame.commands.skip(beforeResume), isEmpty);
    final loc = AppLocalizations.of(
      tester.element(find.byType(MusicFullPlayer)),
    );
    await tester.tap(find.byTooltip(loc.musicPlayerSpeed));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1,5×'));
    await tester.pumpAndSettle();
    expect(frame.commands.last, contains('setPlaybackRate(1.5)'));
    frame.send('rate:1.5');
    await tester.pumpAndSettle();
    expect(music.speed, 1.5);
    expect(music.playing, isTrue);
    expect(frame.closed, isFalse);
    await tester.tap(find.byTooltip(loc.musicFavorite));
    await tester.pumpAndSettle();
    expect(music.liked(clip), isTrue);
    expect(find.byTooltip(loc.musicUnfavorite), findsOneWidget);
    await tester.tap(find.byTooltip(loc.musicShuffle));
    await tester.pumpAndSettle();
    expect(music.shuffle, isTrue);
    await tester.tap(find.byTooltip(loc.musicShuffle));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.queue_music_rounded).last);
    await tester.pumpAndSettle();
    await capture('queue');
    expect(find.text(clip.title), findsOneWidget);
    await tester.tap(find.byTooltip(loc.dlPause));
    await tester.pump();
    expect(frame.commands.last, contains('pauseVideo()'));
    frame.send('2:26500:210000');
    await tester.pumpAndSettle();
    expect(music.playing, isFalse);
    await tester.tap(find.byTooltip(loc.musicPlay));
    await tester.pump();
    expect(frame.commands.last, contains('playVideo()'));
    frame.send('1:26500:210000');
    await tester.pumpAndSettle();
    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(
      tester.getSize(find.byType(WebViewWidget)).shortestSide,
      greaterThanOrEqualTo(200),
    );
    await tester.tap(find.byIcon(Icons.queue_music_rounded).last);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(412, 915);
    appTheme = AppColors.light;
    await render(1.3);
    await capture('412-light');
    tester.view.physicalSize = const Size(320, 640);
    await render(2);
    expect(find.byTooltip(loc.musicShuffle), findsOneWidget);
    expect(find.byTooltip(loc.musicUnfavorite), findsOneWidget);
    expect(
      tester.getSize(find.byType(WebViewWidget)).shortestSide,
      greaterThanOrEqualTo(200),
    );
    tester.view.physicalSize = const Size(800, 360);
    await render(1.3);
    await capture('landscape');
    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(
      tester.getSize(find.byType(WebViewWidget)).shortestSide,
      greaterThanOrEqualTo(200),
    );
    expect(platform.frames, hasLength(1));
    expect(music.playing, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(frame.closed, isTrue);
    expect(music.playing, isFalse);
    expect(music.position.value, 26500);
    expect(find.byType(WebViewWidget), findsNothing);
    await tester.tap(find.text(clip.title));
    await tester.pumpAndSettle();
    expect(platform.frames, hasLength(1));
    expect(music.playing, isFalse);
    await music.toggle();
    await tester.pumpAndSettle();
    final next = platform.frames.last;
    expect(next, isNot(same(frame)));
    next.send('ready');
    next.send('1:29500:210000');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(next.closed, isTrue);
    next.send('1:42000:210000');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(music.position.value, 29500);
    expect(music.playing, isFalse);
    expect(find.byType(WebViewWidget), findsNothing);
    expect(platform.frames, hasLength(2));
    tester.view.physicalSize = const Size(740, 288);
    await music.toggle();
    await tester.pumpAndSettle();
    expect(music.loading, isFalse);
    expect(platform.frames, hasLength(2));
    expect(
      find.text(
        'Perbesar pemutar atau putar perangkat untuk memutar video ini.',
      ),
      findsOneWidget,
    );
    expect(find.text(loc.musicWatchYouTube), findsOneWidget);
    expect(find.byType(WebViewWidget), findsNothing);
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expect(platform.frames, hasLength(2));
    await tester.tap(find.byTooltip(loc.musicPlay));
    await tester.pumpAndSettle();
    final covered = platform.frames.last;
    covered.send('ready');
    covered.send('1:31500:210000');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pengaturan musik'));
    await tester.pumpAndSettle();
    expect(covered.closed, isTrue);
    expect(music.playing, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(WebViewWidget), findsNothing);
    expect(music.position.value, 31500);
    await tester.tap(find.byTooltip(loc.musicPlay));
    await tester.pumpAndSettle();
    final retry = platform.frames.last;
    expect(retry, isNot(same(covered)));
    retry.send('ready');
    retry.send('1:32500:210000');
    focus.updates.add({'online': false});
    retry.send('error');
    await tester.pumpAndSettle();
    expect(retry.closed, isTrue);
    expect(music.failed, isTrue);
    expect(find.text(loc.musicUnavailable), findsOneWidget);
    final beforeReconnect = music.videoRequest;
    final beforeCover = focus.commands.length;
    await tester.tap(find.byTooltip('Pengaturan musik'));
    await tester.pumpAndSettle();
    expect(find.byType(MusicFullPlayer), findsNothing);
    retry.send('1:34500:210000');
    focus.updates.add({'online': true});
    await tester.pumpAndSettle();
    expect(music.videoRequest, beforeReconnect);
    expect(music.position.value, 32500);
    expect(focus.commands.length, beforeCover);
    expect(platform.frames.last, same(retry));
    expect(find.byType(MusicFullPlayer), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip(loc.retry));
    await tester.tap(find.byTooltip(loc.retry));
    await tester.pumpAndSettle();
    final restricted = platform.frames.last;
    expect(restricted, isNot(same(retry)));
    restricted.send('external');
    await tester.pumpAndSettle();
    expect(restricted.closed, isTrue);
    expect(music.videoExternal, isTrue);
    expect(music.playing, isFalse);
    expect(find.text(loc.musicWatchYouTube), findsOneWidget);
    expect(find.byTooltip(loc.retry), findsNothing);
    expect(find.byType(WebViewWidget), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
