import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart';
import 'package:kumaanime/features/nchat/profile/overview.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart';
import 'package:material_ui/material_ui.dart';

class _LocalProfile extends ProfileRepository {
  _LocalProfile(super.uid) : viewer = SocialService.instance.uid;

  @override
  final String? viewer;

  @override
  bool get current => SocialService.instance.uid == viewer;
}

void main() {
  testWidgets('history opens only for the owner and switches watch/read after a Hive reload', (tester) async {
    final root = Directory.systemTemp.createTempSync('nova-profile-history-');
    Hive.init(root.path);
    addTearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });
    final tracking = ContentTracking.instance;
    final social = SocialService.instance;
    Future<void> switchOwner(String uid) async {
      final box = await Hive.openBox(HiveBox.kumaanime.boxName);
      await box.put('socialLocalUid', uid);
      final restored = Completer<void>();
      void check() {
        if (!restored.isCompleted && tracking.owner == uid && (tracking.ready || tracking.diskError)) {
          restored.complete();
        }
      }
      tracking.addListener(check);
      try {
        await social.init();
        tracking.start();
        await restored.future.timeout(const Duration(seconds: 2));
        expect(tracking.diskError, isFalse);
      } finally {
        tracking.removeListener(check);
      }
    }

    final chapter = ContentUnit.fromMap({'id': 'unit1'});
    final book = ContentItem.fromMap({'kind': 'manga', 'id': 'book:garden', 'title': 'Garden'});
    final movie = ContentItem.fromMap({'kind': 'movie', 'id': 'movie:river', 'title': 'River'});
    await tester.runAsync(() async {
      await switchOwner('writer');
      await tracking.progress(movie, chapter, position: 10000, total: 90000);
      expect(tracking.history, isEmpty);
      await tracking.setHistory(true);
      await tracking.progress(movie, chapter, position: 60000, total: 90000);
      await tracking.progress(book, chapter, position: 3, total: 12);
      await switchOwner('reader');
      expect(tracking.history, isEmpty);
      await switchOwner('writer');
      expect(tracking.position(book.id, chapter.id), 3);
      expect(tracking.position(movie.id, chapter.id), 60000);
    });
    Future<void> open(String uid) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.dark),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProfileOverview(
                repo: _LocalProfile(uid),
                profile: UserProfile(),
                document: const {},
                showFavorites: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open('reader');
    expect(find.text('Activity history'), findsNothing);
    await open('writer');
    await tester.tap(find.text('Activity history'));
    await tester.pumpAndSettle();
    expect(find.byType(NovaContentLibraryPage), findsOneWidget);
    expect(find.text('River'), findsOneWidget);
    expect(find.text('Garden'), findsNothing);
    await tester.tap(find.text('Reading history'));
    await tester.pumpAndSettle();
    expect(find.text('Garden'), findsOneWidget);
    expect(find.text('River'), findsNothing);
    await tester.runAsync(() => switchOwner('reader'));
    await tester.pumpAndSettle();
    expect(find.text('Garden'), findsNothing);
    expect(find.byType(NovaContentLibraryPage), findsNothing);
    expect(find.text('Please sign in again.'), findsOneWidget);
  });
}
