import 'package:cloud_firestore/cloud_firestore.dart';

class MonetizationRead {
  static Map<String, dynamic> map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Object?> list(Object? value) => value is List ? value : const [];

  static String str(Object? value, [String fallback = '']) =>
      value is String ? value : fallback;

  static bool flag(Object? value, [bool fallback = false]) {
    if (value is bool) return value;
    if (value == 'true') return true;
    if (value == 'false') return false;
    return fallback;
  }

  static int integer(Object? value, [int fallback = 0]) {
    if (value is int) return value;
    if (value is num && value.isFinite) return value.truncate();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }

  static int nonNeg(Object? value, [int fallback = 0]) {
    final v = integer(value, fallback);
    return v < 0 ? 0 : v;
  }

  static List<String> strings(Object? value) => list(value)
      .whereType<String>()
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  static DateTime? date(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    if (value is Map) {
      final seconds = value['_seconds'] ?? value['seconds'];
      if (seconds is num) {
        return DateTime.fromMillisecondsSinceEpoch((seconds * 1000).toInt());
      }
    }
    return null;
  }
}

class RewardRule {
  final String action;
  final int orbs;
  final int referredOrbs;
  final bool enabled;
  final int minReferredAccountAgeDays;

  const RewardRule({
    required this.action,
    required this.orbs,
    required this.referredOrbs,
    required this.enabled,
    required this.minReferredAccountAgeDays,
  });

  factory RewardRule.fromMap(String action, Map<String, dynamic> m) =>
      RewardRule(
        action: action,
        orbs: MonetizationRead.nonNeg(m['orbs']),
        referredOrbs: MonetizationRead.nonNeg(m['referredOrbs']),
        enabled: MonetizationRead.flag(m['enabled'], true),
        minReferredAccountAgeDays:
            MonetizationRead.nonNeg(m['minReferredAccountAgeDays']),
      );
}

class PayoutMethod {
  final String id;
  final String label;
  final String accountLabel;
  final String pattern;

  const PayoutMethod({
    required this.id,
    required this.label,
    required this.accountLabel,
    required this.pattern,
  });

  bool accepts(String value) {
    final v = value.replaceAll(RegExp(r'\s'), '');
    if (v.length < 4 || v.length > 40) return false;
    if (pattern.isEmpty) return true;
    try {
      return RegExp(pattern).hasMatch(v);
    } catch (_) {
      return true;
    }
  }
}

class RedemptionQuote {
  final int orbs;
  final int amount;
  final String currency;

  const RedemptionQuote(
      {required this.orbs, required this.amount, required this.currency});
}

class RedemptionRules {
  final bool enabled;
  final int minOrbs;
  final int rateOrbs;
  final int rateAmount;
  final String currency;
  final int maxOpenRequests;
  final int maxPerMonth;
  final DateTime? openUntil;
  final List<PayoutMethod> methods;

  const RedemptionRules({
    required this.enabled,
    required this.minOrbs,
    required this.rateOrbs,
    required this.rateAmount,
    required this.currency,
    required this.maxOpenRequests,
    required this.maxPerMonth,
    required this.openUntil,
    required this.methods,
  });

  factory RedemptionRules.fromMap(Map<String, dynamic> m) {
    final rate = MonetizationRead.map(m['rate']);
    final rateOrbs = MonetizationRead.nonNeg(rate['orbs'], 1);
    return RedemptionRules(
      enabled: MonetizationRead.flag(m['enabled']),
      minOrbs: MonetizationRead.nonNeg(m['minOrbs']),
      rateOrbs: rateOrbs < 1 ? 1 : rateOrbs,
      rateAmount: MonetizationRead.nonNeg(rate['amount']),
      currency: MonetizationRead.str(m['currency'], 'IDR'),
      maxOpenRequests: MonetizationRead.nonNeg(m['maxOpenRequests'], 1),
      maxPerMonth: MonetizationRead.nonNeg(m['maxPerMonth']),
      openUntil: MonetizationRead.date(m['openUntil']),
      methods: MonetizationRead.list(m['methods'])
          .map(MonetizationRead.map)
          .where((e) => MonetizationRead.str(e['id']).trim().isNotEmpty)
          .map((e) => PayoutMethod(
                id: MonetizationRead.str(e['id']).trim(),
                label: MonetizationRead.str(e['label'], MonetizationRead.str(e['id'])),
                accountLabel: MonetizationRead.str(e['accountLabel']),
                pattern: MonetizationRead.str(e['pattern']),
              ))
          .toList(),
    );
  }

  RedemptionQuote quote(int requestedOrbs) {
    final units = (requestedOrbs < 0 ? 0 : requestedOrbs) ~/ rateOrbs;
    return RedemptionQuote(
      orbs: units * rateOrbs,
      amount: units * rateAmount,
      currency: currency,
    );
  }

  int get effectiveMinimum {
    final units = (minOrbs + rateOrbs - 1) ~/ rateOrbs;
    final min = units * rateOrbs;
    return min < rateOrbs ? rateOrbs : min;
  }
}

class ReferralEventConfig {
  static const String signupAction = 'signup';

  final bool enabled;
  final String eventId;
  final String title;
  final String description;
  final DateTime? startAt;
  final DateTime? endAt;
  final String shareMessage;
  final String shareLink;
  final Map<String, RewardRule> rewards;
  final int claimWindowHours;
  final int holdHours;
  final RedemptionRules redemption;

  const ReferralEventConfig({
    required this.enabled,
    required this.eventId,
    required this.title,
    required this.description,
    required this.startAt,
    required this.endAt,
    required this.shareMessage,
    required this.shareLink,
    required this.rewards,
    required this.claimWindowHours,
    required this.holdHours,
    required this.redemption,
  });

  static final ReferralEventConfig disabled =
      ReferralEventConfig.fromMap(const {});

  factory ReferralEventConfig.fromMap(Map<String, dynamic>? raw) {
    final m = raw ?? const {};
    final rewards = <String, RewardRule>{};
    MonetizationRead.map(m['rewards']).forEach((key, value) {
      final action = key.trim();
      if (!RegExp(r'^[a-z0-9_]{1,40}$').hasMatch(action)) return;
      rewards[action] = RewardRule.fromMap(action, MonetizationRead.map(value));
    });
    final eligibility = MonetizationRead.map(m['eligibility']);
    final referred = MonetizationRead.map(eligibility['referred']);
    final limits = MonetizationRead.map(m['limits']);
    final eventId = MonetizationRead.str(m['eventId'], 'default').trim();
    return ReferralEventConfig(
      enabled: MonetizationRead.flag(m['enabled']),
      eventId: eventId.isEmpty ? 'default' : eventId,
      title: MonetizationRead.str(m['title']),
      description: MonetizationRead.str(m['description']),
      startAt: MonetizationRead.date(m['startAt']),
      endAt: MonetizationRead.date(m['endAt']),
      shareMessage: MonetizationRead.str(m['shareMessage']),
      shareLink: MonetizationRead.str(m['shareLink']),
      rewards: rewards,
      claimWindowHours:
          MonetizationRead.nonNeg(referred['claimWindowHours'], 72),
      holdHours: MonetizationRead.nonNeg(limits['holdHours'], 72),
      redemption: RedemptionRules.fromMap(MonetizationRead.map(m['redemption'])),
    );
  }

  bool isActive(DateTime now) {
    if (!enabled) return false;
    if (startAt != null && now.isBefore(startAt!)) return false;
    if (endAt != null && !now.isBefore(endAt!)) return false;
    return true;
  }

  bool isRedemptionOpen(DateTime now) {
    if (!enabled || !redemption.enabled) return false;
    if (startAt != null && now.isBefore(startAt!)) return false;
    final until = redemption.openUntil ?? endAt;
    if (until != null && !now.isBefore(until)) return false;
    return true;
  }

  bool isVisible(DateTime now) => isActive(now) || isRedemptionOpen(now);

  RewardRule? get signupReward {
    final r = rewards[signupAction];
    return r != null && r.enabled ? r : null;
  }

  List<RewardRule> get activeRewards =>
      rewards.values.where((r) => r.enabled && r.orbs > 0).toList()
        ..sort((a, b) {
          if (a.action == signupAction) return -1;
          if (b.action == signupAction) return 1;
          return a.minReferredAccountAgeDays.compareTo(b.minReferredAccountAgeDays);
        });

  bool canClaim(DateTime now, DateTime? accountCreatedAt) {
    if (!isActive(now) || signupReward == null || accountCreatedAt == null) {
      return false;
    }
    return now.difference(accountCreatedAt) <= Duration(hours: claimWindowHours);
  }

  String shareText(String code) {
    final template = shareMessage.isEmpty ? '{code} {link}' : shareMessage;
    final link = shareLink.replaceAll('{code}', code);
    return template
        .replaceAll('{code}', code)
        .replaceAll('{link}', link)
        .trim();
  }
}

class OrbWallet {
  final int balance;
  final int locked;
  final int lifetimeEarned;
  final int lifetimeRedeemed;

  const OrbWallet({
    required this.balance,
    required this.locked,
    required this.lifetimeEarned,
    required this.lifetimeRedeemed,
  });

  static const empty =
      OrbWallet(balance: 0, locked: 0, lifetimeEarned: 0, lifetimeRedeemed: 0);

  factory OrbWallet.fromMap(Map<String, dynamic>? m) => m == null
      ? empty
      : OrbWallet(
          balance: MonetizationRead.integer(m['balance']),
          locked: MonetizationRead.integer(m['locked']),
          lifetimeEarned: MonetizationRead.integer(m['lifetimeEarned']),
          lifetimeRedeemed: MonetizationRead.integer(m['lifetimeRedeemed']),
        );
}

enum LedgerKind {
  referralReward('referral_reward'),
  referredBonus('referred_bonus'),
  redemptionHold('redemption_hold'),
  redemptionRelease('redemption_release'),
  redemptionPaid('redemption_paid'),
  adminAdjustment('admin_adjustment'),
  unknown('unknown');

  final String wire;
  const LedgerKind(this.wire);

  static LedgerKind parse(String value) => LedgerKind.values
      .firstWhere((k) => k.wire == value, orElse: () => LedgerKind.unknown);
}

class LedgerEntry {
  final String id;
  final LedgerKind kind;
  final int amount;
  final int lockedDelta;
  final int balanceAfter;
  final String refType;
  final String refId;
  final String note;
  final DateTime? createdAt;

  const LedgerEntry({
    required this.id,
    required this.kind,
    required this.amount,
    required this.lockedDelta,
    required this.balanceAfter,
    required this.refType,
    required this.refId,
    required this.note,
    required this.createdAt,
  });

  factory LedgerEntry.fromMap(String id, Map<String, dynamic> m) => LedgerEntry(
        id: id,
        kind: LedgerKind.parse(MonetizationRead.str(m['kind'])),
        amount: MonetizationRead.integer(m['amount']),
        lockedDelta: MonetizationRead.integer(m['lockedDelta']),
        balanceAfter: MonetizationRead.integer(m['balanceAfter']),
        refType: MonetizationRead.str(m['refType']),
        refId: MonetizationRead.str(m['refId']),
        note: MonetizationRead.str(m['note']),
        createdAt: MonetizationRead.date(m['createdAt']),
      );
}

enum ReferralStatus {
  pending('pending'),
  flagged('flagged'),
  approved('approved'),
  rejected('rejected'),
  unknown('unknown');

  final String wire;
  const ReferralStatus(this.wire);

  static ReferralStatus parse(String value) => ReferralStatus.values
      .firstWhere((s) => s.wire == value, orElse: () => ReferralStatus.unknown);

  bool get awaiting => this == pending || this == flagged;
}

class StatusChange {
  final String status;
  final String actorType;
  final List<String> reasons;
  final String note;
  final DateTime? at;

  const StatusChange({
    required this.status,
    required this.actorType,
    required this.reasons,
    required this.note,
    required this.at,
  });

  static List<StatusChange> listFrom(Object? raw) => MonetizationRead.list(raw)
      .map(MonetizationRead.map)
      .map((m) => StatusChange(
            status: MonetizationRead.str(m['status']),
            actorType: MonetizationRead.str(m['actorType']),
            reasons: MonetizationRead.strings(m['reasons']),
            note: MonetizationRead.str(m['note']),
            at: MonetizationRead.date(m['at']),
          ))
      .toList();
}

class ReferralRecord {
  final String id;
  final String eventId;
  final String action;
  final String code;
  final String referrerUid;
  final String referredUid;
  final int orbs;
  final ReferralStatus status;
  final List<String> flags;
  final List<String> reasons;
  final String waitReason;
  final String deviceModel;
  final bool? devicePhysical;
  final DateTime? createdAt;
  final DateTime? eligibleAt;
  final List<StatusChange> history;

  const ReferralRecord({
    required this.id,
    required this.eventId,
    required this.action,
    required this.code,
    required this.referrerUid,
    required this.referredUid,
    required this.orbs,
    required this.status,
    required this.flags,
    required this.reasons,
    required this.waitReason,
    required this.deviceModel,
    required this.devicePhysical,
    required this.createdAt,
    required this.eligibleAt,
    required this.history,
  });

  factory ReferralRecord.fromMap(String id, Map<String, dynamic> m) =>
      ReferralRecord(
        id: id,
        eventId: MonetizationRead.str(m['eventId']),
        action: MonetizationRead.str(m['action']),
        code: MonetizationRead.str(m['code']),
        referrerUid: MonetizationRead.str(m['referrerUid']),
        referredUid: MonetizationRead.str(m['referredUid']),
        orbs: MonetizationRead.nonNeg(m['orbs']),
        status: ReferralStatus.parse(MonetizationRead.str(m['status'])),
        flags: MonetizationRead.strings(m['flags']),
        reasons: MonetizationRead.strings(m['reasons']),
        waitReason: MonetizationRead.str(m['waitReason']),
        deviceModel: MonetizationRead.str(m['deviceModel']),
        devicePhysical: m['devicePhysical'] is bool ? m['devicePhysical'] as bool : null,
        createdAt: MonetizationRead.date(m['createdAt']),
        eligibleAt: MonetizationRead.date(m['eligibleAt']),
        history: StatusChange.listFrom(m['history']),
      );
}

enum RedemptionStatus {
  pendingReview('pending_review'),
  approved('approved'),
  rejected('rejected'),
  paid('paid'),
  cancelled('cancelled'),
  unknown('unknown');

  final String wire;
  const RedemptionStatus(this.wire);

  static RedemptionStatus parse(String value) => RedemptionStatus.values
      .firstWhere((s) => s.wire == value, orElse: () => RedemptionStatus.unknown);

  bool get open => this == pendingReview || this == approved;
}

class RedemptionRecord {
  final String id;
  final String uid;
  final int orbs;
  final int amount;
  final String currency;
  final String methodLabel;
  final String accountNumberMasked;
  final RedemptionStatus status;
  final List<String> flags;
  final String reviewNote;
  final String payoutReference;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<StatusChange> history;

  const RedemptionRecord({
    required this.id,
    required this.uid,
    required this.orbs,
    required this.amount,
    required this.currency,
    required this.methodLabel,
    required this.accountNumberMasked,
    required this.status,
    required this.flags,
    required this.reviewNote,
    required this.payoutReference,
    required this.createdAt,
    required this.updatedAt,
    required this.history,
  });

  factory RedemptionRecord.fromMap(String id, Map<String, dynamic> m) =>
      RedemptionRecord(
        id: id,
        uid: MonetizationRead.str(m['uid']),
        orbs: MonetizationRead.nonNeg(m['orbs']),
        amount: MonetizationRead.nonNeg(m['amount']),
        currency: MonetizationRead.str(m['currency'], 'IDR'),
        methodLabel: MonetizationRead.str(m['methodLabel']),
        accountNumberMasked: MonetizationRead.str(m['accountNumberMasked']),
        status: RedemptionStatus.parse(MonetizationRead.str(m['status'])),
        flags: MonetizationRead.strings(m['flags']),
        reviewNote: MonetizationRead.str(m['reviewNote']),
        payoutReference: MonetizationRead.str(m['payoutReference']),
        createdAt: MonetizationRead.date(m['createdAt']),
        updatedAt: MonetizationRead.date(m['updatedAt']),
        history: StatusChange.listFrom(m['history']),
      );
}

class ReferralProfile {
  final String code;
  final String referredBy;
  final int approvedCount;
  final int claimCount;
  final int orbsEarned;
  final bool blocked;

  const ReferralProfile({
    required this.code,
    required this.referredBy,
    required this.approvedCount,
    required this.claimCount,
    required this.orbsEarned,
    required this.blocked,
  });

  static const empty = ReferralProfile(
      code: '', referredBy: '', approvedCount: 0, claimCount: 0, orbsEarned: 0, blocked: false);

  factory ReferralProfile.fromMap(Map<String, dynamic>? m) => m == null
      ? empty
      : ReferralProfile(
          code: MonetizationRead.str(m['code']),
          referredBy: MonetizationRead.str(m['referredBy']),
          approvedCount: MonetizationRead.nonNeg(m['approvedCount']),
          claimCount: MonetizationRead.nonNeg(m['claimCount']),
          orbsEarned: MonetizationRead.nonNeg(m['orbsEarned']),
          blocked: MonetizationRead.flag(m['blocked']),
        );
}

class ReferralState {
  final OrbWallet wallet;
  final ReferralProfile profile;
  final List<ReferralRecord> referrals;
  final List<LedgerEntry> ledger;
  final List<RedemptionRecord> redemptions;

  const ReferralState({
    required this.wallet,
    required this.profile,
    required this.referrals,
    required this.ledger,
    required this.redemptions,
  });

  factory ReferralState.fromMap(Map<String, dynamic> m) => ReferralState(
        wallet: OrbWallet.fromMap(MonetizationRead.map(m['wallet'])),
        profile: ReferralProfile.fromMap(MonetizationRead.map(m['profile'])),
        referrals: MonetizationRead.list(m['referrals'])
            .map(MonetizationRead.map)
            .map((e) => ReferralRecord.fromMap(MonetizationRead.str(e['id']), e))
            .toList(),
        ledger: MonetizationRead.list(m['ledger'])
            .map(MonetizationRead.map)
            .map((e) => LedgerEntry.fromMap(MonetizationRead.str(e['entryId']), e))
            .toList(),
        redemptions: MonetizationRead.list(m['redemptions'])
            .map(MonetizationRead.map)
            .map((e) => RedemptionRecord.fromMap(MonetizationRead.str(e['id']), e))
            .toList(),
      );
}
