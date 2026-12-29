import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/conversation.dart';
import 'package:kumaanime/features/chat/widgets/inbox_header.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/composer/composer.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/widgets/inbox_navigation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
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
  for (final (size, scale, code, dark) in [
    (const Size(360, 800), 1.0, 'id', true),
    (const Size(360, 800), 2.0, 'id', false),
    (const Size(412, 915), 1.3, 'en', false),
    (const Size(412, 915), 1.3, 'id', true),
    (const Size(800, 1120), 2.0, 'en', true),
  ]) {
    final name = '${size.width.toInt()}-$scale-$code';
    testWidgets('long name, three-digit unread and repeated IME reply $name', (
      tester,
    ) async {
      currentUserSettings = SettingsModal(darkMode: dark, locale: code);
      appTheme = dark ? AppColors.dark : AppColors.light;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.reset);
      final loc = lookupAppLocalizations(Locale(code));
      final capture = GlobalKey();
      Future<void> shot(String page) async {
        const target = String.fromEnvironment('NOVA_CHAT_CAPTURE');
        if (target.isEmpty) return;
        final boundary =
            capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = File('output/nova-rework/$target/chat-$page-$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }

      Widget app(Widget body) => RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(appTheme),
          locale: Locale(code),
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
            child: NChatAppearanceScope(child: child!),
          ),
          home: Scaffold(resizeToAvoidBottomInset: false, body: body),
        ),
      );
      final search = TextEditingController();
      final scroll = ScrollController();
      final focus = FocusNode();
      addTearDown(search.dispose);
      addTearDown(scroll.dispose);
      addTearDown(focus.dispose);
      const contact = 'Nara Prameswari · Klub Animasi Nusantara';
      const preview = 'Hari ini kita lanjut dari episode terakhir, ya?';
      const reply = ChatMessage(id: 'm5', senderId: 'peer', text: preview);
      final input = TextEditingController();
      final drafts = <String>[];
      final composer = RoomComposer(
        input: input,
        isCurrent: () => true,
        canType: () => false,
        saveDraft: (value) async => drafts.add(value),
        setTyping: (_) async => fail('typing disabled'),
        saveEdit: (_, _) async => fail('not editing'),
      );
      addTearDown(composer.dispose);
      final typed = <String>[];
      Widget room() => NChatBackdrop(
        child: ChatViewport(
          timeline: Column(
            children: [
              NChatFloatingHeader(
                title: contact,
                subtitle: loc.ncOnline,
                avatarHeroTag: 'dm',
                actions: [
                  AppIconButton(
                    icon: AppIcons.call,
                    tooltip: loc.ncCall,
                    onPressed: () => fail('unexpected call'),
                  ),
                  AppIconButton(
                    icon: AppIcons.moreHorizontal,
                    tooltip: loc.ncSettings,
                    onPressed: () => fail('unexpected menu'),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  reverse: true,
                  children: [
                    NChatSwipeToReply(
                      onReply: () => composer.startReply(reply),
                      child: const NChatBubble(
                        message: reply,
                        mine: false,
                        delivery: NChatDelivery.sent,
                      ),
                    ),
                    NChatBubble(
                      message: ChatMessage(
                        id: 'm4',
                        senderId: 'me',
                        text: 'Aku baru selesai episode enam.',
                        createdAt: DateTime(2026, 6, 1, 20, 12),
                      ),
                      mine: true,
                      delivery: NChatDelivery.read,
                    ),
                    NChatBubble(
                      message: ChatMessage(
                        id: 'm3',
                        senderId: 'peer',
                        text: 'Besok ada episode baru.',
                        createdAt: DateTime(2026, 6, 1, 20, 11),
                      ),
                      mine: false,
                      delivery: NChatDelivery.sent,
                    ),
                  ],
                ),
              ),
            ],
          ),
          footer: NChatComposer(
            controller: composer,
            offline: false,
            retry: () => fail('not offline'),
            builder: (_) => NChatMessageComposer(
              controller: input,
              hint: loc.msgInputHint,
              onChanged: composer.changed,
              onSend: typed.add,
              onAttach: () => fail('unexpected attachment'),
              onCamera: () => fail('unexpected camera'),
              onSticker: () => fail('unexpected sticker'),
              onVoiceNote: (_) => fail('unexpected microphone'),
              replyName: composer.reply == null ? '' : contact,
              replyText: composer.reply?.text ?? '',
              onCancelReply: composer.cancelReply,
            ),
          ),
        ),
      );
      var opened = false;
      await tester.pumpWidget(
        app(
          SafeArea(
            child: NChatInboxView(
              header: InboxHeader(
                title: loc.homeTitle,
                actions: [
                  InboxComposeButton(
                    onPressed: () => fail('unexpected new room'),
                  ),
                ],
              ),
              navigation: InboxNavigation(
                active: InboxSpace.chats,
                indicators: const {},
                onSelected: (_) => fail('unexpected category'),
              ),
              controller: search,
              scroll: scroll,
              focusNode: focus,
              onChanged: (_) => fail('unexpected search'),
              selected: NChatInboxFilter.all,
              showFilters: false,
              onSelected: (_) => fail('unexpected filter'),
              onArchive: () => fail('unexpected archive'),
              unread: 125,
              slivers: [
                SliverList.list(
                  children: [
                    NChatConversationTile(
                      name: contact,
                      time: '21:34',
                      preview: preview,
                      pinned: true,
                      unread: 125,
                      mentioned: true,
                      muted: true,
                      onTap: () => opened = true,
                    ),
                    NChatConversationTile(
                      name: 'Klub film',
                      time: '20:12',
                      preview: 'Sampai nanti',
                      kind: NChatKind.group,
                      onTap: () => fail('wrong room'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await shot('list');
      expect(find.text('99+').hitTestable(), findsOneWidget);
      await tester.tap(find.byType(NChatConversationTile).first);
      expect(opened, isTrue);
      await tester.pumpWidget(app(room()));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(NChatSwipeToReply), const Offset(144, 0));
      await tester.pumpAndSettle();
      expect(composer.reply?.id, 'm5');
      await tester.enterText(find.byType(TextField), 'Setuju, sampai nanti.');
      for (final inset in [310.0, 0.0, 310.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pumpAndSettle();
        expect(input.text, 'Setuju, sampai nanti.');
        expect(
          tester.getBottomRight(find.byTooltip(loc.ncSend)).dy,
          lessThanOrEqualTo(size.height - inset),
        );
      }
      await shot('ime');
      await tester.tap(find.byTooltip(loc.ncSend));
      await tester.pumpAndSettle();
      expect(typed, ['Setuju, sampai nanti.']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
