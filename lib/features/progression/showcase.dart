import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'art/emblem.dart';
import 'progress_cards.dart';
import 'progress_state.dart';
import 'progress_text.dart';
import 'progression_controller.dart';

class AchievementShelf extends StatelessWidget {
  const AchievementShelf({super.key, required this.state, this.onSelect});
  final ProgressState state;
  final ValueChanged<ProgressItem>? onSelect;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(loc.showcaseLabel, style: type.subtitle),
        const SizedBox(height: AppSpacing.sm),
        if (state.showcase.isEmpty)
          Text(loc.emptyShowcase, style: type.bodySub),
        for (final item in state.showcase)
          InkWell(
            onTap: onSelect == null ? null : () => onSelect!(item),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.touchTarget,
              ),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: AchievementArt(
                      item: item,
                      label: item.title(loc),
                      size: ProgressArt.badge,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(item.title(loc), style: type.bodyStrong),
                  ),
                  if (onSelect != null)
                    const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
                ],
              ),
            ),
          ),
        if (state.badges.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(loc.accountBadge, style: type.bodySub),
          const SizedBox(height: AppSpacing.xs),
          _CollectedBadges(state: state),
        ],
      ],
    );
  }
}

class _CollectedBadges extends StatefulWidget {
  const _CollectedBadges({required this.state});
  final ProgressState state;

  @override
  State<_CollectedBadges> createState() => _CollectedBadgesState();
}

class _CollectedBadgesState extends State<_CollectedBadges> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final state = widget.state;
    final visible = _expanded
        ? state.badges
        : state.badges.take(ProgressState.maxPins);
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final badge in visible) _Badge(id: badge, state: state),
        if (state.badges.length > ProgressState.maxPins)
          Semantics(
            expanded: _expanded,
            child: AppButton.text(
              label: _expanded
                  ? loc.showLess
                  : '${loc.showMore} (+${state.badges.length - ProgressState.maxPins})',
              onPressed: () => setState(() => _expanded = !_expanded),
            ),
          ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.id, required this.state});
  final String id;
  final ProgressState state;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final season = id.startsWith('seasonal_')
        ? int.tryParse(id.substring(9))
        : null;
    final item =
        state.achievement(season != null ? 'seasonal' : id) ??
        state.ranks.where((rank) => rank.id == id).firstOrNull;
    if (item == null) return NovaBadge(id: BadgeRegistry.canonicalId(id), size: 48);
    final label = season != null
        ? '${loc.limited} · ${loc.dateAt(season)}'
        : item.title(loc);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        image: true,
        excludeSemantics: true,
        child: AchievementArt(
          item: item,
          label: label,
          size: AppSpacing.touchTarget,
          collected: true,
        ),
      ),
    );
  }
}

class ShowcaseEditor extends StatefulWidget {
  const ShowcaseEditor({
    super.key,
    required this.controller,
    required this.initial,
  });
  final ProgressionController controller;
  final ProgressState initial;

  @override
  State<ShowcaseEditor> createState() => _ShowcaseEditorState();
}

class _ShowcaseEditorState extends State<ShowcaseEditor> {
  late final _ids = widget.initial.pinned.toList();
  late String _privacy = widget.initial.privacy;
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    final saved = await widget.controller.showcase(_ids, _privacy);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final expired =
            state != null &&
            _ids.any((id) => state.achievement(id)?.completed != true);
        final enabled =
            !_saving && !widget.controller.busy && state != null && !expired;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(loc.pinHint, style: type.bodySub),
            const SizedBox(height: AppSpacing.sm),
            Text(loc.nsAchievementPrivacy, style: type.bodyStrong),
            FluentSegmented<String>(
              values: ProgressState.visibility,
              selected: _privacy,
              margin: EdgeInsets.zero,
              labelOf: loc.audience,
              onChanged: (value) => setState(() => _privacy = value),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              '${loc.showcaseLabel}  ·  ${_ids.length} / ${ProgressState.maxPins}',
              style: type.subtitle,
            ),
            if (state != null && !state.achievements.any((a) => a.completed))
              Text(loc.emptyShowcase, style: type.bodySub),
            if (state != null)
              for (final item in state.achievements.where((a) => a.completed))
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _ids.contains(item.id),
                  secondary: AchievementArt(
                    item: item,
                    label: item.title(loc),
                    size: ProgressArt.badge,
                  ),
                  title: Text(item.title(loc), style: type.bodyStrong),
                  subtitle: _ids.contains(item.id)
                      ? Text(
                          '#${_ids.indexOf(item.id) + 1}',
                          style: type.caption,
                        )
                      : null,
                  onChanged:
                      !enabled ||
                          (_ids.length == ProgressState.maxPins &&
                              !_ids.contains(item.id))
                      ? null
                      : (checked) => setState(() {
                          if (checked == true) {
                            _ids.add(item.id);
                          } else {
                            _ids.remove(item.id);
                          }
                        }),
                ),
            if (expired)
              NovaFeedback(
                message: loc.offerChanged,
                actionLabel: loc.retry,
                onAction: () => setState(
                  () => _ids.removeWhere(
                    (id) => state.achievement(id)?.completed != true,
                  ),
                ),
              ),
            if (widget.controller.error case final error?)
              NovaErrorState(
                error: error,
                compact: true,
                fallback: loc.epSaveFailed,
                onRetry: widget.controller.refresh,
              ),
            AppButton.primary(
              label: loc.epSave,
              loading: _saving,
              onPressed: enabled ? _save : null,
            ),
          ],
        );
      },
    );
  }
}

class AchievementComparison extends StatelessWidget {
  const AchievementComparison({
    super.key,
    required this.peer,
    required this.mine,
    required this.name,
  });
  final ProgressState peer, mine;
  final String name;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final state in [peer, mine]) ...[
          Text(state == peer ? name : loc.rankingYou, style: type.subtitle),
          const SizedBox(height: AppSpacing.sm),
          RankSummary(state: state, compact: true),
          const SizedBox(height: AppSpacing.lg),
        ],
        Text(loc.comparisonLabel, style: type.title),
        if (peer.showcase.isEmpty) Text(loc.emptyShowcase, style: type.bodySub),
        for (final item in peer.showcase) ...[
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              AchievementArt(
                item: item,
                label: item.title(loc),
                size: ProgressArt.badge,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(item.title(loc), style: type.subtitle)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final entry in [
            (name, item),
            (loc.rankingYou, mine.achievement(item.id)),
          ])
            if (entry.$2 case final other?) ...[
              Text(
                '${entry.$1} · ${other.completed ? loc.unlockedLabel : loc.lockedLabel}',
                style: type.bodyStrong,
              ),
              NovaProgressIndicator(
                value: other.progress,
                target: other.target,
                label: other.unlockedAt > 0
                    ? loc.dateAt(other.unlockedAt)
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
        ],
      ],
    );
  }
}
