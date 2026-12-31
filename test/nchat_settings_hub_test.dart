import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart';
import 'package:kumaanime/features/nchat/settings/navigation/history.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  HubCatalog catalog(String language, {bool member = true, bool mobile = true,
    bool password = true}) => buildHubCatalog(
    lookupAppLocalizations(Locale(language)),
    member: member,
    subscription: false,
    mobile: mobile,
    emailVerified: true,
    passwordAccount: password,
    developer: false,
    language: language,
    version: '',
    emoji: '',
    displayName: 'Member',
    handle: '@member',
    flag: (key) => key == 'sendOnEnter',
    number: (_) => 1024,
    locked: false,
    syncing: false,
  );

  testWidgets('preference values align at the end and reflow without clipping', (
    tester,
  ) async {
    final l = lookupAppLocalizations(const Locale('id'));
    var opened = false;
    Widget row(double width, double scale, String label, String value) =>
        MaterialApp(
          theme: AppTheme.build(AppColors.dark),
          home: MediaQuery(
            data: MediaQueryData(
              disableAnimations: true,
              textScaler: TextScaler.linear(scale),
            ),
            child: Center(
              child: SizedBox(
                width: width,
                child: NChatSettingsRow(
                  label: label,
                  value: value,
                  onTap: () => opened = true,
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(row(600, 1, l.nsQuickReaction, 'A'));
    final bounds = tester.getRect(find.byType(NChatSettingsRow));
    expect(tester.getRect(find.text('A')).right, greaterThan(bounds.right - 64));

    await tester.pumpWidget(row(288, 1.6, l.nsBioPrivacy, l.nsMutual));
    final title = tester.getRect(find.text(l.nsBioPrivacy));
    final value = tester.getRect(find.text(l.nsMutual));
    expect(value.top, greaterThanOrEqualTo(title.bottom));
    expect(value.left, title.left);
    expect(value.height, greaterThan(title.height));
    await tester.tap(find.text(l.nsMutual));
    expect(opened, isTrue);
  });

  test('release opt-in and the global preview ceiling have distinct searchable destinations', () {
    final id = catalog('id');
    expect(
      id.search('Episode dan bab baru').single.id,
      'notifications/contentReleaseNotifications',
    );
    expect(
      id.search('pratinjau di semua chat').single.id,
      'notifications/messagePreview',
    );
    expect(
      id.search('pratinjau bawaan').single.id,
      'notifications/chatPreview',
    );
  });
  test('settings search joins localized keywords and dynamic values and ranks direct hits first', () {
    final en = catalog('en');
    expect(
      en.search('  PASSWORD   change ').map((e) => e.id),
      contains('security/password'),
    );
    expect(en.search('1024 MB').single.id, 'storage');
    expect(en.search('NAMEPLATE').map((e) => e.id), contains('edit'));
    expect(en.search('nameplates in chat').first.id, 'behavior/showNameplatesInChat');
    expect(
      en.search('password').first.title.toLowerCase(),
      contains('password'),
    );
    expect(en.search(' @member ').map((e) => e.id), contains('profile'));
    final id = catalog('id');
    expect(
      id.search('  KATA   sandi ').map((e) => e.id),
      contains('security/password'),
    );
    expect(id.search('kunci aplikasi').single.id, 'security/appLock');
    expect(id.search('papan nama di chat').first.id, 'behavior/showNameplatesInChat');
    expect(id.search('   '), isEmpty);
  });

  test('performance choices link to the localized device settings section', () {
    final target = Uri.parse('https://n.chat/settings/accessibility/performanceMode');
    for (final (language, term) in [('en', 'Balanced'), ('id', 'Seimbang')]) {
      final hub = catalog(language, member: false);
      final mode = hub.resolve(target)!;
      expect(mode.page, 'accessibility');
      expect(hub.search(term), contains(mode));
      expect(hub.search(mode.title).first, mode);
    }
  });

  test('backup and storage search respect account and platform support', () {
    final uri = Uri.parse('https://n.chat/settings/backup');
    final en = catalog('en');
    expect(en.resolve(uri)?.title, 'Chat backup');
    expect(en.search('Google Drive').single.id, 'backup');
    expect(catalog('en', member: false).resolve(uri), isNull);
    expect(catalog('en', mobile: false).resolve(uri), isNull);
    expect(en.search('media upload quality').single.id, 'data/uploadQuality');
    expect(en.search('automatic downloads').single.id, 'data/automaticDownloads');
    expect(en.search('photo upload quality').single.id, 'data/compressImages');
    expect(en.search('remove photo metadata').single.id, 'data/stripMetadata');
    expect(en.search('to gallery').single.id, 'data/saveToGallery');
    final id = catalog('id');
    expect(id.search('cadangan chat').first.id, 'backup');
    expect(id.search('media lokal').first.id, 'storage/storageOriginals');
    expect(id.search('tidak ada di perangkat').first.id, 'storage/storageMissing');
  });

  test('links use the current access-filtered catalog and reject noncanonical authorities and paths', () {
    final en = catalog('en');
    final link = Uri.parse('https://n.chat/settings/security/password');
    expect(en.resolve(link)?.anchor, 'password');
    expect(catalog('en', member: false).resolve(link), isNull);
    expect(catalog('en', password: false).resolve(link), isNull);
    expect(catalog('en', password: false).resolve(Uri.parse('https://n.chat/settings/security/delete')), isNull);
    expect(en.resolve(Uri.parse('https://n.chat/settings/premium')), isNull);
    for (final invalid in [
      'http://n.chat/settings/security',
      'https://u@n.chat/settings/security',
      'https://n.chat.example/settings/security',
      'https://n.chat/settings/security%2Fpassword',
      'https://n.chat/settings/security/delete?confirm=true',
      'https://n.chat/settings/security/unknown',
      'https://n.chat/settings/account/extra/route',
    ]) {
      expect(en.resolve(Uri.parse(invalid)), isNull, reason: invalid);
    }
  });

  test('recent settings move to the front without duplicates and evict only the oldest', () {
    final recent = ['one', 'two', 'three', 'four', 'five', 'six'];
    final next = SettingsHistory.promote(recent, 'two');
    expect(next, ['two', 'one', 'three', 'four', 'five', 'six']);
    expect(SettingsHistory.promote(next, 'seven'), [
      'seven',
      'two',
      'one',
      'three',
      'four',
      'five',
    ]);
  });

  test('device lock honors the exact deadline and corrupt stored timers fail closed', () {
    const policy = LockPolicy(chat: true, app: true, delay: 5);
    final restored = LockPolicy.decode(policy.encode());
    expect(restored.expired(const Duration(minutes: 4, seconds: 59)), isFalse);
    expect(restored.expired(const Duration(minutes: 5)), isTrue);
    expect(
      LockPolicy.decode(policy.copyWith(delay: 99).encode())
          .expired(Duration.zero),
      isTrue,
    );
    expect(() => LockPolicy.decode('{"app":"false"}'), throwsFormatException);
    expect(restored.chat, isTrue);
    expect(restored.app, isTrue);
  });
}
