import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/admin/standing.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/nchat/standing/panel.dart';
import 'package:kumaanime/features/nchat/standing/presentation.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInstructions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

// Use only with server/standing-billing.integration.cjs and a separate QA app ID.
class _Network extends HttpOverrides {
  bool offline = false;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _Local(super.createHttpClient(context), this);
}

class _Local extends Fake implements HttpClient {
  _Local(this.client, this.network);
  final HttpClient client;
  final _Network network;
  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;
  @override
  set idleTimeout(Duration value) => client.idleTimeout = value;
  @override
  set userAgent(String? value) => client.userAgent = value;
  @override
  set findProxy(String Function(Uri)? value) => client.findProxy = value;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (network.offline ||
        url.origin != 'https://nova.invalid' ||
        method != 'POST') {
      throw const SocketException('offline');
    }
    final chat = url.path.startsWith('/nchat/');
    return client.openUrl(
      method,
      Uri.http(
        '127.0.0.1:${chat ? 19320 : 19321}',
        chat ? url.path.substring(6) : url.path,
      ),
    );
  }

  @override
  void close({bool force = false}) => client.close(force: force);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (novaApiBaseUrl != 'https://nova.invalid') return;
  testWidgets(
    'standing → restriction → appeal → admin decision → QRIS recovery and signed receipt',
    (tester) async {
      final control = HttpClient();
      Future<void> command(String path, Map<String, Object?> data) async {
        final request = await control.postUrl(
          Uri.http('127.0.0.1:19322', '/$path'),
        );
        request.write(jsonEncode(data));
        final response = await request.close();
        expect(
          await response.transform(utf8.decoder).join(),
          'ok',
          reason: path,
        );
      }

      final previous = HttpOverrides.current;
      final network = _Network();
      HttpOverrides.global = network;
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: 'demo-only',
          appId: '1:123456789:android:123456789abcdef0',
          messagingSenderId: '123456789',
          projectId: 'demo-nova-nchat',
        ),
      );
      final auth = FirebaseAuth.instance;
      await auth.useAuthEmulator(
        '127.0.0.1',
        19319,
        automaticHostMapping: false,
      );
      expect(auth.app.options.projectId, 'demo-nova-nchat');
      FirebaseBootstrap.initialized = true;
      final loc = lookupAppLocalizations(const Locale('en'));
      final random = Random.secure();
      final password = base64Url.encode(
        List.generate(24, (_) => random.nextInt(256)),
      );
      final suffix = DateTime.now().microsecondsSinceEpoch;
      String email(String role) => 'nova-standing-$role-$suffix@example.test';
      Future<String> register(String role) async {
        final user = (await auth.createUserWithEmailAndPassword(
          email: email(role),
          password: password,
        )).user!;
        await command('register', {
          'token': await user.getIdToken(),
          'admin': role == 'admin' || role == 'reviewer',
        });
        return user.uid;
      }

      Future<void> login(String role) async {
        await tester.pumpWidget(const SizedBox());
        await auth.signInWithEmailAndPassword(
          email: email(role),
          password: password,
        );
      }

      addTearDown(() async {
        await auth.signOut();
        HttpOverrides.global = previous;
        control.close(force: true);
        currentUserSettings = null;
      });
      final member = await register('member');
      final reviewer = await register('reviewer');
      final admin = await register('admin');
      StandingRepository repo(String who) => StandingRepository(
        owner: who,
        current: () => auth.currentUser?.uid == who,
        changes: () => const Stream.empty(),
        call: (data) =>
            novaMemberCall('nchatStanding', const Duration(seconds: 8), data),
      );
      Future<void> mount(Widget page, {bool dark = true}) async {
        appTheme = dark ? AppColors.dark : AppColors.light;
        currentUserSettings = SettingsModal(
          darkMode: dark,
          locale: 'en',
          hapticFeedback: false,
        );
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (_, child) => AppNotificationHost(child: child!),
            home: page,
          ),
        );
      }

      Future<void> waitFor(Finder target) async {
        final end = DateTime.now().add(const Duration(seconds: 15));
        while (target.evaluate().isEmpty && DateTime.now().isBefore(end)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(target, findsWidgets, reason: target.toString());
        await tester.pump(const Duration(milliseconds: 400));
      }

      Future<void> tap(Finder target) async {
        await waitFor(target);
        await tester.ensureVisible(target.first);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(target.first);
        await tester.pump(const Duration(milliseconds: 450));
      }

      Finder key(String id) => find.byKey(ValueKey(id));
      final staff = repo(admin);
      for (final level in NChatStanding.values) {
        if (level != NChatStanding.allGood) {
          await staff.issue(
            targetUid: member,
            level: level,
            durationMinutes: level == NChatStanding.suspended ? 0 : 60,
            reason: 'Repeated invitations',
            requestId: level.index.toRadixString(16).padLeft(32, '0'),
          );
        }
        expect((await staff.fetch(targetUid: member)).level, level);
      }
      await login('member');
      final account = repo(member);
      final sanctions = await account.fetch();
      await mount(
        HubScaffold(
          title: loc.ncStanding,
          children: [StandingPanel(uid: member, repository: account)],
        ),
      );
      await waitFor(
        find.text(
          loc.ncStandingHeadline(standingLabel(loc, NChatStanding.suspended)),
        ),
      );
      await expectLater(
        callNovaFunction('watchGetQuota'),
        throwsA(
          isA<MonetizationException>().having(
            (e) => e.reason,
            'reason',
            'standing_restricted',
          ),
        ),
      );
      final id = sanctions.violations
          .firstWhere((v) => v.level == NChatStanding.suspended)
          .id;
      final row = key('standing.violation.$id');
      final reason = key('standing.reason');
      await tap(row);
      await waitFor(reason);
      await tester.enterText(reason, 'The invitations were requested.');
      await tap(key('standing.appeal'));
      await waitFor(find.text(loc.ncStandingPending));
      await login('reviewer');
      await mount(StandingAdminPage(repository: repo(reviewer)), dark: false);
      await tap(row);
      await waitFor(reason);
      await tester.enterText(reason, 'Permission confirmed');
      await tap(key('standing.approve'));
      await tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.widgetWithText(AppButton, loc.ncStandingApprove),
        ),
      );
      await waitFor(find.text(loc.ncStandingApproved));
      await login('admin');
      for (final violation in sanctions.violations.where(
        (item) => item.id != id,
      )) {
        await staff.revoke(violation.id, 'Permission confirmed');
      }
      await login('member');
      expect((await account.fetch()).level, NChatStanding.allGood);
      expect((await callNovaFunction('watchGetQuota'))['limit'], 6);
      final billing = SubscriptionService.instance;
      await mount(const AndroidSubscriptionPage());
      await tap(find.text('Continue'));
      await tap(find.text('Create invoice'));
      final code = find.byType(QrImageView);
      await waitFor(code);
      final tx = (await billing.fetchState()).openInvoice!;
      await command('scan', {
        'image': base64Encode(await qrisPng(tx.qrString!)),
      });
      network.offline = true;
      await expectLater(
        billing.invoice(tx.id),
        throwsA(isA<MonetizationException>()),
      );
      await tester.pumpWidget(const SizedBox());
      network.offline = false;
      await mount(const AndroidSubscriptionPage(), dark: false);
      await tap(find.text('Open invoice'));
      await waitFor(code);
      await tap(key('qris-cancel'));
      await tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.widgetWithText(AppButton, loc.subQrisCancel),
        ),
      );
      await waitFor(find.text(loc.subQrisCancelled));
      expect(
        (await billing.invoice(tx.id)).transaction.status,
        PaymentStatus.cancelled,
      );
      await mount(const AndroidSubscriptionPage());
      await tap(find.text('Continue'));
      await tap(find.text('Create invoice'));
      await waitFor(code);
      final expired = (await billing.fetchState()).openInvoice!;
      await command('expire', {'id': expired.id});
      await tap(find.text(loc.subQrisCheck));
      await tap(find.text(loc.subQrisGenerate));
      await waitFor(code);
      final fresh = (await billing.fetchState()).openInvoice!;
      expect(fresh.id, isNot(expired.id));
      await command('settle', {'id': fresh.id});
      await waitFor(find.text(loc.subQrisReceipt));
      expect(code, findsNothing);
      expect((await billing.restore()).entitlement.active, isTrue);
      expect((await callNovaFunction('watchGetQuota'))['unlimited'], true);
      await tester.pumpWidget(const SizedBox());
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
