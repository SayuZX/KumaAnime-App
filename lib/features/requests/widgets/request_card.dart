import 'package:kumaanime/core/commons/relativeTime.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'request_shared.dart';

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
    final created = request.createdAt;
    final tags = [
      requestCategoryLabel(request.category, loc),
      if (request.year > 0) '${request.year}',
      if (request.genre.isNotEmpty) request.genre.split(',').first.trim(),
    ].join(' · ');
    return AppCard(
      border: false,
      padding: AppSpacing.cardInsets,
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RequestPoster(request: request, width: 60),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RequestStatusBadge(status: request.status),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      request.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: colors.typography.subtitle,
                    ),
                    Text(
                      tags,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: colors.typography.caption,
                    ),
                    if (review)
                      Text(
                        '${loc.reqPriority} · ${request.priorityScore}',
                        style: colors.typography.caption,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (request.status == RequestStatus.processing) ...[
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              label: loc.reqProgressDone(request.progress),
              child: FluentProgressBar(value: request.progress / 100),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.requesterName.isEmpty
                          ? loc.reqAnon
                          : request.requesterName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: colors.typography.bodyStrong,
                    ),
                    if (created != null)
                      Text(
                        relativeTimeLabel(loc, created),
                        style: colors.typography.caption,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Tooltip(
                message: loc.reqCommentsCount(request.commentCount),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(
                      AppIcons.comment01,
                      size: 16,
                      color: colors.textSub,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      compactRequestCount(request.commentCount),
                      style: colors.typography.caption,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.textScalerOf(context)
                      .scale(85)
                      .clamp(85.0, 118.0),
                ),
                child: RequestVoteButton(request: request),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RequestSkeleton extends StatelessWidget {
  const RequestSkeleton({super.key});

  @override
  Widget build(BuildContext context) => KumaShimmer(
    child: Column(
      children: [
        for (var i = 0; i < 3; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Row(
              children: [
                ShimmerBox(width: 60, height: 88, radius: AppRadius.sm),
                SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShimmerBox(width: 88, height: 18),
                      SizedBox(height: 10),
                      ShimmerBox(height: 16),
                      SizedBox(height: 8),
                      FractionallySizedBox(
                        widthFactor: .6,
                        child: ShimmerBox(height: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
