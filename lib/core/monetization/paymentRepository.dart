import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';

String billingReason(Object error) {
  if (error is! MonetizationException) return '';
  if (error.code == 'permission-denied' &&
      error.reason == 'distribution_not_allowed') {
    return error.reason;
  }
  return switch (error.code) {
    'unauthenticated' ||
    'permission-denied' ||
    'resource-exhausted' ||
    'not-found' => error.code,
    _ => error.reason.isEmpty ? error.code : error.reason,
  };
}

bool accountUnavailable(Object error) => const {
  'unauthenticated',
  'account_required',
  'sign_in_required',
  'permission-denied',
  'feature_disabled',
}.contains(billingReason(error));

bool needsPlanReview(Object error) => const {
  'price_changed',
  'gateway_changed',
  'payment_in_progress',
  'method_unavailable',
  'payment_method_unavailable',
  'distribution_not_allowed',
  'unknown_tier',
  'plan_change_unavailable',
  'qris_inactive',
  'payment_unverified',
}.contains(billingReason(error));

/// A checkout can race another device or lose the response after reservation.
/// Only the account's ledger identifies the invoice that may be paid.
class PaymentRepository {
  const PaymentRepository(this.service);

  final SubscriptionService service;

  Future<String> checkout(
    SubscriptionTier tier, {
    required bool Function() current,
  }) async {
    if (!current()) throw accountChanged;
    try {
      final result = await service.checkoutTier(
        tier,
        method: 'qris',
        gateway: 'axiom',
      );
      return result.transactionId;
    } on MonetizationException catch (error) {
      if (error.reason != 'payment_in_progress') rethrow;
      if (!current()) throw accountChanged;
      final page = await service.history();
      final open = page.transactions
          .where((tx) => tx.isQris && !tx.status.terminal)
          .firstOrNull;
      if (open == null) rethrow;
      return open.id;
    }
  }

  Future<String> regenerate(
    PaymentTransaction expired, {
    required bool Function() current,
  }) async {
    if (!expired.isQris || expired.status != PaymentStatus.expired) {
      throw const MonetizationException(
        'failed-precondition',
        'invalid_transaction',
      );
    }
    final state = await service.fetchState();
    if (!current()) throw accountChanged;
    if (!state.visible)
      throw const MonetizationException(
        'permission-denied',
        'feature_disabled',
      );
    final catalog = state.catalog;
    if (!catalog.canCheckout) {
      throw MonetizationException(
        'failed-precondition',
        catalog.unavailableReason ?? 'method_unavailable',
      );
    }
    // A delayed transfer may already have settled since the expired screen opened.
    final latest =
        state.transactions.where((tx) => tx.id == expired.id).firstOrNull ??
        (await service.invoice(expired.id)).transaction;
    if (!current()) throw accountChanged;
    if (latest.status != PaymentStatus.expired) return latest.id;
    final open = state.openInvoice;
    if (open != null) return open.id;
    final member = state.entitlement;
    if (member.active && (member.lifetime || member.nextTierName.isNotEmpty)) {
      throw const MonetizationException(
        'failed-precondition',
        'plan_change_unavailable',
      );
    }
    final tier = catalog.tiers.where((t) => t.id == expired.tierId).firstOrNull;
    if (tier == null)
      throw const MonetizationException('failed-precondition', 'unknown_tier');
    if (tier.price != expired.amount || expired.currency != catalog.currency) {
      throw const MonetizationException('failed-precondition', 'price_changed');
    }
    return checkout(tier, current: current);
  }
}
