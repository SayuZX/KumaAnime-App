import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/controllers/badge_controller.dart';
import 'package:kumaanime/features/badges/data/badge_registry.dart';
import 'package:kumaanime/features/badges/domain/badge_models.dart';
import 'package:kumaanime/features/badges/presentation/badge_collection_page.dart';
import 'package:kumaanime/features/badges/presentation/badge_query.dart';
import 'package:kumaanime/features/badges/widgets/nova_badge_card.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _first = BadgeEntry(
  id: 'nova_first_light', group: 'achievement',
  asset: 'assets/nova_badges_v2/nova_first_light.webp',
  nameEn: 'Nova First Light', nameId: 'Nova Cahaya Pertama',
  requirementEn: 'Verify your account', requirementId: 'Verifikasi akunmu',
  owned: true, obtainedAt: 1735689600000, progress: 1,
);
const _diamond = BadgeEntry(
  id: 'nova_achievements_diamond', group: 'achievements',
  asset: 'assets/nova_badges/nova_achievements_diamond.webp',
  nameEn: 'Diamond', nameId: 'Berlian', rarity: 'mythic',
  owned: true, obtainedAt: 1735776000000,
);
const _rank = BadgeEntry(
  id: 'nova_diamond', group: 'rank',
  asset: 'assets/nova_badges_v2/nova_diamond.webp',
  nameEn: 'Nova Diamond', nameId: 'Nova Berlian', rarity: 'rare',
  requirementEn: 'Earn 7,500 XP', requirementId: 'Dapatkan 7.500 XP',
  progress: 6000, target: 7500,
);
const _movie = BadgeEntry(
  id: 'nova_double_feature', group: 'achievement',
  asset: 'assets/nova_badges_v2/nova_double_feature.webp',
  nameEn: 'Nova Double Feature', nameId: 'Nova Dua Film',
  progress: 1, target: 2, seasonal: true, limited: true,
);
const _inventory = [_first, _diamond, _rank, _movie];
const _now = 1735862400000;

BadgeEvent _event({bool claimed = false, bool eligible = true, int end = _now + 60000}) => BadgeEvent(
  id: 'journey', key: 'journey:2025', kind: 'daily',
  titleEn: 'Nova First Journey', titleId: 'Perjalanan Pertama Nova',
  descriptionEn: 'Verify your account', descriptionId: 'Verifikasi akunmu',
  banner: _first.asset, start: _now - 1000, end: end,
  target: 1, progress: eligible ? 1 : 0, eligible: eligible && !claimed,
  claimedAt: claimed ? _now : null, xp: 30, badgeIds: [_first.id],
  history: [if (claimed) (at: _now, xp: 30, badgeIds: [_first.id])],
);

class _Collection extends BadgeController {
  @override
  String? owner = 'member';
  @override
  int now = _now;
  @override
  List<BadgeEntry> inventory = _inventory;
  @override
  List<String> equipped = [_first.id, _diamond.id];
  @override
  List<BadgeEvent> events = [_event()];
  @override
  List<BadgeEvent> missions = [_event(eligible: false)];
  @override
  int get xp => 6000;
  @override
  int get level => 7;
  @override
  int get rank => 3;
  @override
  int get seasonXp => 150;
  @override
  List<BadgeRankHistory> get seasonHistory => const [(at: _now, rank: 0, xp: 150, seasonId: 'S25')];
  @override
  BadgeEntry? entry(String id) => inventory.where((item) => item.id == id).firstOrNull ?? super.entry(id);
  final claims = <String>[];
  @override
  Future<void> refresh() => Future.value();
  @override
  Future<void> equip(List<String> ids) async {
    equipped = List.of(ids);
    notifyListeners();
  }
  @override
  Future<void> claim(String key) async {
    claims.add(key);
    events = [_event(claimed: true)];
    notifyListeners();
  }
}

Future<void> _render(WidgetTester tester, _Collection data, {
  Size size = const Size(375, 812), double scale = 1,
  bool events = false, bool missions = false, bool dark = true, String language = 'en',
}) async {
  final theme = appTheme;
  final settings = currentUserSettings;
  addTearDown(() {
    tester.view.reset();
    currentUserSettings = settings;
    appTheme = theme;
    data.dispose();
  });
  appTheme = dark ? AppColors.dark : AppColors.light;
  currentUserSettings = SettingsModal(darkMode: dark, reduceMotion: true);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.build(appTheme),
    locale: Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: true),
      child: child!,
    ),
    home: BadgeCollectionPage(controller: data, showEvents: events, showMissions: missions),
  ));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => BadgeRegistry.instance.load());

  test('search, eligibility groups and ranking keep same-name cosmetics distinct', () {
    List<String> ids({BadgeCategory category = BadgeCategory.all, String text = '', String rarity = '', BadgeOrder order = BadgeOrder.catalog}) =>
        queryBadges(_inventory, locale: 'id_ID', equipped: [_diamond.id, _first.id], category: category, search: text, rarity: rarity, order: order).map((entry) => entry.id).toList();
    expect(ids(text: '  BERLIAN '), [_diamond.id, _rank.id]);
    expect(ids(category: BadgeCategory.achievements, text: 'berlian'), [_diamond.id]);
    expect(ids(category: BadgeCategory.rank, text: '7.500'), [_rank.id]);
    expect(ids(category: BadgeCategory.equipped), [_diamond.id, _first.id]);
    expect(ids(category: BadgeCategory.unlocked, order: BadgeOrder.newest), [_diamond.id, _first.id]);
    expect(ids(category: BadgeCategory.locked, order: BadgeOrder.progress), [_rank.id, _movie.id]);
    expect(ids(category: BadgeCategory.entertainment), [_movie.id]);
    expect(ids(category: BadgeCategory.seasonal), [_movie.id]);
    expect(ids(rarity: 'mythic'), [_diamond.id]);
    expect(ids(order: BadgeOrder.rarity).take(2), [_diamond.id, _rank.id]);
  });

  testWidgets('a drag remains a draft until saved and a locked badge cannot be equipped', (tester) async {
    final data = _Collection();
    await _render(tester, data);
    final from = find.byKey(ValueKey('featured-${_first.id}'));
    final to = find.byKey(ValueKey('featured-${_diamond.id}'));
    final gesture = await tester.startGesture(tester.getCenter(from));
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(to));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(data.equipped, [_first.id, _diamond.id]);
    await _tap(tester, find.text('Save'));
    expect(data.equipped, [_diamond.id, _first.id]);
    await _tap(tester, find.byKey(ValueKey(_rank.id)));
    expect(find.text('Earn 7,500 XP'), findsOneWidget);
    expect(find.text('Pin to profile'), findsNothing);
  });

  testWidgets('five featured badges require removal before a new one can be added', (tester) async {
    final data = _Collection();
    data.inventory = [
      for (final item in BadgeRegistry.instance.entries.take(6))
        BadgeEntry(id: item.id, group: item.group, asset: item.asset, nameEn: item.nameEn, nameId: item.nameId, owned: true),
    ];
    data.equipped = data.inventory.take(5).map((entry) => entry.id).toList();
    await _render(tester, data);
    await _tap(tester, find.byKey(ValueKey(data.inventory.last.id)));
    expect(find.text('Remove a featured badge to make room.'), findsOneWidget);
    expect(find.text('Pin to profile'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(ValueKey('featured-${data.inventory.first.id}')));
    await _tap(tester, find.text('Unpin'));
    await _tap(tester, find.byKey(ValueKey(data.inventory.last.id)));
    await _tap(tester, find.text('Pin to profile'));
    await _tap(tester, find.text('Save'));
    expect(data.equipped, data.inventory.skip(1).map((entry) => entry.id));
  });

  testWidgets('event claims use the period key and server receipts, not duplicate local rewards', (tester) async {
    final data = _Collection();
    await _render(tester, data, events: true);
    expect(find.text('Ends in 00:01:00'), findsOneWidget);
    await _tap(tester, find.text('Claim reward'));
    expect(data.claims, ['journey:2025']);
    expect(find.text('Claim reward'), findsNothing);
    await _tap(tester, find.text('Claim history'));
    expect(find.text('+30 XP'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('expired events become unclaimable without another server notification', (tester) async {
    final data = _Collection();
    await _render(tester, data, events: true);
    data.now += 60000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ended'), findsOneWidget);
    expect(find.text('Claim reward'), findsNothing);
    expect(data.claims, isEmpty);
  });

  testWidgets('mission eligibility and seasonal rank use separate server values', (tester) async {
    final data = _Collection();
    await _render(tester, data, size: const Size(1024, 768), missions: true);
    expect(find.text('Daily'), findsOneWidget);
    await _tap(tester, find.text('Claim reward'));
    expect(data.claims, isEmpty);
    await _tap(tester, find.text('Rank'));
    expect(find.text('1,500 XP to Nova Diamond'), findsOneWidget);
    await _tap(tester, find.descendant(
      of: find.byType(FluentSegmented<bool>),
      matching: find.text('Season rank'),
    ));
    expect(find.text('350 XP to Nova Silver'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('S25'), 240,
      scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
    );
    expect(find.textContaining('S25'), findsOneWidget);
  });

  for (final size in [const Size(375, 812), const Size(812, 375)]) {
    testWidgets('Indonesian search and empty recovery at large text $size', (tester) async {
      await _render(tester, _Collection(), size: size, language: 'id', scale: 2, dark: false);
      final field = find.byType(TextField);
      await tester.ensureVisible(field);
      await tester.enterText(field, 'tidak cocok');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Hapus filter'));
      await tester.enterText(field, 'verifikasi');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(ValueKey(_first.id)), 120,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      expect(find.byType(NovaBadgeCard), findsOneWidget);
      await _tap(tester, find.byKey(ValueKey(_first.id)));
      expect(find.text('Verifikasi akunmu'), findsOneWidget);
    });
  }
}
