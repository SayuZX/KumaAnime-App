import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_editor.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

Future<AppLocalizations> _editor(WidgetTester tester, {
  required bool group,
  RoomMode mode = RoomMode.link,
  bool canCreate = true,
}) async {
  final previous = currentUserSettings;
  currentUserSettings = SettingsModal(darkMode: true, reduceMotion: true);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(375, 812);
  addTearDown(() {
    currentUserSettings = previous;
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('en'),
    theme: AppTheme.build(AppColors.dark),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    home: RoomEditor(
      repository: RoomRepository('owner', watchSeed: (contentId: 'show', unitId: 'ep')),
      convId: 'conversation',
      mode: mode,
      directory: RoomDirectory.fromMap({
        'together': group,
        'maxParticipants': group ? 4 : 2,
        'serverTime': DateTime.utc(2031, 1, 1, 12).millisecondsSinceEpoch,
        'enabled': true,
        'canCreate': canCreate,
        'rooms': [],
      }),
    ),
  ));
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(RoomEditor)));
}

Future<void> _tap(WidgetTester tester, String label) async {
  final item = find.text(label);
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  testWidgets('a personal link ignores a watch seed and keeps free video controls', (tester) async {
    final loc = await _editor(tester, group: false);
    expect(find.text(loc.ntEntryWatch), findsNothing);
    expect(find.text(loc.ntEntryPrivate), findsNothing);
    await _tap(tester, loc.ncCallVideo);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    await _tap(tester, loc.grCreate);
    expect(find.text(loc.grNameRequired), findsOneWidget);
  });

  testWidgets('the server cap includes the host and is reflected in private invitation slots', (tester) async {
    final loc = await _editor(tester, group: true);
    await _tap(tester, loc.ntEntryPrivate);
    expect(find.text('0 / 3'), findsOneWidget);
    await _tap(tester, loc.ntEntryLimit);
    expect(find.text('5'), findsNothing);
    expect(find.text('1'), findsNothing);
    await _tap(tester, '2');
    expect(find.text('0 / 1'), findsOneWidget);
    await captureNova(tester, 'nova-entry-private');
    await _tap(tester, loc.ntEntryPrivate);
    expect(find.text(loc.grInvite), findsNothing);
  });

  testWidgets('scheduled seed can be removed without losing the schedule', (tester) async {
    final loc = await _editor(tester, group: true, mode: RoomMode.schedule);
    expect(find.text(loc.ntEntryParty), findsWidgets);
    await tester.enterText(find.byType(TextField), 'Friday');
    final remove = find.byTooltip(loc.ncCancel);
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text(loc.ntEntryParty), findsNothing);
    expect(find.text(loc.grSchedule), findsWidgets);
    expect(find.text('Friday'), findsOneWidget);
    expect(find.text(loc.grTime), findsOneWidget);
  });

  testWidgets('channel creation omits scheduling and watch seed; read-only users cannot submit', (tester) async {
    final loc = await _editor(tester, group: true, mode: RoomMode.channel, canCreate: false);
    expect(find.text(loc.grTime), findsNothing);
    expect(find.text(loc.ntEntryWatch), findsNothing);
    final button = find.widgetWithText(AppButton, loc.grCreateChannel);
    expect(tester.widget<AppButton>(button).onPressed, isNull);
  });
}
