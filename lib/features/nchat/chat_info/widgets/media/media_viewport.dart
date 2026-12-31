import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:material_ui/material_ui.dart';

/// Stable buckets avoid a different decode for every split-pane width.
int thumbnailDecodeWidth(double width, double dpr, int cap, NChatTier tier) {
  if (!width.isFinite || width <= 0) return cap;
  final density = switch (tier) {
    NChatTier.lite => dpr.clamp(1.0, 2.0),
    NChatTier.balanced => dpr.clamp(1.0, 3.0),
    NChatTier.high => dpr,
  };
  return ((width * density / 32).ceil() * 32).clamp(1, cap);
}

/// Coalesce sliver inserts/removals once per frame. A message can contribute
/// several independent links, so a single disposed tile cannot evict its page.
class MediaViewport extends StatefulWidget {
  const MediaViewport({super.key, required this.onChanged, required this.child});

  final ValueChanged<Iterable<String>> onChanged;
  final Widget child;

  @override
  State<MediaViewport> createState() => _MediaViewportState();
}

class _MediaViewportState extends State<MediaViewport> {
  final _ids = <String, int>{};
  bool _scheduled = false;
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = NChatPerformance.active(context);
    if (_enabled == enabled) return;
    _enabled = enabled;
    _schedule();
  }

  @override
  void didUpdateWidget(MediaViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onChanged != oldWidget.onChanged) _schedule();
  }

  void _add(String id) {
    _ids[id] = (_ids[id] ?? 0) + 1;
    if (_ids[id] == 1) _schedule();
  }

  void _remove(String id) {
    final count = _ids[id]!;
    if (count > 1) {
      _ids[id] = count - 1;
    } else {
      _ids.remove(id);
      _schedule();
    }
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      widget.onChanged(_enabled ? _ids.keys : const <String>[]);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class MediaViewportItem extends StatefulWidget {
  const MediaViewportItem({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  State<MediaViewportItem> createState() => _MediaViewportItemState();
}

class _MediaViewportItemState extends State<MediaViewportItem> {
  _MediaViewportState? _viewport;

  @override
  void initState() {
    super.initState();
    _viewport = context.findAncestorStateOfType<_MediaViewportState>();
    _viewport?._add(widget.id);
  }

  @override
  void didUpdateWidget(MediaViewportItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _viewport?._remove(oldWidget.id);
      _viewport?._add(widget.id);
    }
  }

  @override
  void dispose() {
    _viewport?._remove(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
