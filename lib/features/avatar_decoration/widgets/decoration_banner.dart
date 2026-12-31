import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../profile_customization/presentation/catalog_strings.dart';
import '../models/decoration_product.dart';

class DecorationBanner extends StatelessWidget {
  const DecorationBanner({
    super.key,
    required this.collection,
    required this.expanded,
    required this.onTap,
    this.title,
    this.count,
    this.subtitle,
    this.remote = false,
  });

  final DecorationCollection collection;
  final String? title, subtitle;
  final int? count;
  final bool expanded, remote;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final label = title ?? collection.title;
    final ink = remote ? colors.text : AppTokens.overlayIcon;
    return Semantics(
      header: true,
      expanded: expanded,
      child: AppPressable(
        semanticsLabel: [
          label,
          ?subtitle,
          if (count != null) '$count',
          expanded ? loc.catalogCollapse : loc.catalogExpand,
        ].join(', '),
        onTap: onTap,
        pressedScale: .99,
        transparentSurface: remote,
        focusedBorderColor: colors.accent,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: ExcludeSemantics(
          child: Stack(
            children: [
              if (!remote)
                Positioned.fill(
                  child: Image.asset(
                    collection.artwork,
                    fit: BoxFit.cover,
                    alignment: Alignment.centerRight,
                    color: AppColors.dark.background.withValues(alpha: .58),
                    colorBlendMode: BlendMode.srcATop,
                  ),
                ),
              Container(
                constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
                padding: EdgeInsetsDirectional.fromSTEB(
                  remote ? 0 : AppSpacing.md,
                  AppSpacing.sm,
                  remote ? 0 : AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            remote ? label : label.toUpperCase(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: colors.typography.subtitle.copyWith(color: ink),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: colors.typography.caption.copyWith(
                                color: remote ? colors.textSub : ink,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Text('$count', style: colors.typography.bodyStrong.copyWith(color: ink)),
                    ],
                    const SizedBox(width: AppSpacing.sm),
                    AnimatedRotation(
                      turns: expanded ? .25 : 0,
                      duration: AppAnimations.disabled(context)
                          ? Duration.zero
                          : AppAnimations.fast,
                      child: AppIcon(NovaIcons.chevronRight, color: ink, size: AppIconSize.sm),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
