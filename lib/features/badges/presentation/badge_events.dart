import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/progression/progress_text.dart' show ProgressText;
import 'package:material_ui/material_ui.dart';

import '../controllers/badge_controller.dart';
import '../domain/badge_models.dart';
import '../widgets/nova_badge.dart';
import 'badge_labels.dart';
import 'badge_showcase.dart';

const _missionKinds = [
  '', 'daily', 'weekly', 'monthly', 'seasonal', 'permanent',
  'secret', 'community', 'clan', 'premium', 'world',
];

enum _Window { active, upcoming, ended }

_Window _window(BadgeEvent event, int now) {
  if (event.start > now) return _Window.upcoming;
  if (event.end > 0 && event.end <= now) return _Window.ended;
  return _Window.active;
}

class BadgeEvents extends StatefulWidget {
  const BadgeEvents({super.key, required this.controller, required this.missions, required this.onPreview});

  final BadgeController controller;
  final bool missions;
  final ValueChanged<BadgeEntry> onPreview;

  @override
  State<BadgeEvents> createState() => _BadgeEventsState();
}

class _BadgeEventsState extends State<BadgeEvents> {
  BadgeController get _source => widget.controller;
  List<BadgeEvent> get _items => widget.missions ? _source.missions : _source.events;
  late final _clock = ValueNotifier<int>(_source.now);
  Timer? _ticker;
  String _filter = '';
  String? _claiming;
  bool _visible = false;
  int? _boundary;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = NChatPerformance.active(context) && ModalRoute.isCurrentOf(context) != false;
    _schedule();
  }

  @override
  void didUpdateWidget(BadgeEvents oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  // Only countdown labels tick. BadgeController refreshes the server key at
  // the boundary; the local transition disables expired actions immediately.
  void _schedule() {
    _ticker?.cancel();
    if (!_visible) return;
    final now = _source.now;
    _clock.value = now;
    int? next;
    for (final item in _items) {
      final boundary = item.start > now ? item.start : item.end;
      if (boundary > now && (next == null || boundary < next)) next = boundary;
    }
    _boundary = next;
    if (next == null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = _source.now;
      if (now >= _boundary!) {
        setState(_schedule);
      } else {
        _clock.value = now;
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _clock.dispose();
    super.dispose();
  }

  Future<void> _claim(BadgeEvent event) async {
    if (_claiming != null || !event.eligible || event.claimedAt != null || _window(event, _source.now) != _Window.active) return;
    final labels = BadgeLabels.of(context);
    setState(() => _claiming = event.key);
    try {
      await _source.claim(event.key);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${labels.claimed} · ${event.title(labels.locale)}')));
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(labels.claimError)));
    } finally {
      if (mounted) setState(() => _claiming = null);
    }
  }

  void _history(BadgeEvent event) {
    final labels = BadgeLabels.of(context);
    final type = context.appColors.typography;
    final owner = _source.owner;
    AppBottomSheet.show<void>(
      context,
      title: labels.claimHistory,
      description: event.title(labels.locale),
      child: ListenableBuilder(
        listenable: _source,
        builder: (context, _) {
          if (!mounted || _source.owner != owner) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (event.history.isEmpty) Text(labels.noClaims, style: type.bodySub),
              for (final receipt in event.history)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(labels.date(receipt.at), style: type.bodyStrong),
                      if (receipt.xp > 0) Text('+${labels.number(receipt.xp)} XP', style: type.bodySub),
                      for (final id in receipt.badgeIds)
                        if (_source.entry(id) case final BadgeEntry entry)
                          _Reward(entry: entry),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final filters = widget.missions
        ? {for (final kind in _missionKinds) kind: labels.kind(kind)}
        : {'': labels.loc.msgFilterAll, 'active': labels.active, 'upcoming': labels.upcoming, 'ended': labels.ended, 'claimed': labels.claimed};
    final now = _source.now;
    final items = _filter.isEmpty ? _items : _items.where((row) {
      if (widget.missions) return row.kind == _filter;
      if (_filter == 'claimed') return row.claimedAt != null || row.history.isNotEmpty;
      return _window(row, now).name == _filter;
    }).toList(growable: false);
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Row(
              children: [
                Expanded(child: Text('${widget.missions ? labels.missions : labels.events} · ${labels.number(items.length)}', style: context.appColors.typography.subtitle)),
                Flexible(
                  child: FluentChip(
                    label: filters[_filter]!,
                    selected: _filter.isNotEmpty,
                    icon: AppIcons.filter,
                    onTap: () async {
                      final selected = await AppBottomSheet.choose(context,
                        title: widget.missions ? labels.missions : labels.events,
                        choices: filters,
                        selected: _filter,
                      );
                      if (mounted && selected != null) setState(() => _filter = selected);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        if (items.isEmpty)
          SliverToBoxAdapter(
            child: NovaFeedback(
              icon: AppIcons.calendar03,
              message: widget.missions ? labels.noMissions : labels.noEvents,
              actionLabel: _filter.isEmpty ? labels.loc.retry : labels.reset,
              onAction: _filter.isEmpty ? _source.refresh : () => setState(() => _filter = ''),
            ),
          )
        else
          SliverList.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
            itemBuilder: (context, index) {
              final event = items[index];
              return _EventCard(
                key: ValueKey(event.key),
                event: event,
                isMission: widget.missions,
                clock: _clock,
                controller: _source,
                onPreview: widget.onPreview,
                onClaim: _claiming == null ? () => _claim(event) : null,
                onHistory: () => _history(event),
                claiming: _claiming == event.key,
              );
            },
          ),
      ],
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    super.key,
    required this.event,
    required this.isMission,
    required this.clock,
    required this.controller,
    required this.onPreview,
    required this.onClaim,
    required this.onHistory,
    required this.claiming,
  });

  final BadgeEvent event;
  final bool isMission;
  final ValueNotifier<int> clock;
  final BadgeController controller;
  final ValueChanged<BadgeEntry> onPreview;
  final VoidCallback? onClaim;
  final VoidCallback onHistory;
  final bool claiming;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    final window = _window(event, clock.value);
    final claimed = event.claimedAt;
    final remote = event.banner.startsWith('https://');
    final cap = switch (NChatPerformance.effectsTier(context)) {
      NChatTier.lite => 640,
      NChatTier.balanced => 960,
      NChatTier.high => 1440,
    };
    final ImageProvider art = remote
        ? ResizeImage(
            CachedNetworkImageProvider(event.banner, maxWidth: 1440),
            width: cap,
            height: cap,
            policy: ResizeImagePolicy.fit,
          )
        : ExactAssetImage(event.banner);
    final banner = Image(
      image: art,
      fit: remote ? BoxFit.cover : BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) => event.badgeIds.isEmpty
          ? AppIcon(AppIcons.calendar03, size: 40, color: colors.accent)
          : Center(child: NovaBadge(id: event.badgeIds.first, size: 56)),
    );
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (remote) AspectRatio(aspectRatio: 3, child: banner),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [colors.tint(isMission ? colors.iris : colors.sky), colors.layer],
              ),
            ),
            child: Padding(
              padding: AppSpacing.cardInsets,
              child: Row(
                children: [
                  if (!remote) ...[
                    SizedBox.square(dimension: 64, child: banner),
                    const SizedBox(width: AppSpacing.md),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isMission) Text(labels.kind(event.kind), style: type.caption),
                        Text(event.title(labels.locale), style: type.subtitle),
                        const SizedBox(height: AppSpacing.xs),
                        if (window == _Window.ended)
                          Text(labels.ended, style: type.caption)
                        else if (window == _Window.active && event.end == 0)
                          Text(labels.ongoing, style: type.caption)
                        else
                          ValueListenableBuilder<int>(
                            valueListenable: clock,
                            builder: (context, now, _) => Text(
                              window == _Window.upcoming
                                  ? labels.startsIn(labels.countdown(event.start - now))
                                  : labels.endsIn(labels.countdown(event.end - now)),
                              style: type.caption.copyWith(color: colors.accent),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: AppSpacing.cardInsets,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(event.description(labels.locale), style: type.body),
                if (event.start > 0 || event.end > 0) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(eventPeriod(labels, event), style: type.caption),
                ],
                if (event.target > 0) ...[
                  const SizedBox(height: AppSpacing.md),
                  FluentProgressBar(value: (event.progress / event.target).clamp(0, 1)),
                  const SizedBox(height: AppSpacing.xs),
                  Text(labels.ratio(event.progress, event.target), style: type.caption),
                ],
                const SizedBox(height: AppSpacing.md),
                Text([labels.rewards, if (event.xp > 0) '+${labels.number(event.xp)} XP'].join(' · '), style: type.bodyStrong),
                for (final id in event.badgeIds)
                  if (controller.entry(id) case final BadgeEntry entry)
                    _Reward(entry: entry, onTap: () => onPreview(entry)),
                if (claimed != null)
                  Text('${labels.claimed} · ${labels.date(claimed)}', style: type.bodyStrong.copyWith(color: colors.success))
                else if (window == _Window.active) ...[
                  const SizedBox(height: AppSpacing.sm),
                  if (!event.eligible && event.progress >= event.target && event.xp > 0)
                    Text(labels.loc.dailyLimit, style: type.bodySub),
                  AppButton.primary(
                    label: labels.claim,
                    expand: true,
                    loading: claiming,
                    onPressed: event.eligible ? onClaim : null,
                  ),
                ],
                AppButton.subtle(icon: AppIcons.workHistory, label: labels.claimHistory, onPressed: onHistory),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Reward extends StatelessWidget {
  const _Reward({required this.entry, this.onTap});

  final BadgeEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
        child: Row(
          children: [
            NovaBadge(id: entry.id, size: 32),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(entry.name(labels.locale), style: colors.typography.body)),
            if (onTap != null) AppIcon(AppIcons.arrowRight01, size: 16, color: colors.textSub),
          ],
        ),
      ),
    );
  }
}
