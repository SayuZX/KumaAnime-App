import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/profile/profile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/profileBannerEditor.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'canceling the system picker keeps the generated preview and Apply saves only that cover',
    (tester) async {
      final social = SocialService.instance;
      const uid = 'editor-owner';
      await tester.runAsync(() async {
        final box = await Hive.openBox(
          HiveBox.kumaanime.boxName,
          bytes: Uint8List(0),
        );
        await box.putAll({
          'socialLocalUid': uid,
          'socialProfile': {'displayName': 'Nova Reader', 'bannerSeed': 28},
        });
        await social.init();
      });
      addTearDown(Hive.close);
      const picker = MethodChannel('plugins.flutter.io/image_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      var opened = false;
      messenger.setMockMethodCallHandler(picker, (call) async {
        expect(call.method, 'pickImage');
        expect(call.arguments['requestFullMetadata'], isFalse);
        opened = true;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
      final original = await social.profileForEditing();
      final draft = original.copy()..displayName = 'Unsaved';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.light),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(),
        ),
      );
      final context = tester.element(find.byType(Scaffold));
      final result = AppBottomSheet.show<UserProfile>(
        context,
        isDismissible: false,
        child: ProfileBannerEditor(uid: uid, original: original, draft: draft),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      int seed() => tester
          .widget<NovaBannerGenerator>(find.byType(NovaBannerGenerator))
          .seed;
      expect(seed(), 28);
      await tap('Regenerate Banner');
      final generated = seed();
      expect(generated, isNot(28));
      await tap('Upload Custom Banner');
      await tap('Continue');
      expect(opened, isTrue);
      expect(seed(), generated);
      expect(social.profile.bannerSeed, 28);
      await tap('Apply');
      expect(find.byType(ProfileBannerEditor), findsNothing);
      expect((await result)!.bannerSeed, generated);
      await tester.runAsync(social.init);
      expect(social.profile.displayName, 'Nova Reader');
      expect(social.profile.bannerSeed, generated);
      expect(social.profile.banner, isEmpty);
    },
  );
}
