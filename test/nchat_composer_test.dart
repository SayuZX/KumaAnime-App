import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late TextEditingController controller;
  late FocusNode focus;
  late List<String> sends;
  late List<String> changes;

  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
    controller = TextEditingController();
    focus = FocusNode();
    sends = [];
    changes = [];
  });

  tearDown(() {
    controller.dispose();
    focus.dispose();
  });

  Widget surface(Widget child, {double width = 320, double scale = 1}) {
    return MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(scale),
                padding: const EdgeInsets.only(bottom: 28, top: 24),
              ),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(width: width, child: child),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget composer({
    bool forceSend = false,
    bool editing = false,
    bool enabled = true,
    String blockedNotice = '',
    int maxLength = kChatTextLimit,
    VoidCallback? onSticker,
  }) {
    return NChatInputBar(
      controller: controller,
      focusNode: focus,
      hint: 'Type a message…',
      onSend: sends.add,
      onChanged: changes.add,
      onCamera: () => fail('Camera opened unexpectedly'),
      onAttach: () => fail('Attachment menu opened unexpectedly'),
      onSticker: onSticker ?? () => fail('Emoji picker opened unexpectedly'),
      onVoice: () => fail('Voice note triggered unexpectedly'),
      forceSend: forceSend,
      enabled: enabled,
      editing: editing,
      blockedNotice: blockedNotice,
      maxLength: maxLength,
    );
  }

  Finder action(String label) => find.byWidgetPredicate(
    (widget) => widget is AppIconButton && widget.tooltip == label,
  );

  testWidgets(
    'keyboard send ignores IME composition and escape keeps a draft',
    (tester) async {
      await tester.pumpWidget(surface(composer(), width: 500));
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      controller.value = controller.value.copyWith(
        composing: const TextRange(start: 0, end: 5),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sends, isEmpty);
      controller.clearComposing();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(sends, ['Hello']);
      await tester.enterText(find.byType(TextField), 'A new draft');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      expect(controller.text, 'A new draft');
    },
  );

  testWidgets('a narrow pane keeps the draft and focus across emoji input', (
    tester,
  ) async {
    var emojiOpened = false;
    await tester.pumpWidget(
      surface(
        composer(onSticker: () => emojiOpened = true),
        width: 260,
        scale: 2,
      ),
    );
    await tester.enterText(find.byType(TextField), '  Hello');
    await tester.pump();
    await tester.tap(action('Emoji'));
    await tester.pump();
    expect(emojiOpened, isTrue);
    expect(focus.hasFocus, isFalse);
    controller.text += ' again  ';
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(
      tester.getBottomRight(action('Send')).dy,
      lessThanOrEqualTo(tester.getBottomRight(find.byType(Scaffold)).dy - 28),
    );
    await tester.tap(action('Send'));
    await tester.pump();
    expect(sends, ['Hello again']);
    expect(changes.last, isEmpty);
    expect(controller.text, isEmpty);
    expect(action('Attach'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'counter follows grapheme edits and rejects oversized pasted drafts',
    (tester) async {
      await tester.pumpWidget(surface(composer(maxLength: 4)));
      await tester.enterText(find.byType(TextField), 'a');
      await tester.pump();
      expect(find.text('3 left'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'ae\u0301b');
      await tester.pump();
      expect(find.text('1 left'), findsOneWidget);
      controller.text = '12345';
      await tester.pump();
      await tester.tap(action('Send'));
      expect(sends, isEmpty);
      expect(controller.text, '12345');
      controller.text = '1234';
      await tester.pump();
      await tester.tap(action('Send'));
      expect(sends, ['1234']);
    },
  );

  testWidgets('only forwarding permits an empty send, never while disabled', (
    tester,
  ) async {
    controller.text = '  ';
    await tester.pumpWidget(surface(composer()));
    expect(action('Send'), findsNothing);
    await tester.pumpWidget(surface(composer(forceSend: true, enabled: false)));
    await tester.tap(action('Send'));
    expect(sends, isEmpty);
    await tester.pumpWidget(surface(composer(forceSend: true)));
    await tester.tap(action('Send'));
    expect(sends, ['']);
    expect(controller.text, isEmpty);
  });

  testWidgets(
    'editing uses save, then a block removes input and keyboard focus',
    (tester) async {
      await tester.pumpWidget(surface(composer()));
      controller.text = 'Correction';
      await tester.pumpWidget(surface(composer(editing: true)));
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      await tester.tap(action('Save'));
      await tester.pump();
      expect(sends, ['Correction']);
      expect(action('Attach'), findsNothing);
      await tester.pumpWidget(surface(composer(blockedNotice: 'Blocked')));
      await tester.pump();
      expect(find.text('Blocked'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(focus.hasFocus, isFalse);
    },
  );

  testWidgets(
    'embedded header keeps its actions and typing state at large text',
    (tester) async {
      var opened = false;
      await tester.pumpWidget(
        surface(
          NChatFloatingHeader(
            title: 'A name too long to fit',
            subtitle: 'Last seen recently',
            showBack: false,
            onBack: () => fail('Embedded back button invoked'),
            typing: true,
            verified: true,
            actions: [
              AppIconButton(
                icon: AppIcons.moreHorizontal,
                tooltip: 'Menu',
                onPressed: () => opened = true,
              ),
            ],
          ),
          width: 260,
          scale: 2,
        ),
      );
      expect(action('Back'), findsNothing);
      expect(find.text('typing…'), findsOneWidget);
      expect(tester.getSize(find.byType(NChatFloatingHeader)).height, 62 + 24);
      await tester.tap(action('Menu'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancelled or disabled swipes never reply under reduced motion', (
    tester,
  ) async {
    var replies = 0;
    Widget swipe({bool enabled = true}) => surface(
      NChatSwipeToReply(
        enabled: enabled,
        onReply: () => replies++,
        child: const SizedBox(height: 56, width: 300, child: Text('Swipe')),
      ),
    );
    await tester.pumpWidget(swipe());
    final target = find.byType(NChatSwipeToReply);
    final gesture = await tester.startGesture(tester.getCenter(target));
    await gesture.moveBy(const Offset(32, 0));
    await gesture.moveBy(const Offset(90, 0));
    await tester.pump();
    await gesture.cancel();
    await tester.pump();
    expect(replies, 0);
    expect(
      tester.getTopLeft(find.text('Swipe')).dx,
      tester.getTopLeft(target).dx,
    );
    await tester.pumpWidget(swipe(enabled: false));
    await tester.drag(target, const Offset(140, 0));
    expect(replies, 0);
  });

  testWidgets(
    'outgoing receipt announces each stage and never labels incoming text',
    (tester) async {
      Widget message(NChatDelivery delivery, {bool mine = true}) => surface(
        NChatBubble(
          message: ChatMessage(
            id: 'm',
            senderId: 'sender',
            text: 'Hi',
            createdAt: DateTime(2026, 5, 1, 12, 10),
          ),
          mine: mine,
          delivery: delivery,
        ),
      );
      for (final stage in {
        NChatDelivery.sending: 'Sending',
        NChatDelivery.sent: 'Sent',
        NChatDelivery.delivered: 'Delivered',
        NChatDelivery.read: 'Read',
      }.entries) {
        await tester.pumpWidget(message(stage.key));
        expect(find.bySemanticsLabel(RegExp(stage.value)), findsOneWidget);
      }
      await tester.pumpWidget(message(NChatDelivery.read, mine: false));
      expect(find.bySemanticsLabel(RegExp('Read')), findsNothing);
    },
  );
}
