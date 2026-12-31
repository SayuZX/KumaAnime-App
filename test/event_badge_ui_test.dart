import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/badges/presentation/badge_query.dart';
import 'package:kumaanime/features/badges/presentation/badge_showcase.dart';
import 'package:kumaanime/features/progression/profile_progress.dart';
import 'package:kumaanime/features/progression/visitor_event_badges.dart';
import 'package:kumaanime/features/seasonal/models/seasonal_calendar.dart';
import 'package:kumaanime/features/seasonal/widgets/event_badge_card.dart';
import 'package:kumaanime/features/seasonal/widgets/event_badge_preview.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/progression_fixture.dart';
import 'nova_capture.dart';

const _labor = 'nova_day_08';
const _newYear = 'nova_day_01';
const _today = '2027-01-12';

BadgeEntry _design({String? date, bool owned = false}) => BadgeEntry(
  id: _labor,
  asset: 'assets/seasonal/badges/08.webp',
  group: 'event',
  nameId: 'Hari Keselamatan dan Kesehatan Kerja',
  nameEn: 'Occupational Safety and Health Day',
  requirementId: 'Buka Nova saat acara berlangsung.',
  requirementEn: 'Open Nova on the day of the event.',
  owned: owned,
  eventId: date,
  obtainedAt: owned
      ? DateTime.utc(2027, 1, 11, 17).millisecondsSinceEpoch
      : null,
  seasonal: true,
  rarity: 'limited',
);

class _Collection extends BadgeController {
  _Collection(this.calendar, this.inventory);

  @override
  final SeasonalCalendar calendar;
  @override
  final List<BadgeEntry> inventory;
  @override
  String get owner => 'rose';
  @override
  int get now => DateTime.utc(2027, 1, 11, 17).millisecondsSinceEpoch;
  @override
  List<String> equipped = [];
  @override
  BadgeEntry? entry(String id) =>
      inventory.where((entry) => entry.id == id).firstOrNull;
  @override
  Future<void> refresh() async {}
  @override
  Future<void> equip(List<String> ids) async {
    equipped = List.of(ids);
    notifyListeners();
  }
}

Future<void> _render(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(375, 812),
  double scale = 1,
  String locale = 'en',
  bool motion = false,
}) async {
  final previous = currentUserSettings;
  final theme = appTheme;
  addTearDown(() {
    tester.view.reset();
    currentUserSettings = previous;
    appTheme = theme;
  });
  appTheme = locale == 'id' ? AppColors.light : AppColors.dark;
  currentUserSettings = SettingsModal(
    darkMode: appTheme.isDark,
    reduceMotion: !motion,
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: !motion,
        ),
        child: child!,
      ),
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder get _scroll => find
    .descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    )
    .first;

Map<String, dynamic> _receipt(SeasonalOccasion event) => {
  'id': event.id,
  'at': DateTime.parse('${event.date}T07:00:00Z').millisecondsSinceEpoch,
  'date': event.date,
  'title': event.title,
  'titleEn': event.name('en'),
  'holiday': event.holiday,
};

Widget _profile(TestProgressRepository repo) => Scaffold(
  body: SingleChildScrollView(
    child: ProfileProgress(repository: repo, uid: 'maya', name: 'Maya'),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SeasonalCalendar calendar;
  setUpAll(() async {
    await loadNovaFonts();
    calendar = await SeasonalCalendar.load();
    await BadgeRegistry.instance.load();
  });

  test(
    'dates distinguish acquisition from later events and unscheduled designs',
    () {
      final earned = _design(owned: true, date: _today);
      final pending = _design(date: _today);
      expect(
        EventBadgeStatus.forEntry(_design(), _today),
        EventBadgeStatus.locked,
      );
      expect(
        EventBadgeStatus.forEntry(pending, '2027-01-11'),
        EventBadgeStatus.upcoming,
      );
      expect(
        EventBadgeStatus.forEntry(pending, _today),
        EventBadgeStatus.available,
      );
      expect(
        EventBadgeStatus.forEntry(pending, '2027-01-13'),
        EventBadgeStatus.expired,
      );
      expect(
        EventBadgeStatus.forEntry(earned, '2028-01-01'),
        EventBadgeStatus.unlocked,
      );
      expect(
        EventBadgeStatus.forEntry(earned, _today, occasion: '2027-05-01'),
        EventBadgeStatus.upcoming,
      );
      expect(
        EventBadgeStatus.forEntry(earned, '2028-01-01', occasion: '2027-05-01'),
        EventBadgeStatus.expired,
      );
    },
  );

  test(
    'event, special, achievement and rank filters do not merge similar designs',
    () {
      final registry = BadgeRegistry.instance;
      final entries = [
        _design(),
        registry.byId('nova_profile_verified')!,
        registry.byId('nova_achievements_diamond')!,
        registry.byId('nova_diamond')!,
      ];
      for (final (category, expected) in [
        (BadgeCategory.event, _labor),
        (BadgeCategory.special, 'nova_profile_verified'),
        (BadgeCategory.achievements, 'nova_achievements_diamond'),
        (BadgeCategory.rank, 'nova_diamond'),
      ]) {
        expect(
          queryBadges(
            entries,
            locale: 'en',
            equipped: const [],
            category: category,
          ).single.id,
          expected,
        );
      }
    },
  );

  for (final size in [const Size(320, 700), const Size(812, 375)]) {
    testWidgets('ID event preview, repeated date search and pin at $size', (
      tester,
    ) async {
      final source = _Collection(calendar, [
        _design(owned: true, date: _today),
        for (final id in calendar.events.map((e) => e.id).toSet())
          if (id != _labor) BadgeRegistry.instance.byId(id)!,
        BadgeRegistry.instance.byId('nova_profile_verified')!,
      ]);
      addTearDown(source.dispose);
      await _render(
        tester,
        BadgeCollectionPage(controller: source),
        size: size,
        locale: 'id',
        scale: 1.8,
      );
      await _tap(tester, find.text('Lencana acara'));
      expect(find.text('Lencana acara · 1 / 112'), findsOneWidget);
      if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
        final context = tester.element(find.byType(BadgeCollectionPage));
        final art = tester
            .widgetList<Image>(find.byType(Image))
            .map((image) => image.image)
            .toSet();
        await tester.runAsync(
          () => Future.wait([
            for (final asset in art) precacheImage(asset, context),
          ]),
        );
        await tester.pumpAndSettle();
        await captureNova(tester, 'event-grid-${size.width.toInt()}');
      }
      final field = find.byType(TextField);
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Hari Buruh Internasional');
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey(_labor));
      await tester.scrollUntilVisible(card, 120, scrollable: _scroll);
      await _tap(tester, card);
      final preview = find.byType(EventBadgePreview);
      expect(preview, findsOneWidget);
      await captureNova(tester, 'event-preview-${size.width.toInt()}');
      expect(find.text('Dikoleksi · 12 Jan 2027'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BadgeDetails),
          matching: find.text('Hari Buruh Internasional'),
        ),
        findsOneWidget,
      );
      await tester.drag(preview, const Offset(36, 0));
      await tester.pump();
      expect(
        find.descendant(of: preview, matching: find.byType(ShaderMask)),
        findsNothing,
      );
      await _tap(
        tester,
        find.descendant(
          of: find.byType(BadgeDetails),
          matching: find.text('Sematkan di profil'),
        ),
      );
      expect(source.equipped, isEmpty);
      await _tap(tester, find.text('Simpan'));
      expect(source.equipped, [_labor]);
    });
  }

  testWidgets('available unearned designs have no pin or manual claim action', (
    tester,
  ) async {
    final source = _Collection(calendar, [_design(date: _today)]);
    addTearDown(source.dispose);
    await _render(tester, BadgeCollectionPage(controller: source));
    expect(find.text('Available'), findsOneWidget);
    await _tap(tester, find.byType(EventBadgeCard));
    final details = find.byType(BadgeDetails);
    expect(
      find.descendant(
        of: details,
        matching: find.text('Open Nova on the day of the event.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: details, matching: find.text('Pin to profile')),
      findsNothing,
    );
    expect(
      find.descendant(of: details, matching: find.text('Claim reward')),
      findsNothing,
    );
  });
  testWidgets('one permanent design spans history and upcoming events', (
    tester,
  ) async {
    final source = _Collection(calendar, [_design(owned: true, date: _today)]);
    addTearDown(source.dispose);
    await _render(
      tester,
      BadgeCollectionPage(controller: source),
      size: const Size(820, 720),
    );
    await _tap(tester, find.text('Event badges'));
    await _tap(tester, find.text('Upcoming events'));
    expect(
      find.text(calendar.forBadge(_labor).last.name('en')),
      findsOneWidget,
    );
    expect(
      find.textContaining('May 1, 2027 · Upcoming · Design already collected'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Event history'));
    expect(find.textContaining('Jan 12, 2027 · Unlocked'), findsOneWidget);
    expect(find.textContaining('May 1, 2027'), findsNothing);
  });

  testWidgets('event art tilts on drag and settles without idle work', (
    tester,
  ) async {
    final preview = EventBadgePreview(
      entry: _design(owned: true, date: _today),
    );
    await _render(tester, Scaffold(body: Center(child: preview)), motion: true);
    final art = find.byType(EventBadgePreview);
    final gesture = await tester.startGesture(tester.getCenter(art));
    await gesture.moveBy(const Offset(42, 16));
    await tester.pump();
    final transform = tester.widget<Transform>(
      find.descendant(
        of: art,
        matching: find.byWidgetPredicate(
          (w) => w is Transform && w.child is ShaderMask,
        ),
      ),
    );
    expect(transform.transform.entry(2, 0).abs(), greaterThan(.01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: art, matching: find.byType(ShaderMask)),
      findsNothing,
    );
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'visitor sees only authorized receipts, pinned first; denial clears an open preview',
    (tester) async {
      final repo = TestProgressRepository();
      addTearDown(repo.updates.close);
      repo.data = progressData(uid: 'maya', privacy: '')
        ..['seasonal'] = [
          _receipt(calendar.forBadge(_newYear).first),
          _receipt(calendar.forBadge(_labor).first),
        ]
        ..['equippedSeasonal'] = ['nova_day_02', _labor, _labor];
      await _render(tester, _profile(repo));
      final shelf = find.byType(VisitorEventBadges);
      final art = find.descendant(of: shelf, matching: find.byType(NovaBadge));
      expect(tester.widgetList<NovaBadge>(art).map((widget) => widget.id), [
        _labor,
        _newYear,
      ]);
      await _tap(tester, art.first);
      expect(find.byType(EventBadgePreview), findsOneWidget);
      expect(find.text('Equipped'), findsOneWidget);
      await captureNova(tester, 'event-visitor');
      expect(find.text('Collected · Jan 12, 2027'), findsOneWidget);
      expect(find.text('Pin to profile'), findsNothing);
      expect(find.text('Unpin'), findsNothing);
      repo.onLoad = () async =>
          throw const NovaMemberException('permission-denied', 'private');
      repo.updates.add(1);
      await tester.pumpAndSettle();
      expect(shelf, findsNothing);
      expect(find.byType(BadgeDetails), findsNothing);
      expect(find.textContaining('Jan 12, 2027'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'viewer change never carries an open preview into a private or self profile',
    (tester) async {
      final repo = TestProgressRepository();
      final other = TestProgressRepository('other');
      final self = TestProgressRepository('maya');
      for (final source in [repo, other, self]) {
        addTearDown(source.updates.close);
        source.data = progressData(
          uid: 'maya',
          privacy: source == other ? 'nobody' : 'everyone',
        )..['seasonal'] = [_receipt(calendar.forBadge(_newYear).first)];
      }
      await _render(tester, _profile(repo));
      await _tap(
        tester,
        find.descendant(
          of: find.byType(VisitorEventBadges),
          matching: find.byType(NovaBadge),
        ),
      );
      expect(find.byType(EventBadgePreview), findsOneWidget);
      await _render(tester, _profile(other));
      expect(find.byType(VisitorEventBadges), findsNothing);
      expect(find.byType(EventBadgePreview), findsNothing);
      await _render(tester, _profile(self));
      expect(find.byType(VisitorEventBadges), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
