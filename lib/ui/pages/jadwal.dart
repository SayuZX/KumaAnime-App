import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/jadwalSchedule.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/offlineState.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/ui/models/widgets/header.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class JadwalPage extends StatefulWidget {
  const JadwalPage({super.key});

  @override
  State<JadwalPage> createState() => _JadwalPageState();
}

class _JadwalPageState extends State<JadwalPage>
    with SingleTickerProviderStateMixin {
  final _schedule = JadwalSchedule(
    isOnline: NetworkCheck.isOnline,
    anilist: Anilist(),
  );
  late final _tabController = TabController(
    length: JadwalSchedule.dayCount,
    vsync: this,
    initialIndex: DateTime.now().weekday - 1,
  );

  @override
  void initState() {
    super.initState();
    _schedule.refresh(fromCache: true);
  }

  @override
  void dispose() {
    _schedule.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Widget _buildErrorState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded,
              size: 50, color: AppTokens.textSub),
          const SizedBox(height: 12),
          Text(
            AppLocalizations.of(context).stateErrorJadwal,
            style: TextStyle(color: AppTokens.text, fontSize: 16),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _schedule.refresh,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTokens.accent,
              foregroundColor: AppTokens.onAccent,
            ),
            child: Text(AppLocalizations.of(context).btnRetry),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_off_rounded, size: 55, color: AppTokens.textSub),
          const SizedBox(height: 12),
          Text(
            AppLocalizations.of(context).stateOffline,
            style: TextStyle(
                color: AppTokens.text,
                fontSize: 16,
                fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            AppLocalizations.of(context).stateOfflineSub,
            style: TextStyle(color: AppTokens.textSub, fontSize: 13),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _schedule.refresh,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTokens.accent,
              foregroundColor: AppTokens.onAccent,
            ),
            child: Text(AppLocalizations.of(context).btnRetry),
          ),
        ],
      ),
    );
  }

  Widget _buildDayGrid(int dayIndex) {
    final list = _schedule.day(dayIndex);
    final loc = AppLocalizations.of(context);
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.calendar_month_rounded,
                color: AppTokens.accent, size: 48),
            const SizedBox(height: 12),
            Text(
              loc.stateEmptyJadwal,
              style: TextStyle(color: AppTokens.textSub, fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    final isDesktop = Platform.isWindows || Platform.isLinux;
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      gridDelegate: CatalogGrid(context),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final item = list[index];
        return Cards.animeCard(
          item.id,
          item.title,
          item.cover,
          rating: item.rating,
          badge: loc.cbEpisodeNumber(item.episode),
          subText: loc.labelAiringTime(item.time),
          subIcon: Icons.access_time_filled,
          isMobile: !isDesktop,
        );
      },
    );
  }

  Widget _body(AppLocalizations loc) {
    final status = _schedule.status;
    if (status == ScheduleStatus.loading) {
      return const AnimeGridSkeleton(itemCount: 8);
    }
    if (status == ScheduleStatus.error) return _buildErrorState();
    final offline = status == ScheduleStatus.offline;
    if (offline && !_schedule.hasData) return _buildOfflineState();
    return Stack(
      children: [
        TabBarView(
          controller: _tabController,
          children: List.generate(JadwalSchedule.dayCount, _buildDayGrid),
        ),
        if (offline)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              color: Colors.redAccent,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                loc.stateOfflineCacheAlert,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final days = [
      loc.daysSenin,
      loc.daysSelasa,
      loc.daysRabu,
      loc.daysKamis,
      loc.daysJumat,
      loc.daysSabtu,
      loc.daysMinggu,
    ];

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _schedule.refresh,
          color: palette.accent,
          backgroundColor: palette.layer,
          child: Column(
            children: [
              buildHeader(loc.tabJadwal, context),
              TabBar(
                controller: _tabController,
                isScrollable: true,
                indicatorColor: palette.accent,
                labelColor: palette.accent,
                unselectedLabelColor: palette.textSub,
                tabs: days.map((day) => Tab(text: day)).toList(),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: _schedule,
                  builder: (context, _) => _body(loc),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
