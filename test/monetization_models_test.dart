import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';

void main() {
  final now = DateTime.utc(2026, 9, 13, 12);

  Map<String, dynamic> eventDoc({bool enabled = true}) => {
        'enabled': enabled,
        'eventId': 'promo',
        'startAt': now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
        'endAt': '2026-09-20T00:00:00Z',
        'shareMessage': 'Use {code} at {link}',
        'shareLink': 'https://example.test',
        'rewards': {
          'signup': {'orbs': 100},
          'retained_7d': {'orbs': 50, 'minReferredAccountAgeDays': 7},
          'Bad Key': {'orbs': 10},
          'disabled_one': {'orbs': 5, 'enabled': false},
        },
        'eligibility': {
          'referred': {'claimWindowHours': 48},
        },
        'limits': {'holdHours': 24},
        'redemption': {
          'enabled': true,
          'minOrbs': 450,
          'rate': {'orbs': 100, 'amount': 1000},
          'currency': 'IDR',
          'openUntil': '2026-09-25T00:00:00Z',
          'methods': [
            {'id': 'dana', 'label': 'DANA', 'pattern': r'^08[0-9]{8,12}$'},
            {'label': 'no id'},
          ],
        },
      };

  group('ReferralEventConfig', () {
    test('missing document is disabled and hidden', () {
      final config = ReferralEventConfig.fromMap(null);
      expect(config.enabled, isFalse);
      expect(config.isVisible(now), isFalse);
      expect(config.redemption.rateOrbs, 1);
    });

    test('parses timestamps, ISO dates and filters invalid rewards', () {
      final config = ReferralEventConfig.fromMap(eventDoc());
      expect(config.isActive(now), isTrue);
      expect(config.rewards.keys, containsAll(['signup', 'retained_7d', 'disabled_one']));
      expect(config.rewards.containsKey('Bad Key'), isFalse);
      expect(config.activeRewards.first.action, 'signup');
      expect(config.redemption.methods.map((m) => m.id), ['dana']);
    });

    test('visibility follows the event window and redemption grace period', () {
      final config = ReferralEventConfig.fromMap(eventDoc());
      final afterEnd = DateTime.utc(2026, 9, 22);
      expect(config.isActive(afterEnd), isFalse);
      expect(config.isRedemptionOpen(afterEnd), isTrue);
      expect(config.isVisible(afterEnd), isTrue);
      expect(config.isVisible(DateTime.utc(2026, 9, 26)), isFalse);
      expect(ReferralEventConfig.fromMap(eventDoc(enabled: false)).isVisible(now), isFalse);
    });

    test('claim window is measured from account creation', () {
      final config = ReferralEventConfig.fromMap(eventDoc());
      expect(config.canClaim(now, now.subtract(const Duration(hours: 47))), isTrue);
      expect(config.canClaim(now, now.subtract(const Duration(hours: 49))), isFalse);
      expect(config.canClaim(now, null), isFalse);
    });

    test('share text fills the template', () {
      final config = ReferralEventConfig.fromMap(eventDoc());
      expect(config.shareText('ABCD2345'), 'Use ABCD2345 at https://example.test');
    });
  });

  group('RedemptionRules', () {
    test('quotes round down to the configured rate', () {
      final rules = ReferralEventConfig.fromMap(eventDoc()).redemption;
      final quote = rules.quote(780);
      expect(quote.orbs, 700);
      expect(quote.amount, 7000);
      expect(rules.effectiveMinimum, 500);
    });

    test('payout method pattern validation', () {
      final method = ReferralEventConfig.fromMap(eventDoc()).redemption.methods.first;
      expect(method.accepts('0812 3456 7890'), isTrue);
      expect(method.accepts('12345'), isFalse);
      const open = PayoutMethod(id: 'bank', label: 'Bank', accountLabel: '', pattern: '[');
      expect(open.accepts('BCA 1234567'), isTrue);
    });
  });

  group('Records', () {
    test('statuses parse defensively', () {
      expect(ReferralStatus.parse('flagged').awaiting, isTrue);
      expect(ReferralStatus.parse('nope'), ReferralStatus.unknown);
      expect(RedemptionStatus.parse('pending_review').open, isTrue);
      expect(RedemptionStatus.parse('paid').open, isFalse);
      expect(PaymentStatus.parse('pending').terminal, isFalse);
      expect(PaymentStatus.parse('expired').terminal, isTrue);
    });

    test('ledger entry and wallet tolerate missing fields', () {
      final entry = LedgerEntry.fromMap('x', {'kind': 'redemption_hold', 'amount': -500.0});
      expect(entry.kind, LedgerKind.redemptionHold);
      expect(entry.amount, -500);
      expect(OrbWallet.fromMap(null).balance, 0);
    });

    test('referral code normalization', () {
      expect(ReferralService.normalizeCode(' abcd-2345 '), 'ABCD2345');
      expect(ReferralService.normalizeCode('ab'), isNull);
      expect(ReferralService.normalizeCode('ABC!2345'), isNull);
    });
  });

  group('SubscriptionCatalog', () {
    test('drops invalid and inactive tiers and sorts by sort order', () {
      final catalog = SubscriptionCatalog.fromMap({
        'tiers': [
          {'id': 'gold', 'name': 'Gold', 'price': 40000, 'sort': 2},
          {'id': 'free', 'price': 0},
          {'id': 'old', 'price': 1000, 'active': false},
          {'id': 'silver', 'name': 'Silver', 'price': 15000, 'sort': 1, 'benefits': ['A', 3]},
        ],
      });
      expect(catalog.tiers.map((t) => t.id), ['silver', 'gold']);
      expect(catalog.tiers.first.benefits, ['A']);
    });

    test('empty catalog is reported as empty', () {
      expect(SubscriptionCatalog.fromMap(null).isEmpty, isTrue);
    });

    test('historic donations are account metadata, not a purchasable catalog', () {
      final catalog = SubscriptionCatalog.fromMap({
        'donation': {'enabled': true, 'minAmount': 5000},
      });
      expect(catalog.isEmpty, isTrue);
      final member = Entitlement.fromMap({
        'supporter': true,
        'totalDonated': 75000,
      }, serverTime: now);
      expect(member.supporter, isTrue);
      expect(member.totalDonated, 75000);
      expect(member.active, isFalse);
    });

    test('only server-approved grants remain active until server expiry', () {
      Entitlement grant(Map<String, dynamic> fields) => Entitlement.fromMap(
            {'tierId': 'gold', ...fields},
            serverTime: now,
          );
      final future = now.add(const Duration(days: 3)).millisecondsSinceEpoch;
      expect(grant({'activeUntil': future}).active, isFalse);
      expect(grant({'active': false, 'lifetime': true}).active, isFalse);
      expect(grant({'active': true, 'activeUntil': future}).active, isTrue);
      expect(grant({'active': true, 'activeUntil': now.millisecondsSinceEpoch}).active, isFalse);
      expect(grant({'active': true, 'lifetime': true}).active, isTrue);
    });
  });

  group('Subscription access', () {
    List<String> list(String raw) => RemoteFlags.parseStringList(raw);

    test('flag off hides the page for regular users', () {
      final state = SubscriptionAccessState.evaluate(
        enabled: false,
        testerIds: list('["tester-uid"]'),
        testerRoles: list('["founder"]'),
        uid: 'someone',
        email: 'a@b.c',
        role: 'member',
        signedIn: true,
      );
      expect(state.visible, isFalse);
    });

    test('testers match by uid, email or role', () {
      bool visibleFor({String uid = 'x', String? email, String role = 'member'}) =>
          SubscriptionAccessState.evaluate(
            enabled: false,
            testerIds: list('["tester-uid", "Me@Mail.com"]'),
            testerRoles: list('founder'),
            uid: uid,
            email: email,
            role: role,
            signedIn: true,
          ).visible;
      expect(visibleFor(uid: 'tester-uid'), isTrue);
      expect(visibleFor(uid: 'TESTER-UID'), isFalse);
      expect(visibleFor(email: 'me@mail.com'), isTrue);
      expect(visibleFor(role: 'founder'), isTrue);
      expect(visibleFor(), isFalse);
    });

    test('flag on shows it to every signed-in user but never to guests', () {
      final signedIn = SubscriptionAccessState.evaluate(
          enabled: true, testerIds: const [], testerRoles: const [], uid: 'u', email: null, role: 'member', signedIn: true);
      final guest = SubscriptionAccessState.evaluate(
          enabled: true, testerIds: const [], testerRoles: const [], uid: 'u', email: null, role: 'guest', signedIn: false);
      expect(signedIn.visible, isTrue);
      expect(signedIn.tester, isFalse);
      expect(guest.visible, isFalse);
    });

    test('remote config lists accept JSON or comma separated values', () {
      expect(list('["a", " b ", 3]'), ['a', 'b']);
      expect(list('a, b,,c'), ['a', 'b', 'c']);
      expect(list(''), isEmpty);
    });
  });
}
