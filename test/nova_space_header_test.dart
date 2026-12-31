import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/features/profile/nova_banner_generator.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

String _source(String asset) =>
    'data:image/jpeg;base64,${base64Encode(File('lib/assets/images/$asset').readAsBytesSync())}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  final cover = _source('profile_banner.jpg');
  final icon = _source('owner.webp');
  final banner = find.byType(NovaProfileBanner);
  final avatar = find.byType(NovaAvatarOverlay);
  final art = find.descendant(of: banner, matching: find.byType(Image));

  test('Uploadcare originals survive provider selection and cache by current object URL', () {
    const original =
        'https://ucarecdn.com/162266ea-bb4b-4798-8fa4-21dbe59551d1/';
    final provider = fluentImageProvider(' $original ');
    expect(provider, isA<CachedNetworkImageProvider>());
    expect(provider, fluentImageProvider(original));
    expect(
      provider,
      isNot(fluentImageProvider(original.replaceFirst('1622', '2426'))),
    );
    expect(fluentImageProvider('https://ucarecdn.com/missing'), isNull);
    expect(fluentImageProvider('https://user@example.org/icon.png'), isNull);
  });

  for (final (size, dark, scale, reduced) in [
    (const Size(375, 812), true, 1.0, false),
    (const Size(320, 640), false, 2.0, true),
    (const Size(812, 375), true, 1.3, false),
    (const Size(768, 1024), false, 1.0, true),
  ]) {
    testWidgets('Clan Info artwork, preview and edit stay aligned at $size', (
      tester,
    ) async {
      final oldTheme = appTheme;
      final oldSettings = currentUserSettings;
      final online = ValueNotifier<int>(3);
      final scroll = ScrollController();
      addTearDown(() {
        tester.view.reset();
        appTheme = oldTheme;
        currentUserSettings = oldSettings;
        online.dispose();
        scroll.dispose();
      });
      appTheme = dark ? AppColors.dark : AppColors.light;
      currentUserSettings = SettingsModal(
        darkMode: dark,
        reduceMotion: reduced,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      final loc = lookupAppLocalizations(const Locale('id'));
      const name = 'Langit Senja';
      Widget host({String? url, String? photo, bool editor = false}) {
        final clan = Clan(
          id: 'senja',
          name: name,
          tag: 'LNG',
          memberCount: 17,
          iconUrl: photo ?? icon,
          bannerUrl: url ?? cover,
          totalXp: 1820,
          motto: 'Satu langit, satu tujuan.',
          reputation: 94,
        );
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(appTheme),
          locale: const Locale('id'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              padding: const EdgeInsets.only(top: 28, bottom: 18),
              disableAnimations: reduced,
            ),
            child: child!,
          ),
          home: editor
              ? SpaceEditorLayout(
                  title: loc.clanSettings,
                  name: clan.name,
                  avatar: clan.iconUrl,
                  banner: clan.bannerUrl,
                  saving: false,
                  onEdit: (_) {},
                  children: const [],
                )
              : Scaffold(
                  backgroundColor: appTheme.background,
                  body: CustomScrollView(
                    controller: scroll,
                    slivers: [
                      NovaCollapsibleAppBar(
                        title: name,
                        expandedTitle: loc.ncClanInfo,
                        actions: [
                          AppIconButton(
                            icon: AppIcons.moreHorizontal,
                            tooltip: loc.navMore,
                            onPressed: () {},
                          ),
                        ],
                      ),
                      SliverToBoxAdapter(
                        child: ClanHeaderCard(
                          clan: clan,
                          config: const ClanConfig(),
                          online: online,
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 1200)),
                    ],
                  ),
                ),
        );
      }

      Future<void> settle() async {
        await tester.pumpAndSettle();
        for (final element in find.byType(Image).evaluate().toList()) {
          final provider = (element.widget as Image).image;
          await tester.runAsync(() => precacheImage(provider, element));
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(host());
      await settle();
      final bounds = tester.getRect(banner);
      final face = tester.getRect(avatar);
      expect(bounds.topLeft, Offset.zero);
      expect(bounds.width, size.width);
      if (size.width == 375 || size.width == 768)
        expect(bounds.height, closeTo(size.width / 2.5, 1));
      expect(face.center, Offset(size.width / 2, bounds.bottom));
      expect(
        tester.getRect(find.byTooltip(loc.navMore)).top,
        greaterThanOrEqualTo(28),
      );
      expect(tester.widget<Image>(art).fit, BoxFit.cover);
      expect(find.text(loc.ncOnlineCount('3')), findsOneWidget);
      expect(
        find.descendant(of: avatar, matching: find.byType(Image)),
        findsOneWidget,
      );
      await captureNova(tester, 'clan-${size.width.toInt()}');
      online.value = 0;
      await tester.pump();
      expect(find.text(loc.ncOnlineCount('3')), findsNothing);
      expect(tester.getRect(avatar), face);
      final tag = tester.widget<NovaProfileBanner>(banner).heroTag!;
      final flight = find.byWidgetPredicate((w) => w is Hero && w.tag == tag);
      expect(flight, reduced ? findsNothing : findsOneWidget);
      await tester.tapAt(Offset(size.width * .2, bounds.bottom - 18));
      await settle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(flight, reduced ? findsNothing : findsOneWidget);
      expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      scroll.jumpTo(36);
      await tester.pump();
      expect(
        tester.getTopLeft(art).dy,
        reduced ? equals(-36.0) : inExclusiveRange(-36, 0),
      );
      scroll.jumpTo(bounds.height + face.height);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(NovaCollapsibleAppBar),
          matching: find.text(name),
        ),
        findsOneWidget,
      );
      scroll.jumpTo(0);
      if (size.width == 375) {
        await tester.pumpWidget(
          host(url: icon, photo: 'data:image/png;base64,AAECAwQ='),
        );
        await tester.pumpAndSettle();
        final invalid = (tester
            .widget<Image>(
              find.descendant(of: avatar, matching: find.byType(Image)),
            )
            .image);
        await tester.runAsync(
          () => precacheImage(
            invalid,
            tester.element(avatar),
            onError: (_, _) {},
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('LS'), findsOneWidget);
        expect(tester.getRect(banner), bounds);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(
        host(url: '', photo: 'data:image/png;base64,%%%'),
      );
      await tester.pumpAndSettle();
      expect(find.text('LS'), findsOneWidget);
      expect(find.byType(NovaBannerGenerator), findsOneWidget);
      expect(tester.getRect(banner), bounds);
      if (size.width == 375) await captureNova(tester, 'clan-default');
      await tester.pumpWidget(host(editor: true));
      await settle();
      expect(tester.getRect(banner), bounds);
      expect(tester.getRect(avatar), face);
      expect(tester.widget<Image>(art).fit, BoxFit.cover);
      expect(tester.takeException(), isNull);
    });
  }
}
