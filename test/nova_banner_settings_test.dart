import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'editor keeps the cover flush and save reachable above the form',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 720);
      addTearDown(tester.view.reset);
      const locale = Locale('id');
      final loc = lookupAppLocalizations(locale);
      var saves = 0;
      final edits = <bool>[];
      const field = Key('field');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(appTheme),
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 32, bottom: 24),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: SpaceEditorLayout(
            title: loc.clanSettings,
            name: 'Dara',
            avatar: '',
            banner: '',
            saving: false,
            showSave: true,
            onSave: () => saves++,
            onEdit: edits.add,
            children: const [SizedBox(key: field, height: 1600)],
          ),
        ),
      );
      await tester.pump();
      final header = find.byType(NovaSpaceIdentity);
      expect(tester.getTopLeft(header), Offset.zero);
      expect(tester.getSize(header).width, 375);
      expect(tester.getTopLeft(find.byKey(field)).dx, greaterThan(0));
      await tester.tapAt(const Offset(32, 108));
      await tester.pump();
      expect(edits, [true]);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
      await tester.pumpAndSettle();
      final save = find.byTooltip(loc.ncSave);
      expect(tester.getTopLeft(save).dy, greaterThanOrEqualTo(32));
      await tester.tap(save);
      expect(saves, 1);
    },
  );
}
