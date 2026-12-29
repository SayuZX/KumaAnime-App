import 'dart:async';

import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/clans/guild_construction.dart';
import 'package:kumaanime/features/nova_world/bridge/nova_world_bridge.dart';
import 'package:kumaanime/features/nova_world/launcher/nova_world_launch.dart';
import 'package:kumaanime/features/world/nova_world_page.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanLeaderboardPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

bool _id(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'id';

class ClanGuild extends StatefulWidget {
  const ClanGuild({
    super.key,
    required this.clan,
    required this.permissions,
    required this.fromWorld,
  });

  final Clan clan;
  final ClanPermissions permissions;
  final bool fromWorld;

  @override
  State<ClanGuild> createState() => _ClanGuildState();
}

class _ClanGuildState extends State<ClanGuild> with WidgetsBindingObserver {
  final _owner = ClanService.instance.uid;
  Timer? _reset;
  int? _day;
  String? _season;
  bool _failed = false;
  int _generation = 0;
  late final _dedicated = NovaWorldBridge.available();
  late Stream<ClanWorldState?> _world = ClanService.instance.watchWorld(
    widget.clan.id,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCalendar();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadCalendar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _loadCalendar() async {
    final owner = _owner;
    if (owner == null || owner != ClanService.instance.uid) return;
    final generation = ++_generation;
    _reset?.cancel();
    try {
      final value = await ClanService.instance.guildCalendar(
        owner,
        widget.clan.id,
      );
      if (!mounted ||
          generation != _generation ||
          owner != ClanService.instance.uid)
        return;
      setState(() {
        _failed = false;
        _day = value.day;
        _season = value.seasonId;
      });
      _reset = Timer(
        value.untilReset + const Duration(milliseconds: 250),
        _loadCalendar,
      );
    } on Exception {
      if (!mounted || generation != _generation) return;
      setState(() {
        _failed = true;
        _day = null;
        _season = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _id(context);
    final clan = widget.clan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSurface(
          radius: AppRadius.lg,
          padding: EdgeInsets.zero,
          child: FluentTile(
            icon: AppIcons.ranking,
            title: id ? 'Peringkat musim ini' : 'Season standings',
            description: _season == null
                ? null
                : '${_season == clan.seasonId ? clan.seasonXp : 0} XP',
            onTap: () =>
                AndroidClanLeaderboardPage.open(context, seasonal: true),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (_failed)
          AppButton.secondary(
            label: AppLocalizations.of(context).retry,
            icon: AppIcons.refresh,
            onPressed: _loadCalendar,
          )
        else if (_day == null)
          const Center(child: AppLoading()),
        GuildConstruction(
          clanId: clan.id,
          canBuild: widget.permissions.isOfficerOrAbove,
          day: _day,
        ),
        if (clan.achievements.isNotEmpty) ...[
          _heading(id ? 'Pencapaian' : 'Achievements'),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final key in clan.achievements)
                FluentPill(
                  icon: AppIcons.award01,
                  label: _label(key, id),
                  color: context.appColors.accent,
                ),
            ],
          ),
        ],
        if (!widget.fromWorld &&
            NovaWorldPage.supported &&
            novaWorldServer(const String.fromEnvironment('NOVA_WORLD_SERVER'))
                .isNotEmpty)
          FutureBuilder<bool>(
            future: _dedicated,
            builder: (context, snap) {
              if (snap.data != true) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: AppSurface(
                  radius: AppRadius.lg,
                  padding: EdgeInsets.zero,
                  child: FluentTile(
                    icon: AppIcons.gameController03,
                    title: id
                        ? 'Buka Guild di Nova World'
                        : 'Open the Guild in Nova World',
                    description: id
                        ? 'Setor Gold di Balai, simpan bahan di Gudang, atau bangun di wilayah klan.'
                        : 'Donate Gold at the Hall, store supplies or build on clan land.',
                    onTap: () =>
                        NChatRoutes.push(context, const NovaWorldPage()),
                  ),
                ),
              );
            },
          ),
        if (clan.worldId.isNotEmpty)
          StreamBuilder<ClanWorldState?>(
            stream: _world,
            builder: (context, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: AppButton.secondary(
                    icon: AppIcons.refresh,
                    label: id
                        ? 'Muat ulang data Nova World'
                        : 'Reload Nova World data',
                    onPressed: () => setState(
                      () => _world = ClanService.instance.watchWorld(clan.id),
                    ),
                  ),
                );
              }
              if (snap.connectionState == ConnectionState.waiting)
                return const Center(child: AppLoading());
              final world = snap.data;
              if (world == null) return const SizedBox.shrink();
              return _WorldDetails(world: world, day: _day);
            },
          ),
      ],
    );
  }
}

Widget _heading(String text) =>
    FluentOverline(text, padding: const EdgeInsets.fromLTRB(4, 16, 4, 8));

String _label(String key, bool id) => switch (key) {
  'gather' => id ? 'Kumpulkan bahan' : 'Gather materials',
  'build' => id ? 'Bangun di wilayah klan' : 'Build on clan land',
  'kill' => id ? 'Kalahkan monster' : 'Defeat monsters',
  'dungeon' => id ? 'Tuntaskan dungeon' : 'Clear the dungeon',
  'first_build' => id ? 'Bangunan pertama' : 'First building',
  'dungeon_clear' => id ? 'Dungeon ditaklukkan' : 'Dungeon cleared',
  'weekly_complete' => id ? 'Misi mingguan tuntas' : 'Weekly mission complete',
  'expanded_hq' => id ? 'Markas diperluas' : 'HQ expanded',
  'clan_level_5' => id ? 'Klan level 5' : 'Clan level 5',
  'meadow' => id ? 'Padang Luma' : 'Luma Meadow',
  'forest' => id ? 'Hutan Mirai' : 'Mirai Forest',
  'mountain' => id ? 'Air Terjun Awan' : 'Cloud Falls',
  'beach' => id ? 'Pantai Mutiara' : 'Pearl Beach',
  'hall' => id ? 'Serambi luas' : 'Grand hall',
  'survey' => id ? 'Juru ukur' : 'Surveyor',
  'trade' => id ? 'Jalur karavan' : 'Caravan route',
  'archive' => id ? 'Arsip ekspedisi' : 'Expedition archive',
  _ =>
    key
        .replaceAll('_', ' ')
        .replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}')
        .trim(),
};

class _WorldDetails extends StatelessWidget {
  const _WorldDetails({required this.world, required this.day});
  final ClanWorldState world;
  final int? day;

  @override
  Widget build(BuildContext context) {
    final id = _id(context);
    final style = context.appColors.typography;
    final warehouse = id ? 'Gudang bersama' : 'Shared warehouse';
    final history = id ? 'Riwayat Nova World' : 'Nova World activity';
    final stock = world.warehouse.entries
        .where((item) => item.value > 0)
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(id ? 'Balai klan · Nova World' : 'Clan hall · Nova World'),
        AppSurface(
          radius: AppRadius.lg,
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  if (world.biome.isNotEmpty) _label(world.biome, id),
                  id
                      ? 'Tingkat balai ${world.level}'
                      : 'Hall tier ${world.level}',
                ].join(' · '),
                style: style.bodyStrong,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Radius ${world.radius} m · ${world.buildings} ${id ? 'bangunan' : 'buildings'}',
                style: style.bodySub,
              ),
              if (world.skills.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  world.skills.map((key) => _label(key, id)).join(' · '),
                  style: style.bodySub,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              FluentPill(
                icon: AppIcons.moneyReceive01,
                label: '${id ? 'Kas' : 'Treasury'} · ${world.treasury} Gold',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSurface(
          radius: AppRadius.lg,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              FluentTile(
                icon: AppIcons.archive,
                title: warehouse,
                description: stock.isEmpty
                    ? (id ? 'Gudang kosong' : 'No items in storage')
                    : '${stock.length} ${id ? 'jenis barang' : 'item types'}',
                onTap: stock.isEmpty
                    ? null
                    : () => _showList(context, warehouse, stock.length, (
                        context,
                        i,
                      ) {
                        final item = stock[i];
                        return FluentTile(
                          title:
                              world.warehouseNames[item.key] ??
                              _label(item.key, id),
                          trailing: Text(
                            '×${item.value}',
                            style: style.bodyStrong,
                          ),
                        );
                      }),
              ),
              if (world.log.isNotEmpty)
                FluentTile(
                  icon: AppIcons.workHistory,
                  title: history,
                  description: '${world.log.first.name} ${world.log.first.text}'
                      .trim(),
                  onTap: () => _showList(context, history, world.log.length, (
                    context,
                    i,
                  ) {
                    final event = world.log[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${event.name} ${event.text}'.trim(),
                            style: style.body,
                          ),
                          Text(
                            clanFormatDate(context, event.time),
                            style: style.caption,
                          ),
                        ],
                      ),
                    );
                  }),
                ),
            ],
          ),
        ),
        if (day != null) ...[
          _heading(id ? 'Misi Nova World' : 'Nova World missions'),
          _MissionProgress(world: world, now: day!),
        ],
      ],
    );
  }

  void _showList(
    BuildContext context,
    String title,
    int count,
    IndexedWidgetBuilder builder,
  ) {
    AppBottomSheet.show<void>(
      context,
      title: title,
      scrollable: false,
      heightFactor: .65,
      child: ListView.builder(itemCount: count, itemBuilder: builder),
    );
  }
}

class _MissionProgress extends StatelessWidget {
  const _MissionProgress({required this.world, required this.now});
  final ClanWorldState world;
  final int now;

  @override
  Widget build(BuildContext context) {
    final id = _id(context);
    final weekly = world.weekly(now);
    final style = context.appColors.typography;
    return AppSurface(
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            id
                ? 'Harian · Diperbarui 00.00 UTC'
                : 'Daily · Resets at 00:00 UTC',
            style: style.bodyStrong,
          ),
          for (final goal in ClanWorldState.dailyGoals.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_label(goal.key, id), style: style.body),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    world.claimed(goal.key, now)
                        ? (id ? 'Diklaim' : 'Claimed')
                        : '${world.progress(goal.key, now)}/${goal.value}',
                    style: style.bodyStrong,
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${id ? 'Klaim minggu ini' : 'Claims this week'} · $weekly/${ClanWorldState.weeklyGoal}',
            style: style.bodyStrong,
          ),
          const SizedBox(height: AppSpacing.sm),
          FluentProgressBar(
            value: weekly / ClanWorldState.weeklyGoal,
            height: 6,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            id
                ? 'Klaim misi di Nova World. Bonus otomatis setelah tujuh klaim dalam seminggu.'
                : 'Claim missions in Nova World. Seven claims in one week earn the bonus automatically.',
            style: style.caption,
          ),
        ],
      ),
    );
  }
}
