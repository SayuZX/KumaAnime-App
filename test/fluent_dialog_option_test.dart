import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/ui.dart';

void main() {
  setUpAll(() {
    appTheme = AppColors.dark;
  });

  ({bool confirmed, bool option})? result;

  Future<void> pumpHost(WidgetTester tester, {String? optionLabel}) async {
    result = null;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () async {
              result = await AppDialog.confirmWithOption(
                context,
                title: 'Hapus pesan?',
                body: 'Pesan akan dihapus.',
                confirmLabel: 'Hapus',
                cancelLabel: 'Batal',
                optionLabel: optionLabel,
                danger: true,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('confirm without touching the checkbox returns option=false',
      (tester) async {
    await pumpHost(tester, optionLabel: 'Also delete for Rey');
    expect(find.text('Also delete for Rey'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);

    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.confirmed, isTrue);
    expect(result!.option, isFalse);
  });

  testWidgets('checking the option then confirming returns option=true',
      (tester) async {
    await pumpHost(tester, optionLabel: 'Also delete for Rey');

    await tester.tap(find.text('Also delete for Rey'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();

    expect(result!.confirmed, isTrue);
    expect(result!.option, isTrue);
  });

  testWidgets('cancel returns confirmed=false even with the option checked',
      (tester) async {
    await pumpHost(tester, optionLabel: 'Also delete for Rey');

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();

    expect(result!.confirmed, isFalse);
  });

  testWidgets('null optionLabel hides the checkbox row', (tester) async {
    await pumpHost(tester);
    expect(find.byType(Checkbox), findsNothing);

    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(result!.confirmed, isTrue);
    expect(result!.option, isFalse);
  });
}
