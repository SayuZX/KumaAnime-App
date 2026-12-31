import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';

class BillingDistribution {
  final bool android;
  final bool direct;

  const BillingDistribution({required this.android, required this.direct});

  static BillingDistribution get current => BillingDistribution(
    android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
    direct: const bool.fromEnvironment(
      'NOVA_DIRECT_BILLING',
      defaultValue: true,
    ),
  );

  bool allows(String gateway, String method) =>
      android && direct && gateway == 'axiom' && method == 'qris';
}

class TierGrants {
  final int? watchQuotaLimit;
  final int watchQuotaBonus;
  final String subscriberRole;
  final List<String> badgeIds;
  final List<String> featureIds;

  const TierGrants({
    this.watchQuotaLimit,
    this.watchQuotaBonus = 0,
    this.subscriberRole = '',
    this.badgeIds = const [],
    this.featureIds = const [],
  });

  factory TierGrants.fromMap(Map<String, dynamic> m) {
    final limit = MonetizationRead.integer(m['watchQuotaLimit'], -1);
    return TierGrants(
      watchQuotaLimit: limit < 0 ? null : limit,
      watchQuotaBonus: MonetizationRead.nonNeg(m['watchQuotaBonus']),
      subscriberRole: MonetizationRead.str(m['subscriberRole']),
      badgeIds: MonetizationRead.strings(m['badgeIds']),
      featureIds: MonetizationRead.strings(m['featureIds']),
    );
  }
}

class SubscriptionTier {
  final String id;
  final String name;
  final String description;
  final int price;
  final String period;
  final int durationDays;
  final List<String> benefits;
  final String entitlement;
  final bool highlight;
  final int sort;
  final TierGrants grants;
  final String? quoteId;
  final String? replacesTransactionId;

  const SubscriptionTier({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.period,
    required this.durationDays,
    required this.benefits,
    required this.entitlement,
    required this.highlight,
    required this.sort,
    this.grants = const TierGrants(),
    this.quoteId,
    this.replacesTransactionId,
  });

  SubscriptionTier forReplacement(String transactionId) => SubscriptionTier(
    id: id,
    name: name,
    description: description,
    price: price,
    period: period,
    durationDays: durationDays,
    benefits: benefits,
    entitlement: entitlement,
    highlight: highlight,
    sort: sort,
    grants: grants,
    quoteId: quoteId,
    replacesTransactionId: transactionId,
  );

  static SubscriptionTier? fromMap(Map<String, dynamic> m, int index) {
    final id = MonetizationRead.str(m['id']).trim();
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,40}$').hasMatch(id)) return null;
    final price = m['price'];
    final period = MonetizationRead.str(m['period'], 'monthly');
    final days = m['durationDays'] ?? 30;
    if (price is! int || price <= 0 || price > 10000000 ||
        days is! int || days < 0 || days > 3650 ||
        (days == 0) != (period == 'lifetime') ||
        (m.containsKey('active') && m['active'] != true) ||
        (m.containsKey('quoteId') && !_validQuote(m['quoteId']))) {
      return null;
    }
    return SubscriptionTier(
      id: id,
      name: MonetizationRead.str(m['name'], id),
      description: MonetizationRead.str(m['description']),
      price: price,
      period: period,
      durationDays: days,
      quoteId: m['quoteId'] as String?,
      benefits: MonetizationRead.strings(m['benefits']),
      entitlement: MonetizationRead.str(m['entitlement'], id),
      highlight: MonetizationRead.flag(m['highlight']),
      grants: TierGrants.fromMap(MonetizationRead.map(m['grants'])),
      sort: MonetizationRead.nonNeg(m['sort'], index),
    );
  }
}

bool _validQuote(Object? value) =>
    value is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(value);

class SubscriptionCatalog {
  final String currency;
  final String gateway;
  final String headline;
  final List<String> methods;
  final String? unavailableReason;
  final List<String> freeBenefits;
  final List<SubscriptionTier> tiers;

  const SubscriptionCatalog({
    required this.currency,
    required this.gateway,
    required this.headline,
    this.methods = const [],
    this.unavailableReason,
    this.freeBenefits = const [],
    required this.tiers,
  });

  factory SubscriptionCatalog.fromMap(
    Map<String, dynamic>? raw, {
    BillingDistribution? distribution,
  }) {
    final m = raw ?? const {};
    final policy = distribution ?? BillingDistribution.current;
    final gateway = m['gateway'] == 'axiom' ? 'axiom' : '';
    final currency = MonetizationRead.str(m['currency'], 'IDR');
    final supported = policy.allows(gateway, 'qris') && currency == 'IDR';
    final reason = supported ? _paymentIssue(m['unavailableReason']) : null;
    final available =
        supported &&
        m['unavailableReason'] == null &&
        MonetizationRead.list(m['methods']).contains('qris');
    final tiers = <SubscriptionTier>[];
    final seen = <String>{};
    final duplicates = <String>{};
    final list = MonetizationRead.list(m['tiers']);
    for (var i = 0; i < list.length; i++) {
      final tier = SubscriptionTier.fromMap(MonetizationRead.map(list[i]), i);
      if (tier == null) continue;
      if (!seen.add(tier.id)) duplicates.add(tier.id);
      tiers.add(tier);
    }
    if (duplicates.isNotEmpty) tiers.removeWhere((t) => duplicates.contains(t.id));
    tiers.sort((a, b) => a.sort.compareTo(b.sort));
    return SubscriptionCatalog(
      currency: currency,
      gateway: gateway,
      headline: MonetizationRead.str(m['headline']),
      methods: available ? const ['qris'] : const [],
      unavailableReason: reason,
      freeBenefits: MonetizationRead.strings(m['freeBenefits']),
      tiers: tiers,
    );
  }

  bool get isEmpty => tiers.isEmpty;

  bool get canCheckout =>
      gateway == 'axiom' &&
      currency == 'IDR' &&
      unavailableReason == null &&
      methods.contains('qris');
}

enum PaymentStatus {
  pending('pending'),
  paid('paid'),
  failed('failed'),
  expired('expired'),
  cancelled('cancelled'),
  refunded('refunded'),
  unknown('unknown');

  final String wire;
  const PaymentStatus(this.wire);

  static PaymentStatus parse(String value) => PaymentStatus.values.firstWhere(
    (s) => s.wire == value,
    orElse: () => PaymentStatus.unknown,
  );

  bool get terminal => this != pending && this != unknown;
}

class PaymentTransaction {
  final String id;
  final String kind;
  final String tierId;
  final String label;
  final int amount;
  final String currency;
  final String gateway;
  final PaymentStatus status;
  final DateTime? createdAt;
  final DateTime? paidAt;
  final List<StatusChange> history;
  final String requestId;
  final String? quoteId;
  final String method;
  final int fee;
  final DateTime? expiresAt;
  final DateTime? activeFrom;
  final DateTime? activeUntil;
  final bool entitlementApplied;
  final String? issue;
  final Map<String, dynamic> payload;

  const PaymentTransaction({
    required this.id,
    required this.kind,
    required this.tierId,
    required this.label,
    required this.amount,
    required this.currency,
    required this.gateway,
    required this.status,
    required this.createdAt,
    required this.paidAt,
    required this.history,
    this.requestId = '',
    this.quoteId,
    this.method = '',
    this.fee = 0,
    this.expiresAt,
    this.activeFrom,
    this.activeUntil,
    this.entitlementApplied = false,
    this.issue,
    this.payload = const {},
  });

  bool get isDonation => kind == 'donation';
  bool get isQris =>
      kind == 'subscription' &&
      gateway == 'axiom' &&
      method == 'qris' &&
      currency == 'IDR';
  bool get needsAccessSync =>
      isQris && status == PaymentStatus.paid && !entitlementApplied;
  String? get qrString =>
      isQris && status == PaymentStatus.pending && issue == null
      ? payload['qrString'] as String?
      : null;
  String? get merchantName => payload['merchantName'] as String?;

  factory PaymentTransaction.fromMap(
    String id,
    Map<String, dynamic> m, {
    BillingDistribution? distribution,
    DateTime? serverTime,
  }) {
    final gateway = MonetizationRead.str(m['gateway']);
    final method = MonetizationRead.str(m['method']);
    final status = PaymentStatus.parse(MonetizationRead.str(m['status']));
    final expiresAt = MonetizationRead.date(m['expiresAt']);
    return PaymentTransaction(
      id: id,
      kind: MonetizationRead.str(m['kind']),
      tierId: MonetizationRead.str(m['tierId']),
      label: MonetizationRead.str(m['label']),
      amount: MonetizationRead.nonNeg(m['amount']),
      currency: MonetizationRead.str(m['currency'], 'IDR'),
      gateway: gateway,
      status: status,
      requestId: MonetizationRead.str(m['requestId']),
      quoteId: _validQuote(m['quoteId']) ? m['quoteId'] as String : null,
      method: method,
      fee: MonetizationRead.nonNeg(m['fee']),
      expiresAt: expiresAt,
      activeFrom: MonetizationRead.date(m['activeFrom']),
      activeUntil: MonetizationRead.date(m['activeUntil']),
      entitlementApplied: status == PaymentStatus.paid && m['entitlementApplied'] == true,
      issue: _paymentIssue(m['issue']),
      payload: m['kind'] == 'subscription'
          ? _paymentPayload(
              m,
              distribution,
              gateway,
              method,
              status,
              expiresAt,
              serverTime,
            )
          : const {},
      createdAt: MonetizationRead.date(m['createdAt']),
      paidAt: MonetizationRead.date(m['paidAt']),
      history: StatusChange.listFrom(m['history']),
    );
  }
}

String? _paymentIssue(Object? value) => switch (value) {
  'qris_inactive' ||
  'gateway_unavailable' ||
  'payment_unverified' => value as String,
  _ => null,
};

final _qrFormat = RegExp(r'^000201[ -~]{1,2042}6304[0-9A-F]{4}$');
final _tagHeader = RegExp(r'[0-9]{4}');

// Only present an EMV dynamic code for the exact invoice. This is a display
// check; a QR string can never establish that a transfer has been received.
Map<String, String>? _qrFields(String value, int amount) {
  if (amount <= 0 || !_qrFormat.hasMatch(value)) return null;
  final tags = <String, String>{};
  for (var i = 0; i < value.length;) {
    if (_tagHeader.matchAsPrefix(value, i) == null) return null;
    final tag = value.substring(i, i + 2);
    final size = int.parse(value.substring(i + 2, i + 4));
    i += 4;
    if (size == 0 || i + size > value.length || tags.containsKey(tag))
      return null;
    tags[tag] = value.substring(i, i + size);
    i += size;
  }
  final total = tags['54'];
  if (tags['01'] != '12' ||
      tags['53'] != '360' ||
      tags['58'] != 'ID' ||
      (total != '$amount' && total != '$amount.00') ||
      tags['63'] != value.substring(value.length - 4))
    return null;
  var crc = 0xffff;
  for (var i = 0; i < value.length - 4; i++) {
    crc ^= value.codeUnitAt(i) << 8;
    for (var bit = 0; bit < 8; bit++) {
      crc = ((crc << 1) ^ ((crc & 0x8000) != 0 ? 0x1021 : 0)) & 0xffff;
    }
  }
  return crc == int.parse(tags['63']!, radix: 16) ? tags : null;
}

Map<String, dynamic> _paymentPayload(
  Map<String, dynamic> m,
  BillingDistribution? distribution,
  String gateway,
  String method,
  PaymentStatus status,
  DateTime? expiresAt,
  DateTime? serverTime,
) {
  if (status != PaymentStatus.pending ||
      expiresAt == null ||
      serverTime == null ||
      !expiresAt.isAfter(serverTime) ||
      m['issue'] != null ||
      !(distribution ?? BillingDistribution.current).allows(gateway, method) ||
      m['currency'] != 'IDR') {
    return const {};
  }
  final payload = m['payload'];
  final amount = m['amount'];
  if (payload is! Map || amount is! int) return const {};
  final qr = payload['qrString'];
  if (qr is! String) return const {};
  final tags = _qrFields(qr, amount);
  if (tags == null) return const {};
  final merchant = tags['59']?.trim();
  final supplied = MonetizationRead.str(payload['merchantName']).trim();
  if (supplied.isNotEmpty && supplied != merchant) return const {};
  return {
    'qrString': qr,
    if (merchant != null && merchant.isNotEmpty) 'merchantName': merchant,
  };
}

class Entitlement {
  final String tierId;
  final String tierName;
  final DateTime? activeUntil;
  final bool lifetime;
  final bool supporter;
  final int totalDonated;
  final String subscriberRole;
  final List<String> badgeIds;
  final List<String> featureIds;
  final int watchQuotaLimit;
  final String nextTierName;
  final DateTime? nextActiveUntil;
  final bool _active;
  final ({DateTime time, Stopwatch elapsed})? _clock;

  Duration? get remaining {
    final clock = _clock;
    final until = activeUntil;
    if (!_active || lifetime || clock == null || until == null) return null;
    return until.difference(clock.time) - clock.elapsed.elapsed;
  }

  bool get active => _active && (lifetime || (activeUntil != null &&
      (_clock == null || remaining! > Duration.zero)));

  const Entitlement({
    required this.tierId,
    required this.tierName,
    required this.activeUntil,
    required this.lifetime,
    required this.supporter,
    required this.totalDonated,
    this.subscriberRole = '',
    this.badgeIds = const [],
    this.featureIds = const [],
    this.watchQuotaLimit = 6,
    this.nextTierName = '',
    this.nextActiveUntil,
    bool active = false,
    ({DateTime time, Stopwatch elapsed})? clock,
  }) : _active = active,
       _clock = clock;

  static const none = Entitlement(
    tierId: '',
    tierName: '',
    activeUntil: null,
    lifetime: false,
    supporter: false,
    totalDonated: 0,
  );

  factory Entitlement.fromMap(
    Map<String, dynamic>? m, {
    required DateTime serverTime,
  }) => m == null
      ? none
      : Entitlement(
          tierId: MonetizationRead.str(m['tierId']),
          tierName: MonetizationRead.str(m['tierName']),
          activeUntil: MonetizationRead.date(m['activeUntil']),
          lifetime: m['lifetime'] == true,
          supporter: MonetizationRead.flag(m['supporter']),
          totalDonated: MonetizationRead.nonNeg(m['totalDonated']),
          subscriberRole: MonetizationRead.str(m['subscriberRole']),
          badgeIds: MonetizationRead.strings(m['badgeIds']),
          featureIds: MonetizationRead.strings(m['featureIds']),
          watchQuotaLimit: MonetizationRead.nonNeg(m['watchQuotaLimit'], 6),
          nextTierName: MonetizationRead.str(m['nextTierName']),
          nextActiveUntil: MonetizationRead.date(m['nextActiveUntil']),
          active:
              m['active'] == true &&
              m['sandbox'] != true &&
              MonetizationRead.str(m['tierId']).trim().isNotEmpty,
          clock: (time: serverTime, elapsed: Stopwatch()..start()),
        );
}

class CheckoutSession {
  final String transactionId;
  final String gateway;
  final int amount;
  final String currency;
  final Map<String, dynamic> payload;
  final DateTime? expiresAt;
  final String label;
  final PaymentStatus status;
  final DateTime? serverTime;

  const CheckoutSession({
    required this.transactionId,
    required this.gateway,
    required this.amount,
    required this.currency,
    required this.payload,
    required this.expiresAt,
    required this.label,
    this.status = PaymentStatus.pending,
    this.serverTime,
  });

  factory CheckoutSession.fromMap(
    Map<String, dynamic> m,
    String label, {
    BillingDistribution? distribution,
  }) {
    final gateway = MonetizationRead.str(m['gateway']);
    final status = PaymentStatus.parse(MonetizationRead.str(m['status']));
    final serverTime = MonetizationRead.date(m['serverTimeMs']);
    final expiresAt = MonetizationRead.date(m['expiresAtMs']);
    return CheckoutSession(
      transactionId: MonetizationRead.str(m['transactionId']),
      gateway: gateway,
      status: status,
      serverTime: serverTime,
      amount: MonetizationRead.nonNeg(m['amount']),
      currency: MonetizationRead.str(m['currency']),
      payload:
          serverTime != null && (m['kind'] ?? 'subscription') == 'subscription'
          ? _paymentPayload(
              m,
              distribution,
              gateway,
              MonetizationRead.str(m['method'], 'qris'),
              status,
              expiresAt,
              serverTime,
            )
          : const {},
      expiresAt: expiresAt,
      label: label,
    );
  }
}
