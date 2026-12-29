import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_preview.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('NotoSans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(rootBundle.load('lib/assets/fonts/NotoSans-$weight.ttf'));
    }
    await fonts.load();
  });
  testWidgets('choosing an audience enables that signal without changing last seen', (tester) async {
    final box = await Hive.openBox('privacy-audience', bytes: Uint8List(0));
    final settings = NChatSettings.instance..attach(box, null);
    addTearDown(() async {
      settings.detach();
      await box.close();
    });
    await settings.update({
      'showOnline': false, 'showLastSeen': false,
      'lastSeenPrivacy': 'nobody', 'onlinePrivacy': 'nobody',
    });
    const locale = Locale('en');
    final loc = lookupAppLocalizations(locale);
    await tester.pumpWidget(MaterialApp(
      locale: locale,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const NChatPrivacyPage(),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(loc.nsOnlinePrivacy));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.nsOnlinePrivacy));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.nsFriendsOnly).last);
    await tester.pumpAndSettle();
    expect(settings.text('onlinePrivacy'), 'friends');
    expect(settings.flag('showOnline'), isTrue);
    expect(settings.flag('showLastSeen'), isFalse);
    expect(settings.text('lastSeenPrivacy'), 'nobody');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (name, colors, size, scale, locale) in [
    ('phone', AppColors.light, const Size(375, 812), 1.0, 'en'),
    ('landscape', AppColors.dark, const Size(812, 375), 1.6, 'id'),
    ('tablet', AppColors.amoled, const Size(1024, 768), 2.0, 'id'),
    ('compact', AppColors.dark, const Size(320, 568), 1.4, 'en'),
  ]) {
    testWidgets(
      'settings, selected room preview and message controls fit $name with reduced motion',
      (tester) async {
        currentUserSettings = SettingsModal(
          darkMode: colors.isDark,
          cardScale: 1,
          locale: locale,
        );
        appTheme = colors;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final key = GlobalKey();
        Widget app(Widget page) => RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(locale),
            theme: AppTheme.build(colors),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(scale),
              ),
              child: NovaEventScope(child: child!),
            ),
            home: page,
          ),
        );
        final l = lookupAppLocalizations(Locale(locale));
        Future<void> capture(String page) async {
          if (!const bool.fromEnvironment('NCHAT_SURFACE_CAPTURE')) return;
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            final output = File('output/nchat/$name-$page.png');
            await output.parent.create(recursive: true);
            await output.writeAsBytes(png!.buffer.asUint8List());
          });
        }

        final scroll = ScrollController();
        final input = TextEditingController();
        final focus = FocusNode();
        addTearDown(scroll.dispose);
        addTearDown(input.dispose);
        addTearDown(focus.dispose);
        var opened = '';
        await tester.pumpWidget(
          app(
            Scaffold(
              body: SafeArea(
                child: NChatInboxView(
                  header: Padding(
                    padding: AppSpacing.cardInsets,
                    child: Text(l.ncTabChats, style: colors.typography.title),
                  ),
                  scroll: scroll,
                  controller: input,
                  focusNode: focus,
                  selected: NChatInboxFilter.all,
                  unread: 3,
                  onChanged: (_) {},
                  onSelected: (_) {},
                  onArchive: () {},
                  slivers: [
                    SliverList.list(
                      children: [
                        for (final (name, preview, time, unread) in [
                          ('Nara', 'Sampai ketemu besok', '21:40', 3),
                          (
                            'Klub Animasi Nusantara',
                            'Jadwal diskusi minggu ini',
                            '20:15',
                            0,
                          ),
                          ('Ari', 'Terima kasih', '19:25', 0),
                        ])
                          NChatConversationTile(
                            name: name,
                            preview: preview,
                            time: time,
                            unread: unread,
                            kind: name == 'Ari' || name == 'Nara'
                                ? NChatKind.direct
                                : NChatKind.group,
                            pinned: unread > 0,
                            muted: name == 'Ari',
                            onTap: () => opened = name,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await capture('inbox');
        final first = find.byType(NChatConversationTile).first;
        await tester.ensureVisible(first);
        await tester.pumpAndSettle();
        await tester.tap(first);
        expect(opened, 'Nara');
        await tester.pumpWidget(app(const NChatBehaviorPage(room: 'room')));
        await tester.pumpAndSettle();
        expect(find.text(l.nsSendOnEnter), findsOneWidget);
        await capture('behavior');
        await tester.pumpWidget(app(const NChatNotificationSettings()));
        await tester.pumpAndSettle();
        expect(find.text(l.nsNotifications), findsOneWidget);
        await tester.ensureVisible(find.text(l.nsQuietHours));
        await tester.pumpAndSettle();
        expect(find.text(l.nsQuietHours).hitTestable(), findsOneWidget);
        await tester.pumpWidget(app(const NChatPrivacyPage()));
        await tester.pumpAndSettle();
        expect(find.text(l.nsAvatarPrivacy), findsOneWidget);
        await tester.ensureVisible(find.text(l.nsForwardPrivacy));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.nsForwardPrivacy));
        await tester.pumpAndSettle();
        expect(find.text(l.nsMutual), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.pumpWidget(app(const NChatVoiceVideoPage()));
        await tester.pumpAndSettle();
        expect(find.text(l.nsAudioOutput), findsOneWidget);
        await capture('voice');
        await tester.pumpWidget(
          app(
            const Scaffold(
              body: SafeArea(child: NChatAppearancePreview(expanded: true)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NChatBubble), findsWidgets);
        await capture('room');
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
