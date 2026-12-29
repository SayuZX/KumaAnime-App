import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/files/file_tile.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/group_details.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/info_scaffold.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/links/link_metadata.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show thumbnailUri;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'localized actions reflow and group details expand on small screens',
    (tester) async {
      currentUserSettings = SettingsModal(darkMode: true);
      appTheme = AppColors.dark;
      addTearDown(() => currentUserSettings = null);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const room = Conversation(
        id: 'team',
        participants: ['alice'],
        kind: 'group',
        description: 'Satu\nDua\nTiga\nEmpat\nLima\nEnam',
      );
      const locale = Locale('id');
      final labels = lookupAppLocalizations(locale);
      var calls = 0;
      for (final (width, scale) in [(400.0, 1.0), (320.0, 2.0)]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: locale,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 800),
                disableAnimations: true,
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      NChatInfoHeader(
                        room: room,
                        identity: const Text('Team'),
                        actions: [
                          NChatQuickAction(
                            icon: AppIcons.call,
                            label: labels.ncCallVoice,
                            onTap: () => calls++,
                          ),
                          NChatQuickAction(
                            icon: AppIcons.video01,
                            label: labels.ncCallVideo,
                            onTap: () => calls++,
                          ),
                          NChatQuickAction(
                            icon: AppIcons.share01,
                            label: labels.nciShare,
                            onTap: () => calls++,
                          ),
                        ],
                      ),
                      GroupDetails(
                        room: room,
                        board: ({bool pinned = false}) async =>
                            fail('Unexpected board navigation'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (scale == 1) {
          final call = tester.getRect(find.text(labels.ncCallVoice));
          final share = tester.getRect(find.text(labels.nciShare));
          expect(share.top, greaterThan(call.bottom));
        }
        await tester.tap(find.text(labels.ncCallVoice));
        await tester.pump();
      }
      expect(calls, 2);
      final about = find.text(labels.msgProfileAbout);
      await tester.ensureVisible(about);
      await tester.pumpAndSettle();
      final preview = tester.getSize(find.text(room.description));
      await tester.tap(about);
      await tester.pumpAndSettle();
      final expanded = find.byType(SelectableText);
      expect(tester.widget<SelectableText>(expanded).data, room.description);
      expect(tester.getSize(expanded).height, greaterThan(preview.height));
    },
  );

  test('same-origin visual derivatives survive cache serialization without accepting unrelated hosts', () {
    const origin = 'https://res.cloudinary.com/nova/video/upload';
    const url = '$origin/clip.mp4?version=1';
    const preview = '$origin/so_0,w_320/clip.jpg';
    ChatMessage parse(Object value) => ChatMessage.fromMap({
      'senderId': 'alice',
      'type': 'video',
      'mediaUrl': url,
      'thumbnailUrl': value,
    }, 'clip');
    final row = parse(preview);
    final restored = ChatMessage.fromMap(row.toMap(), row.id);
    expect(thumbnailUri(restored, 320), Uri.parse(preview));
    for (final other in [
      'https://example.org/preview',
      'https://user@res.cloudinary.com/image',
      'https://res.cloudinary.com:444/image',
      'http://res.cloudinary.com/image',
      123,
    ]) {
      expect(thumbnailUri(parse(other), 320), isNull);
    }
  });
  ChatMessage file(String name, {String subtype = '', DateTime? expiresAt}) =>
      ChatMessage(
        senderId: 'alice',
        id: name,
        type: MessageType.file,
        mediaUrl: 'https://cdn.example.org/opaque/',
        extras: {'fileName': name, 'subtype': subtype},
        expiresAt: expiresAt,
      );

  test('large shared file archive respects the clear cutoff, deletions and hidden rows', () {
    final at = DateTime.utc(2026, 1, 1);
    final rows = List.generate(
      4000,
      (i) => ChatMessage(
        id: '$i',
        senderId: 'alice',
        type: MessageType.file,
        mediaUrl: 'https://cdn.example.org/$i.pdf',
        createdAt: at.add(Duration(seconds: i)),
        hiddenFor: i % 3 == 0 ? const ['me'] : const [],
        deleted: i % 5 == 0,
      ),
    );
    final items = sharedAttachments(
      rows,
      SpaceMediaTab.files,
      'me',
      at.add(const Duration(seconds: 3900)),
    );
    expect(items.map((entry) => entry.message.id), [
      for (var i = 3901; i < 4000; i++)
        if (i % 3 != 0 && i % 5 != 0) '$i',
    ]);
  });
  test('voice recordings, music files and documents have separate tabs even with opaque CDN paths', () {
    final rows = [
      file('Track.MP3'),
      file('note.m4a', subtype: 'voice'),
      file('ledger.XLSX'),
      file('old.pdf', expiresAt: DateTime.utc(2001)),
    ];
    List<String> ids(SpaceMediaTab tab) => sharedAttachments(
      rows,
      tab,
      'me',
      null,
    ).map((a) => a.message.id).toList();
    expect(ids(SpaceMediaTab.files), ['ledger.XLSX']);
    expect(ids(SpaceMediaTab.audio), ['Track.MP3']);
    expect(ids(SpaceMediaTab.voice), ['note.m4a']);
    expect(NChatFileKind.of(rows[2]), NChatFileKind.spreadsheet);
    expect(NChatFileKind.of(file('invoice.pdf.zip')), NChatFileKind.archive);
  });

  test('typed shares keep their intended target and captions contribute independent links', () {
    const message = ChatMessage(
      id: 'post',
      senderId: 'user',
      text: 'More: https://sample.org/watch_(part_1). https://sample.org/watch_(part_1)',
      extras: {
        'share': {'kind': 'profile', 'title': 'Aditi', 'refId': 'alice_42'},
      },
    );
    expect(messageLinks(message).map((uri) => uri.toString()), [
      'https://sample.org/watch_(part_1)',
      'https://n.chat/profile/alice_42',
    ]);
    final item = sharedAttachments(
      [message],
      SpaceMediaTab.shared,
      'me',
      null,
    ).single;
    expect(item.uri.host, 'n.chat');
    expect(matchesMediaSearch(item, 'aditi', 'sender'), isTrue);
    expect(matchesMediaSearch(item, 'n.chat', 'sender'), isTrue);
    expect(matchesMediaSearch(item, 'missing', 'sender'), isFalse);
  });

  test('link metadata honors page-relative URLs, drops unsafe images, and decodes HTML entities', () {
    final meta = NChatLinkMetadata.parse(
      Uri.parse('https://example.org/news/item'),
      '''
      <html><head><title>Ignored</title>
      <meta property="og:title" content="News &amp; review">
      <meta name="description" content="Upcoming releases">
      <meta property="og:image" content="http://127.0.0.1/hidden.png">
      <link rel="shortcut icon" href="assets/favicon.png"></head></html>
    ''',
    );
    expect(meta.title, 'News & review');
    expect(meta.description, 'Upcoming releases');
    expect(meta.image, isNull);
    expect(meta.icon.toString(), 'https://example.org/news/assets/favicon.png');
  });

  test('unsupported schemes, credentials and unsafe local URLs are never auto-previewed', () {
    for (final value in [
      'https://127.0.0.1/file',
      'https://localhost/',
      'https://[::1]/',
      'https://cache.local/',
      'http://cdn.example.org/file',
      'file:///private/photo.png',
      'https://user:password@media.example.org/cover.jpg',
      'https://site.example.org/\u202efile',
      'https://site.example.org/%E2%80%AEcover.jpg',
      'https://site.example.org/%FF',
    ]) {
      expect(safeMediaUri(value), isNull, reason: value);
    }
    expect(
      messageLinks(
        const ChatMessage(
          id: 'e',
          senderId: 'u',
          text: 'ab@n.chat/test https://example.org/elsewhere',
        ),
      ),
      [Uri.parse('https://example.org/elsewhere')],
    );
    expect(safeMediaUri('javascript:alert(1)', link: true), isNull);
    expect(
      safeMediaUri('kumaanime://join/private/test-code', link: true)?.host,
      'join',
    );
    expect(safeMediaUri('kumaanime://info?id=0', link: true), isNull);
  });

  test('call links keep the exact invitation token and reject invalid private targets', () {
    const token = 'AbCdEf0123456789AbCdEf0123456789';
    const base = 'https://n.chat/call/';
    const link = 'kumaanime://call/$token';
    const message = ChatMessage(
      id: 'link',
      senderId: 'user',
      text: '$base$token $link',
    );
    expect(messageLinks(message).map((uri) => uri.toString()), [
      '$base$token',
      link,
    ]);
    expect(safeMediaUri('$base$token?redirect=private', link: true), isNull);
    expect(safeMediaUri('${base}short', link: true), isNull);
    expect(
      safeMediaUri('kumaanime://call/$token#fragment', link: true),
      isNull,
    );
  });

  test('multipart retries resume at the first unacknowledged boundary without dropping tail bytes', () {
    const chunk = MediaUploadService.multipartSize;
    const size = 3 * chunk + 1;
    final ranges = MediaUploadService.uploadRanges(
      size,
      acknowledged: 2,
    ).toList();
    expect(ranges, [
      (start: 2 * chunk, end: 3 * chunk),
      (start: 3 * chunk, end: size),
    ]);
    expect(
      MediaUploadService.uploadRanges(3 * chunk, acknowledged: 3),
      isEmpty,
    );
    expect(MediaUploadService.uploadRanges(size, acknowledged: 4), isEmpty);
    expect(
      () => MediaUploadService.uploadRanges(size, acknowledged: 5).first,
      throwsArgumentError,
    );
    expect(
      () => MediaUploadService.uploadRanges(size, acknowledged: -1).first,
      throwsArgumentError,
    );
  });

  test('equal timestamps keep a stable forward order; grouping respects calendar boundaries', () {
    final instant = DateTime(2026, 12, 31, 23, 59);
    final a = ChatMessage(id: 'a', senderId: 'me', createdAt: instant);
    final b = ChatMessage(id: 'b', senderId: 'me', createdAt: instant);
    final c = ChatMessage(id: 'c', senderId: 'me', createdAt: DateTime(2027));
    final rows = [c, b, a]..sort(compareMediaTime);
    expect(rows, [a, b, c]);
    expect(periodOf(a, MediaPeriod.day), DateTime(2026, 12, 31));
    expect(periodOf(b, MediaPeriod.month), DateTime(2026, 12));
    expect(periodOf(c, MediaPeriod.year), DateTime(2027));
  });
}
