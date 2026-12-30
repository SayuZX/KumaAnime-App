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
import 'package:kumaanime/features/nchat/chat_room/widgets/composer/composer_action.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/recording_strip.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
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
    return NChatMessageComposer(
      controller: controller,
      focusNode: focus,
      hint: 'Type a message…',
      onSend: sends.add,
      onChanged: changes.add,
      onCamera: () => fail('Camera opened unexpectedly'),
      onAttach: () => fail('Attachment menu opened unexpectedly'),
      onSticker: onSticker ?? () => fail('Emoji picker opened unexpectedly'),
      onVoiceNote: (_) => fail('Voice note triggered unexpectedly'),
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

  testWidgets('the composer keeps a stable action target as a long draft grows and scrolls', (
    tester,
  ) async {
    await tester.pumpWidget(surface(composer(), width: 375));
    final actionSlot = find.byType(NChatComposerAction);
    final input = find.byType(TextField);
    final original = tester.getRect(actionSlot);
    final initialHeight = tester.getSize(input).height;
    expect(original.width, greaterThanOrEqualTo(kMinInteractiveDimension));
    expect(find.byType(NChatVoiceRecorder), findsOneWidget);
    expect(tester.getCenter(action('Emoji')).dx, lessThan(tester.getCenter(input).dx));
    expect(tester.getCenter(action('Attach')).dx, greaterThan(tester.getCenter(input).dx));
    expect(tester.getRect(action('Camera')).right, lessThan(original.left));
    await tester.enterText(input, 'First\nSecond\nThird');
    await tester.pump();
    expect(tester.getRect(actionSlot), original);
    expect(tester.getSize(input).height, greaterThan(initialHeight));
    expect(find.byType(NChatVoiceRecorder), findsNothing);
    expect(action('Send'), findsOneWidget);
    final longDraft = List.generate(30, (i) => 'Line $i').join('\n');
    await tester.enterText(input, longDraft);
    await tester.pump();
    final capped = tester.getSize(input).height;
    await tester.enterText(input, '$longDraft\nLast line');
    await tester.pump();
    expect(tester.getSize(input).height, capped);
    expect(tester.getRect(actionSlot), original);
    expect(focus.hasFocus, isTrue);
    await tester.tap(action('Send'));
    await tester.pump();
    expect(sends.single, '$longDraft\nLast line');
    expect(tester.getSize(input).height, initialHeight);
    expect(tester.getRect(actionSlot), original);
  });

  testWidgets('light and dark wallpaper changes preserve editor and selection without themed outlines', (
    tester,
  ) async {
    Widget room(String paper, bool dark) => surface(
      NChatAppearanceScope(
        preview: {'wallpaper': paper},
        previewDark: dark,
        child: composer(),
      ),
      width: 375,
    );
    await tester.pumpWidget(room('none', true));
    final input = find.byType(TextField);
    await tester.enterText(input, 'Unsent');
    controller.selection = const TextSelection(baseOffset: 1, extentOffset: 3);
    await tester.pump();
    final state = tester.state<EditableTextState>(find.byType(EditableText));
    await tester.pumpWidget(room('gradient', false));
    await tester.pumpAndSettle();
    expect(tester.state<EditableTextState>(find.byType(EditableText)), same(state));
    expect(controller.selection.textInside(controller.text), 'ns');
    expect(focus.hasFocus, isTrue);
    final decoration = tester.widget<InputDecorator>(find.byType(InputDecorator)).decoration;
    expect(decoration.filled, isFalse);
    expect([
      decoration.border,
      decoration.enabledBorder,
      decoration.disabledBorder,
      decoration.focusedBorder,
      decoration.errorBorder,
      decoration.focusedErrorBorder,
    ], everyElement(InputBorder.none));
  });

  testWidgets('sending after a completed IME edit keeps Enter available', (
    tester,
  ) async {
    await tester.pumpWidget(surface(NChatMessageComposer(
      controller: controller,
      focusNode: focus,
      hint: 'Message',
      onSend: sends.add,
      sendOnEnter: true,
    )));
    await tester.enterText(find.byType(TextField), 'A');
    await tester.pump();
    controller.value = controller.value.copyWith(composing: const TextRange.collapsed(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sends, ['A']);
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('the camera shortcut keeps unsent text and is absent in edit mode', (
    tester,
  ) async {
    var captures = 0;
    Widget camera({bool editing = false}) => surface(
      NChatMessageComposer(
        controller: controller,
        hint: 'Message',
        editing: editing,
        onCamera: () => captures++,
        onSend: sends.add,
      ),
    );
    await tester.pumpWidget(camera());
    await tester.enterText(find.byType(TextField), 'Not a caption');
    await tester.pump();
    await tester.tap(action('Camera'));
    expect(captures, 1);
    expect(controller.text, 'Not a caption');
    expect(sends, isEmpty);
    await tester.pumpWidget(camera(editing: true));
    await tester.pump();
    expect(action('Camera'), findsNothing);
    expect(action('Save'), findsOneWidget);
  });

  testWidgets('reply jump and edit cancellation do not submit the draft', (tester) async {
    var jumped = false;
    var cancelled = false;
    Widget banner(bool editing) => surface(NChatMessageComposer(
      controller: controller,
      hint: 'Message',
      onSend: sends.add,
      editing: editing,
      replyName: editing ? '' : 'Rina',
      replyText: editing ? 'Before correction' : 'Quoted message',
      onTapReply: () => jumped = true,
      onCancelEdit: () => cancelled = true,
    ));
    await tester.pumpWidget(banner(false));
    await tester.tap(find.text('Reply to Rina'));
    expect(jumped, isTrue);
    controller.text = 'Correction';
    await tester.pumpWidget(banner(true));
    await tester.pump();
    expect(find.text('Before correction', findRichText: true), findsOneWidget);
    await tester.tap(action('Cancel'));
    expect(cancelled, isTrue);
    expect(sends, isEmpty);
  });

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

  testWidgets('a forward allows an empty note but never submits while disabled', (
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
        NChatDelivery.failed: 'Failed to send message',
      }.entries) {
        await tester.pumpWidget(message(stage.key));
        expect(find.bySemanticsLabel(RegExp(stage.value)), findsOneWidget);
      }
      await tester.pumpWidget(message(NChatDelivery.read, mine: false));
      expect(find.bySemanticsLabel(RegExp('Read')), findsNothing);
    },
  );
}
