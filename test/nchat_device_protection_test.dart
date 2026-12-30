import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const localAuth = MethodChannel('plugins.flutter.io/local_auth');
  const privacy = MethodChannel('nova/nchat/privacy');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final guard = DeviceProtection.instance;
  final l = lookupAppLocalizations(const Locale('en'));
  late Future<bool> Function() authenticate;
  late List<bool> secure;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    secure = [];
    authenticate = () async => false;
    messenger.setMockMethodCallHandler(localAuth, (call) async {
      if (call.method == 'isDeviceSupported') return true;
      expect(call.method, 'authenticate');
      expect(call.arguments['stickyAuth'], isFalse);
      expect(call.arguments['biometricOnly'], isFalse);
      return authenticate();
    });
    messenger.setMockMethodCallHandler(privacy, (call) async {
      expect(call.method, 'secure');
      secure.add(call.arguments as bool);
      return null;
    });
  });

  tearDown(() async {
    guard.background(false);
    await guard.bind(null);
    messenger.setMockMethodCallHandler(localAuth, null);
    messenger.setMockMethodCallHandler(privacy, null);
  });

  Widget app(Widget child) => MaterialApp(
    theme: AppTheme.build(AppColors.dark),
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Scaffold(body: child),
  );

  testWidgets('private chat is neither interactive nor announced until unlocked; resume and exit relock it', (tester) async {
    var taps = 0;
    await guard.bind('owner');
    await guard.save('owner', const LockPolicy(chat: true));
    await guard.bind('visitor');
    expect(guard.protected, isFalse);
    expect(await DeviceProtection.isProtected('visitor'), isFalse);
    expect(await DeviceProtection.isProtected('owner'), isTrue);
    await guard.bind('owner');
    final chat = app(NChatLockGate(
      child: Center(child: FilledButton(onPressed: () => taps++, child: const Text('Private chat'))),
    ));
    await tester.pumpWidget(chat);
    await tester.pumpAndSettle();
    final content = find.text('Private chat');
    expect(content.hitTestable(), findsNothing);
    expect(find.bySemanticsLabel('Private chat'), findsNothing);
    await tester.tap(find.text(l.ahUnlock));
    await tester.pumpAndSettle();
    expect(find.text(l.ahVerifyDeviceError), findsOneWidget);
    expect(content.hitTestable(), findsNothing);
    authenticate = () async => true;
    await tester.tap(find.text(l.ahUnlock));
    await tester.pumpAndSettle();
    await tester.tap(content);
    expect(taps, 1);
    expect(find.bySemanticsLabel('Private chat'), findsOneWidget);
    guard.background(true);
    await tester.pump();
    expect(content.hitTestable(), findsNothing);
    expect(find.text(l.ahUnlock), findsNothing);
    guard.background(false);
    await tester.pumpAndSettle();
    expect(content.hitTestable(), findsNothing);
    await tester.tap(find.text(l.ahUnlock));
    await tester.pumpAndSettle();
    expect(content.hitTestable(), findsOneWidget);
    await tester.pumpWidget(app(const SizedBox.shrink()));
    await tester.pumpWidget(chat);
    await tester.pumpAndSettle();
    expect(content.hitTestable(), findsNothing);
    expect(taps, 1);
  });

  testWidgets('an OS result arriving after chat dismissal or an account switch cannot unlock a new route', (tester) async {
    await guard.bind('owner');
    await guard.save('owner', const LockPolicy(chat: true));
    authenticate = () async {
      expect(guard.prompting, isTrue);
      guard.closeChat();
      return true;
    };
    const gate = NChatLockGate(child: Text('Private'));
    await tester.pumpWidget(app(gate));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.ahUnlock));
    await tester.pumpAndSettle();
    expect(find.text(l.ahUnlock), findsOneWidget);
    expect(guard.locked(chat: true), isTrue);
    authenticate = () async {
      expect(await guard.verify('Duplicate', unlock: true), isFalse);
      await guard.bind('visitor');
      await guard.bind('owner');
      return true;
    };
    expect(await guard.verify('Verify', unlock: true, chat: true), isFalse);
    expect(guard.locked(chat: true), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('invalid vault policy fails closed and retry restores app lock; temporary backgrounds honor grace period', (tester) async {
    const storage = FlutterSecureStorage();
    const key = 'nchat.protection.owner';
    await storage.write(key: key, value: '{broken');
    await guard.bind('owner');
    expect(await DeviceProtection.isProtected('owner'), isTrue);
    expect(guard.failed, isTrue);
    expect(guard.protected, isTrue);
    authenticate = () async => true;
    expect(await guard.verify('Verify', unlock: true), isFalse);
    await tester.pumpWidget(app(const NChatProtection(child: Center(child: Text('Account')))));
    await tester.pumpAndSettle();
    expect(find.text(l.ahLockError), findsOneWidget);
    final content = find.text('Account').hitTestable();
    expect(content, findsNothing);
    await storage.write(key: key, value: const LockPolicy(app: true, delay: 1).encode());
    await tester.tap(find.text(l.retry));
    await tester.pumpAndSettle();
    expect(find.text(l.ahAppLock), findsOneWidget);
    expect(content, findsNothing);
    await tester.tap(find.text(l.ahUnlock));
    await tester.pumpAndSettle();
    expect(content, findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(content, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(content, findsOneWidget);
    await guard.bind(null);
    await guard.bind('owner');
    await tester.pumpAndSettle();
    expect(content, findsNothing);
    expect(guard.policy.delay, 1);
  });

  testWidgets('recents and sensitive enrollment preserve the stronger Android screen policy', (tester) async {
    await guard.bind('owner');
    await guard.save('owner', const LockPolicy(recents: true));
    expect(secure, [true]);
    guard.background(true);
    expect(guard.obscured, isTrue);
    guard.background(false);
    await guard.sensitive(() async {
      await guard.save('owner', const LockPolicy());
      expect(secure, [true]);
      guard.background(true);
      expect(guard.obscured, isTrue);
      guard.background(false);
    });
    expect(secure, [true, false]);
    await expectLater(guard.sensitive(() async => throw const FormatException()), throwsFormatException);
    expect(secure, [true, false, true, false]);
    guard.background(true);
    expect(guard.obscured, isFalse);
  });
}
