import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class _Session extends BadgeController {
  final rowIds = ValueNotifier<List<String>>(const []);
  final receipts = <List<String>>[];
  bool offline = false;

  @override
  String? owner = 'one';
  @override
  List<String> fresh = const [];
  @override
  int rank = 0;
  @override
  String? error;
  @override
  List<BadgeEntry> get inventory => BadgeRegistry.instance.entries.toList();

  @override
  BadgeEntry? entry(String id) {
    final art = super.entry(id);
    if (art == null || art.group != 'rank') return art;
    final earned = BadgeRegistry.rankIds.indexOf(id) <= rank;
    return BadgeEntry(
      id: id,
      group: art.group,
      asset: art.asset,
      nameEn: art.nameEn,
      nameId: art.nameId,
      owned: true,
      source: earned ? 'rank' : 'admin',
    );
  }

  @override
  ValueNotifier<List<String>> watchRow(String uid) => rowIds;

  void publish() => notifyListeners();

  @override
  Future<void> acknowledge(List<String> ids) async {
    receipts.add(ids);
    if (offline) {
      error = 'unavailable';
      publish();
      throw const NovaMemberException('unavailable', 'offline');
    }
    fresh = fresh.where((id) => !ids.contains(id)).toList();
    publish();
  }

  @override
  void dispose() {
    rowIds.dispose();
    super.dispose();
  }
}

Future<void> _mount(
  WidgetTester tester,
  Widget body, {
  String locale = 'en',
  bool reduce = false,
  double scale = 1,
  Size size = const Size(375, 812),
  _Session? session,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: Locale(locale),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.build(reduce ? AppColors.dark : AppColors.light),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: reduce,
        padding: const EdgeInsets.only(top: 52),
        textScaler: TextScaler.linear(scale),
      ),
      child: session == null
          ? child!
          : NovaBadgeUnlock(controller: session, child: child!),
    ),
    home: Scaffold(body: Center(child: body)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BadgeRegistry.instance.load);

  testWidgets('rank and achievement art stay distinct, named and still', (tester) async {
    await _mount(
      tester,
      const Row(mainAxisSize: MainAxisSize.min, children: [
        NovaRankBadge(rank: 4),
        NovaBadge(id: 'nova_achievements_diamond'),
        NovaRankBadge(rank: 8),
        NovaBadge(id: 'nova_achievements_legend'),
        NovaRankBadge(rank: 10),
      ]),
      locale: 'id',
    );
    final images = tester.widgetList<Image>(find.byType(Image));
    expect(images.map((image) => image.semanticLabel), [
      'Lencana: Nova Berlian', 'Lencana: Berlian',
      'Lencana: Nova Legenda', 'Lencana: Legenda',
    ]);
    expect(images.map((image) => (image.image as ExactAssetImage).assetName), [
      'assets/nova_badges_v2/nova_diamond.webp',
      'assets/nova_badges/nova_achievements_diamond.webp',
      'assets/nova_badges_v2/nova_legend.webp',
      'assets/nova_badges/nova_achievements_legend.webp',
    ]);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('bounded chat bubbles fit whole badges and remove empty space', (tester) async {
    final session = _Session();
    addTearDown(session.dispose);
    const verified = 'nova_profile_verified';
    session.rowIds.value = const ['nova_nchat_bunny', verified, 'nova_legend'];
    Widget strip(double width, {bool verified = true}) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: IntrinsicWidth(
        child: NovaBadgeRow(uid: 'one', verified: verified, controller: session),
      ),
    );
    await _mount(tester, strip(42));
    expect(tester.getSize(find.byType(NovaBadgeRow)), const Size(42, 20));
    expect(tester.widgetList<Image>(find.byType(Image)).map((i) => i.semanticLabel),
        ['Verified', 'Badge: Bunny']);
    await _mount(tester, strip(19));
    expect(find.byType(Image), findsNothing);
    session.rowIds.value = const [
      'nova_nchat_bunny', 'nova_screen_kitsune', 'nova_legend',
      'nova_profile_creator', 'nova_god',
    ];
    await _mount(tester, strip(130));
    expect(tester.getSize(find.byType(NovaBadgeRow)), const Size(130, 20));
    expect(find.byType(Image), findsNWidgets(6));
    session.rowIds.value = const ['nova_nchat_bunny', verified, 'nova_legend'];
    await _mount(tester, strip(112, verified: false));
    expect(tester.widgetList<Image>(find.byType(Image)).map((i) => i.semanticLabel),
        ['Badge: Bunny', 'Badge: Verified', 'Badge: Nova Legend']);
    session.rowIds.value = const [];
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(NovaBadgeRow)), Size.zero);
  });

  testWidgets('preview tilts on drag then returns to rest without idle frames', (tester) async {
    const preview = NovaBadgePreview(id: 'nova_god');
    final badge = find.byType(NovaBadgePreview);
    final shine = find.descendant(of: badge, matching: find.byType(ShaderMask));
    await _mount(tester, preview, size: const Size(812, 375));
    expect(shine, findsNothing);
    final gesture = await tester.startGesture(tester.getCenter(badge));
    await gesture.moveBy(const Offset(32, 12));
    await tester.pump();
    expect(shine, findsOneWidget);
    final transform = tester.widget<Transform>(find.descendant(
      of: badge,
      matching: find.byWidgetPredicate(
        (widget) => widget is Transform && widget.child is ShaderMask,
      ),
    ));
    expect(transform.transform.entry(2, 0).abs(), greaterThan(.01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(shine, findsNothing);
    await tester.tap(badge);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shine, findsOneWidget);
    await tester.pumpAndSettle();
    expect(shine, findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await _mount(tester, preview, reduce: true);
    await tester.drag(badge, const Offset(32, 0));
    await tester.pump();
    expect(shine, findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('each national day unlock has a separate capsule and receipt', (tester) async {
    final session = _Session()..fresh = ['nova_day_02', 'nova_day_82'];
    addTearDown(session.dispose);
    await _mount(tester, const SizedBox.shrink(), session: session);
    for (final id in ['nova_day_02', 'nova_day_82']) {
      expect(find.text('Badge unlocked'), findsOneWidget);
      expect(find.text(session.entry(id)!.name('en')), findsOneWidget);
      await tester.tap(find.text('Badge unlocked'));
      await tester.pumpAndSettle();
      expect(session.receipts.last, [id]);
    }
    expect(session.fresh, isEmpty);
    expect(find.text('Badge unlocked'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rank promotion precedes grouped unlocks; no cross-account ack', (tester) async {
    final session = _Session()..rank = 2;
    addTearDown(session.dispose);
    final feedback = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          feedback.add(call.arguments as String);
        }
        return null;
      },
    );
    await _mount(tester, const SizedBox.shrink(), session: session);
    expect(find.text('Rank up'), findsNothing);
    session
      ..rank = 3
      ..fresh = const ['nova_nchat_bunny', 'nova_screen_kitsune']
      ..publish();
    await tester.pumpAndSettle();
    expect(find.text('Nova Platinum'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Rank up')).dy, greaterThan(52));
    expect(feedback, ['HapticFeedbackType.successNotification']);
    await tester.tap(find.text('Rank up'));
    await tester.pumpAndSettle();
    expect(find.text('2 badges unlocked'), findsOneWidget);
    expect(find.text('Bunny, Kitsune'), findsOneWidget);
    session.publish();
    await tester.pumpAndSettle();
    expect(session.receipts, isEmpty);
    session
      ..owner = 'two'
      ..rank = 0
      ..fresh = const []
      ..publish();
    await tester.pumpAndSettle();
    expect(find.text('Bunny, Kitsune'), findsNothing);
    await tester.pump(const Duration(seconds: 6));
    expect(session.receipts, isEmpty);
  });

  testWidgets('an offline promotion waits for foreground display before ack', (tester) async {
    const ids = ['nova_silver', 'nova_gold'];
    final session = _Session()
      ..rank = 2
      ..fresh = ids;
    addTearDown(session.dispose);
    await _mount(tester, const SizedBox.shrink(), session: session);
    expect(find.text('Rank up'), findsOneWidget);
    expect(find.text('Nova Gold'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 6));
    expect(session.receipts, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(session.receipts, [ids]);
    expect(find.text('Rank up'), findsNothing);
  });

  testWidgets('reduced motion and offline ack do not replay a dismissed unlock', (tester) async {
    const ids = ['nova_god'];
    final session = _Session()
      ..fresh = ids
      ..offline = true;
    addTearDown(session.dispose);
    await _mount(tester, const SizedBox.shrink(), session: session,
        reduce: true, locale: 'id', scale: 2);
    expect(find.text('Lencana terbuka'), findsOneWidget);
    expect(find.text('Nova Dewa'), findsOneWidget);
    expect(find.text('Naik pangkat'), findsNothing);
    expect(find.byType(ShaderMask), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(session.receipts, [ids]);
    expect(find.text('Nova Dewa'), findsNothing);
    session
      ..offline = false
      ..error = null
      ..publish();
    await tester.pumpAndSettle();
    expect(session.receipts, [ids, ids]);
    expect(session.fresh, isEmpty);
    expect(find.text('Nova Dewa'), findsNothing);
  });
}
