import 'dart:io';
import 'dart:typed_data';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../preparation.dart';
import 'review_item.dart';

class ReviewStrip extends StatefulWidget {
  const ReviewStrip({
    super.key,
    required this.items,
    required this.index,
    required this.select,
    required this.reorder,
  });

  final List<ReviewItem> items;
  final int index;
  final ValueChanged<int> select;
  final ReorderCallback reorder;

  @override
  State<ReviewStrip> createState() => _ReviewStripState();
}

class _ReviewStripState extends State<ReviewStrip> {
  static const double _extent = 64;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(ReviewStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final distance =
          (widget.index + .5) * _extent - position.viewportDimension / 2;
      final target = distance.clamp(0.0, position.maxScrollExtent);
      final duration = roomMotion(context);
      if (duration == Duration.zero) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: duration,
          curve: AppAnimations.curve,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return SizedBox(
      height: _extent,
      child: ReorderableListView.builder(
        scrollController: _scroll,
        scrollDirection: Axis.horizontal,
        itemExtent: _extent,
        proxyDecorator: (child, _, animation) => Material(
          type: MaterialType.transparency,
          child: roomMotion(context) == Duration.zero
              ? child
              : ScaleTransition(
                  scale: Tween<double>(begin: 1, end: 1.08).animate(animation),
                  child: child,
                ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        buildDefaultDragHandles: false,
        onReorderItem: widget.reorder,
        itemCount: widget.items.length,
        itemBuilder: (context, index) {
          final item = widget.items[index];
          final selected = index == widget.index;
          return ReorderableDelayedDragStartListener(
            key: ObjectKey(item),
            index: index,
            child: Semantics(
              label: loc.roomAlbumIndex(index + 1, widget.items.length),
              hint: loc.ncmReorder,
              selected: selected,
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.select(index),
                child: Container(
                  margin: const EdgeInsets.all(AppSpacing.xs),
                  decoration: BoxDecoration(
                    color: colors.layerAlt,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      width: 2,
                      color: selected ? colors.accent : Colors.transparent,
                    ),
                  ),
                  padding: const EdgeInsets.all(1),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (item.video)
                          _Cover(
                            key: ValueKey((item.path, item.clip.start)),
                            item: item,
                          )
                        else
                          Image(
                            image: ResizeImage(
                              FileImage(File(item.path)),
                              width: 144,
                              height: 144,
                              policy: ResizeImagePolicy.fit,
                            ),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const AppIcon(AppIcons.imageNotFound01),
                          ),
                        if (item.video)
                          const Center(
                            child: AppIcon(
                              AppIcons.playCircle,
                              color: AppTokens.overlayIcon,
                            ),
                          ),
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: CircleAvatar(
                            radius: 10,
                            backgroundColor: selected
                                ? colors.accent
                                : colors.sheet,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${index + 1}',
                                style: colors.typography.bodyStrong.copyWith(
                                  fontSize: 12,
                                  color: selected
                                      ? colors.onAccent
                                      : colors.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Cover extends StatefulWidget {
  const _Cover({super.key, required this.item});
  final ReviewItem item;

  @override
  State<_Cover> createState() => _CoverState();
}

class _CoverState extends State<_Cover> {
  late final _frame = MediaPreparation.videoFrame(
    File(widget.item.source),
    Duration(seconds: widget.item.clip.start),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _frame,
    builder: (_, snapshot) {
      final data = snapshot.data;
      return data == null
          ? const SizedBox.shrink()
          : Image.memory(data, fit: BoxFit.cover, cacheWidth: 144);
    },
  );
}
