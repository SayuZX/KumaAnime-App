import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';

class PayoutDetails {
  final String methodId;
  final String accountName;
  final String accountNumber;

  const PayoutDetails(this.methodId, this.accountName, this.accountNumber);
}

class AdminReviewService {
  AdminReviewService._();

  static final AdminReviewService instance = AdminReviewService._();

  MonetizationBackend get _backend => MonetizationBackend.instance;

  bool? _cachedAdmin;
  String? _cachedUid;

  Future<bool> isAdmin() async {
    if (!_backend.available || !_backend.signedIn) return false;
    final uid = _backend.uid;
    if (_cachedAdmin != null && _cachedUid == uid) return _cachedAdmin!;
    try {
      final res = await _backend.call('admin.isAdmin');
      _cachedAdmin = MonetizationRead.flag(res['admin']);
      _cachedUid = uid;
      return _cachedAdmin!;
    } on MonetizationException {
      return false;
    }
  }

  Future<List<ReferralRecord>> fetchReferrals(ReferralStatus status,
      {int limit = 100}) async {
    final res = await _backend
        .call('admin.referrals', {'status': status.wire, 'limit': limit});
    return MonetizationRead.list(res['items'])
        .map(MonetizationRead.map)
        .map((e) => ReferralRecord.fromMap(MonetizationRead.str(e['id']), e))
        .toList();
  }

  Future<List<RedemptionRecord>> fetchRedemptions(RedemptionStatus status,
      {int limit = 100}) async {
    final res = await _backend
        .call('admin.redemptions', {'status': status.wire, 'limit': limit});
    return MonetizationRead.list(res['items'])
        .map(MonetizationRead.map)
        .map((e) => RedemptionRecord.fromMap(MonetizationRead.str(e['id']), e))
        .toList();
  }

  Future<void> reviewReferral(String id,
          {required bool approve,
          String reason = '',
          bool blockReferrer = false}) =>
      _backend.call('admin.reviewReferral', {
        'id': id,
        'decision': approve ? 'approve' : 'reject',
        'reason': reason,
        'blockReferrer': blockReferrer,
      });

  Future<void> reviewRedemption(String id,
          {required String decision,
          String note = '',
          String payoutReference = ''}) =>
      _backend.call('admin.reviewRedemption', {
        'id': id,
        'decision': decision,
        'note': note,
        'payoutReference': payoutReference,
      });

  Future<PayoutDetails> revealPayout(String id) async {
    final res = await _backend.call('admin.revealPayout', {'id': id});
    return PayoutDetails(
      MonetizationRead.str(res['methodId']),
      MonetizationRead.str(res['accountName']),
      MonetizationRead.str(res['accountNumber']),
    );
  }

  Stream<List<ReferralRecord>> watchReferrals(ReferralStatus status,
      {int limit = 100}) async* {
    yield await fetchReferrals(status, limit: limit);
  }

  Stream<List<RedemptionRecord>> watchRedemptions(RedemptionStatus status,
      {int limit = 100}) async* {
    yield await fetchRedemptions(status, limit: limit);
  }
}
