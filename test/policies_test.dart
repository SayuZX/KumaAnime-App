import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/policies/repository.dart';
import 'package:kumaanime/features/settings/sections/privacy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

Future<void> _show(
  WidgetTester tester,
  Widget page, {
  String lang = 'en',
  Size size = const Size(375, 812),
  double scale = 1,
  bool light = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(light ? AppColors.light : AppColors.dark),
      locale: Locale(lang),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(scale),
        ),
        child: AppNotificationHost(child: child!),
      ),
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadNovaFonts();
    await PolicyRepository.instance.local('en');
    await PolicyRepository.instance.local('id');
  });

  test(
    'translations share anchor identities and document version history',
    () async {
      final repository = PolicyRepository();
      final en = await repository.local('en');
      final id = await repository.local('id');
      expect(en.documents.keys, unorderedEquals(id.documents.keys));
      for (final entry in en.documents.entries) {
        final translated = id.documents[entry.key]!;
        expect(
          translated.sections.map((s) => s.id),
          entry.value.sections.map((s) => s.id),
        );
        expect(
          translated.history.map((h) => (h.version, h.updated, h.effective)),
          entry.value.history.map((h) => (h.version, h.updated, h.effective)),
        );
        expect(translated.summary, isNot(entry.value.summary));
      }
    },
  );

  test('newer history survives restart, partial or rolled-back feeds and network loss', () async {
    final box = await Hive.openBox(
      HiveBox.kumaanime.boxName,
      bytes: Uint8List(0),
    );
    addTearDown(box.close);
    final raw = await rootBundle.loadString('assets/policies/en.json');
    final feed = jsonDecode(raw) as Map;
    final doc = feed['documents']['privacy'];
    final previous = doc['history'][0] as Map;
    doc['history'].insert(0, {
      ...previous,
      'version': previous['version'] + 1,
      'change': 'Revised retention notice',
    });
    doc['summary'] = 'Revised summary';
    feed['revision']++;
    String? body = jsonEncode(feed);
    PolicyRepository create() => PolicyRepository(
      client: () => MockClient((request) async {
        expect(
          request.url.toString(),
          'https://nova.axiomcreative.xyz/policies/en.json',
        );
        expect(request.headers.containsKey('Authorization'), isFalse);
        if (body == null) throw http.ClientException('offline');
        return http.Response.bytes(utf8.encode(body!), 200);
      }),
    );
    final updated = await create().refresh('en');
    expect(
      updated!.documents['privacy']!.history.first.change,
      'Revised retention notice',
    );
    feed['revision']++;
    for (final invalid in [
      raw,
      '{',
      null,
      jsonEncode({...feed, 'language': 'id'}),
      jsonEncode({
        ...feed,
        'documents': {'privacy': doc},
      }),
    ]) {
      body = invalid;
      final clean = create();
      expect(await clean.refresh('en'), isNull);
      expect(
        (await clean.local('en')).documents['privacy']!.summary,
        'Revised summary',
      );
    }
    doc['history'].removeLast();
    body = jsonEncode(feed);
    expect(await create().refresh('en'), isNull);
    expect(
      (await create().local('id')).documents['privacy']!.summary,
      isNot('Revised summary'),
    );
  });

  testWidgets(
    'Nova settings opens selectable policy, anchor, search, copy, history and return',
    (tester) async {
      await _show(tester, const PrivacySettings(embedded: false));
      await captureNova(tester, 'app-center');
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();
      expect(find.byType(NovaPolicyReader), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.textContaining('Not in effect'), findsOneWidget);
      await captureNova(tester, 'app-after');
      await tester.tap(find.text('Messages and temporary files').first);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        greaterThan(0),
      );
      expect(
        find.text('Messages and temporary files').last.hitTestable(),
        findsOneWidget,
      );
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData')
            copied = call.arguments['text'];
          return null;
        },
      );
      await tester.tap(find.byTooltip('Copy section link').at(2));
      await tester.pumpAndSettle();
      expect(copied, 'https://nova.axiomcreative.xyz/privacy/#messages');
      AppNotification.dismiss();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Find in document'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'no-result-[?');
      await tester.pumpAndSettle();
      expect(find.text('No results'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Google Drive');
      await tester.pumpAndSettle();
      expect(find.text('1 / 1'), findsOneWidget);
      await captureNova(tester, 'app-search');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Change history'));
      await tester.tap(find.text('Change history'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Describes account verification'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Back to top'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NovaPolicyCenter), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Drive');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Google Drive Backup'), findsOneWidget);
      expect(find.text('Terms of Service'), findsNothing);
    },
  );

  testWidgets('reading messages is not consent and needs no session', (
    tester,
  ) async {
    await _show(tester, const NovaPolicyReader(slug: 'messages'));
    expect(find.text('Messages Policy'), findsOneWidget);
    expect(find.textContaining('does not record agreement'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('Agree & Continue'), findsNothing);
  });

  testWidgets(
    'Indonesian light reader remains navigable on landscape and enlarged text',
    (tester) async {
      await _show(
        tester,
        const NovaPolicyReader(slug: 'location'),
        lang: 'id',
        light: true,
        size: const Size(812, 375),
        scale: 1.6,
      );
      expect(find.text('Privasi Lokasi'), findsOneWidget);
      expect(find.textContaining('Belum berlaku'), findsOneWidget);
      await tester.tap(find.byTooltip('Daftar isi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Berbagi lokasi langsung').first);
      await tester.pumpAndSettle();
      expect(
        find.text('Berbagi lokasi langsung').last.hitTestable(),
        findsOneWidget,
      );
      await captureNova(tester, 'app-id-landscape');
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Kembali ke atas'));
      await tester.pumpAndSettle();
      expect(find.text('Privasi Lokasi').hitTestable(), findsOneWidget);
      await captureNova(tester, 'app-id-large');
    },
  );
}
