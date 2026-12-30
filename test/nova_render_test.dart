import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:kumaanime/features/startup/startup.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:provider/provider.dart';
import 'package:hive/hive.dart';

void main() {
  testWidgets('render real catalog, player, reveal, dock', (tester) async {
    final boundary = GlobalKey();
    final tmp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('nova-preview'),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp!.path,
        );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    await tester.runAsync(() async {
      final loader = FontLoader('NotoSans')
        ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'))
        ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf'));
      await loader.load();
      await (FontLoader(
        'Inter',
      )..addFont(rootBundle.load('lib/assets/fonts/Inter-Bold.ttf'))).load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
      Hive.init(tmp!.path);
      await Hive.openBox('test');
    });
    final controller = MusicController(
      storage: Hive.box('test'),
      repository: MusicRepository(
        dataApi: YouTubeDataApiClient(
          apiKey: 'test-only',
          client: MockClient((request) async {
            expect(request.url.host, 'youtube.googleapis.com');
            return http.Response(
              jsonEncode({
                'items': [
                  if (request.url.path.endsWith('/videos'))
                    for (var i = 1; i <= 4; i++)
                      {
                        'id': 'soundtrack$i',
                        'snippet': {
                          'categoryId': '10',
                          'title': 'Soundtrack $i',
                          'channelTitle': 'Studio $i',
                        },
                        'contentDetails': {'duration': 'PT3M12S'},
                      },
                ],
              }),
              200,
            );
          }),
        ),
      ),
    );
    final shot = (String name) async {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/tmp/nova-$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    };
    var ready = false, dark = true, scale = 1.0;
    var selected = 0;
    final art = File('lib/assets/images/profile_banner.jpg').readAsBytesSync();
    Widget app() {
      currentUserSettings = SettingsModal(
        darkMode: dark,
        reduceMotion: scale > 1,
      );
      appTheme = dark ? AppColors.dark : AppColors.light;
      final theme = AppTheme.build(appTheme);
      return RepaintBoundary(
        key: boundary,
        child: NovaOpening(
          ready: ready,
          background: appTheme.background,
          reduceMotion: scale > 1,
          child: ChangeNotifierProvider.value(
            value: controller,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              locale: const Locale('id'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: scale > 1,
                ),
                child: child!,
              ),
              home: Scaffold(
                extendBody: true,
                body: selected == 0
                    ? ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Text('Nova', style: theme.textTheme.headlineLarge),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 420,
                            child: CatalogSpotlight(
                              artwork: Image.memory(art, fit: BoxFit.cover),
                              title: 'Nova',
                              eyebrow: 'Anime',
                              action: 'Tonton',
                              details: const ['Drama', 'Fantasi'],
                              onOpen: () {},
                            ),
                          ),
                        ],
                      )
                    : const MusicPage(),
                bottomNavigationBar: AndroidNavBar(
                  index: selected,
                  onSelect: (i) => selected = i,
                  items: const [
                    AndroidNavItem(icon: Icons.home_rounded, label: 'Beranda'),
                    AndroidNavItem(
                      icon: Icons.update_rounded,
                      label: 'Terbaru',
                    ),
                    AndroidNavItem(
                      icon: Icons.graphic_eq_rounded,
                      label: 'Musik',
                    ),
                    AndroidNavItem(
                      icon: Icons.bookmark_rounded,
                      label: 'Koleksi',
                    ),
                    AndroidNavItem(icon: Icons.chat_rounded, label: 'Pesan'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await tester.runAsync(() async {
      final context = tester.element(find.byType(Scaffold));
      await precacheImage(MemoryImage(art), context);
    });
    await tester.pumpFrames(app(), const Duration(milliseconds: 300));
    await shot('start');
    ready = true;
    await tester.pumpFrames(app(), const Duration(milliseconds: 1350));
    await shot('catalog');
    selected = 2;
    await tester.pumpWidget(app());
    await tester.pump();
    await shot('music');
    expect(find.text('Soundtrack 1'), findsOneWidget);
    expect(find.textContaining('YouTube'), findsWidgets);
    dark = false;
    scale = 2;
    tester.view.physicalSize = const Size(812, 375);
    await tester.pumpWidget(app());
    await shot('landscape');
    tester.view.physicalSize = const Size(1040, 850);
    await tester.pumpWidget(app());
    await shot('tablet');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      controller.dispose();
      await Hive.box('test').flush();
      await Hive.close();
      await tmp!.delete(recursive: true);
    });
  });
}
