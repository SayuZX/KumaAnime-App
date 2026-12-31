import 'dart:io';

import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_player.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/composer/composer_action.dart';
import 'package:kumaanime/features/nchat/media/editor/review_item.dart';
import 'package:kumaanime/features/nchat/media/editor/review_strip.dart';
import 'package:kumaanime/features/nchat/media/editor/video_edit.dart';
import 'package:kumaanime/features/nchat/media/editor/video_trim.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/settings/storage/controls.dart'
    show formatTraffic;
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMediaEditorPage.dart';
import 'package:material_ui/material_ui.dart';

Future<void> discardEditedPhoto(String path) => releaseReviewFile(path);

typedef MediaSelection = ({String path, ChatMediaKind kind});
typedef MediaReview = ({
  List<MediaSelection> items,
  String caption,
  bool original,
  String? quality,
  bool viewOnce,
  Map<String, Map<String, dynamic>> edits,
});

class NChatAttachmentPreview extends StatefulWidget {
  const NChatAttachmentPreview({
    super.key,
    required this.items,
    required this.caption,
    required this.room,
  });
  final String room;
  final List<MediaSelection> items;
  final String caption;

  @override
  State<NChatAttachmentPreview> createState() => _ReviewState();
}

class _ReviewState extends State<NChatAttachmentPreview> {
  late final _items = [
    for (final item in widget.items) ReviewItem(item.path, item.kind),
  ];
  late final _caption = TextEditingController(text: widget.caption);
  final _pages = PageController();
  int _index = 0;
  ReviewItem get _item => _items[_index];
  bool _submitted = false;
  bool _once = false;
  bool _preparing = false;
  bool _cancelled = false;
  bool _zoomed = false;
  String? _quality;
  String get _owner => downloadOwner(widget.room) ?? '';
  String _qualityFor(ReviewItem item) {
    final preferred =
        _quality ??
        MediaPreparation.quality(_owner, widget.room, video: item.video);
    return item.edited && preferred == 'original' ? 'hd' : preferred;
  }

  String get _selected => _qualityFor(_item);
  AppLocalizations get _loc => AppLocalizations.of(context);
  Map<String, String> get _choices => {
    'standard': _loc.novaSettingsStandard,
    'hd': _loc.ncmHd,
    'original': _loc.ncmOriginalFile,
  };

  @override
  void dispose() {
    for (final item in _items) {
      item.dispose();
    }
    _pages.dispose();
    _caption.dispose();
    super.dispose();
  }

  void _move(int from, int to) {
    if (from == to) return;
    final current = _item;
    setState(() {
      _zoomed = false;
      _items.insert(to, _items.removeAt(from));
      _index = _items.indexOf(current);
    });
    _pages.jumpToPage(_index);
  }

  void _remove() {
    setState(() {
      _zoomed = false;
      _items.removeAt(_index).dispose();
      if (_index == _items.length) _index--;
    });
    _pages.jumpToPage(_index);
  }

  Future<void> _chooseQuality() async {
    final selected = _selected;
    final options = _choices;
    final choice = await AppBottomSheet.show<String>(
      context,
      title: _loc.nstoreUploadQuality,
      child: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in options.entries)
              AppSheetOption(
                label: entry.value,
                description: entry.key == 'original'
                    ? _loc.ncmOriginalPrivacy
                    : null,
                selected: entry.key == selected,
                onTap: () => Navigator.pop(context, entry.key),
              ),
          ],
        ),
      ),
    );
    if (!mounted ||
        choice == null ||
        choice == _quality && choice != 'original')
      return;
    if (choice == 'original' && _items.any((item) => item.edited)) {
      final reset = await AppDialog.confirm(
        context,
        title: _loc.ncmOriginalFile,
        body: _loc.ncmResetEdits,
        confirmLabel: _loc.caReset,
      );
      if (!mounted || !reset) return;
    }
    setState(() {
      _zoomed = false;
      for (final item in _items) {
        final previous = _qualityFor(item);
        if (choice == 'original') {
          item.reset();
        } else if (previous != choice) {
          item.clearPreview();
        }
      }
      _quality = choice;
    });
  }

  Future<void> _edit() async {
    FocusScope.of(context).unfocus();
    final item = _item;
    if (item.video) {
      final ReviewInfo info;
      try {
        info = await item.info;
      } on Exception {
        if (mounted) AppNotification.error(_loc.ncFilePickFailed);
        return;
      }
      if (!mounted || item != _item) return;
      final clip = await AppBottomSheet.show<VideoEdit>(
        context,
        title: _loc.ncmTrim,
        child: VideoTrim(
          source: item.source,
          durationMs: info.durationMs,
          edit: item.clip,
        ),
      );
      if (!mounted || clip == null) return;
      final old = item.clip;
      if (clip.start == old.start &&
          clip.end == old.end &&
          clip.muted == old.muted)
        return;
      setState(() {
        if (_quality == 'original' && clip.changed) _quality = 'hd';
        item.clearPreview();
        item.clip = clip;
      });
      return;
    }
    final source = item.path;
    final edited = await AndroidMediaEditorPage.open(
      context,
      sourcePath: source,
    );
    if (edited == null || edited == source) return;
    if (!mounted) {
      item.replacePhoto(edited);
      item.dispose();
      return;
    }
    setState(() {
      if (_quality == 'original') _quality = 'hd';
      _zoomed = false;
      item.replacePhoto(edited);
    });
  }

  Future<void> _preview() async {
    if (_preparing || _submitted) return;
    final item = _item;
    if (item.preview != null) {
      setState(() {
        _zoomed = false;
        item.showingOutput = !item.showingOutput;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _cancelled = false;
      _preparing = true;
      _zoomed = false;
    });
    final route = ModalRoute.of(context);
    bool active() =>
        mounted && _preparing && !_cancelled && route?.isCurrent == true;
    try {
      await item.preparePreview(
        owner: _owner,
        room: widget.room,
        quality: _selected,
        active: active,
      );
    } on Exception catch (error) {
      Logs.messages.log('Review export failed: ${error.runtimeType}');
      if (active()) AppNotification.error(_loc.ncmPreviewFailed);
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _submit(String caption) async {
    if (_submitted || _preparing) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    setState(() => _submitted = true);
    final motion = roomMotion(context);
    if (motion != Duration.zero) await Future<void>.delayed(motion);
    if (!mounted || route?.isCurrent != true) {
      if (mounted) setState(() => _submitted = false);
      return;
    }
    final edits = <String, Map<String, dynamic>>{};
    final items = <MediaSelection>[];
    for (final item in _items) {
      final path = item.take(edits);
      if (item.edited && item.preview == null) {
        edits[path]!['mediaQuality'] = _qualityFor(item);
      }
      items.add((path: path, kind: item.kind));
    }
    navigator.pop<MediaReview>((
      items: items,
      caption: _once ? '' : caption,
      original: _quality == 'original',
      quality: _quality,
      viewOnce: _once,
      edits: edits,
    ));
  }

  Widget _page(BuildContext context, int index) {
    final item = _items[index];
    final path = item.showingOutput ? item.preview! : item.path;
    if (item.video) {
      if (index != _index || _preparing || _submitted)
        return const SizedBox.shrink();
      if (item.clip.changed && !item.showingOutput) {
        return _EditedVideo(
          key: ValueKey((item.source, item.clip)),
          item: item,
          play: _preview,
        );
      }
      return NChatMediaPlayer.preview(key: ValueKey(path), file: File(path));
    }
    if (_submitted && (item.edited || item.showingOutput || _once))
      return const SizedBox.shrink();
    return _ReviewPhoto(
      key: ValueKey((path, index == _index)),
      path: path,
      private: _once,
      onZoom: (value) {
        if (index == _index && _zoomed != value)
          setState(() => _zoomed = value);
      },
    );
  }

  Widget _options() {
    final item = _item;
    final colors = context.appColors;
    final supported = !item.video || MediaPreparation.canExportVideo;
    return FutureBuilder<ReviewInfo>(
      key: ValueKey(item.path),
      future: item.info,
      builder: (context, snapshot) {
        final info = snapshot.data;
        final quality = supported && info?.animated != true
            ? _selected
            : 'original';
        final actual = quality == 'original' || item.preview != null;
        final size = info == null
            ? null
            : formatTraffic(context, item.estimate(info, quality));
        final label = _choices[quality]!;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: _chooseQuality,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.touchTarget,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label,
                                  style: colors.typography.bodyStrong,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (size != null)
                                  Semantics(
                                    label: actual
                                        ? size
                                        : '${_loc.ncmEstimated}: $size',
                                    excludeSemantics: true,
                                    child: Text(
                                      actual ? size : '≈ $size',
                                      style: colors.typography.bodySub,
                                      maxLines: 1,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const AppIcon(
                          AppIcons.arrowDown01,
                          size: AppIconSize.sm,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (quality != 'original')
                AppIconButton(
                  icon: item.showingOutput ? AppIcons.viewOff : AppIcons.view,
                  isSelected: item.showingOutput,
                  tonal: item.showingOutput,
                  tooltip: item.showingOutput
                      ? _loc.ncmNatural
                      : _loc.ncmPreview,
                  onPressed: _preview,
                ),
              if (_items.length == 1 &&
                  (item.video || item.kind == ChatMediaKind.image))
                AppIconButton(
                  icon: AppIcons.timer01,
                  tooltip: _loc.ncmViewOnce,
                  isSelected: _once,
                  filled: _once,
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    setState(() => _once = !_once);
                  },
                )
              else if (_items.length > 1) ...[
                AppIconButton(
                  icon: AppIcons.arrowLeft01,
                  tooltip: WidgetsLocalizations.of(context).reorderItemLeft,
                  onPressed: _index == 0
                      ? null
                      : () => _move(_index, _index - 1),
                ),
                AppIconButton(
                  icon: AppIcons.arrowRight01,
                  tooltip: WidgetsLocalizations.of(context).reorderItemRight,
                  onPressed: _index == _items.length - 1
                      ? null
                      : () => _move(_index, _index + 1),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _composer() {
    if (!_once) {
      return NChatMessageComposer(
        controller: _caption,
        hint: _loc.roomCaption,
        maxLength: kChatCaptionLimit,
        attachmentCount: _items.length,
        sending: _submitted,
        clearOnSend: false,
        onSend: _submit,
      );
    }
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_loc.ncmViewOnce, style: colors.typography.bodyStrong),
                Text(_loc.ncmPrivateCaption, style: colors.typography.bodySub),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          NChatComposerAction(
            child: AppIconButton(
              key: ValueKey(_submitted),
              filled: true,
              icon: _submitted ? AppIcons.hourglass : NovaIcons.send,
              tooltip: _submitted
                  ? _loc.ncSending
                  : _loc.ncAttachSendCount('1'),
              onPressed: _submitted ? null : () => _submit(''),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = _loc;
    final item = _item;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope<MediaReview>(
      canPop: !_submitted && !_preparing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _preparing) setState(() => _cancelled = true);
      },
      child: AbsorbPointer(
        absorbing: _submitted,
        child: Scaffold(
          appBar: AppBar(
            leading: _preparing
                ? AppIconButton(
                    icon: AppIcons.arrowLeft01,
                    tooltip: loc.ncCancel,
                    onPressed: _cancelled
                        ? null
                        : () => setState(() => _cancelled = true),
                  )
                : null,
            title: Text(
              item.showingOutput || _preparing
                  ? loc.ncmPreview
                  : loc.roomAlbumIndex(_index + 1, _items.length),
              overflow: TextOverflow.ellipsis,
            ),
            actions: _preparing
                ? []
                : [
                    if (item.edited)
                      AppIconButton(
                        icon: AppIcons.refresh,
                        tooltip: loc.caReset,
                        onPressed: () => setState(() {
                          _zoomed = false;
                          item.reset();
                        }),
                      ),
                    if (item.video
                        ? MediaPreparation.canExportVideo
                        : item.kind == ChatMediaKind.image)
                      AppIconButton(
                        icon: item.video ? AppIcons.film01 : AppIcons.edit02,
                        tooltip: item.video ? loc.ncmTrim : loc.msgEdit,
                        onPressed: _edit,
                      ),
                    if (_items.length > 1)
                      AppIconButton(
                        icon: AppIcons.delete02,
                        tooltip: loc.ncDelete,
                        onPressed: _remove,
                      ),
                  ],
          ),
          body: SafeArea(
            child: AbsorbPointer(
              absorbing: _preparing,
              child: LayoutBuilder(
                builder: (context, bounds) => Column(
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PageView.builder(
                            controller: _pages,
                            itemCount: _items.length,
                            physics: _zoomed
                                ? const NeverScrollableScrollPhysics()
                                : null,
                            onPageChanged: (index) => setState(() {
                              _zoomed = false;
                              _index = index;
                            }),
                            itemBuilder: _page,
                          ),
                          if (_preparing)
                            ColoredBox(
                              color: context.appColors.scrim,
                              child: const Center(child: AppLoading()),
                            ),
                        ],
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: bounds.maxHeight),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!keyboard) ...[
                              if (_items.length > 1)
                                ReviewStrip(
                                  items: _items,
                                  index: _index,
                                  select: _pages.jumpToPage,
                                  reorder: _move,
                                ),
                              _options(),
                            ],
                            _composer(),
                          ],
                        ),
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

class _ReviewPhoto extends StatefulWidget {
  const _ReviewPhoto({
    super.key,
    required this.path,
    required this.onZoom,
    required this.private,
  });
  final String path;
  final bool private;
  final ValueChanged<bool> onZoom;
  @override
  State<_ReviewPhoto> createState() => _ReviewPhotoState();
}

class _ReviewPhotoState extends State<_ReviewPhoto> {
  final _transform = TransformationController();
  bool _zoomed = false;
  Offset _tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    _transform.addListener(() {
      final value = _transform.value.getMaxScaleOnAxis() > 1.01;
      if (value == _zoomed) return;
      setState(() => _zoomed = value);
      widget.onZoom(value);
    });
  }

  @override
  void dispose() {
    if (widget.private) {
      _image(1440).evict();
      _image(2560).evict();
    }
    _transform.dispose();
    super.dispose();
  }

  ResizeImage _image(int edge) => ResizeImage(
    FileImage(File(widget.path)),
    width: edge,
    height: edge,
    policy: ResizeImagePolicy.fit,
  );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final edge = _zoomed ? 2560 : 1440;
    return GestureDetector(
      onDoubleTapDown: (details) => _tap = details.localPosition,
      onDoubleTap: () {
        _transform.value = _zoomed
            ? Matrix4.identity()
            : (Matrix4.identity()
                ..translateByDouble(-_tap.dx, -_tap.dy, 0, 1)
                ..scaleByDouble(2, 2, 2, 1));
      },
      child: MediaQuery(
        data: _zoomed
            ? media
            : media.copyWith(
                gestureSettings: const DeviceGestureSettings(
                  touchSlop: double.infinity,
                ),
              ),
        child: InteractiveViewer(
          transformationController: _transform,
          panEnabled: _zoomed,
          child: Image(
            image: _image(edge),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (context, _, _) => Center(
              child: Text(AppLocalizations.of(context).ncFilePickFailed),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditedVideo extends StatefulWidget {
  const _EditedVideo({super.key, required this.item, required this.play});
  final ReviewItem item;
  final VoidCallback play;

  @override
  State<_EditedVideo> createState() => _EditedVideoState();
}

class _EditedVideoState extends State<_EditedVideo> {
  late final _frame = MediaPreparation.videoFrame(
    File(widget.item.path),
    Duration(seconds: widget.item.clip.start),
  );

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final clip = item.clip;
    final loc = AppLocalizations.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        FutureBuilder(
          future: _frame,
          builder: (_, snapshot) {
            final frame = snapshot.data;
            return frame == null
                ? const SizedBox.shrink()
                : Image.memory(frame, fit: BoxFit.contain);
          },
        ),
        Center(
          child: AppIconButton(
            icon: AppIcons.play,
            filled: true,
            tooltip: loc.ncmPreview,
            onPressed: widget.play,
          ),
        ),
        PositionedDirectional(
          bottom: AppSpacing.sm,
          end: AppSpacing.sm,
          child: Material(
            color: context.appColors.sheet,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (clip.muted)
                    const AppIcon(AppIcons.volumeOff, size: AppIconSize.sm),
                  const SizedBox(width: AppSpacing.xs),
                  FutureBuilder<ReviewInfo>(
                    future: item.info,
                    builder: (_, snapshot) => Text(
                      snapshot.data == null
                          ? loc.ncmTrim
                          : nchatElapsedLabel(
                              clip.durationMs(snapshot.data!.durationMs),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
