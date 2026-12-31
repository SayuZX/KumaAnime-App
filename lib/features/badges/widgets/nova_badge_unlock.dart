import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../animations/badge_reveal.dart';
import '../controllers/badge_controller.dart';
import '../data/badge_registry.dart';
import '../domain/badge_models.dart';
import '../presentation/badge_labels.dart';
import 'nova_badge.dart';

/// Mount once under MaterialApp.builder. The navigator stays out of the
/// animation builder and keeps receiving input outside the top capsule.
class NovaBadgeUnlock extends StatefulWidget {
  const NovaBadgeUnlock({super.key, required this.child, this.controller});

  final Widget child;
  final BadgeController? controller;

  @override
  State<NovaBadgeUnlock> createState() => _NovaBadgeUnlockState();
}

class _Notice {
  const _Notice(this.entry, this.ids, {this.promotion = false});

  final BadgeEntry entry;
  final List<String> ids;
  final bool promotion;
}

class _NovaBadgeUnlockState extends State<NovaBadgeUnlock>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  BadgeController get _controller => widget.controller ?? BadgeController.instance;
  late final AnimationController _motion;
  final _shown = <String>{};
  final _retry = <String>{};
  Timer? _timer;
  _Notice? _current;
  String? _owner;
  int? _rank;
  bool _promoted = false, _scheduled = false, _closing = false;

  bool get _active {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this);
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(NovaBadgeUnlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    (oldWidget.controller ?? BadgeController.instance).removeListener(_schedule);
    _controller.addListener(_schedule);
    _reset();
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _timer?.cancel();
      if (_motion.isAnimating) _motion.stop();
    } else if (_closing) {
      _closing = false;
      _dismiss();
    } else if (_current != null) {
      _motion.value = 1;
      _startTimer();
    } else {
      _schedule();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _motion.dispose();
    super.dispose();
  }

  void _reset() {
    _timer?.cancel();
    _motion.stop();
    _closing = _promoted = false;
    _current = null;
    _rank = null;
    _owner = null;
    _shown.clear();
    _retry.clear();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      if (mounted) _sync();
    });
  }

  void _sync() {
    final data = _controller;
    if (_owner != data.owner || (_rank != null && data.inventory.isEmpty)) {
      setState(_reset);
      _owner = data.owner;
    }
    if (_owner == null || data.inventory.isEmpty) return;
    if (_rank != null && data.rank != _rank) {
      _promoted = data.rank > _rank!;
    }
    _rank = data.rank;
    if (!_active || data.loading || data.error != null) return;

    final fresh = data.fresh;
    if (_shown.isNotEmpty) _shown.retainAll(fresh);
    if (_retry.isNotEmpty) _retry.retainAll(fresh);
    if (_retry.isNotEmpty) {
      final retry = _retry.toList();
      _retry.clear();
      unawaited(_acknowledge(retry));
    }
    if (_current != null || (!_promoted && fresh.isEmpty)) return;
    if (!_promoted && fresh.every(_shown.contains)) return;
    final unseen = _shown.isEmpty
        ? fresh
        : fresh.where((id) => !_shown.contains(id)).toList();
    final tier = BadgeRegistry.rankIds[data.rank];
    final rank = data.entry(tier);
    // A cosmetic grant (including a higher tier) is never an XP promotion.
    if (rank != null &&
        data.rank > 0 &&
        (_promoted || (unseen.contains(tier) && rank.source == 'rank'))) {
      _promoted = false;
      final earned = unseen.where((id) {
        final item = data.entry(id);
        return item?.group == 'rank' && item?.source == 'rank';
      }).toList();
      _show(_Notice(rank, earned, promotion: true));
    } else if (unseen.isNotEmpty) {
      _show(_Notice(data.entry(unseen.first)!, unseen));
    }
  }

  void _show(_Notice notice) {
    setState(() => _current = notice);
    _motion.duration = NovaMotion.duration(context, NovaMotion.complex);
    _motion.forward(from: 0);
    if (currentUserSettings?.hapticFeedback != false) {
      HapticFeedback.successNotification();
    }
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer(
      Duration(seconds: MediaQuery.accessibleNavigationOf(context) ? 8 : 4),
      _dismiss,
    );
  }

  void _dismiss() {
    final notice = _current;
    if (notice == null || _closing || !_active) return;
    _closing = true;
    _timer?.cancel();
    _motion.reverseDuration = NovaMotion.duration(context, NovaMotion.micro);
    _motion.reverse().then((_) {
      if (!mounted || notice != _current) return;
      _closing = false;
      setState(() => _current = null);
      if (_owner == _controller.owner && notice.ids.isNotEmpty) {
        _shown.addAll(notice.ids);
        unawaited(_acknowledge(notice.ids));
      }
      _schedule();
    });
  }

  Future<void> _acknowledge(List<String> ids) async {
    final owner = _owner;
    try {
      await _controller.acknowledge(ids);
    } on NovaMemberException {
      // Retry only after a later successful snapshot still lists these IDs.
      if (mounted && owner == _owner) _retry.addAll(ids);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = _current;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (notice != null && _owner == _controller.owner)
          SafeArea(
            minimum: EdgeInsets.symmetric(
              horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AnimatedBuilder(
                  animation: _motion,
                  child: _Capsule(notice: notice, dismiss: _dismiss),
                  builder: (context, child) {
                    final t = _motion.value;
                    final value = _closing ? t : NovaMotion.spring.transform(t);
                    return FractionalTranslation(
                      translation: Offset(0, (value - 1) * 1.3),
                      child: Opacity(opacity: (t * 3).clamp(0.0, 1.0), child: child),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.notice, required this.dismiss});

  final _Notice notice;
  final VoidCallback dismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final labels = BadgeLabels.of(context);
    final title = notice.promotion
        ? labels.rankUp
        : labels.unlockedCount(notice.ids.length);
    final name = notice.promotion || notice.ids.length == 1
        ? notice.entry.name(labels.locale)
        : notice.ids
            .map((id) => BadgeRegistry.instance.byId(id)?.name(labels.locale))
            .whereType<String>()
            .join(', ');
    const radius = BorderRadius.all(Radius.circular(AppRadius.sheet));
    return Semantics(
      container: true,
      liveRegion: true,
      onDismiss: dismiss,
      child: GestureDetector(
        onVerticalDragUpdate: (details) {
          if (details.localPosition.dy < 0) dismiss();
        },
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < 0) dismiss();
        },
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          decoration: BoxDecoration(
            color: colors.isAmoled ? colors.background : colors.layer,
            borderRadius: radius,
            border: Border.all(color: colors.stroke, width: .8),
            boxShadow: AppTokens.shadow(2),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              enableFeedback: false,
              onTap: dismiss,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 20, 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.md,
                  children: [
                    ExcludeSemantics(
                      child: NovaBadge(
                        id: notice.entry.id,
                        size: AppSpacing.touchTarget,
                        motion: notice.promotion
                            ? BadgeMotion.promotion
                            : BadgeMotion.unlock,
                      ),
                    ),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: colors.typography.bodySub,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              name,
                              style: colors.typography.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
