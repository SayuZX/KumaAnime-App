import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidPaymentHistoryPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInvoicePage.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

final _server = DateTime.utc(2034, 7, 10, 10);
const _plans = [
  SubscriptionTier(id: 'week', name: 'Nova Mini', price: 8000, period: 'weekly',
      durationDays: 7, description: '', benefits: ['12 episode per hari'],
      entitlement: 'mini', highlight: false, sort: 0),
  SubscriptionTier(id: 'month', name: 'Nova Plus', price: 29000, period: 'monthly',
      durationDays: 30, description: '', benefits: ['Episode tanpa batas', 'Akses lebih awal'],
      entitlement: 'plus', highlight: true, sort: 1),
  SubscriptionTier(id: 'year', name: 'Nova Max', price: 249000, period: 'yearly',
      durationDays: 365, description: '', benefits: ['Episode tanpa batas', 'Lencana Max'],
      entitlement: 'max', highlight: false, sort: 2),
];

Entitlement _member({bool scheduled = false}) => Entitlement(
    active: true, tierId: 'month', tierName: 'Nova Plus', watchQuotaLimit: 0,
    activeUntil: _server.add(const Duration(days: 12)), lifetime: false,
    supporter: false, totalDonated: 0, nextTierName: scheduled ? 'Nova Max' : '',
    nextActiveUntil: scheduled ? _server.add(const Duration(days: 377)) : null);

PaymentTransaction _transaction({String id = 'inv-1', String gateway = 'axiom',
    String kind = 'subscription', int amount = 29000,
    PaymentStatus status = PaymentStatus.pending, int seconds = 1200,
    String title = 'Nova Plus', Map<String, dynamic>? payload, bool scheduled = false}) {
  final paid = status == PaymentStatus.paid;
  return PaymentTransaction(
    id: id, kind: kind, tierId: 'month', label: title, amount: amount,
    currency: 'IDR', gateway: gateway, status: status, createdAt: _server,
    paidAt: paid ? _server : null, history: const [], method: 'qris',
    expiresAt: _server.add(Duration(seconds: seconds)), entitlementApplied: paid,
    activeFrom: paid ? _server.add(Duration(days: scheduled ? 12 : 0)) : null,
    activeUntil: paid ? _server.add(Duration(days: scheduled ? 42 : 30)) : null,
    payload: payload ?? const {'qrString': 'Nova QR display fixture - not a payment'},
  );
}

class _Service implements SubscriptionService {
  final _account = StreamController<void>.broadcast();
  final _invoices = StreamController<InvoiceState>.broadcast();
  Entitlement member = Entitlement.none;
  List<String> methods = ['qris'];
  List<PaymentTransaction> recent = [];
  List<SubscriptionTier> tiers = _plans;
  final orders = <(String, String, String)>[];
  final pages = <String?>[];
  final ledger = <String?, PaymentPage>{};
  Exception? checkoutError;
  Exception? stateError;
  Exception? historyError;
  Completer<void>? checkoutPending;
  Completer<void>? statePending;
  PaymentTransaction transaction = _transaction();
  int restores = 0;
  bool terminalSession = false;

  @override
  Stream<void> get accountChanges => _account.stream;

  @override
  Future<SubscriptionState> fetchState() async {
    await statePending?.future;
    if (stateError != null) throw stateError!;
    return SubscriptionState(tester: false, entitlement: member, serverTime: _server,
      transactions: recent, catalog: SubscriptionCatalog(currency: 'IDR',
        gateway: 'axiom', headline: '', tiers: tiers, methods: methods,
        freeBenefits: const ['6 episode per hari']));
  }

  @override
  Stream<SubscriptionState> watchState() => fetchState().asStream();

  @override
  Future<CheckoutSession> checkoutTier(SubscriptionTier tier,
      {required String method, required String gateway}) async {
    orders.add((tier.id, method, gateway));
    await checkoutPending?.future;
    if (checkoutError != null) throw checkoutError!;
    transaction = _transaction(amount: tier.price, title: tier.name,
      status: terminalSession ? PaymentStatus.paid : PaymentStatus.pending);
    recent = [transaction];
    return CheckoutSession(transactionId: transaction.id, gateway: gateway,
      status: transaction.status, amount: tier.price, currency: 'IDR',
      payload: transaction.payload, expiresAt: transaction.expiresAt, label: tier.name);
  }

  @override
  Future<PaymentPage> history({String? after}) async {
    pages.add(after);
    if (historyError != null) throw historyError!;
    return ledger[after] ?? const PaymentPage(transactions: [], hasMore: false);
  }

  @override
  Future<InvoiceState> invoice(String transactionId) async {
    if (transaction.id != transactionId) throw StateError('Unexpected invoice');
    return InvoiceState(transaction: transaction, serverTime: _server);
  }

  @override
  Stream<InvoiceState> watchInvoice(String transactionId) async* {
    yield await invoice(transactionId);
    yield* _invoices.stream;
  }

  void emit(PaymentTransaction tx) {
    transaction = tx;
    recent = [tx];
    _invoices.add(InvoiceState(transaction: tx, serverTime: _server));
  }

  @override
  Future<SubscriptionState> restore() {
    restores++;
    member = _member();
    return fetchState();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _render = bool.fromEnvironment('NOVA_BILLING_RENDER');
final _boundary = GlobalKey();

Future<void> _show(WidgetTester tester, _Service service, {
    Widget? home, String language = 'en', double scale = 1, bool dark = true,
    Size size = const Size(375, 812), bool loading = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    currentUserSettings = null;
    service._invoices.close();
    service._account.close();
  });
  currentUserSettings = SettingsModal(darkMode: dark, reduceMotion: scale > 1);
  appTheme = dark ? AppColors.dark
      : AppColors.light;
  if (_render && home == null && !loading) {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => precacheImage(
        const AssetImage('assets/launcher_icons/webp/mint.webp'), tester.element(find.byType(SizedBox).first)));
  }
  await tester.pumpWidget(RepaintBoundary(key: _boundary, child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.build(appTheme), locale: Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale), disableAnimations: scale > 1), child: child!),
    home: home ?? AndroidSubscriptionPage(service: service),
  )));
  if (loading) {
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (!_render) return;
  await tester.pump(const Duration(milliseconds: 100));
  await tester.runAsync(() async {
    final image = await (_boundary.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('/tmp/nova-billing-$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('NotoSans')
      ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf'))).load();
    if (_render) {
      await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    }
  });

  testWidgets('small phone: QRIS checkout, paid snapshot and membership sync', (tester) async {
    final service = _Service();
    await _show(tester, service, language: 'id');
    expect(find.text('Gratis'), findsWidgets);
    expect(find.text('6 episode per hari'), findsOneWidget);
    await _shot(tester, 'membership');
    await _tap(tester, find.text('Lanjutkan'));
    expect(find.text('QRIS via AXIOM'), findsOneWidget);
    expect(find.text('Biaya layanan'), findsOneWidget);
    expect(find.text('Rp 0'), findsOneWidget);
    await _shot(tester, 'checkout');
    await _tap(tester, find.text('Buat tagihan'));
    expect(service.orders, [('month', 'qris', 'axiom')]);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Menunggu pembayaran'), findsOneWidget);
    await _shot(tester, 'qris');
    service.member = _member();
    service.emit(_transaction(status: PaymentStatus.paid));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Sudah dibayarkan'), findsOneWidget);
    await _shot(tester, 'paid');
    await _tap(tester, find.text('Selesai'));
    expect(find.textContaining('Aktif sampai'), findsOneWidget);
    expect(find.text('Perpanjang paket'), findsOneWidget);
  });

  testWidgets('landscape: reduced motion, large type, light theme and QRIS payment', (tester) async {
    final service = _Service();
    await _show(tester, service, size: const Size(812, 375), scale: 2, dark: false);
    await _shot(tester, 'landscape');
    await _tap(tester, find.byKey(const ValueKey('tier-week')));
    await _tap(tester, find.text('Continue'));
    expect(find.text('QRIS via AXIOM'), findsOneWidget);
    await _tap(tester, find.text('Create invoice'));
    expect(service.orders, [('week', 'qris', 'axiom')]);
    final qr = find.byType(QrImageView);
    expect(qr, findsOneWidget);
    final bounds = tester.getRect(qr);
    expect(bounds.width, bounds.height);
    expect(bounds.right, lessThanOrEqualTo(tester.getRect(find.textContaining('Scan QRIS')).left));
    await tester.ensureVisible(qr);
    await tester.pumpAndSettle();
    await _shot(tester, 'qris-landscape');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('large type and scheduled plan changes preserve the current period', (tester) async {
    final service = _Service()..member = _member();
    await _show(tester, service, scale: 2, size: const Size(320, 640));
    await _tap(tester, find.byKey(const ValueKey('tier-year')));
    await _tap(tester, find.text('Continue'));
    expect(find.textContaining('Nova Plus remains active until'), findsOneWidget);
    await _tap(tester, find.text('Create invoice'));
    service.member = _member(scheduled: true);
    service.emit(_transaction(status: PaymentStatus.paid, title: 'Nova Max', scheduled: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nova Max starts on'), findsOneWidget);
    await _tap(tester, find.text('Done'));
    expect(find.textContaining('Nova Max starts'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    expect(find.text('Extend plan'), findsNothing);
    await _shot(tester, 'scheduled-large');
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown checkout response retries QRIS and guards double submit', (tester) async {
    final service = _Service()
      ..checkoutError = const MonetizationException('unavailable', 'do-not-show-this');
    await _show(tester, service);
    await _tap(tester, find.text('Continue'));
    await _tap(tester, find.text('Create invoice'));
    expect(find.textContaining('do-not-show-this'), findsNothing);
    expect(find.textContaining('Retry with the same method'), findsOneWidget);
    await _shot(tester, 'recovery');
    service.checkoutError = null;
    service.checkoutPending = Completer<void>();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.tap(find.text('Create invoice'));
    service.checkoutPending!.complete();
    await tester.pumpAndSettle();
    expect(service.orders, [('month', 'qris', 'axiom'), ('month', 'qris', 'axiom')]);
    expect(find.byType(QrImageView), findsOneWidget);
    await _shot(tester, 'qris-retry');
    service.emit(_transaction(payload: const {}));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    service._account.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Sign in with an account first.'), findsOneWidget);
    expect(find.text('inv-1'), findsNothing);
  });

  testWidgets('price changes return to plan review instead of creating another invoice', (tester) async {
    final service = _Service()..checkoutError = const MonetizationException('failed-precondition', 'price_changed');
    await _show(tester, service);
    await _tap(tester, find.text('Continue'));
    await _tap(tester, find.text('Create invoice'));
    expect(find.textContaining('Prices or payment methods changed'), findsOneWidget);
    await _tap(tester, find.text('Review plans'));
    expect(find.text('Choose plan'), findsOneWidget);
    expect(service.orders, [('month', 'qris', 'axiom')]);
  });

  testWidgets('reopen pending invoice and await server confirmation when countdown ends', (tester) async {
    final service = _Service()..transaction = _transaction(seconds: 3);
    service.recent = [service.transaction];
    await _show(tester, service);
    expect(find.text('Continue'), findsNothing);
    await _tap(tester, find.text('Open invoice'));
    expect(find.text('00:00:03'), findsOneWidget);
    service.transaction = _transaction(seconds: 0);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('Payment window closed'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Choose another plan'), findsNothing);
    service.emit(_transaction(status: PaymentStatus.expired));
    await tester.pumpAndSettle();
    expect(find.text('Expired'), findsOneWidget);
    await _shot(tester, 'expired');
    await _tap(tester, find.text('Choose another plan'));
    expect(find.text('Continue'), findsOneWidget);
    expect(service.orders, isEmpty);
  });

  testWidgets('paginated history opens correct invoice and routes failed payment to plans', (tester) async {
    final service = _Service();
    final failed = _transaction(id: 'older', title: 'Nova Mini', status: PaymentStatus.failed);
    service.transaction = failed;
    service.ledger[null] = PaymentPage(transactions: [_transaction(status: PaymentStatus.paid)], hasMore: true);
    service.ledger['inv-1'] = PaymentPage(transactions: [failed], hasMore: false);
    await _show(tester, service, size: const Size(768, 1024), dark: false);
    await _tap(tester, find.byTooltip('Transaction history'));
    await _tap(tester, find.text('Load older transactions'));
    expect(service.pages, [null, 'inv-1']);
    expect(find.text('Nova Plus'), findsOneWidget);
    await _shot(tester, 'history-tablet');
    await _tap(tester, find.text('Nova Mini'));
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('older'), findsOneWidget);
    await _shot(tester, 'failed');
    await _tap(tester, find.text('Choose another plan'));
    expect(find.text('Choose plan'), findsOneWidget);
    expect(service.orders, isEmpty);
  });

  testWidgets('empty history stays recoverable', (tester) async {
    final service = _Service();
    await _show(tester, service, home: AndroidPaymentHistoryPage(service: service));
    expect(find.text('No transactions yet.'), findsOneWidget);
    service.ledger[null] = PaymentPage(transactions: [_transaction()], hasMore: false);
    await _tap(tester, find.byTooltip('Refresh'));
    expect(find.text('Waiting for payment'), findsOneWidget);
  });

  testWidgets('history keeps receipts offline but erases them when access is revoked', (tester) async {
    final service = _Service();
    service.ledger[null] = PaymentPage(transactions: [_transaction()], hasMore: false);
    await _show(tester, service, home: AndroidPaymentHistoryPage(service: service));
    service.historyError = const MonetizationException('unavailable', 'network_unavailable');
    await _tap(tester, find.byTooltip('Refresh'));
    expect(find.text('Waiting for payment'), findsOneWidget);
    service.historyError = const MonetizationException('permission-denied', 'not_allowed');
    await _tap(tester, find.text('Retry'));
    expect(find.text('Waiting for payment'), findsNothing);
    expect(find.text('Nova Plus'), findsNothing);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text("This isn't available for your account yet."), findsOneWidget);
  });

  testWidgets('loading, safe failure, unavailable methods and account restore', (tester) async {
    final service = _Service()
      ..statePending = Completer<void>()
      ..stateError = const MonetizationException('unavailable', 'private-detail')
      ..methods = [];
    await _show(tester, service, loading: true);
    expect(find.byType(MonoLoading), findsOneWidget);
    service.statePending!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('private-detail'), findsNothing);
    service.stateError = null;
    await _tap(tester, find.text('Retry'));
    expect(find.text('Continue'), findsNothing);
    expect(find.text("This payment method isn't available."), findsOneWidget);
    await _tap(tester, find.text('Restore membership'));
    expect(service.restores, 1);
    expect(find.textContaining('Active until'), findsOneWidget);
    expect(service.orders, isEmpty);
  });

  testWidgets('leaving checkout before confirmation does not create an invoice', (tester) async {
    final service = _Service();
    await _show(tester, service);
    await _tap(tester, find.text('Continue'));
    expect(find.text('One payment. No automatic renewal.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Choose plan'), findsOneWidget);
    expect(service.orders, isEmpty);
    expect(find.text('Open invoice'), findsNothing);
    await _shot(tester, 'checkout-abandoned');
  });

  testWidgets('a denied restore clears the old plan and history until fresh access', (tester) async {
    final service = _Service()..member = _member(scheduled: true);
    await _show(tester, service);
    await _tap(tester, find.text('Plan details'));
    expect(find.text('No daily episode limit'), findsOneWidget);
    service.stateError = const MonetizationException('permission-denied', 'account_blocked');
    await _tap(tester, find.text('Restore membership'));
    expect(find.text("This isn't available for your account yet."), findsOneWidget);
    expect(find.textContaining('Active until'), findsNothing);
    expect(find.textContaining('Nova Max starts'), findsNothing);
    expect(find.text('No daily episode limit'), findsNothing);
    expect(find.byTooltip('Transaction history'), findsNothing);
    await _shot(tester, 'restore-denied');
    service.stateError = null;
    service.member = Entitlement.none;
    await _tap(tester, find.text('Retry'));
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Extend plan'), findsNothing);
    expect(service.orders, isEmpty);
  });

  testWidgets('a stale payment code disappears on throttle and cancellation', (tester) async {
    final service = _Service();
    await _show(tester, service, home: PaymentInvoicePage(
        service: service, transactionId: 'inv-1', allowPayment: true));
    expect(find.byType(QrImageView), findsOneWidget);
    service._invoices.addError(const MonetizationException('resource-exhausted', 'rate_limited'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Too many requests. Wait a moment and try again.'), findsOneWidget);
    service.emit(_transaction());
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    service.emit(_transaction(status: PaymentStatus.cancelled));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Choose another plan'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(service.orders, isEmpty);
  });

  testWidgets('refunded receipts never offer a second payment', (tester) async {
    final service = _Service()..transaction = _transaction(status: PaymentStatus.refunded);
    await _show(tester, service, home: PaymentInvoicePage(
        service: service, transactionId: 'inv-1', allowPayment: true));
    expect(find.text('This payment was refunded.'), findsOneWidget);
    expect(find.text('Choose another plan'), findsNothing);
    expect(find.byType(QrImageView), findsNothing);
    expect(service.orders, isEmpty);
  });

  testWidgets('loss of invoice access removes the code, reference and payment action', (tester) async {
    final service = _Service();
    await _show(tester, service, home: PaymentInvoicePage(
        service: service, transactionId: 'inv-1', allowPayment: true));
    expect(find.byType(QrImageView), findsOneWidget);
    service._invoices.addError(const MonetizationException('permission-denied', 'not_allowed'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('inv-1'), findsNothing);
    expect(find.text('Check status'), findsNothing);
    expect(find.text("This isn't available for your account yet."), findsOneWidget);
  });

  testWidgets('checkout distinguishes disabled billing from a signed-out account', (tester) async {
    final service = _Service()
      ..checkoutError = const MonetizationException('permission-denied', 'feature_disabled');
    await _show(tester, service);
    await _tap(tester, find.text('Continue'));
    await _tap(tester, find.text('Create invoice'));
    expect(find.text("This isn't available for your account yet."), findsOneWidget);
    expect(find.text('Create invoice'), findsNothing);
    expect(find.text('Sign in with an account first.'), findsNothing);
    service._account.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Sign in with an account first.'), findsOneWidget);
    expect(find.text("This isn't available for your account yet."), findsNothing);
  });

  testWidgets('legacy receipts and donations never expose QR or payment actions', (tester) async {
    final legacy = _transaction(id: 'old', gateway: 'legacy');
    final donation = _transaction(id: 'gift', kind: 'donation', status: PaymentStatus.failed);
    final service = _Service()..recent = [legacy, donation];
    service.ledger[null] = PaymentPage(transactions: service.recent, hasMore: false);
    await _show(tester, service);
    expect(find.text('Continue'), findsOneWidget);
    await _tap(tester, find.byTooltip('Transaction history'));
    for (final receipt in service.recent) {
      service.transaction = receipt;
      await _tap(tester, find.byKey(ValueKey(receipt.id)));
      expect(find.text(receipt.id), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Check status'), findsNothing);
      expect(find.text('Choose another plan'), findsNothing);
      await _tap(tester, find.text('Done'));
    }
    expect(service.orders, isEmpty);
  });

  testWidgets('blocked catalog keeps pending invoices read-only', (tester) async {
    final service = _Service()..methods = [];
    service.recent = [service.transaction];
    service.ledger[null] = PaymentPage(transactions: service.recent, hasMore: false);
    await _show(tester, service);
    expect(find.text('Open invoice'), findsNothing);
    await _tap(tester, find.byTooltip('Transaction history'));
    await _tap(tester, find.text('Nova Plus'));
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    expect(service.orders, isEmpty);
  });

  testWidgets('replayed terminal session never shows a payable QR', (tester) async {
    final service = _Service()..terminalSession = true;
    await _show(tester, service);
    await _tap(tester, find.text('Continue'));
    await _tap(tester, find.text('Create invoice'));
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Paid'), findsOneWidget);
  });

  testWidgets('pending without instructions stays recoverable after offline status error', (tester) async {
    final service = _Service()..transaction = _transaction(payload: const {});
    await _show(tester, service, home: PaymentInvoicePage(
        service: service, transactionId: 'inv-1', allowPayment: true));
    expect(find.textContaining('Instructions unavailable'), findsOneWidget);
    service._invoices.addError(const MonetizationException('unavailable', 'internal-message'));
    await tester.pumpAndSettle();
    expect(find.textContaining('internal-message'), findsNothing);
    expect(find.textContaining('Unable to connect'), findsOneWidget);
    service.transaction = _transaction();
    await _tap(tester, find.text('Check status'));
    expect(find.byType(QrImageView), findsOneWidget);
    expect(service.orders, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
