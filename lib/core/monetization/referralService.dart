import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/monetization/deviceSignals.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';

class ReferralClaimResult {
  final String status;
  final String? reason;

  const ReferralClaimResult(this.status, this.reason);

  bool get accepted =>
      status == 'pending' || status == 'flagged' || status == 'approved';
}

class ReferralCodeResult {
  final String code;
  final bool eligible;
  final String? reason;

  const ReferralCodeResult(this.code, this.eligible, this.reason);
}

class ReferralService {
  ReferralService._();

  static final ReferralService instance = ReferralService._();

  static const String _pendingCodeKey = 'referral_pending_code';
  static const String _clipboardCheckedKey = 'referral_clipboard_checked';
  static const String _consumedCodeKey = 'referral_consumed_code';
  static const Duration _configRefresh = Duration(minutes: 15);

  static final RegExp _clipboardPattern =
      RegExp(r'KUMANIME-REF:([A-Z0-9]{6,12})');

  final ValueNotifier<ReferralEventConfig> config =
      ValueNotifier(ReferralEventConfig.disabled);
  final ValueNotifier<bool> visible = ValueNotifier(false);

  StreamSubscription<User?>? _authSub;
  Timer? _windowTimer;
  Timer? _refreshTimer;
  Future<void>? _loading;
  ReferralState? _stateCache;
  DateTime? _stateCachedAt;
  Future<ReferralState>? _stateLoading;

  MonetizationBackend get _backend => MonetizationBackend.instance;

  void start() {
    if (!_backend.available || _authSub != null) return;
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user == null) {
        _apply(ReferralEventConfig.disabled);
        return;
      }
      refreshConfig();
    }, onError: (_) {});
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(_configRefresh, (_) => refreshConfig());
  }

  void stop() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _windowTimer?.cancel();
    _windowTimer = null;
    _authSub?.cancel();
    _authSub = null;
  }

  Future<void> refreshConfig() {
    return _loading ??= _loadConfig().whenComplete(() => _loading = null);
  }

  Future<void> _loadConfig() async {
    if (!_backend.available) return;
    try {
      final raw = await _backend.call('event.config', const {}, false);
      _apply(ReferralEventConfig.fromMap(raw));
    } on MonetizationException catch (err) {
      Logs.app.log('[REFERRAL] config fetch failed: ${err.reason}');
      _apply(ReferralEventConfig.disabled);
    }
  }

  void _apply(ReferralEventConfig next) {
    config.value = next;
    _recomputeVisibility();
  }

  void _recomputeVisibility() {
    _windowTimer?.cancel();
    final now = DateTime.now();
    final cfg = config.value;
    visible.value = cfg.isVisible(now);
    final boundaries = <DateTime?>[
      cfg.startAt,
      cfg.endAt,
      cfg.redemption.openUntil,
    ].whereType<DateTime>().where((d) => d.isAfter(now)).toList()
      ..sort();
    if (boundaries.isEmpty) return;
    final wait = boundaries.first.difference(now) + const Duration(seconds: 1);
    if (wait > const Duration(days: 20)) return;
    _windowTimer = Timer(wait, _recomputeVisibility);
  }

  Future<ReferralState> fetchState({int ledgerLimit = 50}) {
    final cachedAt = _stateCachedAt;
    if (_stateCache != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(seconds: 2)) {
      return Future.value(_stateCache!);
    }
    return _stateLoading ??= _backend
        .call('referral.state', {'ledgerLimit': ledgerLimit}).then((res) {
      final next = ReferralState.fromMap(res);
      _stateCache = next;
      _stateCachedAt = DateTime.now();
      return next;
    }).whenComplete(() => _stateLoading = null);
  }

  Future<ReferralCodeResult> fetchCode() async {
    final device = await DeviceSignals.collect();
    final res = await _backend.call('referral.getCode', {'device': device});
    return ReferralCodeResult(
      MonetizationRead.str(res['code']),
      MonetizationRead.flag(res['eligible']),
      res['reason'] as String?,
    );
  }

  Future<ReferralClaimResult> claim(String code) async {
    final normalized = normalizeCode(code);
    if (normalized == null) {
      return const ReferralClaimResult('rejected', 'invalid_code');
    }
    final device = await DeviceSignals.collect();
    final res = await _backend
        .call('referral.claim', {'code': normalized, 'device': device});
    final result = ReferralClaimResult(
      MonetizationRead.str(res['status'], 'rejected'),
      res['reason'] as String?,
    );
    if (result.accepted || result.reason == 'already_referred') {
      await clearPendingCode();
      try {
        await (await _box()).put(_consumedCodeKey, normalized);
      } catch (_) {}
    }
    return result;
  }

  static String? normalizeCode(String raw) {
    final code = raw.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    return RegExp(r'^[A-Z0-9]{6,12}$').hasMatch(code) ? code : null;
  }

  Future<Box> _box() async {
    final name = HiveBox.misc.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> rememberPendingCode(String raw) async {
    final code = normalizeCode(raw);
    if (code == null) return;
    try {
      await (await _box()).put(_pendingCodeKey, code);
    } catch (err) {
      Logs.app.log('[REFERRAL] store pending code failed: $err');
    }
  }

  Future<String?> pendingCode() async {
    try {
      final value = (await _box()).get(_pendingCodeKey);
      return value is String && value.isNotEmpty ? value : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearPendingCode() async {
    try {
      await (await _box()).delete(_pendingCodeKey);
    } catch (_) {}
  }

  /// Reads the clipboard once per install (and again when the register form
  /// opens without a pending code) looking for the `KUMANIME-REF:<CODE>`
  /// marker that the landing page copies. A found code is stored as the
  /// pending code; a code that was already claimed is never re-applied.
  Future<String?> detectClipboardCode({bool force = false}) async {
    try {
      final box = await _box();
      if (!force && box.get(_clipboardCheckedKey) == true) return null;
      await box.put(_clipboardCheckedKey, true);
      if (await pendingCode() != null) return null;

      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text ?? '';
      if (text.isEmpty) return null;
      final match = _clipboardPattern.firstMatch(text.toUpperCase());
      if (match == null) return null;
      final code = normalizeCode(match.group(1)!);
      if (code == null) return null;
      if (box.get(_consumedCodeKey) == code) return null;

      await rememberPendingCode(code);
      Logs.app.log('[REFERRAL] clipboard code detected');
      return code;
    } catch (err) {
      Logs.app.log('[REFERRAL] clipboard detect failed: $err');
      return null;
    }
  }

  Future<Map<String, dynamic>> requestRedemption({
    required int orbs,
    required String methodId,
    required String accountName,
    required String accountNumber,
  }) =>
      _backend.call('redemption.request', {
        'orbs': orbs,
        'methodId': methodId,
        'accountName': accountName,
        'accountNumber': accountNumber,
      });

  Future<void> cancelRedemption(String id) =>
      _backend.call('redemption.cancel', {'id': id});

  Stream<OrbWallet> watchWallet() => _pollState((state) => state.wallet);

  Stream<ReferralProfile> watchProfile() =>
      _pollState((state) => state.profile);

  Stream<List<ReferralRecord>> watchMyReferrals() =>
      _pollState((state) => state.referrals);

  Stream<List<LedgerEntry>> watchLedger({int limit = 50}) =>
      _pollState((state) => state.ledger.take(limit).toList());

  Stream<List<RedemptionRecord>> watchMyRedemptions({int limit = 50}) =>
      _pollState((state) => state.redemptions.take(limit).toList());

  Stream<T> _pollState<T>(T Function(ReferralState state) select) async* {
    while (true) {
      yield select(await fetchState());
      await Future<void>.delayed(const Duration(seconds: 15));
      _stateCachedAt = null;
    }
  }
}
