import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

typedef _Doc = NovaSnapshot;

enum GuildAction { donate, build }

class GuildConstruction extends StatefulWidget {
  const GuildConstruction({
    super.key,
    required this.clanId,
    required this.canBuild,
    required this.day,
  });

  final int? day;
  final String clanId;
  final bool canBuild;

  @override
  State<GuildConstruction> createState() => _GuildConstructionState();
}

class _GuildConstructionState extends State<GuildConstruction> {
  final _uid = SocialService.instance.memberUid;
  late Stream<_Doc> _hall;
  late Stream<_Doc> _member;
  GuildAction? _pending;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  void _connect() {
    if (_uid == null) return;
    final clan = NovaStore.instance.collection('clans').doc(widget.clanId);
    _hall = clan.collection('guild').doc('hall').snapshots(serverOnly: true);
    _member = clan.collection('members').doc(_uid).snapshots(serverOnly: true);
  }

  bool get _active =>
      mounted && _uid != null && SocialService.instance.memberUid == _uid;

  Future<void> _change(GuildAction action, Map<String, dynamic> fields) async {
    if (!_active || _pending != null) return;
    setState(() => _pending = action);
    try {
      await SocialService.instance.callAsMember(_uid!, 'nchatGuild', {
        'action': action.name,
        'id': widget.clanId,
        ...fields,
      });
      if (_active)
        AppNotification.success(
          action == GuildAction.donate
              ? context.spaceText('Supplies donated', 'Bahan disumbangkan')
              : context.spaceText(
                  'Clan hall upgraded in Nova World',
                  'Balai klan ditingkatkan di Nova World',
                ),
        );
    } on Exception catch (error) {
      if (_active) AppNotification.error(spaceFailure(context, error));
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  Future<void> _donate(int available, int donated, Timestamp? joined) async {
    final loc = AppLocalizations.of(context);
    final label = context.spaceText('Donate supplies', 'Sumbang bahan');
    final input = await AppDialog.input(
      context,
      title: label,
      hint: '1–${available.clamp(1, 10000)}',
      confirmLabel: loc.ncSend,
    );
    if (!_active || input == null) return;
    final amount = int.tryParse(input);
    if (amount == null || amount < 1 || amount > available || amount > 10000) {
      AppNotification.warning(
        context.spaceText(
          'Enter a valid quantity.',
          'Masukkan jumlah yang sesuai.',
        ),
      );
      return;
    }
    await _change(GuildAction.donate, {
      'balance': available,
      'amount': amount,
      'donated': donated,
      'joinedAt': joined == null
          ? ''
          : '${joined.seconds}:${joined.nanoseconds}',
      'requestId': 'donation_$donated',
    });
  }

  Future<void> _build(int stage, int cost) async {
    final ok = await AppDialog.confirm(
      context,
      title: context.spaceText('Upgrade the hall?', 'Tingkatkan balai?'),
      body: context.spaceText(
        'Use $cost shared supplies to build stage ${stage + 1} in Aurelia.',
        'Gunakan $cost bahan bersama untuk membangun tahap ${stage + 1} di Aurelia.',
      ),
      confirmLabel: context.spaceText('Build', 'Bangun'),
    );
    if (ok) await _change(GuildAction.build, {'stage': stage});
  }

  Widget _error() => AppButton.secondary(
    icon: AppIcons.refresh,
    label: AppLocalizations.of(context).retry,
    onPressed: () => setState(_connect),
  );

  @override
  Widget build(BuildContext context) {
    if (!_active) return const SizedBox.shrink();
    return RepaintBoundary(
      child: StreamBuilder<_Doc>(
        key: ValueKey(widget.clanId),
        stream: _hall,
        builder: (context, hall) {
          if (hall.hasError) return _error();
          if (hall.data == null) return const Center(child: AppLoading());
          return StreamBuilder<_Doc>(
            stream: _member,
            builder: (context, member) {
              if (member.hasError) return _error();
              if (member.data == null) return const Center(child: AppLoading());
              if (!_active || !member.data!.exists)
                return const SizedBox.shrink();
              final mine = member.data!.data()!;
              final balance = (mine['supplies'] as num?)?.toInt() ?? 0;
              final donated = (mine['donated'] as num?)?.toInt() ?? 0;
              return GuildHallPanel(
                data: hall.data!.data() ?? const {},
                supplies: balance,
                donated: donated,
                canBuild: widget.canBuild,
                pending: _pending,
                day: widget.day,
                donate: () =>
                    _donate(balance, donated, mine['joinedAt'] as Timestamp?),
                buildStage: _build,
              );
            },
          );
        },
      ),
    );
  }
}

class GuildHallPanel extends StatelessWidget {
  const GuildHallPanel({
    super.key,
    required this.data,
    required this.supplies,
    required this.donated,
    required this.day,
    required this.canBuild,
    this.pending,
    required this.donate,
    required this.buildStage,
  });

  final Map<String, dynamic> data;
  final int supplies, donated;
  final int? day;
  final bool canBuild;
  final GuildAction? pending;
  final VoidCallback donate;
  final void Function(int stage, int cost) buildStage;

  @override
  Widget build(BuildContext context) {
    final tr = context.spaceText;
    final palette = context.appColors;
    int number(String key, [int fallback = 0]) =>
        (data[key] as num?)?.toInt() ?? fallback;
    final stage = number('stage');
    final stock = number('materials');
    final cost = number('nextCost', 10);
    final day = this.day;
    final daily = number('day') == day ? number('daily') : 0;
    final weekly = day != null && number('week') == (day + 3) ~/ 7
        ? number('weekly')
        : 0;
    final dailyWins = number('dailyWins');
    final weeklyWins = number('weeklyWins');
    Widget quest(String title, int current, int goal, int bonus) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 4,
              spacing: 12,
              children: [
                Text(title, style: palette.typography.bodyStrong),
                Text('$current / $goal XP', style: palette.typography.bodySub),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (current / goal).clamp(0.0, 1.0),
              color: current >= goal ? palette.success : palette.accent,
              backgroundColor: palette.layerAlt,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 6),
            Text(
              '${current >= goal ? tr('Earned', 'Diraih') : tr('Reward', 'Hadiah')} · +$bonus ${tr('supplies and reputation', 'bahan dan reputasi')}',
              style: palette.typography.caption,
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NChatSettingsSection(
          label: tr('Clan headquarters · Aurelia', 'Markas klan · Aurelia'),
          footer: tr(
            'Each contribution XP earns one supply. Donate supplies to upgrade the hall in Nova World.',
            'Setiap XP kontribusi menghasilkan satu bahan. Sumbang bahan untuk meningkatkan balai di Nova World.',
          ),
          children: [
            FluentTile(
              icon: AppIcons.home01,
              title: '${tr('Hall', 'Balai')} · $stage/5',
              description: cost == 0
                  ? tr('Fully built', 'Pembangunan selesai')
                  : '$stock / $cost ${tr('shared supplies', 'bahan bersama')}',
            ),
            FluentTile(
              icon: AppIcons.archive,
              title: '$supplies ${tr('personal supplies', 'bahan pribadi')}',
              description: '${tr('Donated', 'Sudah disumbangkan')} · $donated',
            ),
            NChatSettingsAction(
              icon: AppIcons.add01,
              label: tr('Donate supplies', 'Sumbang bahan'),
              busy: pending == GuildAction.donate,
              onTap: pending != null || supplies <= 0 || cost == 0
                  ? null
                  : donate,
            ),
            if (canBuild && cost > 0)
              NChatSettingsAction(
                icon: AppIcons.arrowUp01,
                label: tr(
                  'Build stage ${stage + 1}',
                  'Bangun tahap ${stage + 1}',
                ),
                busy: pending == GuildAction.build,
                onTap: pending != null || stock < cost
                    ? null
                    : () => buildStage(stage, cost),
              ),
          ],
        ),
        if (day != null) ...[
          const SizedBox(height: AppSpacing.md),
          NChatSettingsSection(
            label: tr('Guild missions', 'Misi Guild'),
            footer: tr(
              'Chat, finish episodes or complete Nova World objectives for XP. Daily reset at 00:00 UTC, weekly on Mondays.',
              'Dapatkan XP dari obrolan, episode yang ditonton sampai selesai, dan misi Nova World. Reset pukul 00.00 UTC, mingguan setiap Senin.',
            ),
            children: [
              quest(
                tr('Daily contribution', 'Kontribusi harian'),
                daily,
                number('dailyGoal', 5),
                5,
              ),
              quest(
                tr('Weekly contribution', 'Kontribusi mingguan'),
                weekly,
                number('weeklyGoal', 50),
                25,
              ),
              if (dailyWins + weeklyWins > 0)
                FluentTile(
                  icon: AppIcons.award01,
                  title: tr('Guild achievements', 'Pencapaian Guild'),
                  description: tr(
                    '$dailyWins daily · $weeklyWins weekly',
                    '$dailyWins harian · $weeklyWins mingguan',
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
