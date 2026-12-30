import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/features/registration/verification_field.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatOnboarding.dart';
import 'package:material_ui/material_ui.dart';

import '../nova_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  for (final config in [
    (320, 640, 1.5, 'id'),
    (375, 812, 1.0, 'en'),
    (820, 900, 1.35, 'id'),
  ]) {
    final (width, height, scale, language) = config;
    testWidgets(
      'NChat entry, code and success remain actionable at $width dp',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetViewInsets);
        currentUserSettings = SettingsModal.fromMap({'reduceMotion': true});
        appTheme = language == 'id' ? AppColors.dark : AppColors.light;
        final locale = Locale(language);
        final loc = await AppLocalizations.delegate.load(locale);
        Future<void> show(Widget child) async {
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(appTheme),
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              builder: (context, body) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(scale),
                ),
                child: body!,
              ),
              home: child,
            ),
          );
          await tester.pumpAndSettle();
        }

        var login = false;
        await show(
          NChatWelcome(
            onStart: () => fail('wrong destination'),
            onLogin: () => login = true,
          ),
        );
        final primary = find.widgetWithText(
          NChatRegistrationButton,
          loc.nchatGetStarted,
        );
        expect(tester.getBottomRight(primary).dy, lessThanOrEqualTo(height));
        expect(
          tester.getSize(primary).height,
          greaterThanOrEqualTo(AppSpacing.touchTarget),
        );
        final mark = find.byType(NChatMark);
        final logo = tester.widget<Image>(
          find.descendant(of: mark, matching: find.byType(Image)),
        );
        await tester.runAsync(
          () => precacheImage(logo.image, tester.element(mark)),
        );
        await tester.pump();
        await captureNova(tester, 'welcome-$width');
        await tester.ensureVisible(find.text(loc.nrExisting));
        await tester.tap(find.text(loc.nrExisting));
        expect(login, isTrue);
        tester.view.viewInsets = FakeViewPadding(bottom: height * .32);
        final inputs = <String>[];
        await show(
          NChatOnboardingScaffold(
            step: 3,
            child: NChatRegistrationStep(
              child: NChatVerificationField(
                resendAt: 0,
                busy: false,
                onResend: () => inputs.add('resend'),
                onVerify: inputs.add,
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), '041');
        await tester.pumpAndSettle();
        expect(inputs, isEmpty);
        await captureNova(tester, 'verification-$width');
        await tester.enterText(find.byType(TextField), '041 201');
        expect(inputs, ['041201']);
        tester.view.resetViewInsets();
        var completed = false;
        await show(
          AndroidNChatOnboarding(
            uid: 'local',
            initial: RegistrationStage.welcome,
            summary: () => UserProfile(
              username: 'ayu_reads',
              nickname: 'Ayu',
              displayName: 'Ayu',
              anonymous: false,
            ),
            onBack: () => fail('closed instead of entering'),
            onComplete: () => completed = true,
            advance: (owner, stage) async =>
                expect((owner, stage), ('local', RegistrationStage.complete)),
          ),
        );
        await captureNova(tester, 'complete-$width');
        await tester.ensureVisible(find.text(loc.nrGoToChats));
        await tester.tap(find.text(loc.nrGoToChats));
        await tester.pumpAndSettle();
        expect(completed, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
