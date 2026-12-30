import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/clans/guild_construction.dart';
import 'package:kumaanime/features/nchat/leaderboard/rank_repository.dart';
import 'package:kumaanime/features/nchat/leaderboard/rank_widgets.dart';
import 'package:kumaanime/features/nchat/quests/mission_widgets.dart';
import 'package:kumaanime/features/nchat/quests/quest_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const capture = String.fromEnvironment('NOVA_PROGRESS_CAPTURE');
  for (final (size, scale, dark, lang) in [
    (const Size(360, 800), 1.3, true, 'id'),
    (const Size(412, 915), 1.0, false, 'en'),
    (const Size(375, 812), 2.0, true, 'en'),
    (const Size(812, 375), 1.3, false, 'id'),
  ]) {
    testWidgets('Progress actions and long ranks at $size / $scale', (
      tester,
    ) async {
      final oldTheme = appTheme;
      final settings = currentUserSettings;
      addTearDown(() {
        appTheme = oldTheme;
        currentUserSettings = settings;
        tester.view.reset();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      currentUserSettings = SettingsModal(darkMode: dark, reduceMotion: true);
      appTheme = dark ? AppColors.dark : AppColors.light;
      final boundary = GlobalKey();
      final loc = lookupAppLocalizations(Locale(lang));
      final digits = NumberFormat.decimalPattern(lang);
      if (capture.isNotEmpty) {
        await tester.runAsync(() async {
          await (FontLoader('NotoSans')
                ..addFont(
                  rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf'),
                )
                ..addFont(
                  rootBundle.load('lib/assets/fonts/NotoSans-Bold.ttf'),
                ))
              .load();
          await (FontLoader('Inter')
                ..addFont(rootBundle.load('lib/assets/fonts/Inter-Bold.ttf')))
              .load();
        });
      }
      Future<void> render(String name, Widget child) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              theme: AppTheme.build(appTheme),
              locale: Locale(lang),
              debugShowCheckedModeBanner: false,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: child!,
              ),
              home: Scaffold(
                backgroundColor: appTheme.background,
                body: SingleChildScrollView(
                  key: ValueKey(name),
                  padding: const EdgeInsets.all(16),
                  child: child,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (capture.isNotEmpty) {
          await tester.runAsync(() async {
            final object =
                boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            final image = await object.toImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            final file = File(
              'output/nova-rework/$capture/progress-$name-${size.width.toInt()}-$lang.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(png!.buffer.asUint8List());
            image.dispose();
          });
        }
      }

      var donations = 0;
      await render(
        'guild',
        GuildHallPanel(
          day: 1,
          data: const {
            'stage': 1,
            'materials': 23,
            'nextCost': 25,
            'dailyWins': 2,
          },
          supplies: 4,
          donated: 7,
          canBuild: true,
          donate: () => donations++,
          buildStage: (_, _) => fail('Not enough supplies'),
        ),
      );
      final donate = find.text(
        lang == 'id' ? 'Sumbang bahan' : 'Donate supplies',
      );
      await tester.ensureVisible(donate);
      await tester.tap(donate);
      expect(donations, 1);

      final now = DateTime.utc(2028, 2, 29, 12).millisecondsSinceEpoch;
      final end = DateTime.utc(2028, 3).millisecondsSinceEpoch;
      final state = MissionState({
        'now': now,
        'day': end - 86400000,
        'resetAt': end,
        'nextChange': end,
        'streak': 2,
        'checkedIn': true,
        'history': [],
        'quests': [
          {
            'id': 'clan_xp',
            'key': 'clan_xp_weekly_1',
            'title': 'Earn 20 XP for your clan',
            'titleId': 'Kumpulkan 20 XP untuk klanmu',
            'rewardOrbs': 3,
            'category': 'clan',
            'objective': 'clan',
            'target': 20,
            'progress': 13,
            'destination': 'clan',
            'end': end + 4 * 86400000,
            'period': 'weekly',
          },
          {
            'id': 'daily_login',
            'key': 'daily_login_daily_1',
            'title': 'Daily check-in',
            'titleId': 'Check-in harian',
            'rewardOrbs': 1,
            'category': 'daily',
            'objective': 'checkin',
            'target': 1,
            'progress': 1,
            'completed': true,
            'end': end,
            'period': 'daily',
          },
        ],
      });
      final actions = <String>[];
      await render(
        'missions',
        Column(
          children: [
            for (final quest in state.quests)
              MissionCard(
                item: quest,
                state: state,
                busy: false,
                onAction: () => actions.add(quest.id),
              ),
          ],
        ),
      );
      expect(find.text(loc.novaQuestOneOrb), findsOneWidget);
      expect(
        find.text(
          loc.ncEndsAt(
            DateFormat.yMMMd(lang)
                .add_jm()
                .format(DateTime.fromMillisecondsSinceEpoch(end)),
          ),
        ),
        findsOneWidget,
      );
      for (final label in [loc.novaQuestOpen, loc.ncClaim]) {
        final action = find.text(label);
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
      }
      expect(actions, ['clan_xp', 'daily_login']);
      await render('receipt', const RewardReceipt(amount: 1));
      expect(find.text(loc.novaQuestEarnedOne), findsOneWidget);
      final page = RankPage({
        'now': now,
        'resetAt': end,
        'weights': {'xp': 2, 'quests': 9, 'world': 0},
        'personal': {
          'position': 34,
          'rank': 4,
          'clanTag': 'LUNA',
          'value': 381,
          'name': 'Kirana Putri',
          'movement': -1,
        },
        'rows': [
          for (var i = 0; i < 4; i++)
            {
              'id': 'name$i',
              'name': ['Kirana', 'Ari', 'Sora', 'Cahaya Senja Nusantara'][i],
              'position': i + 1,
              'rank': 8 - i,
              'clanTag': ['NOVA', 'SKY', 'LUNA', 'LUNA'][i],
              'value': 1250 - 10 * i,
              'movement': i - 1,
            },
        ],
      });
      final opened = <String>[];
      await render(
        'rank',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PersonalRank(page: page, digits: digits),
            const SizedBox(height: 16),
            if (scale <= 1.5)
              RankPodium(
                items: page.rows.take(3).toList(),
                user: true,
                digits: digits,
                onOpen: (row) => opened.add(row.id),
              ),
            const SizedBox(height: 8),
            NovaLeaderboardTile(
              entry: page.rows.last,
              digits: digits,
              onOpen: () => opened.add(page.rows.last.id),
              user: true,
            ),
          ],
        ),
      );
      final last = find.text(page.rows.last.name);
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      await tester.tap(last);
      expect(opened, ['name3']);
      await render(
        'scoring',
        RankScoring(page: page, kind: 'user', period: 'daily'),
      );
      expect(find.text(loc.novaRankXp), findsOneWidget);
      expect(find.text('× 2'), findsOneWidget);
      expect(find.text('× 9'), findsOneWidget);
      expect(find.text(loc.novaRankWorld), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
