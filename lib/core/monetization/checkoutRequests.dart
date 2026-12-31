import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';

/// Persist before the callable: a lost response must still identify the same order.
class CheckoutRequests {
  CheckoutRequests(this._storage);

  final FlutterSecureStorage _storage;
  static const _storageTimeout = Duration(seconds: 8);
  final _random = Random.secure();
  Future<void> _tail = Future.value();
  String? _key;
  Map<String, String> _requests = {};

  Future<String> reserve(String uid, SubscriptionTier tier) =>
      _update(uid, (orders) {
        final terms = ['axiom', 'qris', tier.id, tier.price];
        final legacy = jsonEncode(terms);
        if (tier.replacesTransactionId == null && orders.containsKey(legacy)) {
          return orders[legacy]!;
        }
        final quote = tier.quoteId == null ? legacy : jsonEncode([
          ...terms,
          tier.quoteId,
          if (tier.replacesTransactionId != null) tier.replacesTransactionId,
        ]);
        return orders.putIfAbsent(
          quote,
          () =>
              base64Url.encode(List.generate(24, (_) => _random.nextInt(256))),
        );
      });

  Future<void> settle(String uid, Iterable<PaymentTransaction> transactions) {
    final terminal = transactions
        .where(
          (t) =>
              t.status.terminal &&
              !t.needsAccessSync &&
              t.requestId.isNotEmpty &&
              t.isQris,
        )
        .map((t) => t.requestId)
        .toSet();
    if (terminal.isEmpty) return Future.value();
    return _update(
      uid,
      (orders) => orders.removeWhere((_, id) => terminal.contains(id)),
    );
  }

  Future<void> release(String uid, String requestId) =>
      _update(uid, (orders) => orders.removeWhere((_, id) => id == requestId));

  // A state refresh and a checkout can finish together. Serialize their writes
  // and only remove matching request IDs, never a more recent renewal.
  Future<T> _update<T>(String uid, T Function(Map<String, String>) change) {
    final result = _tail.then((_) async {
      try {
        final key = 'nova.checkout.${sha256.convert(utf8.encode(uid))}';
        if (key != _key) {
          final raw = await _storage.read(key: key).timeout(_storageTimeout);
          final decoded = raw == null ? <String, String>{} : jsonDecode(raw);
          if (decoded is! Map ||
              decoded.values.any(
                (value) =>
                    value is! String ||
                    !RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(value),
              )) {
            throw const FormatException();
          }
          _requests = Map<String, String>.from(decoded);
          _key = key;
        }
        final count = _requests.length;
        final value = change(_requests);
        if (count != _requests.length) {
          // Reload from storage after a failed write; never use an unpersisted ID.
          _key = null;
          await _storage
              .write(
                key: key,
                value: _requests.isEmpty ? null : jsonEncode(_requests),
              )
              .timeout(_storageTimeout);
          _key = key;
        }
        return value;
      } on TimeoutException {
        throw const MonetizationException(
          'unavailable',
          'checkout_storage_unavailable',
        );
      } on PlatformException {
        throw const MonetizationException(
          'unavailable',
          'checkout_storage_unavailable',
        );
      } on FormatException {
        throw const MonetizationException(
          'internal',
          'checkout_storage_invalid',
        );
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
