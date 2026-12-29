import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'request_shared.dart';

const _coverWidth = 64.0;

class RequestCard extends StatelessWidget {
  const RequestCard({
    super.key,
    required this.request,
    required this.onOpen,
    this.review = false,
  });
  final ContentRequest request;
  final VoidCallback onOpen;
  final bool review;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final text = colors.typography;
    final tags = [
      requestCategoryLabel(request.category, loc),
      if (request.category == RequestCategory.anime) request.type.label,
      if (request.year > 0) '${request.year}',
      if (request.genre.isNotEmpty) request.genre.split(',').first.trim(),
    ].join(' · ');
    final poster = RequestPoster(request: request, width: _coverWidth);
    final title = request.title.isEmpty ? loc.caUnknown : request.title;
    final status = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        RequestStatusBadge(status: request.status),
        if (request.createdAt case final created?)
          Text(
            MaterialLocalizations.of(context)
                .formatShortDate(created.toLocal()),
            style: text.caption,
          ),
        if (review)
          Text(
            '${loc.reqPriority} · ${request.priorityScore}',
            style: text.caption,
          ),
      ],
    );
    final author = Text(
      request.requesterName.isEmpty ? loc.reqAnon : request.requesterName,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: text.caption,
    );
    final comments = Tooltip(
      message: loc.reqCommentsCount(request.commentCount),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.xs,
        children: [
          AppIcon(
            AppIcons.comment01,
            size: AppIconSize.sm,
            color: colors.textSub,
          ),
          Text(compactRequestCount(request.commentCount), style: text.caption),
        ],
      ),
    );
    final vote = RequestVoteButton(request: request);
    return AppPressable(
      onTap: onOpen,
      transparentSurface: true,
      pressedScale: .99,
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(14) * 21;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  poster,
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.xs,
                      children: [
                        Text(
                          title,
                          maxLines: stacked ? 6 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.subtitle,
                        ),
                        Text(
                          tags,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySub,
                        ),
                        if (!stacked)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: status,
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: AppSpacing.xs,
                    ),
                    child: AppIcon(
                      AppIcons.arrowRight01,
                      semanticLabel: loc.reqDetails,
                      size: AppIconSize.sm,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
              if (stacked) ...[const SizedBox(height: AppSpacing.sm), status],
              if (request.status == RequestStatus.processing ||
                  request.status == RequestStatus.underReview &&
                      request.progress > 0)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Semantics(
                    label: loc.reqProgressDone(request.progress),
                    child: FluentProgressBar(value: request.progress / 100),
                  ),
                ),
              const SizedBox(height: AppSpacing.xs),
              if (stacked)
                Wrap(
                  spacing: AppSpacing.md,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [author, comments, vote],
                )
              else
                Row(
                  spacing: AppSpacing.md,
                  children: [
                    Expanded(child: author),
                    comments,
                    vote,
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

class RequestSkeleton extends StatelessWidget {
  const RequestSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final count = (MediaQuery.sizeOf(context).height / 158).ceil().clamp(3, 8);
    return Semantics(
      liveRegion: true,
      label: loc.reqFeedLoading,
      child: ExcludeSemantics(
        child: KumaShimmer(
          child: Column(
            children: [
              for (var i = 0; i < count; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Column(
                    spacing: AppSpacing.sm,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppSpacing.md,
                        children: [
                          const ShimmerBox(
                            width: _coverWidth,
                            height: 91,
                            radius: AppRadius.sm,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: AppSpacing.md,
                              children: [
                                FractionallySizedBox(
                                  widthFactor: const [.86, .64, .78][i % 3],
                                  child: const ShimmerBox(height: 18),
                                ),
                                const FractionallySizedBox(
                                  widthFactor: .54,
                                  child: ShimmerBox(height: 13),
                                ),
                                const Row(
                                  spacing: AppSpacing.sm,
                                  children: [
                                    ShimmerBox(width: 80, height: 24),
                                    Flexible(
                                      child: ShimmerBox(width: 72, height: 12),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const ShimmerBox(width: 14, height: 14),
                        ],
                      ),
                      const Row(
                        spacing: AppSpacing.md,
                        children: [
                          Flexible(child: ShimmerBox(width: 84, height: 12)),
                          Spacer(),
                          ShimmerBox(width: 30, height: 12),
                          ShimmerBox(width: 64, height: 32),
                        ],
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
