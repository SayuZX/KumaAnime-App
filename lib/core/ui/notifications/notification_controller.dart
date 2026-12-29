part of 'app_notification.dart';

class _Notice {
  _Notice(
    this.kind,
    this.message, {
    this.duration,
    this.actionLabel,
    this.onAction,
    this.progress,
  });

  final _Kind kind;
  final String message;
  final Duration? duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  double? progress;

  bool get busy => kind == _Kind.loading || (progress != null && progress! < 1);
}

/// Mount once inside MaterialApp.builder, above the navigator and its dialogs.
class AppNotificationHost extends StatefulWidget {
  const AppNotificationHost({super.key, required this.child});
  final Widget child;

  @override
  State<AppNotificationHost> createState() => _HostState();
}

class _HostState extends State<AppNotificationHost>
    with SingleTickerProviderStateMixin {
  final _queue = Queue<_Notice>();
  late final AnimationController _motion;
  late final _entry = OverlayEntry(builder: _buildNotice);
  Timer? _timer;
  _Notice? _current;
  bool _closing = false;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this);
    AppNotification._host = this;
  }

  @override
  void dispose() {
    if (AppNotification._host == this) AppNotification._host = null;
    _timer?.cancel();
    _motion.dispose();
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  void show(
    _Kind kind,
    String message,
    Duration? duration,
    String? label,
    VoidCallback? action,
  ) {
    assert((label == null) == (action == null));
    enqueue(
      _Notice(
        kind,
        message.trim(),
        duration: duration,
        actionLabel: label,
        onAction: action,
      ),
    );
  }

  _Notice? enqueue(_Notice next) {
    if (next.message.isEmpty) return null;
    final current = _current;
    if (_closing &&
        current?.message == next.message &&
        current?.kind == next.kind)
      return null;
    final existing = current?.message == next.message && !_closing
        ? current
        : _queue.where((item) => item.message == next.message).firstOrNull;
    if (existing != null) {
      if (existing.kind == _Kind.progress && next.progress != null) {
        if (existing.progress != next.progress) {
          existing.progress = next.progress;
          if (existing == current) _schedule();
        }
        return existing;
      }
      if (!existing.busy || next.kind == existing.kind) return null;
      dismiss(existing);
    }
    _queue.addLast(next);
    if (current == null) _schedule();
    return next;
  }

  // Coalesce same-frame events, including calls during a route's build.
  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      if (!mounted || _closing) return;
      if (_current == null) {
        if (_queue.isEmpty) return;
        _current = _queue.removeFirst();
        _motion.duration = AppAnimations.disabled(context)
            ? Duration.zero
            : AppAnimations.slow;
        _motion.forward(from: 0);
        _feedback(_current!.kind);
      }
      final notice = _current!;
      _entry.markNeedsBuild();
      _timer?.cancel();
      if (notice.busy) return;
      final accessible = MediaQuery.accessibleNavigationOf(context);
      if (accessible && notice.onAction != null) return;
      final duration =
          notice.duration ??
          (notice.progress != null
              ? const Duration(seconds: 1)
              : Duration(
                  seconds: accessible || notice.onAction != null ? 6 : 3,
                ));
      _timer = Timer(duration, () => dismiss(notice));
    });
  }

  void dismiss([_Notice? target]) {
    if (target != null && target != _current) {
      _queue.remove(target);
      return;
    }
    if (_closing) return;
    if (_current == null) {
      if (_queue.isNotEmpty) _queue.removeFirst();
      return;
    }
    _closing = true;
    _timer?.cancel();
    _motion.reverseDuration = AppAnimations.disabled(context)
        ? Duration.zero
        : AppAnimations.fast;
    _motion.reverse().then((_) {
      if (!mounted) return;
      _current = null;
      _closing = false;
      _entry.markNeedsBuild();
      if (_queue.isNotEmpty) _schedule();
    });
  }

  Widget _buildNotice(BuildContext context) {
    final notice = _current;
    if (notice == null) return const SizedBox.shrink();
    return Positioned.fill(
      child: SafeArea(
        minimum: EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: _NotificationMotion(
              animation: _motion,
              child: _Capsule(
                key: ObjectKey(notice),
                notice: notice,
                motion: _motion,
                dismiss: () => dismiss(notice),
                activate: () {
                  if (_closing || notice != _current) return;
                  dismiss(notice);
                  notice.onAction?.call();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      Overlay(initialEntries: [_entry]),
    ],
  );
}

void _feedback(_Kind kind) {
  if (currentUserSettings?.hapticFeedback == false) return;
  switch (kind) {
    case _Kind.success:
      HapticFeedback.successNotification();
    case _Kind.error:
      HapticFeedback.errorNotification();
    case _Kind.warning:
      HapticFeedback.warningNotification();
    case _Kind.info:
      HapticFeedback.selectionClick();
    case _Kind.loading:
    case _Kind.progress:
      break;
  }
}
