import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

typedef RowSnapshot = ({Object revision, Widget Function() build});

class ConversationList extends StatefulWidget {
  const ConversationList({
    super.key,
    required this.rows,
    required this.pinned,
    required this.builder,
    this.onReorder,
  });
  final List<Conversation> rows;
  final int pinned;
  final RowSnapshot Function(Conversation room) builder;
  final void Function(List<String> visible, int from, int to)? onReorder;

  @override
  State<ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends State<ConversationList> {
  var _key = GlobalKey<SliverAnimatedListState>();
  late List<Conversation> _items = widget.rows.skip(widget.pinned).toList();
  final _positions = <String, int>{};
  late Duration _duration;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _duration =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context) ||
            NChatPerformance.watch(context) == NChatTier.lite
        ? Duration.zero
        : NChatTokens.normal;
  }

  @override
  void didUpdateWidget(ConversationList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.rows, widget.rows) &&
        oldWidget.pinned == widget.pinned)
      return;
    final next = widget.rows.skip(widget.pinned).toList();
    final list = _key.currentState;
    if (list == null || _duration == Duration.zero) {
      _items = next;
      return;
    }
    final common = next.length < _items.length ? next.length : _items.length;
    var first = 0;
    while (first < common && next[first].id == _items[first].id) {
      first++;
    }
    if (first == common) {
      if (_items.length - next.length > 16) {
        _key = GlobalKey<SliverAnimatedListState>();
        _items = next;
        return;
      }
      if (_items.length < next.length) {
        list.insertAllItems(
          first,
          next.length - first,
          duration: next.length - first == 1 ? _duration : Duration.zero,
        );
      } else if (_items.length > next.length) {
        for (var i = _items.length - 1; i >= first; i--) {
          final old = _items[i];
          list.removeItem(i, (_, a) => _removed(old, a), duration: _duration);
        }
      }
      _items = next;
      return;
    }
    final targets = next.map((room) => room.id).toSet();
    if (_items.where((c) => !targets.contains(c.id)).take(17).length > 16 ||
        next.length - _items.length > 16) {
      _key = GlobalKey<SliverAnimatedListState>();
      _items = next;
      return;
    }
    int changes = 0;
    void remove(int i) {
      final old = _items.removeAt(i);
      list.removeItem(
        i,
        (_, animation) => _removed(old, animation),
        duration: _duration,
      );
    }

    for (var i = _items.length - 1; i >= 0; i--) {
      if (!targets.contains(_items[i].id)) {
        remove(i);
        changes++;
      }
    }
    for (var i = 0; i < next.length; i++) {
      final room = next[i];
      if (i < _items.length && _items[i].id == room.id) {
        _items[i] = room;
        continue;
      }
      // Replace bulk filter changes in one pass instead of animating thousands
      // of off-screen insertions or performing a quadratic permutation diff.
      if (++changes > 16) {
        _key = GlobalKey<SliverAnimatedListState>();
        _items = next;
        return;
      }
      final previous = _items.indexWhere((c) => c.id == room.id, i);
      if (previous >= 0) remove(previous);
      _items.insert(i, room);
      list.insertItem(i, duration: _duration);
    }
  }

  Widget _removed(Conversation room, Animation<double> animation) =>
      _transition(
        animation,
        HeroMode(
          enabled: false,
          child: ExcludeSemantics(
            child: TickerMode(
              enabled: false,
              child: IgnorePointer(child: widget.builder(room).build()),
            ),
          ),
        ),
      );

  Widget _transition(Animation<double> animation, Widget child) {
    if (animation.isCompleted) return child;
    final eased = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return SizeTransition(
      sizeFactor: eased,
      child: FadeTransition(
        opacity: eased,
        child: SlideTransition(
          textDirection: Directionality.of(context),
          position: Tween(
            begin: const Offset(.18, 0),
            end: Offset.zero,
          ).animate(eased),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final pins = [for (var i = 0; i < widget.pinned; i++) widget.rows[i].id];
    _positions.clear();
    for (var i = 0; i < _items.length; i++) {
      _positions[_items[i].id] = i;
    }
    return SliverMainAxisGroup(
      slivers: [
        if (pins.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: NChatSectionLabel(
              loc.ncPinnedSection,
              count: pins.length,
              accent: false,
            ),
          ),
          SliverReorderableList(
            itemCount: pins.length,
            onReorderItem: (a, b) {
              if (a != b) widget.onReorder?.call(pins, a, b);
            },
            itemBuilder: (context, index) {
              final room = widget.rows[index];
              final move = widget.onReorder;
              return Row(
                key: ValueKey(room.id),
                children: [
                  Expanded(
                    child: _PinnedRow(
                      child: _StableRow(snapshot: widget.builder(room)),
                    ),
                  ),
                  if (move != null && pins.length > 1)
                    Semantics(
                      label: loc.homeMove,
                      onIncrease: index == 0
                          ? null
                          : () => move(pins, index, index - 1),
                      onDecrease: index == pins.length - 1
                          ? null
                          : () => move(pins, index, index + 1),
                      child: ReorderableDelayedDragStartListener(
                        index: index,
                        child: SizedBox.square(
                          dimension: AppSpacing.touchTarget,
                          child: Center(
                            child: AppIcon(
                              AppIcons.sortByDown01,
                              size: AppIconSize.sm,
                              color: context.appColors.textSub,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        if (_duration == Duration.zero)
          SliverList.builder(
            itemCount: _items.length,
            findChildIndexCallback: (key) =>
                _positions[(key as ValueKey<String>).value],
            itemBuilder: (context, i) {
              final room = _items[i];
              return KeyedSubtree(
                key: ValueKey(room.id),
                child: _StableRow(snapshot: widget.builder(room)),
              );
            },
          )
        else
          SliverAnimatedList(
          key: _key,
          initialItemCount: _items.length,
          findChildIndexCallback: (key) =>
              _positions[(key as ValueKey<String>).value],
          itemBuilder: (context, i, animation) {
            final room = _items[i];
            return KeyedSubtree(
              key: ValueKey(room.id),
              child: _transition(
                animation,
                _StableRow(snapshot: widget.builder(room)),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The reorder handle takes space outside the tile. Use the remaining width
/// for the tile's compact metadata layout, just like a split workspace pane.
class _PinnedRow extends StatelessWidget {
  const _PinnedRow({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (_, bounds) => MediaQuery(
        data: media.copyWith(size: Size(bounds.maxWidth, media.size.height)),
        child: child,
      ),
    );
  }
}

class _StableRow extends StatefulWidget {
  const _StableRow({required this.snapshot});
  final RowSnapshot snapshot;
  @override
  State<_StableRow> createState() => _StableRowState();
}

class _StableRowState extends State<_StableRow> {
  late Widget child = widget.snapshot.build();
  @override
  void didUpdateWidget(_StableRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.revision != widget.snapshot.revision)
      child = widget.snapshot.build();
  }

  @override
  Widget build(BuildContext context) => child;
}
