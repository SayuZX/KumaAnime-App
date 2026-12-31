import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/decorations/nova_2027_decoration.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidPaymentHistoryPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationWidgets.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInstructions.dart';
import 'package:kumaanime/ui/android/pages/monetization/paymentInvoicePage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'nova_capture.dart';

final _server = DateTime.utc(2034, 7, 10, 10);
List<SubscriptionTier> _plans({required bool id}) => [
  SubscriptionTier(
    id: 'week',
    name: 'Nova Mini',
    price: 8000,
    period: 'weekly',
    durationDays: 7,
    description: '',
    benefits: [id ? '12 episode per hari' : '12 episodes a day'],
    entitlement: 'mini',
    highlight: false,
    sort: 0,
  ),
  SubscriptionTier(
    id: 'month',
    name: 'Nova Plus',
    price: 29000,
    period: 'monthly',
    durationDays: 30,
    description: '',
    benefits: id
        ? const ['Episode tanpa batas', 'Akses lebih awal']
        : const ['Unlimited episodes', 'Early access'],
    entitlement: 'plus',
    highlight: true,
    sort: 1,
  ),
  SubscriptionTier(
    id: 'year',
    name: 'Nova Max',
    price: 249000,
    period: 'yearly',
    durationDays: 365,
    description: '',
    benefits: id
        ? const ['Episode tanpa batas', 'Lencana Max']
        : const ['Unlimited episodes', 'Max badge'],
    entitlement: 'max',
    highlight: false,
    sort: 2,
  ),
];

Entitlement _member({bool scheduled = false}) => Entitlement(
  active: true,
  tierId: 'month',
  tierName: 'Nova Plus',
  watchQuotaLimit: 0,
  activeUntil: _server.add(const Duration(days: 12)),
  lifetime: false,
  supporter: false,
  totalDonated: 0,
  nextTierName: scheduled ? 'Nova Max' : '',
  nextActiveUntil: scheduled ? _server.add(const Duration(days: 377)) : null,
);

const _codes = {
  8000: '00020101021226290014ID.CO.QRIS.WWW0107FIXTURE520400005303360540480005802ID5912NOVA SANDBOX6007JAKARTA6304852A',
  29000: '00020101021226290014ID.CO.QRIS.WWW0107FIXTURE5204000053033605405290005802ID5912NOVA SANDBOX6007JAKARTA630421CE',
  249000: '00020101021226290014ID.CO.QRIS.WWW0107FIXTURE52040000530336054062490005802ID5912NOVA SANDBOX6007JAKARTA6304E265',
};

PaymentTransaction _transaction({
  String id = 'inv-1',
  String gateway = 'axiom',
  String kind = 'subscription',
  int amount = 29000,
  PaymentStatus status = PaymentStatus.pending,
  int seconds = 1200,
  String title = 'Nova Plus',
  Map<String, dynamic>? payload,
  bool scheduled = false,
  String? issue,
  bool? applied,
  DateTime? activeUntil,
}) {
  final paid = status == PaymentStatus.paid;
  return PaymentTransaction(
    id: id,
    kind: kind,
    tierId: 'month',
    label: title,
    amount: amount,
    currency: 'IDR',
    gateway: gateway,
    status: status,
    createdAt: _server,
    paidAt: paid ? _server : null,
    history: const [],
    method: 'qris',
    expiresAt: _server.add(Duration(seconds: seconds)),
    entitlementApplied: applied ?? paid,
    issue: issue,
    activeFrom: paid ? _server.add(Duration(days: scheduled ? 12 : 0)) : null,
    activeUntil: paid
        ? activeUntil ?? _server.add(Duration(days: scheduled ? 42 : 30))
        : null,
    payload:
        payload ??
        (status == PaymentStatus.pending
            ? {'qrString': _codes[amount]!, 'merchantName': 'NOVA SANDBOX'}
            : const {}),
  );
}

class _Service implements SubscriptionService {
  final _account = StreamController<void>.broadcast();
  final _invoices = StreamController<InvoiceState>.broadcast();
  Entitlement member = Entitlement.none;
  List<String> methods = ['qris'];
  String? unavailableReason;
  int cancels = 0;
  int reads = 0;
  String newId = 'inv-1';
  Completer<void>? invoicePending;
  Completer<InvoiceState>? cancellation;
  List<PaymentTransaction> recent = [];
  List<SubscriptionTier>? tiers;
  bool indonesian = false;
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
    return SubscriptionState(
      tester: false,
      entitlement: member,
      serverTime: _server,
      transactions: recent,
      catalog: SubscriptionCatalog(
        currency: 'IDR',
        gateway: 'axiom',
        headline: '',
        tiers: tiers ??= _plans(id: indonesian),
        methods: methods,
        unavailableReason: unavailableReason,
        freeBenefits: [indonesian ? '6 episode per hari' : '6 episodes a day'],
      ),
    );
  }

  @override
  Stream<SubscriptionState> watchState() => fetchState().asStream();

  @override
  Future<CheckoutSession> checkoutTier(
    SubscriptionTier tier, {
    required String method,
    required String gateway,
  }) async {
    orders.add((tier.id, method, gateway));
    await checkoutPending?.future;
    if (checkoutError != null) throw checkoutError!;
    transaction = _transaction(
      id: newId,
      amount: tier.price,
      title: tier.name,
      status: terminalSession ? PaymentStatus.paid : PaymentStatus.pending,
    );
    recent = [transaction];
    return CheckoutSession(
      transactionId: transaction.id,
      gateway: gateway,
      status: transaction.status,
      amount: tier.price,
      currency: 'IDR',
      payload: transaction.payload,
      expiresAt: transaction.expiresAt,
      label: tier.name,
    );
  }

  @override
  Future<PaymentPage> history({String? after}) async {
    pages.add(after);
    if (historyError != null) throw historyError!;
    return ledger[after] ?? const PaymentPage(transactions: [], hasMore: false);
  }

  @override
  Future<InvoiceState> cancelInvoice(String transactionId) async {
    cancels++;
    if (transaction.id != transactionId)
      throw StateError('Unexpected cancellation');
    if (cancellation != null) return cancellation!.future;
    transaction = _transaction(
      id: transactionId,
      status: PaymentStatus.cancelled,
    );
    recent = [transaction];
    return InvoiceState(transaction: transaction, serverTime: _server);
  }

  @override
  Future<InvoiceState> invoice(String transactionId) async {
    reads++;
    await invoicePending?.future;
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

class _QrPicker extends FilePickerPlatform {
  final saved = Completer<({String name, String type, Uint8List png})>();

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved.complete((name: fileName, type: mimeType, png: bytes));
    return Uri.file('/downloads/$fileName');
  }
}

const _render = bool.fromEnvironment('NOVA_BILLING_RENDER');
const _capture = String.fromEnvironment('NOVA_CAPTURE_DIR') != '';
final _boundary = GlobalKey();

Future<void> _show(
  WidgetTester tester,
  _Service service, {
  Widget? home,
  String language = 'en',
  double scale = 1,
  bool dark = true,
  Size size = const Size(375, 812),
  bool loading = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    currentUserSettings = null;
    service._invoices.close();
    service._account.close();
  });
  service.indonesian = language == 'id';
  currentUserSettings = SettingsModal(darkMode: dark, reduceMotion: scale > 1);
  appTheme = dark ? AppColors.dark : AppColors.light;
  if ((_capture || _render) && home == null && !loading) {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => precacheImage(
        ResizeImage.resizeIfNeeded(
          60,
          null,
          AssetImage(dark
              ? 'assets/launcher_icons/preview/nova_premium_aurora.webp'
              : 'assets/launcher_icons/preview/nova_premium_glacier.webp'),
        ),
        tester.element(find.byType(SizedBox).first),
      ),
    );
  }
  final content = home ?? AndroidSubscriptionPage(service: service);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(appTheme),
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: scale > 1,
          ),
          child: child!,
        ),
        home: content is AndroidSubscriptionPage
            ? NovaEventScope(now: () => DateTime.utc(2027, 1, 1), child: content)
            : content,
      ),
    ),
  );
  if (loading) {
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
  if (content is AndroidSubscriptionPage) {
    final scope = SeasonalScheduler.maybeOf(tester.element(find.byType(AndroidSubscriptionPage)));
    expect(scope?.primary.value?.id, 'nova_day_01');
    expect(find.byType(SeasonalBannerDecoration), findsNothing);
    expect(find.byType(Nova2027Decoration), findsNothing);
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _shot(WidgetTester tester, String name) async {
  await captureNova(tester, 'billing-$name');
  if (!_render) return;
  await tester.pump(const Duration(milliseconds: 100));
  await tester.runAsync(() async {
    final image =
        await (_boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary)
            .toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('/tmp/nova-billing-$name.png')
        .writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  setUpAll(SeasonalCalendar.load);

  testWidgets(
    'download is a square PNG with exact modules and an opaque four-module quiet zone',
    (tester) async {
      final data = _codes[29000]!;
      final png = await tester.runAsync(() => qrisPng(data));
      final bitmap = image.decodePng(png!)!;
      final matrix = QrImage(
        QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
      );
      expect(bitmap.width, bitmap.height);
      final scale = bitmap.width ~/ (matrix.moduleCount + 8);
      expect(scale, greaterThanOrEqualTo(4));
      for (var row = -4; row < matrix.moduleCount + 4; row++) {
        for (var col = -4; col < matrix.moduleCount + 4; col++) {
          final pixel = bitmap.getPixel(
            (col + 4) * scale + scale ~/ 2,
            (row + 4) * scale + scale ~/ 2,
          );
          final ink =
              row >= 0 &&
              col >= 0 &&
              row < matrix.moduleCount &&
              col < matrix.moduleCount &&
              matrix.isDark(row, col);
          expect(pixel.a, 255);
          expect(pixel.r, ink ? 0 : 255);
        }
      }
    },
  );

  testWidgets(
    'download action passes a scanner-ready PNG to the system save picker',
    (tester) async {
      final service = _Service();
      final original = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = original);
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      final button = tester.widget<AppButton>(
        find.byKey(const ValueKey('qris-download')),
      );
      final saved = await tester.runAsync(() async {
        final picker = _QrPicker();
        FilePickerPlatform.instance = picker;
        button.onPressed!();
        return picker.saved.future.timeout(const Duration(seconds: 3));
      });
      await tester.pumpAndSettle();
      expect(saved!.type, 'image/png');
      expect(saved.name, endsWith('.png'));
      expect(image.decodePng(saved.png)!.width, greaterThan(300));
      expect(find.byType(QrImageView), findsOneWidget);
      expect(service.orders, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'provider activation and temporary outage explain why checkout is disabled',
    (tester) async {
      final service = _Service()
        ..methods = []
        ..unavailableReason = 'gateway_unavailable';
      await _show(tester, service);
      expect(
        find.textContaining('QRIS is temporarily unavailable'),
        findsOneWidget,
      );
      expect(find.text('Continue'), findsNothing);
      await _shot(tester, 'outage');
      service.unavailableReason = 'qris_inactive';
      await _tap(tester, find.text('Retry'));
      expect(find.textContaining('hasn’t activated QRIS'), findsOneWidget);
      await _shot(tester, 'inactive');
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Continue'), findsNothing);
      expect(service.orders, isEmpty);
    },
  );

  testWidgets(
    'payment in progress on another device opens its invoice without reissuing',
    (tester) async {
      final service = _Service()
        ..checkoutError = const MonetizationException(
          'failed-precondition',
          'payment_in_progress',
        );
      service.transaction = _transaction(id: 'other-device');
      service.ledger[null] = PaymentPage(
        transactions: [service.transaction],
        hasMore: false,
      );
      await _show(tester, service);
      await _tap(tester, find.text('Continue'));
      await _tap(tester, find.text('Create invoice'));
      expect(find.text('other-device'), findsOneWidget);
      expect(find.text('NOVA SANDBOX'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(service.orders, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'cancellation needs confirmation and provider result, then removes payment actions',
    (tester) async {
      final service = _Service();
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      await _tap(tester, find.byKey(const ValueKey('qris-cancel')));
      expect(find.textContaining('Don’t use a saved code'), findsOneWidget);
      await _tap(tester, find.text('Keep invoice'));
      expect(service.cancels, 0);
      expect(find.byType(QrImageView), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('qris-cancel')));
      await _tap(
        tester,
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Cancel payment'),
        ),
      );
      expect(service.cancels, 1);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.byKey(const ValueKey('qris-download')), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Choose another plan'), findsOneWidget);
    },
  );

  testWidgets(
    'settlement racing cancellation wins; no stale QR or second payment is offered',
    (tester) async {
      final service = _Service()..cancellation = Completer<InvoiceState>();
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      await _tap(tester, find.byKey(const ValueKey('qris-cancel')));
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Cancel payment'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(QrImageView), findsNothing);
      service.cancellation!.complete(
        InvoiceState(
          transaction: _transaction(status: PaymentStatus.paid),
          serverTime: _server,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('Payment receipt'), findsOneWidget);
      expect(find.text('Choose another plan'), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
    },
  );

  testWidgets(
    'expired QR regeneration revalidates price and opens the fresh invoice only once',
    (tester) async {
      final service = _Service()
        ..transaction = _transaction(status: PaymentStatus.expired)
        ..newId = 'fresh';
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      expect(find.byType(QrImageView), findsNothing);
      await _tap(tester, find.text('Generate new QRIS'));
      expect(service.orders, [('month', 'qris', 'axiom')]);
      expect(find.text('fresh'), findsOneWidget);
      expect(find.text('inv-1'), findsNothing);
      expect(find.byType(QrImageView), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a delayed settlement blocks regeneration for a previously expired QR',
    (tester) async {
      final service = _Service()
        ..transaction = _transaction(status: PaymentStatus.expired);
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      service.transaction = _transaction(status: PaymentStatus.paid);
      service.recent = [service.transaction];
      await _tap(tester, find.text('Generate new QRIS'));
      expect(service.orders, isEmpty);
      expect(find.text('Payment receipt'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
    },
  );

  testWidgets(
    'an ambiguous void hides the QR and resumes status checks without assuming cancellation',
    (tester) async {
      final service = _Service()..cancellation = Completer<InvoiceState>();
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      await _tap(tester, find.byKey(const ValueKey('qris-cancel')));
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Cancel payment'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      service.transaction = _transaction(issue: 'payment_unverified');
      service.cancellation!.completeError(
        const MonetizationException('unavailable', 'payment_unverified'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.textContaining('couldn’t verify'), findsOneWidget);
      expect(find.text('Check status'), findsOneWidget);
      service.emit(_transaction(status: PaymentStatus.cancelled));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(service.cancels, 1);
    },
  );

  testWidgets('a changed quote prevents regeneration without plan review', (
    tester,
  ) async {
    final service = _Service()
      ..transaction = _transaction(
        status: PaymentStatus.expired,
        amount: 28000,
      );
    await _show(
      tester,
      service,
      home: PaymentInvoicePage(
        service: service,
        transactionId: 'inv-1',
        allowPayment: true,
      ),
    );
    await _tap(tester, find.text('Generate new QRIS'));
    expect(
      find.textContaining('Prices or payment methods changed'),
      findsOneWidget,
    );
    expect(find.text('Generate new QRIS'), findsNothing);
    expect(find.text('Choose another plan'), findsOneWidget);
    expect(service.orders, isEmpty);
  });

  testWidgets(
    'return from wallet hides stale instructions even during check cooldown',
    (tester) async {
      final service = _Service();
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      await _tap(tester, find.text('Check status'));
      expect(service.reads, 2);
      service.invoicePending = Completer<void>();
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(find.byType(QrImageView), findsNothing);
      service.transaction = _transaction(status: PaymentStatus.paid);
      service.invoicePending!.complete();
      await tester.pumpAndSettle();
      expect(service.reads, 3);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'unverified and unknown states never prompt payment; paid access is reconciled',
    (tester) async {
      final service = _Service()
        ..transaction = _transaction(status: PaymentStatus.unknown);
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      expect(find.text('Checking payment'), findsOneWidget);
      service.emit(_transaction(issue: 'payment_unverified'));
      await tester.pumpAndSettle();
      expect(find.textContaining('couldn’t verify'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Cancel payment'), findsNothing);
      service.emit(_transaction(status: PaymentStatus.paid, applied: false));
      await tester.pumpAndSettle();
      expect(service.restores, 1);
      expect(find.textContaining('checking your membership'), findsOneWidget);
      expect(find.text('Restore membership'), findsOneWidget);
      service.emit(_transaction(status: PaymentStatus.paid));
      await tester.pumpAndSettle();
      expect(find.text('Restore membership'), findsNothing);
      expect(find.text('Done'), findsOneWidget);
    },
  );

  testWidgets(
    'an unresponsive invoice offers a bounded retry; late data cannot reveal old account',
    (tester) async {
      final service = _Service()..invoicePending = Completer<void>();
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
        loading: true,
      );
      await tester.pump(const Duration(seconds: 46));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      service._account.add(null);
      await tester.pump();
      service.invoicePending!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('inv-1'), findsNothing);
      expect(find.text('Sign in with an account first.'), findsOneWidget);
    },
  );

  for (final premium in [false, true]) {
    testWidgets('membership details work without seasonal art: premium=$premium', (
      tester,
    ) async {
      final service = _Service();
      if (premium) service.member = _member();
      await _show(
        tester,
        service,
        scale: 1.5,
        home: AndroidSubscriptionPage(service: service),
      );
      expect(find.textContaining('2027'), findsNothing);
      final benefit = find.text(premium ? 'No daily episode limit' : '6 episodes a day');
      expect(benefit, findsNothing);
      await _tap(tester, find.text('Plan details'));
      expect(benefit, findsOneWidget);
      await _tap(tester, find.text('Plan details'));
      expect(benefit, findsNothing);
      expect(service.orders, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('tablet: rates and benefits follow the selected plan, not the default', (tester) async {
    final service = _Service();
    await _show(tester, service, size: const Size(768, 1024), dark: false);
    expect(find.text('About Rp 1,143/day'), findsOneWidget);
    expect(find.text('About Rp 967/day'), findsOneWidget);
    expect(find.text('About Rp 682/day'), findsOneWidget);
    expect(find.text('Early access'), findsOneWidget);
    expect(find.text('One payment. No automatic renewal.'), findsOneWidget);
    await _shot(tester, 'plans-en-light');
    await _tap(tester, find.byKey(const ValueKey('tier-year')));
    expect(find.text('Rp 249,000'), findsNWidgets(2));
    expect(find.text('Early access'), findsNothing);
    expect(find.text('Max badge'), findsOneWidget);
    await _tap(tester, find.text('Compare benefits'));
    final sheet = find.byType(BottomSheet);
    for (final benefit in ['12 episodes a day', 'Early access', 'Max badge', '6 episodes a day']) {
      expect(find.descendant(of: sheet, matching: find.text(benefit)), findsOneWidget);
    }
    await _shot(tester, 'benefits-en-light');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Nova Together'));
    expect(find.textContaining('Personal voice and video calls stay free.'), findsOneWidget);
    expect(service.orders, isEmpty);
  });

  testWidgets('settled receipt awaiting access does not sell a second plan', (tester) async {
    final service = _Service()..transaction = _transaction(status: PaymentStatus.paid, applied: false);
    service.recent = [service.transaction];
    await _show(tester, service, dark: false);
    expect(find.text('Free'), findsOneWidget);
    expect(find.textContaining('Don’t pay again.'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    expect(find.text('Open invoice'), findsNothing);
    expect(find.text('Restore membership'), findsOneWidget);
    expect(service.restores, 0);
    expect(service.reads, 0);
    await _shot(tester, 'activation-pending');
    service.recent = [_transaction(status: PaymentStatus.paid)];
    await _tap(tester, find.text('Restore membership'));
    expect(find.textContaining('Active until'), findsOneWidget);
    expect(find.text('Extend plan'), findsOneWidget);
    expect(find.text('Payment receipt'), findsNothing);
    expect(service.orders, isEmpty);
    await _shot(tester, 'active-en-light');
  });

  testWidgets('an unconfirmed invoice never invites a second payment', (tester) async {
    final service = _Service()..recent = [_transaction(status: PaymentStatus.unknown)];
    await _show(tester, service, language: 'id', dark: false);
    final loc = AppLocalizations.of(tester.element(find.byType(AndroidSubscriptionPage)));
    expect(find.text(loc.subQrisChecking), findsOneWidget);
    expect(find.text(loc.monStatusWaitingPayment), findsNothing);
    expect(find.text('Lanjutkan'), findsNothing);
    expect(find.text('Buka tagihan'), findsOneWidget);
    await _shot(tester, 'checking-id-light');
    expect(service.orders, isEmpty);
  });

  testWidgets('lifetime members can inspect their benefits without an upsell', (tester) async {
    final service = _Service()
      ..member = const Entitlement(
        active: true,
        tierId: 'lifetime',
        tierName: 'Nova Pro',
        activeUntil: null,
        lifetime: true,
        supporter: false,
        totalDonated: 0,
        watchQuotaLimit: 0,
      );
    await _show(tester, service, dark: false, language: 'id');
    expect(find.text('Selamanya'), findsOneWidget);
    expect(find.text('Perpanjang paket'), findsNothing);
    expect(find.text('Lanjutkan'), findsNothing);
    expect(find.text('Pilih paket'), findsNothing);
    await _tap(tester, find.text('Detail paket'));
    expect(find.text('Episode tanpa batas harian'), findsOneWidget);
    await _shot(tester, 'lifetime-id-light');
    expect(service.orders, isEmpty);
  });

  testWidgets('expired entitlement uses the latest completed paid period only', (tester) async {
    final last = _server.subtract(const Duration(days: 1));
    final service = _Service()
      ..recent = [
        _transaction(id: 'new', status: PaymentStatus.paid),
        _transaction(id: 'last', status: PaymentStatus.paid, activeUntil: last),
        _transaction(
          id: 'old',
          status: PaymentStatus.paid,
          activeUntil: last.subtract(const Duration(days: 30)),
        ),
      ];
    await _show(tester, service);
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Paid period ended ${MonoFormat.dateTime(last, 'en')}'), findsOneWidget);
    expect(find.text('Extend plan'), findsNothing);
    expect(service.orders, isEmpty);
  });

  testWidgets('an ended plan shows its date and lifetime access has no daily estimate', (tester) async {
    final service = _Service()
      ..member = Entitlement(
        tierId: 'month',
        tierName: 'Nova Plus',
        activeUntil: _server.subtract(const Duration(days: 1)),
        lifetime: false,
        supporter: false,
        totalDonated: 0,
      )
      ..tiers = const [
        SubscriptionTier(
          id: 'lifetime',
          name: 'Nova Pro',
          description: '',
          price: 398000,
          period: 'lifetime',
          durationDays: 0,
          benefits: [],
          entitlement: 'pro',
          highlight: false,
          sort: 0,
          grants: TierGrants(watchQuotaLimit: 0),
        ),
      ];
    await _show(tester, service, size: const Size(320, 640), scale: 2);
    expect(find.textContaining('Plan ended'), findsOneWidget);
    expect(find.text('Lifetime'), findsOneWidget);
    expect(find.text('No daily episode limit'), findsOneWidget);
    expect(find.textContaining('/day'), findsNothing);
    expect(find.text('Extend plan'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(service.orders, isEmpty);
  });

  testWidgets('small phone: QRIS checkout, paid snapshot and membership sync', (
    tester,
  ) async {
    final service = _Service();
    await _show(tester, service, language: 'id');
    expect(find.text('Gratis'), findsWidgets);
    expect(find.text('6 episode per hari'), findsNothing);
    expect(find.text('Sekitar Rp 1.143/hari'), findsOneWidget);
    expect(find.text('Sekali bayar, tanpa perpanjangan otomatis.'), findsOneWidget);
    await _shot(tester, 'membership');
    await _tap(tester, find.text('Bandingkan manfaat'));
    expect(find.text('6 episode per hari'), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('Akses lebih awal')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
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
    expect(find.textContaining('Pindai QRIS'), findsNothing);
    await _tap(tester, find.text('Cara bayar'));
    expect(find.textContaining('Pindai QRIS'), findsOneWidget);
    expect(find.textContaining('Cocokkan nama merchant'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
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

  testWidgets(
    'landscape: reduced motion, large type, light theme and QRIS payment',
    (tester) async {
      final service = _Service();
      await _show(
        tester,
        service,
        size: const Size(812, 375),
        scale: 2,
        dark: false,
      );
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
      expect(
        bounds.right,
        lessThanOrEqualTo(tester.getRect(find.text('How to pay')).left),
      );
      await tester.ensureVisible(qr);
      await tester.pumpAndSettle();
      await _shot(tester, 'qris-landscape');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'large type and scheduled plan changes preserve the current period',
    (tester) async {
      final service = _Service()..member = _member();
      await _show(tester, service, scale: 2, size: const Size(320, 640));
      await _tap(tester, find.byKey(const ValueKey('tier-year')));
      await _tap(tester, find.text('Continue'));
      expect(
        find.textContaining('Nova Plus remains active until'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Create invoice'));
      service.member = _member(scheduled: true);
      service.emit(
        _transaction(
          status: PaymentStatus.paid,
          title: 'Nova Max',
          scheduled: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Nova Max starts on'), findsOneWidget);
      await _tap(tester, find.text('Done'));
      expect(find.textContaining('Nova Max starts'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
      expect(find.text('Extend plan'), findsNothing);
      await _shot(tester, 'scheduled-large');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown checkout response retries QRIS and guards double submit',
    (tester) async {
      final service = _Service()
        ..checkoutError = const MonetizationException(
          'unavailable',
          'do-not-show-this',
        );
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
      expect(service.orders, [
        ('month', 'qris', 'axiom'),
        ('month', 'qris', 'axiom'),
      ]);
      expect(find.byType(QrImageView), findsOneWidget);
      await _shot(tester, 'qris-retry');
      service.emit(_transaction(payload: const {}));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      service._account.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Sign in with an account first.'), findsOneWidget);
      expect(find.text('inv-1'), findsNothing);
    },
  );

  testWidgets(
    'price changes return to plan review instead of creating another invoice',
    (tester) async {
      final service = _Service()
        ..checkoutError = const MonetizationException(
          'failed-precondition',
          'price_changed',
        );
      await _show(tester, service);
      await _tap(tester, find.text('Continue'));
      await _tap(tester, find.text('Create invoice'));
      expect(
        find.textContaining('Prices or payment methods changed'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Review plans'));
      expect(find.text('Choose plan'), findsOneWidget);
      expect(service.orders, [('month', 'qris', 'axiom')]);
    },
  );

  testWidgets(
    'reopen pending invoice and await server confirmation when countdown ends',
    (tester) async {
      final service = _Service()..transaction = _transaction(seconds: 3);
      service.recent = [service.transaction];
      await _show(tester, service);
      expect(find.text('Continue'), findsNothing);
      await _shot(tester, 'open-invoice');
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
    },
  );

  testWidgets(
    'paginated history opens correct invoice and routes failed payment to plans',
    (tester) async {
      final service = _Service();
      final failed = _transaction(
        id: 'older',
        title: 'Nova Mini',
        status: PaymentStatus.failed,
      );
      service.transaction = failed;
      service.ledger[null] = PaymentPage(
        transactions: [_transaction(status: PaymentStatus.paid)],
        hasMore: true,
      );
      service.ledger['inv-1'] = PaymentPage(
        transactions: [failed],
        hasMore: false,
      );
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
    },
  );

  testWidgets('empty history stays recoverable', (tester) async {
    final service = _Service();
    await _show(
      tester,
      service,
      home: AndroidPaymentHistoryPage(service: service),
    );
    expect(find.text('No transactions yet.'), findsOneWidget);
    service.ledger[null] = PaymentPage(
      transactions: [_transaction()],
      hasMore: false,
    );
    await _tap(tester, find.byTooltip('Refresh'));
    expect(find.text('Waiting for payment'), findsOneWidget);
  });

  testWidgets(
    'history keeps receipts offline but erases them when access is revoked',
    (tester) async {
      final service = _Service();
      service.ledger[null] = PaymentPage(
        transactions: [_transaction()],
        hasMore: false,
      );
      await _show(
        tester,
        service,
        home: AndroidPaymentHistoryPage(service: service),
      );
      service.historyError = const MonetizationException(
        'unavailable',
        'network_unavailable',
      );
      await _tap(tester, find.byTooltip('Refresh'));
      expect(find.text('Waiting for payment'), findsOneWidget);
      service.historyError = const MonetizationException(
        'permission-denied',
        'not_allowed',
      );
      await _tap(tester, find.text('Retry'));
      expect(find.text('Waiting for payment'), findsNothing);
      expect(find.text('Nova Plus'), findsNothing);
      expect(find.byTooltip('Refresh'), findsNothing);
      expect(
        find.text("This isn't available for your account yet."),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'loading, safe failure, unavailable methods and account restore',
    (tester) async {
      final service = _Service()
        ..statePending = Completer<void>()
        ..stateError = const MonetizationException(
          'unavailable',
          'private-detail',
        )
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
    },
  );

  testWidgets(
    'leaving checkout before confirmation does not create an invoice',
    (tester) async {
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
    },
  );

  testWidgets(
    'a denied restore clears the old plan and history until fresh access',
    (tester) async {
      final service = _Service()..member = _member(scheduled: true);
      await _show(tester, service);
      await _tap(tester, find.text('Plan details'));
      expect(find.text('No daily episode limit'), findsOneWidget);
      service.stateError = const MonetizationException(
        'permission-denied',
        'account_blocked',
      );
      await _tap(tester, find.text('Restore membership'));
      expect(
        find.text("This isn't available for your account yet."),
        findsOneWidget,
      );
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
    },
  );

  testWidgets('a stale payment code disappears on throttle and cancellation', (
    tester,
  ) async {
    final service = _Service();
    await _show(
      tester,
      service,
      home: PaymentInvoicePage(
        service: service,
        transactionId: 'inv-1',
        allowPayment: true,
      ),
    );
    expect(find.byType(QrImageView), findsOneWidget);
    service._invoices.addError(
      const MonetizationException('resource-exhausted', 'rate_limited'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(
      find.text('Too many requests. Wait a moment and try again.'),
      findsOneWidget,
    );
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
    final service = _Service()
      ..transaction = _transaction(status: PaymentStatus.refunded);
    await _show(
      tester,
      service,
      home: PaymentInvoicePage(
        service: service,
        transactionId: 'inv-1',
        allowPayment: true,
      ),
    );
    expect(find.text('This payment was refunded.'), findsOneWidget);
    expect(find.text('Choose another plan'), findsNothing);
    expect(find.byType(QrImageView), findsNothing);
    expect(service.orders, isEmpty);
  });

  testWidgets(
    'loss of invoice access removes the code, reference and payment action',
    (tester) async {
      final service = _Service();
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      expect(find.byType(QrImageView), findsOneWidget);
      service._invoices.addError(
        const MonetizationException('permission-denied', 'not_allowed'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('inv-1'), findsNothing);
      expect(find.text('Check status'), findsNothing);
      expect(
        find.text("This isn't available for your account yet."),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'checkout distinguishes disabled billing from a signed-out account',
    (tester) async {
      final service = _Service()
        ..checkoutError = const MonetizationException(
          'permission-denied',
          'feature_disabled',
        );
      await _show(tester, service);
      await _tap(tester, find.text('Continue'));
      await _tap(tester, find.text('Create invoice'));
      expect(
        find.text("This isn't available for your account yet."),
        findsOneWidget,
      );
      expect(find.text('Create invoice'), findsNothing);
      expect(find.text('Sign in with an account first.'), findsNothing);
      service._account.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Sign in with an account first.'), findsOneWidget);
      expect(
        find.text("This isn't available for your account yet."),
        findsNothing,
      );
    },
  );

  testWidgets(
    'legacy receipts and donations never expose QR or payment actions',
    (tester) async {
      final legacy = _transaction(id: 'old', gateway: 'legacy');
      final donation = _transaction(
        id: 'gift',
        kind: 'donation',
        status: PaymentStatus.failed,
      );
      final service = _Service()..recent = [legacy, donation];
      service.ledger[null] = PaymentPage(
        transactions: service.recent,
        hasMore: false,
      );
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
    },
  );

  testWidgets('blocked catalog keeps pending invoices read-only', (
    tester,
  ) async {
    final service = _Service()..methods = [];
    service.recent = [service.transaction];
    service.ledger[null] = PaymentPage(
      transactions: service.recent,
      hasMore: false,
    );
    await _show(tester, service);
    expect(find.text('Open invoice'), findsNothing);
    await _tap(tester, find.byTooltip('Transaction history'));
    await _tap(tester, find.text('Nova Plus'));
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    expect(service.orders, isEmpty);
  });

  testWidgets('replayed terminal session never shows a payable QR', (
    tester,
  ) async {
    final service = _Service()..terminalSession = true;
    await _show(tester, service);
    await _tap(tester, find.text('Continue'));
    await _tap(tester, find.text('Create invoice'));
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Paid'), findsOneWidget);
  });

  testWidgets(
    'pending without instructions stays recoverable after offline status error',
    (tester) async {
      final service = _Service()..transaction = _transaction(payload: const {});
      await _show(
        tester,
        service,
        home: PaymentInvoicePage(
          service: service,
          transactionId: 'inv-1',
          allowPayment: true,
        ),
      );
      expect(find.textContaining('Instructions unavailable'), findsOneWidget);
      service._invoices.addError(
        const MonetizationException('unavailable', 'internal-message'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('internal-message'), findsNothing);
      expect(find.textContaining('Unable to connect'), findsOneWidget);
      service.transaction = _transaction();
      await _tap(tester, find.text('Check status'));
      expect(find.byType(QrImageView), findsOneWidget);
      expect(service.orders, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
