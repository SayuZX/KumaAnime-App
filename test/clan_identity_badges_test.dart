import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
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

  testWidgets('badges render verified, role, level, clan tag in that order', (tester) async {
    await pump(
      tester,
      const NChatIdentityBadges(verified: true, role: 'moderator', level: 7, clanTag: 'OWL'),
    );
    final x = [
      tester.getCenter(find.byType(NChatVerifiedBadge)).dx,
      tester.getCenter(find.byType(NChatRoleBadge)).dx,
      tester.getCenter(find.byType(NChatLevelBadge)).dx,
      tester.getCenter(find.byType(NChatClanTag)).dx,
    ];
    expect(x, orderedEquals([...x]..sort()));
    expect(find.text('OWL'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('missing markers leave no gaps and nothing renders when empty', (tester) async {
    await pump(tester, const NChatIdentityBadges(clanTag: 'OWL'));
    expect(find.byType(NChatVerifiedBadge), findsNothing);
    expect(find.byType(NChatLevelBadge), findsNothing);
    expect(find.byType(NChatClanTag), findsOneWidget);

    await pump(tester, const NChatIdentityBadges(role: 'guest'));
    expect(find.byType(Row), findsNothing);
    expect(NChatIdentityBadges.hasAny(role: 'guest'), isFalse);
    expect(NChatIdentityBadges.hasAny(clanTag: 'OWL'), isTrue);
  });

  testWidgets('subscription role and configured badges render together',
      (tester) async {
    await pump(
      tester,
      const NChatIdentityBadges(
        subscriberRole: 'early_access',
        subscriberBadgeIds: ['EARLY_ACCESS', 'SUPPORTER'],
      ),
    );
    expect(find.byType(NChatSubscriberBadge), findsOneWidget);
    expect(find.byType(NChatSubscriptionBenefitBadge), findsNWidgets(2));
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
