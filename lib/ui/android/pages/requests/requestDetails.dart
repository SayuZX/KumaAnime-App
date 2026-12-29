import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/request_input.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

String _date(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final material = MaterialLocalizations.of(context);
  final time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${material.formatShortDate(local)} · $time';
}

class RequestHeadline extends StatelessWidget {
  const RequestHeadline({super.key, required this.request});

  final ContentRequest request;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = context.appColors.typography;
    final category = requestCategoryLabel(request.category, loc);
    final description = [
      category,
      if (request.category == RequestCategory.anime) request.type.label,
      if (request.year > 0) '${request.year}',
    ].join(' · ');
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(description, style: text.bodySub),
        const SizedBox(height: 4),
        Semantics(header: true, child: Text(request.title, style: text.title)),
        if (request.altTitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(request.altTitle, style: text.bodySub),
        ],
        const SizedBox(height: 8),
        Text(
          '${loc.reqRequestedBy} ${request.requesterName.isEmpty ? loc.reqAnon : request.requesterName}',
          style: text.caption,
        ),
        if (request.createdAt != null)
          Text(_date(context, request.createdAt!), style: text.caption),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            constraints.maxWidth < MediaQuery.textScalerOf(context).scale(228);
        final poster = RequestPoster(request: request, width: stack ? 80 : 96);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stack) ...[
              Align(alignment: AlignmentDirectional.centerStart, child: poster),
              const SizedBox(height: 12),
              title,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  poster,
                  const SizedBox(width: 16),
                  Expanded(child: title),
                ],
              ),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  RequestStatusBadge(status: request.status),
                  Text(
                    '${loc.reqProgress} · ${request.progress}%',
                    style: text.bodyStrong,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: request.progress / 100,
              color: context.appColors.accent,
              backgroundColor: context.appColors.stroke,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              semanticsLabel: loc.reqProgress,
            ),
            if (request.rejectionReason.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                request.rejectionReason,
                style: text.body.copyWith(color: context.appColors.danger),
              ),
            ],
          ],
        );
      },
    );
  }
}

class RequestDetails extends StatelessWidget {
  const RequestDetails({super.key, required this.request});

  final ContentRequest request;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName.startsWith('id');
    final colors = context.appColors;
    final text = colors.typography;
    final creator = RequestInput.creator.label(request.category, loc);
    final count = switch (request.category) {
      RequestCategory.film => (loc.reqDuration, loc.reqMinutes(request.count)),
      RequestCategory.music => (
        loc.reqDuration,
        requestTrackDuration(request.count),
      ),
      _ when request.category.readable => (loc.caChapters, '${request.count}'),
      _ => (loc.reqEpisodes, '${request.count}'),
    };
    final fields = [
      if (request.count > 0) count,
      if (request.genre.isNotEmpty) (loc.reqGenre, request.genre),
      if (request.creator.isNotEmpty) (creator, request.creator),
      if (request.releaseStatus.isNotEmpty)
        (loc.reqReleaseStatus, request.releaseStatus),
      (loc.reqPriority, requestPriorityLabel(request.priority, loc)),
      if (request.updatedAt != null && request.updatedAt != request.createdAt)
        (id ? 'Diperbarui' : 'Updated', _date(context, request.updatedAt!)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (request.timeline.isNotEmpty) ...[
          _Heading(id ? 'Riwayat status' : 'Status history'),
          for (final event in request.timeline.reversed)
            _Milestone(
              event: event,
              current: event == request.timeline.last,
              last: event == request.timeline.first,
              showReason:
                  event.reason.isNotEmpty &&
                  event.reason != request.rejectionReason,
            ),
        ],
        for (final (label, value) in [
          (loc.imSynopsis, request.synopsis),
          (loc.reqReason, request.reason),
          (id ? 'Catatan' : 'Notes', request.notes),
        ])
          if (value.isNotEmpty) ...[
            _Heading(label),
            Text(value, style: text.body),
          ],
        _Heading(loc.reqDetails),
        for (final (label, value) in fields)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: Text(label, style: text.bodySub)),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: Text(value, style: text.bodyStrong)),
              ],
            ),
          ),
        Divider(height: 32, color: colors.stroke),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(label, style: context.appColors.typography.subtitle),
    ),
  );
}

class _Milestone extends StatelessWidget {
  const _Milestone({
    required this.event,
    required this.current,
    required this.last,
    required this.showReason,
  });

  final RequestEvent event;
  final bool current;
  final bool last;
  final bool showReason;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final label = requestStatusLabel(
      event.status,
      AppLocalizations.of(context),
    );
    return Stack(
      children: [
        if (!last)
          PositionedDirectional(
            top: 10,
            bottom: 0,
            start: 4,
            child: ColoredBox(
              color: colors.stroke,
              child: const SizedBox(width: 2),
            ),
          ),
        if (!current)
          PositionedDirectional(
            top: 0,
            height: 10,
            start: 4,
            child: ColoredBox(
              color: colors.stroke,
              child: const SizedBox(width: 2),
            ),
          ),
        PositionedDirectional(
          top: 5,
          start: 0,
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: current ? colors.accent : colors.strokeStrong,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: 24, bottom: last ? 0 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    '$label · ${event.progress}%',
                    style: current
                        ? colors.typography.bodyStrong
                        : colors.typography.body,
                  ),
                  if (event.at != null)
                    Text(
                      _date(context, event.at!),
                      style: colors.typography.caption,
                    ),
                ],
              ),
              if (showReason)
                Text(event.reason, style: colors.typography.bodySub),
            ],
          ),
        ),
      ],
    );
  }
}
