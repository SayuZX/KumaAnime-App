import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/chat_viewport.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/greetings/nova_greeting_sticker.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/stickers/stickers.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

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
    debugShowCheckedModeBanner: false,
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

  test('all Bunny originals, offline versions and stills match the registered ID and alpha', () async {
    const files = {
      'wave': '01-Dadah',
      'jump': '02-Lompat',
      'wink': '03-Kedip',
      'peek': '04-Cilukba',
    };
    for (final entry in files.entries) {
      final id = 'nchat.bunny.${entry.key}.v1';
      final sticker = StickerRegistry.lookup(id)!;
      expect(sticker.fileName, 'Bunny-${entry.value}');
      expect(
        Uri.parse(sticker.assetUrl).path,
        endsWith('/nchat/v2/stickers/art/$id.webp'),
      );
      final pending = StickerSendService.message('sender', sticker);
      final restored = PendingText.fromMap(pending.toMap('room'));
      expect(restored.message.mediaUrl, id);
      expect(restored.localPath, isEmpty);
      expect(restored.message.id, pending.message.id);
      expect(restored.message.type, MessageType.sticker);
      expect(restored.message.extras, containsPair('stickerId', id));
      expect(restored.message.extras, containsPair('packId', 'bunny'));
      expect(restored.message.extras, containsPair('assetVersion', 1));
      expect(restored.message.extras, containsPair('animated', true));
      expect(restored.message.extras, containsPair('format', 'webp'));
      expect(restored.message.extras, containsPair('width', 256));
      expect(restored.message.extras, containsPair('height', 256));
      for (final asset in [sticker.animation, sticker.still]) {
        final animated = asset == sticker.animation;
        final data = await rootBundle.load(asset);
        final codec = await ui.instantiateImageCodec(
          Uint8List.sublistView(data),
        );
        try {
          expect(codec.frameCount, animated ? 72 : 1, reason: asset);
          if (animated) expect(codec.repetitionCount, -1);
          Uint8List? first;
          for (var i = 0; i <= (animated ? 18 : 0); i++) {
            final frame = await codec.getNextFrame();
            final image = frame.image;
            try {
              if (animated) expect(frame.duration.inMilliseconds, 40);
              if (i != 0 && i != 18) continue;
              final bytes = Uint8List.sublistView((await image.toByteData())!);
              expect(bytes[3], 0);
              expect(bytes.last, 0);
              expect(
                bytes[(image.height ~/ 2 * image.width + image.width ~/ 2) * 4 +
                    3],
                255,
              );
              if (i == 0) {
                first = bytes;
              } else {
                expect(listEquals(bytes, first), isFalse, reason: asset);
              }
            } finally {
              image.dispose();
            }
          }
        } finally {
          codec.dispose();
        }
      }
    }
  });

  testWidgets('a receiver resolves a Bunny ID without the sender URL or picker cache', (tester) async {
    final row = ChatMessage.fromMap({
      'type': 'sticker', 'stickerId': 'nchat.bunny.peek.v1', 'packId': 'bunny',
      'assetVersion': 1, 'format': 'webp', 'animated': true, 'width': 256, 'height': 256,
    }, 'received');
    await tester.pumpWidget(surface(NChatBubble(
      message: ChatMessage.fromMap(row.toMap(), row.id), mine: false, delivery: NChatDelivery.sent,
    )));
    final art = tester.widget<AnimatedSticker>(find.byType(AnimatedSticker));
    expect(art.sticker.stickerId, 'nchat.bunny.peek.v1');
    expect(find.image(AssetImage(art.sticker.still)), findsOneWidget);
  });

  test('routes avoid the last greeting and retain their own selection', () {
    final first = GreetingStickerController();
    final chosen = first.sticker;
    var previous = chosen;
    for (var i = 0; i < 50; i++) {
      final next = GreetingStickerController().sticker;
      expect(StickerRegistry.greetings, contains(next));
      expect(next, isNot(previous));
      previous = next;
    }
    expect(first.sticker, same(chosen));
  });

  testWidgets('one tap sends the chosen sticker once, with a single haptic', (
    tester,
  ) async {
    final controller = GreetingStickerController();
    final sent = <StickerModel>[];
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
                    controller: controller,
                    room: 'room',
                    displayName: 'Nara',
                    haptics: true,
                    onSend: (greeting) async {
                      sent.add(greeting);
                      await saving.future;
                      final pending = StickerSendService.message(
                        'peer',
                        greeting,
                      );
                      created.value = PendingText.fromMap(pending.toMap('room'))
                          .message;
                      return true;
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
    expect(find.text('No messages yet'), findsOneWidget);
    expect(
      find.text('Say hi to Nara by tapping the sticker below.'),
      findsOneWidget,
    );
    final target = find.byType(AnimatedSticker);
    final chosen = tester.widget<AnimatedSticker>(target).sticker;
    expect(
      find.bySemanticsLabel(
        'Send ${chosen.label(lookupAppLocalizations(const Locale('en')))} sticker',
      ),
      findsOneWidget,
    );
    await tester.tap(target);
    await tester.tap(target);
    await tester.pump();
    expect(sent, [chosen]);
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(find.byType(NChatEmptyConversation), findsOneWidget);
    saving.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(NChatEmptyConversation), findsNothing);
    expect(find.byType(NChatBubble), findsOneWidget);
    expect(tester.widget<AnimatedSticker>(target).sticker, same(chosen));
  });

  testWidgets(
    'storage failure unlocks the same sticker; success stays locked until dismissed',
    (tester) async {
      final controller = GreetingStickerController();
      final sent = <StickerModel>[];
      final haptics = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate')
          haptics.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      Widget invite(bool writable) => NChatEmptyConversation(
        controller: controller,
        displayName: 'Nara',
        room: 'room',
        haptics: false,
        onSend: !writable
            ? null
            : (sticker) async {
                sent.add(sticker);
                return sent.length > 1;
              },
      );
      await tester.pumpWidget(surface(invite(true), code: 'id'));
      expect(find.text('Belum ada pesan'), findsOneWidget);
      expect(
        find.text('Ketuk stiker di bawah untuk menyapa Nara.'),
        findsOneWidget,
      );
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byType(AnimatedSticker));
        await tester.pump();
      }
      expect(sent, [controller.sticker, controller.sticker]);
      expect(haptics, isEmpty);
      await tester.pumpWidget(surface(invite(false)));
      expect(find.text('No messages yet'), findsOneWidget);
      expect(find.byType(InkResponse), findsNothing);
      expect(find.textContaining('tapping the sticker'), findsNothing);
    },
  );

  testWidgets(
    'rebuilds, settings, route visibility and app lifecycle never reroll the greeting',
    (tester) async {
      final box = await Hive.openBox('bunny_motion', bytes: Uint8List(0));
      final settings = NChatSettings.instance..attach(box, null);
      addTearDown(() async {
        settings.detach();
        await box.close();
      });
      final controller = GreetingStickerController();
      final selected = controller.sticker;
      final target = find.byType(AnimatedSticker);
      Widget invite({
        bool visible = true,
        bool reduce = false,
        String name = 'Nara',
      }) => surface(
        NChatEmptyConversation(
          controller: controller,
          displayName: name,
          room: 'direct',
          haptics: false,
          onSend: (_) async => true,
        ),
        visible: visible,
        reduce: reduce,
      );
      void expectFile(String file) {
        expect(tester.widget<AnimatedSticker>(target).sticker, same(selected));
        expect(find.image(AssetImage(file)), findsOneWidget);
      }

      await tester.pumpWidget(invite());
      expectFile(selected.animation);
      await tester.pumpWidget(invite(visible: false));
      expectFile(selected.still);
      await tester.pumpWidget(invite(name: 'Nara Putri'));
      expect(find.textContaining('Nara Putri'), findsOneWidget);
      expectFile(selected.animation);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expectFile(selected.still);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expectFile(selected.animation);
      await settings.update({'animateStickers': false});
      await tester.pump();
      expectFile(selected.still);
      await settings.update({'animateStickers': true});
      await tester.pumpWidget(invite(reduce: true));
      expectFile(selected.still);
      await tester.pumpWidget(const SizedBox.shrink());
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
      final controller = GreetingStickerController();
      await tester.runAsync(loadNovaFonts);
      const footer = SizedBox(key: ValueKey('footer'), height: 60);
      for (final (size, keyboard, scale) in [
        (const Size(375, 812), 0.0, 1.0),
        (const Size(375, 812), 342.0, 1.0),
        (const Size(320, 600), 350.0, 2.5),
        (const Size(812, 375), 202.0, 1.0),
        (const Size(1024, 768), 0.0, 2.0),
      ]) {
        tester.view.physicalSize = size;
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        appTheme = keyboard == 0 ? AppColors.dark : AppColors.light;
        await tester.pumpWidget(
          surface(
            NChatBackdrop(
              child: ChatViewport(
                timeline: NChatEmptyConversation(
                  controller: controller,
                  room: 'room',
                  displayName: 'Nara Prameswari',
                  haptics: false,
                  onSend: (_) async => true,
                ),
                footer: footer,
              ),
            ),
            scale: scale,
          ),
        );
        final target = find.byType(AnimatedSticker);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        final sticker = tester.getRect(target);
        final composer = tester.getRect(find.byWidget(footer));
        expect(sticker.width, greaterThanOrEqualTo(AppSpacing.touchTarget));
        expect(sticker.bottom, lessThanOrEqualTo(composer.top));
        expect(
          tester.getTopLeft(find.text('No messages yet')).dy,
          greaterThanOrEqualTo(0),
        );
        expect(composer.bottom, lessThanOrEqualTo(size.height - keyboard));
        if (size.width == 375)
          expect(sticker.width, inInclusiveRange(150, 200));
        expect(
          tester.widget<AnimatedSticker>(target).sticker,
          same(controller.sticker),
        );
        await tester.runAsync(
          () => precacheImage(
            AssetImage(controller.sticker.still),
            tester.element(target),
          ),
        );
        await tester.pumpAndSettle();
        await captureNova(
          tester,
          'bunny-${size.width.toInt()}-${keyboard.toInt()}',
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'unknown references and deleted stickers cannot resolve local artwork',
    (tester) async {
      for (final (reference, deleted) in [
        ('nova:greeting/../waving', false),
        ('nova:greeting/heart#extra', false),
        ('nova:greeting/waving', true),
        ('nchat.bunny.jump.v1', true),
        ('nchat.bunny.wave.v1?private', false),
        ('nchat.bunny.wave.v5', false),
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
        expect(find.byType(AnimatedSticker), findsNothing);
      }
    },
  );
}
