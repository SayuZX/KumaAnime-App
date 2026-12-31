import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/core/ui/ui.dart';

void main() {
  setUpAll(() {
    appTheme = AppColors.dark;
  });

  Future<void> pump(WidgetTester tester, Widget child) {
    return tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: child)),
    ));
  }

  testWidgets('verified art aligns with the name before its clan tag', (tester) async {
    await pump(
      tester,
      const NovaIdentityName(
        uid: 'member',
        verified: true,
        clanTag: 'OWL',
        child: Text('Andini'),
      ),
    );
    final name = tester.getRect(find.text('Andini'));
    final icon = find.byWidgetPredicate((widget) =>
        widget is NovaBadge && widget.verified && widget.id == 'nova_profile_verified');
    final verified = tester.getRect(icon);
    final clan = tester.getRect(find.text('OWL'));
    expect(verified.left, greaterThan(name.right));
    expect(verified.right, lessThan(clan.left));
    expect(verified.center.dy, closeTo(name.center.dy, 1));
    expect(verified.size, const Size.square(18));
  });

  testWidgets('space tags do not inherit their owner’s personal badges', (tester) async {
    await pump(
      tester,
      const NovaIdentityName(uid: null, clanTag: 'OWL', child: Text('Guild')),
    );
    expect(find.byType(NovaBadgeRow), findsNothing);
    expect(find.byType(NovaBadge), findsNothing);
    expect(find.text('OWL'), findsOneWidget);
    await pump(tester, const NovaIdentityName(uid: null, child: Text('Guild')));
    expect(find.byType(Row), findsNothing);
  });

  testWidgets('a narrow chat title prioritizes a readable name over clipped artwork', (tester) async {
    await pump(
      tester,
      const SizedBox(
        width: 36,
        child: NovaIdentityName(
          uid: 'member',
          verified: true,
          clanTag: 'OWL',
          size: 16,
          child: Text('Andini', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    expect(tester.getSize(find.text('Andini')).width, 36);
    expect(find.byType(NovaBadge), findsNothing);
    expect(find.text('OWL'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('lifetime and expiry control subscriber projections', () {
    expect(
      nchatSubscriberRoleFrom({
        'subscriptionLifetime': true,
        'subscriberRole': 'premium',
      }),
      'premium',
    );
    expect(
      nchatSubscriberBadgeIdsFrom({
        'subscriptionLifetime': true,
        'subscriptionBadgeIds': ['PREMIUM', 'PREMIUM', 'bad value'],
      }),
      ['PREMIUM'],
    );
    expect(
      nchatSubscriberRoleFrom({
        'subscriptionActiveUntil': DateTime.now().subtract(
          const Duration(minutes: 1),
        ),
        'subscriberRole': 'premium',
      }),
      isEmpty,
    );
  });
}
