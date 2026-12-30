import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/imageCompressor.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/tracking/collection.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/features/registration/profile.dart';
import 'package:kumaanime/features/registration/profile_content.dart';
import 'package:kumaanime/features/registration/verification.dart';
import 'package:kumaanime/features/registration/verification_field.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/l10n/generated/app_localizations_en.dart';
import 'package:kumaanime/ui/pages/settingPages/profileImage.dart';
import 'package:material_ui/material_ui.dart';

class _Photo extends ProfileImage {
  _Photo(Uint8List bytes) : super(bytes, false);
  final uploaded = <String>[];
  bool offline = true;
  VoidCallback? beforeReturn;
  @override
  Future<String> upload(String uid, ValueChanged<double> progress) async {
    uploaded.add(uid);
    if (offline) throw const FormatException('unavailable');
    progress(1);
    beforeReturn?.call();
    return 'https://example.test/avatar.png';
  }
}

class _Profiles extends ProfileRegistration {
  _Profiles(this.photo);
  final _Photo photo;
  String owner = 'first';
  final saved = <UserProfile>[];
  @override
  bool current(String uid) => owner == uid;
  @override
  UserProfile profile() => UserProfile(
    nickname: 'Ayu',
    displayName: 'Ayu',
    username: 'ayu_reads',
    anonymous: false,
  );
  @override
  String get decoration => 'none';
  @override
  Future<ProfileImage?> pick(BuildContext context) async => photo;
  @override
  Future<void> commit(
    UserProfile original,
    UserProfile draft,
    String? decoration,
    String? previous,
  ) async {
    saved.add(draft);
  }
}

class _Tracking extends Fake with ChangeNotifier implements ContentTracking {
  final collection = TrackingCollection();
  bool disconnect = false;
  @override
  String owner = 'first';
  @override
  bool member = true;
  @override
  bool ready = true;
  @override
  bool syncing = false;
  @override
  bool offline = false;
  @override
  bool diskError = false;
  @override
  bool get personalized => collection.personalized;
  @override
  List<String> get genres => collection.genres;
  @override
  Future<void> personalize(bool value) async {
    collection.change('personalized', value, 1, queue: true);
    offline = disconnect;
  }

  @override
  Future<void> setGenres(List<String> values) async {
    collection.change('genres', values, 2, queue: true);
  }

  @override
  Future<void> sync() async {
    offline = false;
    syncing = false;
    notifyListeners();
  }
}

class _GoogleProfiles extends ProfileRegistration {
  _GoogleProfiles(this.original);
  final UserProfile original;
  @override
  final _Tracking tracking = _Tracking();
  final saved = <UserProfile>[];
  bool claimed = false;

  @override
  bool current(String uid) => uid == tracking.owner;
  @override
  bool googleMember(String uid) => current(uid);
  @override
  UserProfile profile() => original.copy();
  @override
  String get decoration => 'none';
  @override
  int get cooldownDays => 0;
  @override
  Future<bool> isTaken(String handle, String uid) async => claimed;
  @override
  Future<void> commit(
    UserProfile original,
    UserProfile draft,
    String? decoration,
    String? previous,
  ) async {
    saved.add(draft);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final l = AppLocalizationsEn();
  setUp(() {
    currentUserSettings = SettingsModal.fromMap({'reduceMotion': true});
    appTheme = AppColors.light;
  });

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        theme: AppTheme.build(appTheme),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, content) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(scale),
          ),
          child: content!,
        ),
        home: NChatOnboardingScaffold(
          step: 4,
          child: NChatRegistrationStep(child: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  test('address, random device key and resend deadline are UID-scoped and cleared after linking', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const store = RegistrationCheckpoints();
    final challenge = (
      email: 'ayu@example.org',
      resendAt: DateTime.now().millisecondsSinceEpoch + 60000,
      key: '${'a' * 43}=',
      fromChat: true,
    );
    await store.saveChallenge('first', challenge);
    expect(await store.challenge('new'), isNull);
    expect(await store.challenge('first'), challenge);
    await store.clearChallenge('first');
    expect(await store.challenge('first'), isNull);
  });

  testWidgets(
    'large text in landscape still leaves the main action reachable without a keyboard overlap',
    (tester) async {
      var pressed = false;
      await show(
        tester,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NChatRegistrationHeader(
              title: l.nrIdentity,
              description: l.nrIdentityHint,
            ),
            AppTextField(
              label: l.loginDisplayNameLabel,
              hint: l.loginDisplayNameHint,
            ),
            NChatRegistrationButton(
              label: l.cbContinue,
              onPressed: () => pressed = true,
            ),
          ],
        ),
        scale: 2,
      );
      tester.view.physicalSize = const Size(720, 375);
      tester.view.viewInsets = const FakeViewPadding(bottom: 160);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tap(tester, l.cbContinue);
      expect(pressed, isTrue);
    },
  );

  testWidgets(
    'pasting a formatted OTP preserves a leading zero and never auto-submits twice',
    (tester) async {
      final attempts = <String>[];
      final deadline = DateTime.now().millisecondsSinceEpoch + 60000;
      await show(
        tester,
        NChatVerificationField(
          resendAt: deadline,
          busy: false,
          onVerify: attempts.add,
          onResend: () => fail('premature resend'),
        ),
      );
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.autofillHints, contains(AutofillHints.oneTimeCode));
      await tester.enterText(find.byType(TextField), '012-345');
      await tester.pump();
      expect(attempts, ['012345']);
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'debounced username ignores stale success, offers a valid suggestion and only submits the newly checked name',
    (tester) async {
      final name = TextEditingController(text: 'Ayu Reader');
      final username = TextEditingController();
      addTearDown(name.dispose);
      addTearDown(username.dispose);
      final pending = <String, Completer<bool>>{};
      final saved = <String>[];
      await show(
        tester,
        RegistrationIdentity(
          uid: 'one',
          name: name,
          username: username,
          label: l.cbContinue,
          onSubmit: () => saved.add(username.text),
          isTaken: (handle, owner) {
            expect(owner, 'one');
            return (pending[handle] = Completer<bool>()).future;
          },
        ),
      );
      final field = find.byType(TextField).last;
      await tester.enterText(field, 'alpha');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.enterText(field, 'alphax');
      await tester.pump(const Duration(milliseconds: 460));
      expect(pending.keys, ['alphax']);
      await tester.enterText(field, 'takenname');
      await tester.pump(const Duration(milliseconds: 460));
      pending['takenname']!.complete(true);
      await tester.pump();
      pending['alphax']!.complete(false);
      await tester.pump();
      expect(find.text(l.usernameTaken), findsOneWidget);
      expect(
        tester
            .widget<NChatRegistrationButton>(
              find.byType(NChatRegistrationButton),
            )
            .onPressed,
        isNull,
      );
      await tap(tester, l.nrSuggestion('ayureader'));
      await tester.pump(const Duration(milliseconds: 460));
      pending['ayureader']!.complete(false);
      await tester.pumpAndSettle();
      await tap(tester, l.cbContinue);
      expect(saved, ['ayureader']);
    },
  );

  testWidgets(
    'Google setup keeps the imported identity editable, rechecks the handle and ranks by opted-in genres',
    (tester) async {
      const avatar =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      final store = _GoogleProfiles(
        UserProfile(displayName: 'Ayu Reader', avatarUrl: avatar),
      );
      addTearDown(store.tracking.dispose);
      var advanced = false;
      await show(
        tester,
        NChatProfileSetup(
          uid: 'first',
          service: store,
          onContinue: () => advanced = true,
        ),
        scale: 1.3,
      );
      expect(find.text(l.nrCompleteProfile), findsOneWidget);
      expect(find.text('Ayu Reader'), findsOneWidget);
      expect(
        tester.widget<NChatAvatarPicker>(find.byType(NChatAvatarPicker)).avatar,
        avatar,
      );
      expect(find.text(l.trackingGenres), findsNothing);
      await tap(tester, l.friendsRemove);
      await tap(tester, l.nrSuggestion('ayureader'));
      await tester.pump(const Duration(milliseconds: 460));
      await tester.pumpAndSettle();
      expect(find.text(l.usernameAvailable), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '  Reader  ');
      store.claimed = true;
      await tap(tester, l.cbContinue);
      expect(find.text(l.usernameTaken), findsOneWidget);
      expect(store.saved, isEmpty);
      expect(advanced, isFalse);
      expect(find.text('  Reader  '), findsOneWidget);
      store.claimed = false;
      await tester.enterText(find.byType(TextField).first, 'Ayu Nova');
      await tester.pump();
      await tap(tester, l.nrSuggestion('ayunova'));
      await tester.pump(const Duration(milliseconds: 460));
      await tester.pumpAndSettle();
      await tap(tester, l.trackingPersonalize);
      await tap(tester, 'Fantasy');
      expect(store.tracking.collection.pending, isFalse);
      await tap(tester, l.cbContinue);
      expect(advanced, isTrue);
      final profile = store.saved.single;
      expect(profile.username, 'ayunova');
      expect(profile.displayName, 'Ayu Nova');
      expect(profile.avatar, isEmpty);
      expect(profile.bio, 'Reader');
      final prefs = store.tracking.collection;
      expect(prefs.batch().map((change) => change['key']), [
        'personalized',
        'genres',
      ]);
      final ranked = prefs.rank([
        for (final genre in ['Drama', 'Fantasy'])
          ContentItem.fromMap({
            'id': genre,
            'kind': 'anime',
            'genres': [genre],
          }),
      ]);
      expect(ranked.first.id, 'Fantasy');
    },
  );

  testWidgets(
    'Google profile never derives a public name or suggestion from an email',
    (tester) async {
      final store = _GoogleProfiles(
        UserProfile(displayName: 'private.name@example.org'),
      );
      addTearDown(store.tracking.dispose);
      await show(
        tester,
        NChatProfileSetup(uid: 'first', service: store, onContinue: () {}),
      );
      expect(find.textContaining('private.name'), findsNothing);
      expect(find.textContaining('example.org'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      await tester.enterText(find.byType(TextField).first, 'Ayu');
      await tester.pump();
      await tap(tester, l.nrSuggestion('ayu'));
      await tester.pump(const Duration(milliseconds: 460));
      await tester.pumpAndSettle();
      await tap(tester, l.cbContinue);
      expect(store.saved.single.bio, isEmpty);
      expect(store.tracking.collection.pending, isFalse);
    },
  );

  test('a pending content sync cannot save a draft to a new account', () async {
    final tracking = _Tracking()..syncing = true;
    addTearDown(tracking.dispose);
    final draft = ProfileContent('first', tracking)
      ..personalize(true)
      ..toggleGenre('Drama');
    final saving = expectLater(
      draft.save('first'),
      throwsA(
        isA<RegistrationFailure>().having(
          (e) => e.code,
          'code',
          'account-changed',
        ),
      ),
    );
    tracking.owner = 'second';
    await tracking.sync();
    await saving;
    expect(tracking.collection.pending, isFalse);
  });

  test(
    'an interrupted preference sync retains the selection for retry',
    () async {
      final tracking = _Tracking()..disconnect = true;
      addTearDown(tracking.dispose);
      final draft = ProfileContent('first', tracking)
        ..personalize(true)
        ..toggleGenre('Drama');
      await expectLater(
        draft.save('first'),
        throwsA(
          isA<RegistrationFailure>().having((e) => e.code, 'code', 'content'),
        ),
      );
      expect(tracking.genres, isEmpty);
      tracking.disconnect = false;
      await draft.save('first');
      expect(tracking.personalized, isTrue);
      expect(tracking.genres, ['Drama']);
    },
  );

  test(
    'disabling personalization never publishes unsubmitted genres',
    () async {
      final tracking = _Tracking();
      addTearDown(tracking.dispose);
      final draft = ProfileContent('first', tracking)
        ..personalize(true)
        ..toggleGenre('Drama')
        ..personalize(false);
      await draft.save('first');
      expect(tracking.collection.pending, isFalse);
      expect(tracking.genres, isEmpty);
    },
  );

  testWidgets(
    'avatar crop stays local until submit, upload failure retains the draft and retries under the same account',
    (tester) async {
      final rendered = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder)
            .drawColor(const ui.Color(0xff567891), ui.BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(100, 80);
        picture.dispose();
        final bytes = await ImageCompressor.cropProfileImage(
          image,
          const ui.Rect.fromLTWH(10, 0, 80, 80),
          banner: false,
        );
        image.dispose();
        final result = await ImageCompressor.decodeProfileImage(bytes);
        expect(result.width, 80);
        expect(result.height, 80);
        result.dispose();
        return bytes;
      });
      final upload = _Photo(rendered!);
      final store = _Profiles(upload);
      var advanced = false;
      await show(
        tester,
        NChatProfileSetup(
          uid: store.owner,
          service: store,
          onContinue: () => advanced = true,
        ),
      );
      await tester.tap(find.byType(NChatAvatarPicker));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Weekend reader');
      await tester.pump();
      expect(find.text('Weekend reader'), findsNWidgets(2));
      expect(upload.uploaded, isEmpty);
      await tap(tester, l.cbContinue);
      expect(find.text(l.nrPhotoFailed), findsOneWidget);
      expect(advanced, isFalse);
      expect(store.saved, isEmpty);
      upload.offline = false;
      await tap(tester, l.cbContinue);
      expect(upload.uploaded, ['first', 'first']);
      expect(store.saved.single.avatarUrl, 'https://example.test/avatar.png');
      expect(store.saved.single.bio, 'Weekend reader');
      expect(store.saved.single.username, 'ayu_reads');
      expect(advanced, isTrue);
    },
  );

  test(
    'a completed avatar upload cannot change a different profile after logout',
    () async {
      final upload = _Photo(Uint8List(0))..offline = false;
      final store = _Profiles(upload);
      upload.beforeReturn = () => store.owner = 'other';
      await expectLater(
        store.save(
          uid: 'first',
          original: store.profile(),
          draft: store.profile(),
          photo: upload,
          decoration: null,
          previous: null,
          progress: (_) {},
        ),
        throwsA(
          isA<RegistrationFailure>().having(
            (e) => e.code,
            'code',
            'account-changed',
          ),
        ),
      );
      expect(store.saved, isEmpty);
    },
  );
}
