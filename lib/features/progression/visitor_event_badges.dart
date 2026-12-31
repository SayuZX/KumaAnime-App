import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/domain/badge_models.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
import 'package:kumaanime/features/badges/presentation/badge_showcase.dart';
import 'package:kumaanime/features/badges/widgets/nova_badge.dart';
import 'package:material_ui/material_ui.dart';

import 'progress_state.dart';

/// Stay in ProfileProgress's authorized subtree. An overlay route can outlive
/// the profile when access is revoked or the viewer changes accounts.
class VisitorEventBadges extends StatefulWidget {
  const VisitorEventBadges({super.key, required this.state});

  final ProgressState state;

  @override
  State<VisitorEventBadges> createState() => _VisitorEventBadgesState();
}

class _VisitorEventBadgesState extends State<VisitorEventBadges> {
  String? _selected;
  final _details = GlobalKey();

  void _select(String? id) {
    setState(() => _selected = id);
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _details.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        duration: AppAnimations.disabled(target)
            ? Duration.zero
            : AppAnimations.normal,
        curve: AppAnimations.curve,
        alignment: .1,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final colors = context.appColors;
    final state = widget.state;
    final pinned = state.equippedSeasonal;
    final entries = state.seasonal;
    final ordered = pinned.isEmpty
        ? entries
        : <BadgeEntry>[
            for (final id in pinned)
              entries.firstWhere((entry) => entry.id == id),
            ...entries.where((entry) => !pinned.contains(entry.id)),
          ];
    final selected = _selected == null
        ? null
        : entries.where((entry) => entry.id == _selected).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${labels.eventBadges} · ${labels.number(entries.length)}',
          style: colors.typography.subtitle,
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: 64,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemExtent: 68,
            itemCount: ordered.length,
            itemBuilder: (context, index) {
              final entry = ordered[index];
              final featured = index < pinned.length;
              final active = selected == entry;
              void toggle() => _select(active ? null : entry.id);
              return Semantics(
                button: true,
                selected: active,
                excludeSemantics: true,
                onTap: toggle,
                label: [
                  entry.name(labels.locale),
                  if (featured) labels.equipped,
                ].join(', '),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    onTap: toggle,
                    color: active ? colors.selected : colors.layer,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        NovaBadge(id: entry.id, size: 48),
                        if (featured)
                          PositionedDirectional(
                            top: AppSpacing.xs,
                            end: AppSpacing.xs,
                            child: AppIcon(
                              AppIcons.pin,
                              color: colors.accent,
                              size: AppIconSize.xs,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (selected != null)
          AppCard(
            key: _details,
            margin: const EdgeInsets.only(top: AppSpacing.sm),
            padding: AppSpacing.cardInsetsCompact,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: AppIconButton(
                    icon: AppIcons.cancel01,
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                    onPressed: () => _select(null),
                  ),
                ),
                BadgeDetails(
                  entry: selected,
                  events: const [],
                  equipped: pinned,
                  editable: false,
                ),
              ],
            ),
          ),
      ],
    );
  }
}
