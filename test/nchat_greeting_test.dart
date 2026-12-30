import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/chat_viewport.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/greetings/empty_conversation.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    appTheme = AppColors.dark;
  });

  Widget surface(
    Widget child, {
    bool reduce = true,
    String code = 'en',
    double scale = 1,
    bool visible = true,
  }) => MaterialApp(
    theme: AppTheme.build(appTheme),
    locale: Locale(code),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      resizeToAvoidBottomInset: false,
      body: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduce,
            textScaler: TextScaler.linear(scale),
          ),
          child: TickerMode(enabled: visible, child: child),
        ),
      ),
    ),
  );

  test(
    'the bundled sticker pack decodes with transparent edges for any wallpaper',
    () async {
      for (final name in [
        'paw',
        ...NovaGreeting.values.map((greeting) => greeting.name),
      ]) {
        final data = await rootBundle.load('assets/img/greetings/$name.webp');
        final codec = await ui.instantiateImageCodec(
          Uint8List.sublistView(data),
        );
        final image = (await codec.getNextFrame()).image;
        try {
          final pixels = (await image.toByteData())!;
          int alpha(int x, int y) =>
              pixels.getUint8((y * image.width + x) * 4 + 3);
          for (final x in [0, image.width - 1]) {
            for (final y in [0, image.height - 1]) {
              expect(alpha(x, y), 0, reason: '$name has a visible background');
            }
          }
          expect(alpha(image.width ~/ 2, image.height ~/ 2), 255, reason: name);
        } finally {
          image.dispose();
          codec.dispose();
        }
      }
    },
  );

  testWidgets('one tap sends the chosen sticker once, with a single haptic', (
    tester,
  ) async {
    final sent = <NovaGreeting>[];
    final haptics = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final saving = Completer<void>();
    final created = ValueNotifier<ChatMessage?>(null);
    addTearDown(created.dispose);
    await tester.pumpWidget(
      surface(
        ValueListenableBuilder<ChatMessage?>(
          valueListenable: created,
          builder: (_, message, _) => NChatConversationTransition(
            child: message == null
                ? NChatEmptyConversation(
                    haptics: true,
                    onSend: (greeting) async {
                      sent.add(greeting);
                      await saving.future;
                      final pending = PendingText(
                        sender: 'peer',
                        text: '',
                        reply: null,
                        replyName: '',
                        type: MessageType.sticker,
                        url: greeting.reference,
                      );
                      created.value = PendingText.fromMap(pending.toMap('room'))
                          .message;
                    },
                  )
                : NChatBubble(
                    message: message,
                    mine: false,
                    delivery: NChatDelivery.sent,
                  ),
          ),
        ),
      ),
    );
    expect(find.text('No messages here yet.'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous sticker'));
    await tester.pump();
    expect(find.bySemanticsLabel('Send Heart Bunny sticker'), findsOneWidget);
    await tester.tap(find.byType(NovaGreetingSticker));
    await tester.pump();
    await tester.tap(find.byType(NovaGreetingSticker));
    expect(sent, [NovaGreeting.heart]);
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(find.byType(NChatEmptyConversation), findsOneWidget);
    saving.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(NChatEmptyConversation), findsNothing);
    expect(find.byType(NChatBubble), findsOneWidget);
    expect(
      tester
          .widget<NovaGreetingSticker>(find.byType(NovaGreetingSticker))
          .greeting,
      NovaGreeting.heart,
    );
  });

  testWidgets(
    'every greeting is selectable and read-only rooms do not invite sending',
    (tester) async {
      final sent = <NovaGreeting>[];
      await tester.pumpWidget(
        surface(
          NChatEmptyConversation(
            haptics: false,
            onSend: (greeting) async => sent.add(greeting),
          ),
          code: 'id',
        ),
      );
      expect(find.text('Belum ada pesan.'), findsOneWidget);
      for (final greeting in NovaGreeting.values) {
        await tester.tap(find.byType(NovaGreetingSticker));
        await tester.pump();
        expect(sent.last, greeting);
        await tester.tap(find.byTooltip('Stiker berikutnya'));
        await tester.pump();
      }
      expect(
        find.bySemanticsLabel('Kirim stiker Kelinci melambai'),
        findsOneWidget,
      );
      await tester.pumpWidget(
        surface(const NChatEmptyConversation(onSend: null, haptics: false)),
      );
      expect(find.text('No messages here yet.'), findsOneWidget);
      expect(find.byTooltip('Next sticker'), findsNothing);
      expect(find.byType(AppPressable), findsNothing);
      expect(find.textContaining('tap the sticker'), findsNothing);
    },
  );

  testWidgets('the paw waves only while visible and motion is allowed', (
    tester,
  ) async {
    final box = await Hive.openBox('greeting_preferences', bytes: Uint8List(0));
    final settings = NChatSettings.instance..attach(box, null);
    addTearDown(() async {
      settings.detach();
      await box.close();
    });
    const art = NovaGreetingSticker(
      greeting: NovaGreeting.waving,
      size: 180,
      loop: true,
    );
    final paw = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image == const AssetImage('assets/img/greetings/paw.webp'),
    );
    Offset tip() => tester.getTopLeft(paw);
    await tester.pumpWidget(surface(Center(child: art), reduce: false));
    final first = tip();
    await tester.pump(const Duration(milliseconds: 420));
    expect((tip() - first).distance, greaterThan(3));
    await tester.pumpWidget(
      surface(Center(child: art), reduce: false, visible: false),
    );
    final hidden = tip();
    await tester.pump(const Duration(milliseconds: 370));
    expect(tip(), hidden);
    await tester.pumpWidget(surface(Center(child: art)));
    await tester.pumpAndSettle();
    expect(tip(), first);
    await tester.pumpWidget(surface(Center(child: art), reduce: false));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final background = tip();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tip(), background);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(tip(), isNot(background));
    await settings.update({'animateStickers': false});
    await tester.pumpAndSettle();
    expect(tip(), first);
    await settings.update({'animateStickers': true});
    await tester.pumpWidget(
      surface(
        const NovaGreetingSticker(greeting: NovaGreeting.hello, size: 130),
        reduce: false,
      ),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 200),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'IME, large text, and landscape keep the send target above the composer',
    (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      final sent = <NovaGreeting>[];
      const footer = SizedBox(key: ValueKey('footer'), height: 60);
      for (final (size, keyboard, scale) in [
        (const Size(375, 812), 342.0, 1.0),
        (const Size(320, 600), 350.0, 2.5),
        (const Size(812, 375), 202.0, 1.0),
        (const Size(1024, 768), 0.0, 2.0),
      ]) {
        tester.view.physicalSize = size;
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pumpWidget(
          surface(
            ChatViewport(
              timeline: NChatEmptyConversation(
                haptics: false,
                onSend: (greeting) async => sent.add(greeting),
              ),
              footer: footer,
            ),
            scale: scale,
          ),
        );
        final target = find.byType(NovaGreetingSticker);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        final sticker = tester.getRect(target);
        final composer = tester.getRect(find.byWidget(footer));
        expect(sticker.width, greaterThanOrEqualTo(AppSpacing.touchTarget));
        expect(sticker.bottom, lessThanOrEqualTo(composer.top));
        expect(composer.bottom, lessThanOrEqualTo(size.height - keyboard));
        await tester.tap(target);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(sent, List.filled(4, NovaGreeting.waving));
    },
  );

  testWidgets(
    'unknown references and deleted stickers cannot resolve local artwork',
    (tester) async {
      for (final (reference, deleted) in [
        ('nova:greeting/../waving', false),
        ('nova:greeting/heart#extra', false),
        ('nova:greeting/waving', true),
      ]) {
        await tester.pumpWidget(
          surface(
            NChatBubble(
              message: ChatMessage(
                id: 'id',
                senderId: 'peer',
                type: MessageType.sticker,
                mediaUrl: reference,
                deleted: deleted,
              ),
              mine: false,
              delivery: NChatDelivery.sent,
            ),
          ),
        );
        expect(find.byType(NovaGreetingSticker), findsNothing);
      }
    },
  );
}
