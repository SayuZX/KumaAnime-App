import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/testing.dart';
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
  Future<void> loadHtmlString(String html, {String? baseUrl}) async =>
      closed = baseUrl == null;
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

class _Audio extends Fake implements MusicPlayback {
  @override
  Stream<Map> get events => const Stream.empty();
  @override
  void dispose() {}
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
      packageName: 'app.nova.test',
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
    final music = MusicController(
      storage: box,
      playback: _Audio(),
      catalog: MusicCatalog(
        client: MockClient((_) async => fail('Unexpected network request')),
      ),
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
    Future<void> render(double scale) async {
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
                  disableAnimations: true,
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
    expect(music.preferences.backgroundAudio, isTrue);
    await tester.ensureVisible(find.text('Putar Audius di latar belakang'));
    await tester.tap(find.text('Putar Audius di latar belakang'));
    await tester.pumpAndSettle();
    expect(music.preferences.backgroundAudio, isFalse);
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
    frame.send('ready');
    expect(music.history, isEmpty);
    frame.send('1:26500:210000');
    await tester.pumpAndSettle();
    expect(find.byType(MusicFullPlayer), findsOneWidget);
    await capture('360-dark');
    final loc = AppLocalizations.of(
      tester.element(find.byType(MusicFullPlayer)),
    );
    await tester.tap(find.byTooltip(loc.musicShuffle));
    await tester.pumpAndSettle();
    expect(music.shuffle, isTrue);
    await tester.tap(find.byTooltip(loc.musicShuffle));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.queue_music_rounded).last);
    await tester.pumpAndSettle();
    await capture('queue');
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
    tester.view.physicalSize = const Size(360, 800);
    await render(2);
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
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
