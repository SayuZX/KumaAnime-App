import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_catalog.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class RequestSuggestions extends StatelessWidget {
  const RequestSuggestions({
    super.key,
    required this.items,
    required this.loading,
    required this.failed,
    required this.onPick,
    required this.onRetry,
    required this.onManual,
  });

  final List<RequestSuggestion> items;
  final bool loading, failed;
  final ValueChanged<RequestSuggestion> onPick;
  final VoidCallback onRetry, onManual;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName.startsWith('id');
    final colors = context.appColors;
    if (loading) {
      return Semantics(
        label: loc.sbSearchingStatus,
        liveRegion: true,
        child: const KumaShimmer(
          child: Row(
            children: [
              ShimmerBox(width: 36, height: 48, radius: AppRadius.sm),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShimmerBox(height: 12),
                    SizedBox(height: AppSpacing.sm),
                    FractionallySizedBox(
                      widthFactor: .62,
                      child: ShimmerBox(height: 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (failed || items.isEmpty) {
      return Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                failed
                    ? id
                          ? 'Pencarian gagal. Kamu tetap bisa mengisi sendiri.'
                          : 'Search unavailable. You can still enter the details.'
                    : loc.reqNoSuggestions,
                style: colors.typography.bodySub,
              ),
            ),
          ),
          if (failed)
            AppIconButton(
              icon: AppIcons.refresh,
              tooltip: loc.retry,
              onPressed: onRetry,
            ),
        ],
      );
    }
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in items.take(5))
            AppPressable(
              onTap: () => onPick(item),
              padding: AppSpacing.cardInsetsCompact,
              focusedBorderColor: colors.accent,
              child: Row(
                children: [
                  RequestPoster(request: item.content, width: 36),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: _Summary(
                      request: item.content,
                      source: item.track == null
                          ? item.item?.text('providerName')
                          : item.track!.isYouTube
                          ? 'YouTube'
                          : 'Audius',
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  AppIcon(
                    AppIcons.arrowRight01,
                    color: colors.textSub,
                    size: AppIconSize.sm,
                  ),
                ],
              ),
            ),
          Divider(color: colors.hairline, height: 1),
          AppButton.subtle(
            label: id ? 'Isi sendiri' : 'Enter details manually',
            onPressed: onManual,
            expand: true,
          ),
        ],
      ),
    );
  }
}

class RequestSelection extends StatelessWidget {
  const RequestSelection({
    super.key,
    required this.request,
    required this.onChange,
    this.loading = false,
    this.retry,
  });

  final ContentRequest request;
  final VoidCallback onChange;
  final bool loading;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final id = loc.localeName.startsWith('id');
    return AppSurface(
      padding: AppSpacing.cardInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RequestPoster(request: request, width: 62),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: _Summary(request: request, full: true)),
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: AppLoading(size: 20),
                )
              else
                AppIconButton(
                  icon: AppIcons.edit02,
                  tooltip: loc.reqClearPick,
                  onPressed: onChange,
                ),
            ],
          ),
          if (request.synopsis.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                request.synopsis,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: colors.typography.bodySub,
              ),
            ),
          if (retry != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    id
                        ? 'Sebagian detail tidak dapat dimuat.'
                        : 'Some details could not be loaded.',
                    style: colors.typography.bodySub,
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.refresh,
                  tooltip: loc.retry,
                  onPressed: retry,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.request, this.full = false, this.source});
  final ContentRequest request;
  final bool full;
  final String? source;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final styles = context.appColors.typography;
    final count = request.count;
    final meta = [
      if (source != null) source!,
      if (request.category == RequestCategory.anime) request.type.label,
      if (request.year > 0) request.year.toString(),
      if (count > 0)
        switch (request.category) {
          RequestCategory.film => loc.reqCountMinutes(count),
          RequestCategory.music => requestTrackDuration(count),
          _ when request.category.readable => loc.caChapterCount(count),
          _ => loc.reqCountEpisodes(count),
        },
      if (request.creator.isNotEmpty) request.creator,
      if (full && request.genre.isNotEmpty) request.genre,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          request.title,
          maxLines: full ? 3 : 2,
          overflow: TextOverflow.ellipsis,
          style: styles.bodyStrong,
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            meta.join(' · '),
            maxLines: full ? 4 : 2,
            overflow: TextOverflow.ellipsis,
            style: styles.caption,
          ),
        ],
      ],
    );
  }
}
