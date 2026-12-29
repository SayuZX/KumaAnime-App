import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

class _FirebaseHost extends MockFirebaseApp {
  _FirebaseHost(this.uid);
  final String uid;

  @override
  Future<List<CoreInitializeResponse>> initializeCore() async {
    final apps = await super.initializeCore();
    final user = InternalUserInfo(uid: uid, isAnonymous: false, isEmailVerified: true);
    apps.single.pluginConstants['plugins.flutter.io/firebase_auth'] = {
      'APP_CURRENT_USER': [user.encode(), <Object?>[]],
    };
    return apps;
  }
}

const _channel = BasicMessageChannel<Object?>(
  'dev.flutter.pigeon.cloud_functions_platform_interface.CloudFunctionsHostApi.call',
  StandardMessageCodec(),
);

void main() {
  final emulator = Platform.environment['FIRESTORE_EMULATOR_HOST'];
  testWidgets('weekly AXIOM QRIS: lost response, replay, reconciliation, Premium and history', (tester) async {
    expect(emulator, matches(RegExp(r'^127\.0\.0\.1:\d+$')));
    late Process bridge;
    late StreamIterator<String> replies;
    Future<Map<String, dynamic>> receive() async {
      if (!await replies.moveNext().timeout(const Duration(seconds: 20))) {
        throw StateError('Billing test bridge stopped: ${await bridge.exitCode}');
      }
      return jsonDecode(replies.current.substring(6)) as Map<String, dynamic>;
    }

    final owner = await tester.runAsync(() async {
      bridge = await Process.start('node', ['functions/test/flutterBridge.js'], environment: {
        'GCLOUD_PROJECT': 'demo-nova-billing', 'FIRESTORE_EMULATOR_HOST': emulator!,
      });
      bridge.stderr.transform(utf8.decoder).listen(stderr.write);
      replies = StreamIterator(bridge.stdout.transform(utf8.decoder)
          .transform(const LineSplitter()).where((s) => s.startsWith('@nova ')));
      return receive();
    });
    addTearDown(() {
      currentUserSettings = null;
      bridge.kill();
    });
    TestFirebaseCoreHostApi.setUp(_FirebaseHost(owner!['uid'] as String));
    await Firebase.initializeApp();
    FlutterSecureStorage.setMockInitialValues({});
    final queue = Queue<({Map call, Completer<Object?> reply})>();
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(_channel, (message) {
      final reply = Completer<Object?>();
      queue.add((call: (message as List).single as Map, reply: reply));
      return reply.future;
    });

    Future<Map<String, dynamic>> deliver(String name, {bool drop = false}) async {
      await tester.pump();
      expect(queue, isNotEmpty, reason: 'Expected $name');
      final request = queue.removeFirst();
      expect(request.call['functionName'], name);
      expect(request.call['region'], 'asia-southeast2');
      final response = await tester.runAsync(() async {
        bridge.stdin.writeln(jsonEncode(request.call));
        return receive();
      });
      request.reply.complete(drop ? ['unavailable', 'network_interruption', null] : [response]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      return response!;
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    currentUserSettings = SettingsModal(darkMode: true);
    appTheme = AppColors.dark;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(appTheme), locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      home: const AndroidSubscriptionPage(),
    ));
    final open = await deliver('subscriptionGetState');
    expect(open['entitlement']['active'], isFalse);
    await tap(find.byKey(const ValueKey('tier-premium_weekly')));
    await tap(find.text('Lanjutkan'));
    expect(find.text('QRIS via AXIOM'), findsOneWidget);
    expect(find.text('Rp 3.000'), findsWidgets);
    await tap(find.text('Buat tagihan'));
    final lost = await deliver('subscriptionCheckout', drop: true);
    expect(lost['status'], 'pending');
    expect(find.textContaining('metode yang sama'), findsOneWidget);
    final notice = tester.element(find.textContaining('metode yang sama'));
    await tap(find.text(AppLocalizations.of(notice).retry));
    final retried = await deliver('subscriptionCheckout');
    expect(retried['transactionId'], lost['transactionId']);
    while (queue.isNotEmpty) {
      final name = queue.first.call['functionName'] as String;
      expect(name, isIn(['subscriptionInvoice', 'subscriptionGetState']));
      await deliver(name);
    }
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Menunggu pembayaran'), findsWidgets);
    final granted = await tester.runAsync(() async {
      bridge.stdin.writeln(jsonEncode({'functionName': 'completeTransfer'}));
      return receive();
    });
    expect(granted!['limit'], 16);
    await tester.pump(const Duration(seconds: 8));
    final paid = await deliver('subscriptionInvoice');
    expect(paid['transaction']['entitlementApplied'], isTrue);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Sudah dibayarkan'), findsWidgets);
    await deliver('subscriptionGetState');
    await tap(find.text('Selesai'));
    await deliver('subscriptionGetState');
    expect(find.textContaining('Aktif sampai'), findsOneWidget);
    expect(find.text('Perpanjang paket'), findsOneWidget);
    final history = SubscriptionService.instance.history();
    await deliver('subscriptionHistory');
    final payment = (await history).transactions.single;
    expect(payment.id, lost['transactionId']);
    expect(payment.activeUntil!.difference(payment.activeFrom!), const Duration(days: 7));
    expect(payment.history.map((event) => event.status), ['pending', 'paid']);
    expect(queue, isEmpty);
    await tester.pumpWidget(const SizedBox());
    final exit = await tester.runAsync(() async {
      await bridge.stdin.close();
      await replies.cancel();
      return bridge.exitCode.timeout(const Duration(seconds: 10));
    });
    expect(exit, 0);
  }, skip: emulator == null || Platform.environment['AXIOM_TEST_CORE'] == null ||
      !const bool.fromEnvironment('NOVA_DIRECT_BILLING'));
}
