import 'package:flutter/widgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidOrbsAdminPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidOrbsEventPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidOrbsLedgerPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidPaymentHistoryPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidRedemptionHistoryPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';

class MonetizationRoutes {
  MonetizationRoutes._();

  static const String orbsEvent = '/orbs/event';
  static const String orbsLedger = '/orbs/ledger';
  static const String orbsRedemptions = '/orbs/redemptions';
  static const String orbsAdmin = '/orbs/admin';
  static const String subscription = '/subscription';
  static const String subscriptionHistory = '/subscription/history';

  static final Map<String, WidgetBuilder> builders = {
    orbsEvent: (_) => const AndroidOrbsEventPage(),
    orbsLedger: (_) => const AndroidOrbsLedgerPage(),
    orbsRedemptions: (_) => const AndroidRedemptionHistoryPage(),
    orbsAdmin: (_) => const AndroidOrbsAdminPage(),
    subscription: (_) => const AndroidSubscriptionPage(),
    subscriptionHistory: (_) => const AndroidPaymentHistoryPage(),
  };

  static Future<T?> open<T>(BuildContext context, String route) {
    final builder = builders[route];
    if (builder == null) return Future.value(null);
    return AndroidRoutes.push<T>(context, builder(context));
  }
}
