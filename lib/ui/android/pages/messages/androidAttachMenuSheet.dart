import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/messages/deviceMediaService.dart';
import 'package:kumaanime/features/nchat/location/location_copy.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart' show ChatMediaKind;
import 'package:kumaanime/features/nchat/chat_room/widgets/media/media_review.dart' show MediaSelection;
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart' show roomMotion;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

enum NChatAttachAction {
  camera,
  gallery,
  video,
  file,
  audio,
  contact,
  location,
  catalog,
  poll,
  checklist
}

class NChatAttachPick {
  const NChatAttachPick.action(this.action)
      : assets = const [],
        caption = '';

  const NChatAttachPick.media(this.assets, this.caption) : action = null;

  final NChatAttachAction? action;
  final List<MediaSelection> assets;
  final String caption;

  bool get isAction => action != null;
}

class AndroidAttachMenuSheet extends StatefulWidget {
  const AndroidAttachMenuSheet({super.key, this.haptics = true, this.media});

  final bool haptics;
  final DeviceMediaService? media;

  static Future<NChatAttachPick?> show(
    BuildContext context, {
    bool haptics = true,
    DeviceMediaService? media,
  }) {
    return showModalBottomSheet<NChatAttachPick>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: NChatTokens.maxComposerWidth),
      sheetAnimationStyle: NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : AnimationStyle(duration: NChatTokens.normal, reverseDuration: NChatTokens.fast),
      backgroundColor: Colors.transparent,
      barrierColor: AppTokens.scrim,
      useSafeArea: true,
      builder: (_) => AndroidAttachMenuSheet(haptics: haptics, media: media),
    );
  }

  @override
  State<AndroidAttachMenuSheet> createState() => _AndroidAttachMenuSheetState();
}

class _AndroidAttachMenuSheetState extends State<AndroidAttachMenuSheet>
    with WidgetsBindingObserver {
  static const double _minSheet = 0.42;
  static const double _initialSheet = 0.62;
  static const double _maxSheet = 0.95;

  late final _media = widget.media ?? DeviceMediaService.instance;
  final _caption = TextEditingController();
  final _sheetController = DraggableScrollableController();
  final _selected = <String>[];
  bool _resolving = false;

  bool _booting = true;
  bool _waitingForSettings = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sheetController.dispose();
    _caption.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_waitingForSettings) return;
    _waitingForSettings = false;
    setState(() => _booting = true);
    unawaited(_boot());
  }

  Future<void> _boot({bool request = false}) async {
    final granted = await _media.galleryAccess(request: request);
    if (granted && mounted) await _media.refresh();
    if (mounted) setState(() => _booting = false);
  }

  Future<void> _requestAccess() async {
    setState(() => _booting = true);
    await _boot(request: true);
  }

  Future<void> _openSettings() async {
    _waitingForSettings = true;
    await _media.openSettings();
  }

  Future<void> _retryMedia() async {
    setState(() => _booting = true);
    _media.invalidate();
    await _media.loadMore();
    if (!mounted) return;
    setState(() => _booting = false);
  }

  Future<void> _loadMore() async {
    if (_media.loading || _media.exhausted) return;
    await _media.loadMore();
    if (mounted) setState(() {});
  }

  void _toggle(AssetEntity asset) {
    if (_resolving) return;
    if (widget.haptics) unawaited(HapticFeedback.selectionClick());
    setState(() {
      if (!_selected.remove(asset.id)) _selected.add(asset.id);
    });
  }

  Future<void> _preview(AssetEntity asset) async {
    final changed = await _AssetPreviewPage.open(
      context,
      asset,
      selected: _selected.contains(asset.id),
    );
    if (mounted && changed == true) _toggle(asset);
  }

  void _emitAction(NChatAttachAction action) {
    Navigator.of(context).pop(NChatAttachPick.action(action));
  }

  Future<void> _reviewSelection(String caption) async {
    if (_resolving || _selected.isEmpty || ModalRoute.isCurrentOf(context) == false) return;
    setState(() => _resolving = true);
    final byId = {for (final asset in _media.assets) asset.id: asset};
    final picked = <MediaSelection>[];
    for (final id in _selected) {
      final asset = byId[id];
      final path = asset == null ? null : await _media.pathOf(asset);
      if (!mounted) return;
      if (ModalRoute.isCurrentOf(context) == false) {
        setState(() => _resolving = false);
        return;
      }
      if (path == null || asset == null) {
        setState(() {
          _resolving = false;
          _selected.removeWhere((id) => !byId.containsKey(id));
        });
        AppNotification.warning(AppLocalizations.of(context).ncFilePickFailed);
        return;
      }
      picked.add((
        path: path,
        kind: asset.type == AssetType.video ? ChatMediaKind.video : ChatMediaKind.image,
      ));
    }
    Navigator.of(context).pop(NChatAttachPick.media(picked, caption));
  }

  void _resizeSheet(DragUpdateDetails details) {
    if (!_sheetController.isAttached) return;
    final media = MediaQuery.of(context);
    final height = media.size.height - media.viewInsets.bottom;
    if (height <= 0) return;
    final next = (_sheetController.size - details.delta.dy / height)
        .clamp(_minSheet, _maxSheet)
        .toDouble();
    _sheetController.jumpTo(next);
  }

  void _settleSheet(DragEndDetails details) {
    if (!_sheetController.isAttached) return;
    final velocity = details.primaryVelocity ?? 0;
    if (velocity > 900 && _sheetController.size <= _initialSheet) {
      Navigator.of(context).maybePop();
      return;
    }
    final current = _sheetController.size;
    final target = velocity < -500 || current > 0.78
        ? _maxSheet
        : current < 0.52
            ? _minSheet
            : _initialSheet;
    if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _sheetController.jumpTo(target);
      return;
    }
    unawaited(
      _sheetController.animateTo(
        target,
        duration: NChatTokens.normal,
        curve: AppAnimations.curve,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        controller: _sheetController,
        expand: false,
        initialChildSize: _initialSheet,
        minChildSize: _minSheet,
        maxChildSize: _maxSheet,
        snap: true,
        snapSizes: const [_initialSheet],
        builder: (context, controller) {
          return Material(
            color: palette.sheet,
            surfaceTintColor: Colors.transparent,
            elevation: 3,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.xl),
            ),
            child: LayoutBuilder(builder: (context, bounds) {
              final limited = _media.limited && !_resolving &&
                  MediaQuery.viewInsetsOf(context).bottom == 0;
              final bannerHeight = limited ? bounds.maxHeight / 4 : 0.0;
              final available = (bounds.maxHeight - bannerHeight - AppSpacing.xxxl)
                  .clamp(0.0, bounds.maxHeight);
              return Column(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: _resizeSheet,
                  onVerticalDragEnd: _settleSheet,
                  child: SizedBox(
                    width: double.infinity,
                    height: AppSpacing.xxxl,
                    child: Center(
                      child: Container(
                        width: AppSpacing.buttonHeight,
                        height: AppSpacing.xs,
                        decoration: BoxDecoration(
                          color: palette.strokeStrong,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                      ),
                    ),
                  ),
                ),
                if (limited)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: bannerHeight),
                    child: SingleChildScrollView(primary: false, child: _limitedBanner(loc)),
                  ),
                Expanded(
                  child: AbsorbPointer(absorbing: _resolving, child: _grid(loc, controller)),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: available,
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    reverse: true,
                    child: _bottomBar(loc),
                  ),
                ),
              ],
              );
            }),
          );
        },
      ),
    );
  }

  Widget _limitedBanner(AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
      child: Material(
        color: NChatTokens.accentSoft,
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await _media.presentLimitedPicker();
            if (mounted) setState(() {});
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: Row(
              children: [
                AppIcon(
                  AppIcons.alert02,
                  size: AppIconSize.sm,
                  color: NChatTokens.accent,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    loc.ncAttachGalleryLimited,
                    style: AppTypography.caption.copyWith(
                      color: NChatTokens.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _draggable(ScrollController controller, Widget child) {
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: child,
        ),
      ),
    );
  }

  Widget _grid(AppLocalizations loc, ScrollController controller) {
    if (_booting) {
      return _draggable(
        controller,
        Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: AppLoading(color: NChatTokens.accent),
          ),
        ),
      );
    }

    if (!_media.granted) {
      return _draggable(
        controller,
        _notice(
          loc.ncAttachGalleryPermission,
          AppIcons.image01,
          actionLabel: _media.denied ? loc.stateOpenSettings : loc.ncAttachGalleryAllow,
          onAction: _media.denied ? _openSettings : _requestAccess,
        ),
      );
    }

    final assets = _media.assets;
    if (assets.isEmpty) {
      return _draggable(
        controller,
        _notice(
          _media.lastError == null
              ? loc.ncAttachGalleryEmpty
              : loc.naPhotoError,
          _media.lastError == null
              ? AppIcons.image01
              : AppIcons.alert02,
          actionLabel: _media.lastError == null ? null : loc.retry,
          onAction: _media.lastError == null ? null : _retryMedia,
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final metrics = notification.metrics;
        if (metrics.axis == Axis.vertical &&
            metrics.pixels > metrics.maxScrollExtent - 600) {
          _loadMore();
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 720
              ? 5
              : constraints.maxWidth >= 520
                  ? 4
                  : 3;
          return GridView.builder(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(3, 0, 3, 3),
            gridDelegate: NChatAttachGridDelegate(
              columns: columns,
              spacing: 3,
              leadTall: true,
            ),
            itemCount: assets.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _CameraCell(
                  label: loc.ncAttachCamera,
                  onTap: () => _emitAction(NChatAttachAction.camera),
                );
              }
              final asset = assets[index - 1];
              final order = _selected.indexOf(asset.id);
              return _MediaCell(
                key: ValueKey(asset.id),
                media: _media,
                asset: asset,
                order: order,
                onPreview: () => _preview(asset),
                onSelect: () => _toggle(asset),
              );
            },
          );
        },
      ),
    );
  }

  Widget _notice(
    String label,
    Object icon, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: AppIconSize.xl, color: AppTokens.textSub),
            const SizedBox(height: AppSpacing.md),
            Text(label, textAlign: TextAlign.center, style: AppTypography.bodySub),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.md),
              AppButton.secondary(label: actionLabel, onPressed: onAction),
            ],
          ],
        ),
      ),
    );
  }

  Widget _bottomBar(AppLocalizations loc) {
    return AppAnimatedSize(
      duration: roomMotion(context),
      alignment: Alignment.bottomCenter,
      child: _selected.isEmpty
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Material(
                  key: const ValueKey('attach-bottom-surface'),
                  color: context.appColors.layer,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  clipBehavior: Clip.antiAlias,
                  child: _actionRow(loc),
                ),
              ),
            )
          : NChatMessageComposer(
              key: const ValueKey('attach-send'),
              controller: _caption,
              hint: loc.ncAttachCaptionHint,
              maxLength: kChatCaptionLimit,
              attachmentCount: _selected.length,
              confirmLabel: loc.nfwdReview,
              enabled: !_resolving,
              sending: _resolving,
              clearOnSend: false,
              onSend: _reviewSelection,
            ),
    );
  }

  Widget _actionRow(AppLocalizations loc) {
    final items = <_AttachEntry>[
      _AttachEntry(
        action: NChatAttachAction.gallery,
        icon: AppIcons.image01,
        label: loc.ncmPhotos,
        highlight: true,
      ),
      _AttachEntry(
        action: NChatAttachAction.camera,
        icon: AppIcons.camera01,
        label: loc.ncAttachCamera,
      ),
      _AttachEntry(
        action: NChatAttachAction.location,
        icon: AppIcons.location01,
        label: loc.ncAttachLocation,
      ),
      _AttachEntry(
        action: NChatAttachAction.catalog,
        icon: AppIcons.news01,
        label: loc.ncAttachCatalog,
        starred: true,
      ),
      _AttachEntry(
        action: NChatAttachAction.video,
        icon: AppIcons.video01,
        label: loc.spVideo,
      ),
      _AttachEntry(
        action: NChatAttachAction.file,
        icon: AppIcons.file01,
        label: loc.ncmDocs,
      ),
      _AttachEntry(
        action: NChatAttachAction.audio,
        icon: AppIcons.audioWave01,
        label: loc.ncmAudio,
      ),
      _AttachEntry(
        action: NChatAttachAction.contact,
        icon: AppIcons.userCircle,
        label: loc.locationContact,
      ),
      _AttachEntry(
        action: NChatAttachAction.poll,
        icon: AppIcons.chartBarLine,
        label: loc.ncAttachPoll,
      ),
      _AttachEntry(
        action: NChatAttachAction.checklist,
        icon: AppIcons.checkList,
        label: loc.ncAttachChecklist,
        starred: true,
      ),
    ];

    final scale = MediaQuery.textScalerOf(context).scale(12);
    final minimumSlot = (scale * 5.5).clamp(66.0, 156.0);
    return SizedBox(
      key: const ValueKey('attach-actions'),
      height: 56 + scale * 1.3,
      child: LayoutBuilder(
        builder: (context, box) {
          final slot = (box.maxWidth / items.length).clamp(minimumSlot, double.infinity);
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in items)
                  SizedBox(
                    width: slot,
                    child: _AttachButton(
                      entry: item,
                      onTap: () => _emitAction(item.action),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

}

class _AttachEntry {
  const _AttachEntry({
    required this.action,
    required this.icon,
    required this.label,
    this.starred = false,
    this.highlight = false,
  });

  final NChatAttachAction action;
  final Object icon;
  final String label;

  final bool starred;
  final bool highlight;
}

class _AttachButton extends StatelessWidget {
  const _AttachButton({required this.entry, required this.onTap});

  final _AttachEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final tint = switch (entry.action) {
      NChatAttachAction.gallery => NChatTokens.accent,
      NChatAttachAction.file || NChatAttachAction.poll => palette.sky,
      NChatAttachAction.location || NChatAttachAction.checklist => palette.iris,
      NChatAttachAction.catalog => palette.peach,
      NChatAttachAction.camera || NChatAttachAction.video => palette.text,
      NChatAttachAction.audio => palette.peach,
      NChatAttachAction.contact => palette.sky,
    };
    return Semantics(
      button: true,
      label: entry.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 2,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: entry.highlight ? NChatTokens.accent : AppTokens.tint(tint),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Center(
                      child: AppIcon(
                        entry.icon,
                        size: AppIconSize.md,
                        color: entry.highlight ? NChatTokens.onAccent : tint,
                      ),
                    ),
                    if (entry.starred)
                      Positioned(
                        right: -4,
                        top: -3,
                        child: Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                            color: NChatTokens.accent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.layer,
                              width: 1.5,
                            ),
                          ),
                          child: Center(
                            child: AppIcon(
                              AppIcons.star,
                              size: AppIconSize.tiny,
                              color: NChatTokens.onAccent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Text(
                entry.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: palette.typography.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CameraCell extends StatelessWidget {
  const _CameraCell({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Material(
      color: palette.layerAlt,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Semantics(
          button: true,
          label: label,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Align(
              alignment: Alignment.topRight,
              child: AppIcon(
                AppIcons.camera01,
                size: AppIconSize.xl,
                color: palette.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaCell extends StatefulWidget {
  const _MediaCell({
    super.key,
    required this.media,
    required this.asset,
    required this.order,
    required this.onPreview,
    required this.onSelect,
  });

  final DeviceMediaService media;
  final AssetEntity asset;
  final int order;
  final VoidCallback onPreview;
  final VoidCallback onSelect;

  @override
  State<_MediaCell> createState() => _MediaCellState();
}

class _MediaCellState extends State<_MediaCell> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.media.cachedThumb(widget.asset.id);
    if (_bytes == null) _load();
  }

  Future<void> _load() async {
    final data = await widget.media.thumb(widget.asset);
    if (!mounted || data == null) return;
    setState(() => _bytes = data);
  }

  String get _durationLabel {
    final total = widget.asset.duration;
    if (total <= 0) return '';
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.order >= 0;
    final bytes = _bytes;
    final isVideo = widget.asset.type == AssetType.video;

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect,
        onLongPress: widget.onPreview,
        child: Semantics(
          button: true,
          label: widget.asset.title?.isNotEmpty == true
              ? widget.asset.title
              : isVideo
              ? AppLocalizations.of(context).spVideo
              : AppLocalizations.of(context).ncmPhotos,
          selected: selected,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: selected ? NChatTokens.accent : context.appColors.layerAlt,
                ),
                if (bytes != null)
                  AnimatedScale(
                    duration: roomMotion(context),
                    curve: AppAnimations.curve,
                    scale: selected ? 0.90 : 1,
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                  ),
                if (selected)
                  ColoredBox(
                    color: NChatTokens.accent.withValues(alpha: 0.13),
                  ),
                if (isVideo && _durationLabel.isNotEmpty)
                  Positioned(
                    left: 5,
                    bottom: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.play_arrow_rounded,
                            size: 11,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            _durationLabel,
                            style: const TextStyle(
                              fontSize: 10,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  right: AppSpacing.sm,
                  top: AppSpacing.sm,
                  child: ExcludeSemantics(
                    child: AnimatedContainer(
                      duration: roomMotion(context),
                      curve: AppAnimations.curve,
                      width: AppSpacing.xxxl,
                      height: AppSpacing.xxxl,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? context.appColors.accent : context.appColors.scrim,
                        border: Border.all(color: AppTokens.overlayIcon),
                      ),
                      child: selected
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${widget.order + 1}',
                                style: context.appColors.typography.caption.copyWith(
                                  color: context.appColors.onAccent,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AssetPreviewPage extends StatefulWidget {
  const _AssetPreviewPage({required this.asset, required this.selected});

  final AssetEntity asset;
  final bool selected;

  static Future<bool?> open(BuildContext context, AssetEntity asset, {required bool selected}) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _AssetPreviewPage(asset: asset, selected: selected),
      ),
    );
  }

  @override
  State<_AssetPreviewPage> createState() => _AssetPreviewPageState();
}

class _AssetPreviewPageState extends State<_AssetPreviewPage> with WidgetsBindingObserver {
  File? _file;
  VideoPlayerController? _video;
  Object? _error;
  AudioLease? _lease;
  int _generation = 0;
  bool _foreground = true;
  bool _claiming = false;

  bool get _isVideo => widget.asset.type == AssetType.video;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) unawaited(_pause());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ++_generation;
    final video = _video;
    final lease = _lease;
    _video = null;
    _lease = null;
    if (video != null) unawaited(video.dispose().whenComplete(() async => lease?.release()));
    super.dispose();
  }

  Future<void> _load() async {
    VideoPlayerController? video;
    try {
      final file =
          _isVideo ? await widget.asset.originFile : await widget.asset.file;
      if (file == null) throw StateError('media_unavailable');
      if (_isVideo) {
        video = VideoPlayerController.file(file,
            videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true));
        await video.initialize();
        await video.setLooping(true);
      }
      if (!mounted) {
        await video?.dispose();
        return;
      }
      setState(() {
        _file = file;
        _video = video;
      });
      if (video != null) await _play(video);
    } catch (err) {
      await video?.dispose();
      if (mounted) setState(() => _error = err);
    }
  }

  Future<void> _play(VideoPlayerController video) async {
    if (!_foreground || _claiming || _lease?.isActive == true) return;
    final generation = ++_generation;
    _claiming = true;
    bool current() => mounted && identical(video, _video) && generation == _generation && _foreground;
    Future<void> resume() async {
      if (!current()) return;
      await video.play();
      if (current()) setState(() {});
    }
    try {
      final lease = await AudioSessionManager.instance.acquire(AudioUse.video,
        onInterrupt: () async {
          if (!current()) return;
          await video.pause();
          if (current()) setState(() {});
        },
        onResume: resume,
      );
      if (!current() || lease == null || !lease.isActive) {
        await lease?.release();
        if (current() && lease == null) {
          AppNotification.warning(AppLocalizations.of(context).ncmAudioBusy);
        }
        return;
      }
      _lease = lease;
      await resume();
    } on Exception catch (error) {
      await _pause();
      if (mounted) setState(() => _error = error);
    } finally {
      _claiming = false;
    }
  }

  Future<void> _pause() async {
    ++_generation;
    final lease = _lease;
    _lease = null;
    try {
      await _video?.pause();
    } finally {
      await lease?.release();
      if (mounted) setState(() {});
    }
  }

  void _togglePlayback() {
    final video = _video;
    if (video != null) unawaited(video.value.isPlaying ? _pause() : _play(video));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          AppIconButton(
            tooltip: widget.selected
                ? AppLocalizations.of(context).ncRemoveFromFolder
                : AppLocalizations.of(context).ncSelect,
            icon: widget.selected ? AppIcons.cancel01 : AppIcons.tick02,
            color: AppTokens.overlayIcon,
            onPressed: _file == null ? null : () => Navigator.of(context).pop(true),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(child: _content()),
      ),
    );
  }

  Widget _content() {
    if (_error != null) {
      return AppIcon(
        AppIcons.alert02,
        size: AppIconSize.xl,
        color: Colors.white.withValues(alpha: 0.75),
      );
    }
    if (_file == null) {
      return const AppLoading(color: Colors.white);
    }
    if (!_isVideo) {
      return InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: Image.file(_file!, fit: BoxFit.contain),
      );
    }
    final video = _video;
    if (video == null || !video.value.isInitialized) {
      return const AppLoading(color: Colors.white);
    }
    final ratio =
        video.value.aspectRatio > 0 ? video.value.aspectRatio : 16 / 9;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _togglePlayback,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: ratio,
              child: VideoPlayer(video),
            ),
          ),
          if (!video.value.isPlaying)
            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.58),
                shape: BoxShape.circle,
              ),
              child: const AppIcon(
                AppIcons.play,
                size: AppIconSize.xl,
                color: Colors.white,
              ),
            ),
        ],
      ),
    );
  }
}

class NChatAttachGridDelegate extends SliverGridDelegate {
  const NChatAttachGridDelegate({
    required this.columns,
    required this.spacing,
    this.leadTall = true,
  });

  final int columns;
  final double spacing;
  final bool leadTall;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final usable = constraints.crossAxisExtent - spacing * (columns - 1);
    final cell = usable / columns;
    return _NChatAttachGridLayout(
      columns: columns,
      cell: cell,
      spacing: spacing,
      leadTall: leadTall,
    );
  }

  @override
  bool shouldRelayout(NChatAttachGridDelegate old) =>
      old.columns != columns ||
      old.spacing != spacing ||
      old.leadTall != leadTall;
}

class _NChatAttachGridLayout extends SliverGridLayout {
  const _NChatAttachGridLayout({
    required this.columns,
    required this.cell,
    required this.spacing,
    required this.leadTall,
  });

  final int columns;
  final double cell;
  final double spacing;
  final bool leadTall;

  double get _stride => cell + spacing;

  int get _headCount => leadTall ? (columns - 1) * 2 : 0;

  int _rowOf(double scrollOffset) {
    if (_stride <= 0) return 0;
    final row = (scrollOffset / _stride).floor();
    return row < 0 ? 0 : row;
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    final row = _rowOf(scrollOffset);
    if (!leadTall) return row * columns;
    if (row <= 1) return 0;
    return 1 + _headCount + (row - 2) * columns;
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    final row = _rowOf(scrollOffset);
    if (!leadTall) return row * columns + columns - 1;
    if (row <= 1) return _headCount;
    return 1 + _headCount + (row - 2) * columns + columns - 1;
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    if (!leadTall) {
      final row = index ~/ columns;
      final col = index % columns;
      return SliverGridGeometry(
        scrollOffset: row * _stride,
        crossAxisOffset: col * _stride,
        mainAxisExtent: cell,
        crossAxisExtent: cell,
      );
    }

    if (index == 0) {
      return SliverGridGeometry(
        scrollOffset: 0,
        crossAxisOffset: 0,
        mainAxisExtent: cell * 2 + spacing,
        crossAxisExtent: cell,
      );
    }

    if (index <= _headCount) {
      final slot = index - 1;
      final row = slot ~/ (columns - 1);
      final col = 1 + slot % (columns - 1);
      return SliverGridGeometry(
        scrollOffset: row * _stride,
        crossAxisOffset: col * _stride,
        mainAxisExtent: cell,
        crossAxisExtent: cell,
      );
    }

    final slot = index - 1 - _headCount;
    final row = 2 + slot ~/ columns;
    final col = slot % columns;
    return SliverGridGeometry(
      scrollOffset: row * _stride,
      crossAxisOffset: col * _stride,
      mainAxisExtent: cell,
      crossAxisExtent: cell,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount <= 0) return 0;
    if (!leadTall) {
      final rows = (childCount / columns).ceil();
      return rows * cell + (rows - 1) * spacing;
    }
    if (childCount <= 1 + _headCount) return cell * 2 + spacing;
    final rest = childCount - 1 - _headCount;
    final rows = 2 + (rest / columns).ceil();
    return rows * cell + (rows - 1) * spacing;
  }
}
