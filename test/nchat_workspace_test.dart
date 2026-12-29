import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/workspacePanes.dart';
import 'package:kumaanime/core/ui/ui.dart';

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  Future<void> showWorkspace(
    WidgetTester tester,
    ValueNotifier<double> width,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 700);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(width.dispose);
    var open = false;
    var profile = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: StatefulBuilder(
              builder: (context, update) {
                return ValueListenableBuilder<double>(
                  valueListenable: width,
                  builder: (context, available, _) => SizedBox(
                    width: available,
                    child: WorkspacePanes(
                      inbox: TextButton(
                        onPressed: () => update(() => open = true),
                        child: const Text('Inbox'),
                      ),
                      empty: const Text('Choose a chat'),
                      roomBuilder: !open
                          ? null
                          : (split) => Column(
                              children: [
                                Text(split ? 'Split' : 'Compact'),
                                TextButton(
                                  onPressed: () => update(() => profile = true),
                                  child: const Text('View profile'),
                                ),
                                const TextField(),
                              ],
                            ),
                      profile: profile
                          ? const ColoredBox(
                              color: Colors.black,
                              child: Text('Profile'),
                            )
                          : null,
                      onClose: () => update(() {
                        if (!profile) open = false;
                        profile = false;
                      }),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'uses space left after the rail and preserves the draft across split changes',
    (tester) async {
      final width = ValueNotifier(640.0);
      await showWorkspace(tester, width);
      expect(find.text('Choose a chat'), findsNothing);
      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      expect(find.text('Compact'), findsOneWidget);
      expect(find.text('Inbox'), findsNothing);
      await tester.enterText(find.byType(TextField), 'unsent');
      width.value = 980;
      await tester.pumpAndSettle();
      expect(find.text('Split'), findsOneWidget);
      expect(find.text('Inbox'), findsOneWidget);
      expect(find.text('unsent'), findsOneWidget);
      width.value = 440;
      await tester.pumpAndSettle();
      expect(find.text('unsent'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Inbox'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets(
    'profile docks or covers without stealing back from the active room',
    (tester) async {
      final width = ValueNotifier(1280.0);
      await showWorkspace(tester, width);
      await tester.tap(find.text('Inbox'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View profile'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Profile')).dx,
        greaterThanOrEqualTo(tester.getTopRight(find.byType(TextField)).dx),
      );
      width.value = 375;
      await tester.pumpAndSettle();
      expect(tester.getSize(find.text('Profile')).width, 375);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Profile'), findsNothing);
      expect(find.text('Compact'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Inbox'), findsOneWidget);
    },
  );
}
