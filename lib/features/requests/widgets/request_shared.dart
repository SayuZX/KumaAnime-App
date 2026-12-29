import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:intl/intl.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/requests/request_metadata.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

String compactRequestCount(int count) =>
    count < 1000 ? '$count' : NumberFormat.compact().format(count);

String requestTrackDuration(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

String requestCategoryLabel(RequestCategory category, AppLocalizations loc) =>
    switch (category) {
      RequestCategory.anime => loc.reqCategoryAnime,
      RequestCategory.film => loc.reqCategoryFilm,
      RequestCategory.series => loc.reqCategorySeries,
      RequestCategory.music => loc.navMusic,
      RequestCategory.donghua => loc.caDonghua,
      RequestCategory.manga => loc.caManga,
      RequestCategory.manhwa => loc.caManhwa,
      RequestCategory.manhua => loc.caManhua,
      RequestCategory.comic => loc.caComic,
      RequestCategory.novel => loc.caNovel,
    };

Object requestCategoryIcon(RequestCategory category) => switch (category) {
  RequestCategory.anime => AppIcons.sparkles,
  RequestCategory.film => AppIcons.film01,
  RequestCategory.series => AppIcons.tv01,
  RequestCategory.music => AppIcons.mic01,
  RequestCategory.donghua => AppIcons.playCircle,
  _ => AppIcons.bookmark01,
};

String requestPriorityLabel(RequestPriority priority, AppLocalizations loc) =>
    switch (priority) {
      RequestPriority.low => loc.reqPriorityLow,
      RequestPriority.normal => loc.reqPriorityNormal,
      RequestPriority.high => loc.reqPriorityHigh,
    };

String requestStatusLabel(RequestStatus status, AppLocalizations loc) =>
    switch (status) {
      RequestStatus.pending => loc.reqStatusPending,
      RequestStatus.underReview => loc.reqStatusUnderReview,
      RequestStatus.processing => loc.reqStatusProcessing,
      RequestStatus.completed => loc.reqStatusCompleted,
      RequestStatus.rejected => loc.reqStatusRejected,
      RequestStatus.cancelled => loc.reqStatusCancelled,
    };

String requestFailure(AppLocalizations loc, Object error) {
  if (error is NovaMemberException) {
    return switch (error.code) {
      'already-exists' => loc.reqDuplicate,
      'resource-exhausted' => loc.reqCooldown,
      'failed-precondition' || 'not-found' => loc.reqChanged,
      'permission-denied' => loc.reqDenied,
      'unauthenticated' ||
      'unavailable' ||
      'deadline-exceeded' => loc.reqUnavailable,
      _ => loc.reqSubmitFailed,
    };
  }
  return loc.reqSubmitFailed;
}

class RequestCategories extends StatefulWidget {
  const RequestCategories({
    super.key,
    required this.value,
    required this.onChanged,
    this.includeAll = true,
  });
  final RequestCategory? value;
  final ValueChanged<RequestCategory?> onChanged;
  final bool includeAll;

  @override
  State<RequestCategories> createState() => _RequestCategoriesState();
}

class _RequestCategoriesState extends State<RequestCategories> {
  ScrollController? _scroll;
  double? _target;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final values = widget.includeAll
        ? const <RequestCategory?>[null, ...RequestCategory.values]
        : RequestCategory.values;
    String label(RequestCategory? category) =>
        category == null ? loc.reqAll : requestCategoryLabel(category, loc);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final minWidth = values.fold<double>(
      88.0 * scale,
      (width, category) => math.max(
        width,
        FluentSegmented.segmentWidth(context, label(category), icon: false),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final icons =
            box.maxWidth >=
            (minWidth + AppIconSize.sm + AppSpacing.xs) * values.length;
        final width = math.max(box.maxWidth, minWidth * values.length);
        final center =
            (values.indexOf(widget.value) + .5) * width / values.length;
        final target = (center - box.maxWidth / 2).clamp(
          0.0,
          width - box.maxWidth,
        );
        final scroll = _scroll ??= ScrollController(
          initialScrollOffset: target,
          keepScrollOffset: false,
        );
        if (_target != target && scroll.hasClients) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !scroll.hasClients || _target != target) return;
            if (AppAnimations.disabled(context)) {
              scroll.jumpTo(target);
            } else {
              unawaited(
                scroll.animateTo(
                  target,
                  duration: AppAnimations.fast,
                  curve: AppAnimations.enter,
                ),
              );
            }
          });
        }
        _target = target;
        return SingleChildScrollView(
          controller: scroll,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: FluentSegmented<RequestCategory?>(
              margin: EdgeInsets.zero,
              values: values,
              selected: widget.value,
              labelOf: label,
              iconOf: icons
                  ? (category) => category == null
                        ? AppIcons.grid
                        : requestCategoryIcon(category)
                  : null,
              onChanged: widget.onChanged,
              pill: true,
            ),
          ),
        );
      },
    );
  }
}

class RequestPoster extends StatelessWidget {
  const RequestPoster({super.key, required this.request, required this.width});
  final ContentRequest request;
  final double width;

  @override
  Widget build(BuildContext context) {
    final height = request.category == RequestCategory.music
        ? width
        : width * 1.42;
    if (requestHttpsUri(request.poster) != null) {
      return FluentPoster(
        url: request.poster,
        width: width,
        height: height,
        radius: AppRadius.sm,
      );
    }
    final colors = context.appColors;
    return Container(
      height: height,
      width: width,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: AppIcon(
        requestCategoryIcon(request.category),
        color: colors.accent,
        size: 24,
      ),
    );
  }
}

class RequestStatusBadge extends StatelessWidget {
  const RequestStatusBadge({super.key, required this.status});
  final RequestStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final tint = Color(status.colorValue);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: colors.tint(tint),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: tint),
              child: const SizedBox.square(dimension: 7),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                requestStatusLabel(status, AppLocalizations.of(context)),
                style: colors.typography.caption.copyWith(
                  color: colors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RequestVoteButton extends StatefulWidget {
  const RequestVoteButton({super.key, required this.request});
  final ContentRequest request;

  @override
  State<RequestVoteButton> createState() => _RequestVoteButtonState();
}

class _RequestVoteButtonState extends State<RequestVoteButton> {
  final _service = AnimeRequestService.instance;
  StreamSubscription<bool>? _vote;
  String? _viewer;
  bool? _voted, _pending;
  int? _optimisticCount;
  bool _failed = false;
  int _revision = 0;

  bool get _eligible =>
      _service.available &&
      widget.request.active &&
      widget.request.requesterId != _service.uid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(RequestVoteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request.votes != widget.request.votes)
      _optimisticCount = null;
    _bind(force: widget.request.id != oldWidget.request.id);
  }

  void _bind({bool force = false}) {
    final viewer = _eligible && TickerMode.valuesOf(context).enabled
        ? _service.uid
        : null;
    if (!force && viewer == _viewer) return;
    _viewer = viewer;
    final revision = ++_revision;
    _vote?.cancel();
    _voted = _pending = null;
    _optimisticCount = null;
    _failed = false;
    if (viewer == null) return;
    _vote = _service
        .watchVote(widget.request.id)
        .listen(
          (value) {
            if (mounted && revision == _revision)
              setState(() => _voted = value);
          },
          onError: (Object error) {
            if (mounted && revision == _revision)
              setState(() => _failed = true);
          },
        );
  }

  Future<void> _toggle() async {
    if (_failed) {
      setState(() => _bind(force: true));
      return;
    }
    if (!_eligible ||
        _pending != null ||
        _voted == null ||
        _viewer != _service.uid)
      return;
    final revision = _revision;
    final next = !_voted!;
    final before = widget.request.votes;
    setState(() {
      _pending = next;
      _optimisticCount = math.max(
        0,
        (_optimisticCount ?? before) + (next ? 1 : -1),
      );
    });
    try {
      final count = await _service.setVote(widget.request.id, next);
      if (!mounted || revision != _revision) return;
      setState(() {
        _pending = null;
        _voted = next;
        _optimisticCount = widget.request.votes == before ? count : null;
      });
    } on Exception catch (error) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _pending = null;
        _optimisticCount = null;
      });
      AppNotification.error(
        requestFailure(AppLocalizations.of(context), error),
      );
    }
  }

  @override
  void dispose() {
    _vote?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final count = _optimisticCount ?? widget.request.votes;
    final active = _pending ?? _voted ?? false;
    final enabled =
        _eligible && _pending == null && (_failed || _voted != null);
    return Tooltip(
      message: _failed
          ? loc.retry
          : !_eligible
          ? loc.reqVotes(count)
          : active
          ? loc.reqVotedAction
          : loc.reqVote,
      child: FluentChip(
        label: compactRequestCount(count),
        selected: active,
        icon: _failed ? AppIcons.refresh : AppIcons.thumbsUp,
        onTap: enabled ? _toggle : null,
      ),
    );
  }
}
