import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidAttachMenuSheet.dart';
import 'package:kumaanime/core/ui/ui.dart';

/// Grid width is chosen so the maths stay round: 3 columns of 100 with 3px
/// gutters means the tall lead cell is 203 high.
const double _width = 306;
const double _cell = 100;
const double _spacing = 3;

Future<Map<int, Rect>> _layout(WidgetTester tester, int count) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: _width,
          height: 800,
          child: GridView.builder(
            gridDelegate: const NChatAttachGridDelegate(
              columns: 3,
              spacing: _spacing,
            ),
            itemCount: count,
            itemBuilder: (context, index) => SizedBox(key: ValueKey(index)),
          ),
        ),
      ),
    ),
  );
  final out = <int, Rect>{};
  for (var i = 0; i < count; i++) {
    final finder = find.byKey(ValueKey(i));
    if (finder.evaluate().isEmpty) continue;
    final box = tester.getRect(finder);
    final origin = tester.getRect(find.byType(GridView)).topLeft;
    out[i] = box.shift(-origin);
  }
  return out;
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  testWidgets('the camera cell spans two rows and the next four fill beside it',
      (tester) async {
    final rects = await _layout(tester, 8);

    expect(rects[0]!.left, closeTo(0, 0.01));
    expect(rects[0]!.top, closeTo(0, 0.01));
    expect(rects[0]!.width, closeTo(_cell, 0.01));
    expect(rects[0]!.height, closeTo(_cell * 2 + _spacing, 0.01));

    // Row 0 beside it.
    expect(rects[1]!.top, closeTo(0, 0.01));
    expect(rects[1]!.left, closeTo(_cell + _spacing, 0.01));
    expect(rects[2]!.top, closeTo(0, 0.01));
    expect(rects[2]!.left, closeTo((_cell + _spacing) * 2, 0.01));

    // Row 1 beside it.
    expect(rects[3]!.top, closeTo(_cell + _spacing, 0.01));
    expect(rects[3]!.left, closeTo(_cell + _spacing, 0.01));
    expect(rects[4]!.top, closeTo(_cell + _spacing, 0.01));
    expect(rects[4]!.left, closeTo((_cell + _spacing) * 2, 0.01));

    // Row 2 is a plain three-up row starting at the left edge again.
    for (final index in [5, 6, 7]) {
      expect(rects[index]!.top, closeTo((_cell + _spacing) * 2, 0.01));
      expect(rects[index]!.height, closeTo(_cell, 0.01));
    }
    expect(rects[5]!.left, closeTo(0, 0.01));
    expect(rects[6]!.left, closeTo(_cell + _spacing, 0.01));
    expect(rects[7]!.left, closeTo((_cell + _spacing) * 2, 0.01));
  });

  testWidgets('no cell overlaps another', (tester) async {
    final rects = await _layout(tester, 14);
    final entries = rects.entries.toList();
    for (var a = 0; a < entries.length; a++) {
      for (var b = a + 1; b < entries.length; b++) {
        final overlap = entries[a].value.intersect(entries[b].value);
        expect(
          overlap.width > 0.01 && overlap.height > 0.01,
          isFalse,
          reason: '${entries[a].key} overlaps ${entries[b].key}',
        );
      }
    }
  });

  testWidgets('short lists still lay out without leaving gaps at the top',
      (tester) async {
    final two = await _layout(tester, 2);
    expect(two.length, 2);
    expect(two[1]!.left, closeTo(_cell + _spacing, 0.01));

    final one = await _layout(tester, 1);
    expect(one.length, 1);
    expect(one[0]!.height, closeTo(_cell * 2 + _spacing, 0.01));
  });

  testWidgets('the floating action bar exposes Article without changing API',
      (tester) async {
    NChatAttachPick? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await AndroidAttachMenuSheet.show(context);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey('attach-bottom-surface')), findsOneWidget);
    expect(find.text('Article'), findsOneWidget);
    expect(find.text('Catalog'), findsNothing);

    await tester.tap(find.text('Article'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(result?.action, NChatAttachAction.catalog);
  });

  testWidgets('the action bar stays overflow-free on a narrow screen',
      (tester) async {
    tester.view.physicalSize = const Size(300, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('id'),
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: AndroidAttachMenuSheet()),
      ),
    );
    await tester.pump();

    expect(find.text('Artikel'), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
