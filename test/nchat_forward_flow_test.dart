import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatForwardSheet.dart';
import 'package:kumaanime/core/ui/ui.dart';

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  Future<NChatForwardResult?> openFlow(WidgetTester tester) async {
    NChatForwardResult? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await NChatForwardSheet.open(
                    context,
                    messages: const [
                      ChatMessage(
                        id: 'message-1',
                        senderId: 'alice',
                        text: 'A message to forward',
                      ),
                    ],
                    targets: [
                      NChatForwardTarget(
                        conversationId: 'conversation-1',
                        name: 'Budi',
                        caption: 'Last message',
                        unreadCount: 4,
                        lastMessageAt: DateTime.now(),
                      ),
                      const NChatForwardTarget(
                        conversationId: 'conversation-2',
                        name: 'Kuma Updates',
                        caption: 'Release notes',
                        kind: 'group',
                      ),
                    ],
                    previewOf: (message) => message.text,
                    senderNameOf: (_) => 'Alice',
                  );
                },
                child: const Text('Open forward'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open forward'));
    await tester.pumpAndSettle();

    // Return a closure-like view of the captured result after route actions.
    return result;
  }

  testWidgets(
    'multiple recipients require preview apply and explicit final send',
    (tester) async {
      NChatForwardResult? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await NChatForwardSheet.open(
                      context,
                      messages: const [
                        ChatMessage(
                          id: 'message-1',
                          senderId: 'alice',
                          text: 'A message to forward',
                        ),
                      ],
                      targets: const [
                        NChatForwardTarget(
                          conversationId: 'conversation-1',
                          name: 'Budi',
                          caption: 'Last message',
                          unreadCount: 4,
                        ),
                        NChatForwardTarget(
                          conversationId: 'conversation-2',
                          name: 'Citra',
                          caption: 'Another conversation',
                        ),
                      ],
                      previewOf: (message) => message.text,
                      senderNameOf: (_) => 'Alice',
                    );
                  },
                  child: const Text('Open forward'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open forward'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Budi'));
      await tester.tap(find.text('Citra'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('nchat-forward-review')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('forward-preview-message-1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('nchat-forward-send')), findsNothing);
      expect(result, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('nchat-forward-caption')),
        'For everyone',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('nchat-forward-hide-sender')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('nchat-forward-apply')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('nchat-forward-send')), findsOneWidget);
      expect(result, isNull, reason: 'Apply Changes must not send by itself');

      final sendPosition = tester.getCenter(
        find.byKey(const ValueKey('nchat-forward-send')),
      );
      await tester.tapAt(sendPosition);
      await tester.tapAt(sendPosition);
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.conversationIds, ['conversation-1', 'conversation-2']);
      expect(result!.hideSender, isTrue);
      expect(result!.caption, 'For everyone');
    },
  );

  testWidgets(
    'category filters preserve selection and the selected preview can remove it',
    (tester) async {
      await openFlow(tester);
      await tester.tap(find.text('Budi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Groups'));
      await tester.pumpAndSettle();
      expect(find.text('Kuma Updates'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('selected-conversation-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('recipient-conversation-1')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('remove-conversation-1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('recipient-conversation-1')),
        findsNothing,
      );
      final review = tester.widget<AppButton>(
        find.byKey(const ValueKey('nchat-forward-review')),
      );
      expect(review.onPressed, isNull);
    },
  );

  testWidgets('bookmarking cannot also send to a room or submit twice', (
    tester,
  ) async {
    final saved = Completer<void>();
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: NChatForwardSheet(
          messages: const [
            ChatMessage(id: 'src', senderId: 'owner', text: 'Private bookmark'),
          ],
          targets: const [
            NChatForwardTarget(conversationId: 'a', name: 'Rina'),
          ],
          previewOf: (message) => message.text,
          senderNameOf: (_) => 'Owner',
          onSave: () async {
            attempts++;
            await saved.future;
          },
        ),
      ),
    );
    final bookmark = find.byTooltip('Saved messages');
    await tester.tap(bookmark);
    await tester.tap(bookmark);
    await tester.pump();
    await tester.tap(find.text('Rina'));
    await tester.pump();
    expect(attempts, 1);
    expect(find.byKey(const ValueKey('recipient-a')), findsNothing);
    saved.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rina'));
    await tester.pumpAndSettle();
    expect(bookmark, findsNothing);
  });

  testWidgets(
    'two searches retain three targets with the review action above the keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: NChatForwardSheet(
            messages: const [
              ChatMessage(id: 'src', senderId: 'owner', text: 'Source note'),
            ],
            targets: const [
              NChatForwardTarget(conversationId: 'a', name: 'Rina'),
              NChatForwardTarget(conversationId: 'b', name: 'Rini'),
              NChatForwardTarget(conversationId: 'c', name: 'Budi'),
            ],
            previewOf: (message) => message.text,
            senderNameOf: (_) => 'Owner',
          ),
        ),
      );
      final search = find.byType(EditableText);
      await tester.enterText(search, 'rin');
      await tester.pump();
      expect(find.byKey(const ValueKey('c')), findsNothing);
      for (final id in ['a', 'b']) {
        await tester.tap(find.byKey(ValueKey(id)));
        await tester.pumpAndSettle();
      }
      await tester.enterText(search, 'bud');
      await tester.pump();
      expect(find.byKey(const ValueKey('a')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('c')));
      await tester.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      expect(find.text('Source note'), findsOneWidget);
      expect(
        tester
            .getBottomRight(find.byKey(const ValueKey('nchat-forward-review')))
            .dy,
        lessThanOrEqualTo(490),
      );
    },
  );

  testWidgets('change recipient returns to the picker with selection intact', (
    tester,
  ) async {
    await openFlow(tester);

    await tester.tap(find.text('Budi'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('nchat-forward-review')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('nchat-forward-caption')),
      'Saved note',
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('nchat-forward-change-recipient')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Forward to…'), findsOneWidget);
    expect(find.text('1 selected'), findsWidgets);
    expect(
      find.byKey(const ValueKey('selected-conversation-1')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('nchat-forward-review')));
    await tester.pumpAndSettle();
    expect(find.text('Saved note'), findsOneWidget);
    expect(find.byKey(const ValueKey('nchat-forward-send')), findsNothing);
  });
}
