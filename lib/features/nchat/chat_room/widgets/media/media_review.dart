import 'dart:io';
import 'dart:async';

import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';

import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMediaEditorPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

typedef MediaSelection = ({String path, ChatMediaKind kind});
typedef MediaReview = ({
  List<MediaSelection> items,
  String caption,
  bool original,
});

class NChatMediaReview extends StatefulWidget {
  const NChatMediaReview({
    super.key,
    required this.items,
    required this.caption,
    required this.original,
  });
  final List<MediaSelection> items;
  final String caption;
  final bool original;

  @override
  State<NChatMediaReview> createState() => _ReviewState();
}

class _ReviewState extends State<NChatMediaReview> {
  late final _items = widget.items.toList();
  late final _caption = TextEditingController(text: widget.caption);
  late bool _original = widget.original;
  final _pages = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    _caption.dispose();
    super.dispose();
  }

  Future<void> _edit() async {
    final edited = await AndroidMediaEditorPage.open(
      context,
      sourcePath: _items[_index].path,
      initialCaption: _caption.text,
    );
    if (!mounted || edited == null) return;
    setState(() {
      _items[_index] = (path: edited.path, kind: ChatMediaKind.image);
      _caption.text = edited.caption;
      _original = edited.original;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(loc.roomAlbumIndex(_index + 1, _items.length)),
        actions: [
          if (_items[_index].kind == ChatMediaKind.image)
            AppIconButton(
              icon: AppIcons.edit02,
              tooltip: loc.msgEdit,
              onPressed: _edit,
            ),
          if (_items.length > 1)
            AppIconButton(
              icon: AppIcons.delete02,
              tooltip: loc.ncDelete,
              onPressed: () {
                setState(() {
                  _items.removeAt(_index);
                  if (_index == _items.length) _index--;
                });
                _pages.jumpToPage(_index);
              },
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) => Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: _items.length,
                  onPageChanged: (index) => setState(() => _index = index),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    if (item.kind == ChatMediaKind.video) {
                      return index == _index
                          ? _VideoPreview(
                              key: ValueKey(item.path),
                              path: item.path,
                            )
                          : const SizedBox.shrink();
                    }
                    return InteractiveViewer(
                      child: Image.file(
                        File(item.path),
                        fit: BoxFit.contain,
                        cacheWidth: 1440,
                        errorBuilder: (_, _, _) =>
                            Center(child: Text(loc.ncFilePickFailed)),
                      ),
                    );
                  },
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: bounds.maxHeight),
                child: SingleChildScrollView(
                  reverse: true,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SwitchListTile.adaptive(
                          dense: true,
                          value: _original,
                          title: Text(
                            _original ? loc.roomOriginal : loc.roomCompressed,
                          ),
                          onChanged: (next) => setState(() => _original = next),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _caption,
                                maxLength: kChatCaptionLimit,
                                maxLines: 3,
                                minLines: 1,
                                decoration: InputDecoration(
                                  hintText: loc.roomCaption,
                                  counterText: '',
                                ),
                              ),
                            ),
                            AppIconButton(
                              icon: AppIcons.arrowUp01,
                              filled: true,
                              tooltip: loc.roomSend,
                              onPressed: () => Navigator.of(context)
                                  .pop<MediaReview>((
                                    items: _items,
                                    caption: _caption.text.trim(),
                                    original: _original,
                                  )),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VideoPreview extends StatefulWidget {
  const _VideoPreview({super.key, required this.path});
  final String path;
  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview>
    with WidgetsBindingObserver {
  late final _video = VideoPlayerController.file(File(widget.path));
  late final _ready = _video.initialize();
  AudioLease? _lease;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _video.addListener(_completed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_pause());
  }

  void _completed() {
    if (_video.value.isCompleted && _lease != null) unawaited(_pause());
  }

  Future<void> _pause() async {
    _generation++;
    final lease = _lease;
    _lease = null;
    try {
      if (_video.value.isPlaying) await _video.pause();
    } finally {
      await lease?.release();
    }
  }

  Future<void> _play() async {
    final generation = ++_generation;
    final lease = await AudioSessionManager.instance.acquire(
      AudioUse.video,
      onInterrupt: () async {
        if (mounted) await _video.pause();
        _lease = null;
      },
    );
    if (!mounted ||
        generation != _generation ||
        lease == null ||
        !lease.isActive) {
      await lease?.release();
      if (mounted && lease == null)
        AppNotification.warning(AppLocalizations.of(context).ncmAudioBusy);
      return;
    }
    _lease = lease;
    try {
      await _video.play();
    } on Exception {
      await _pause();
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).roomNoPreview);
    }
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _video.removeListener(_completed);
    unawaited(_lease?.release());
    _video.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _ready,
    builder: (context, state) {
      if (state.hasError)
        return Center(
          child: Text(AppLocalizations.of(context).ncFilePickFailed),
        );
      if (state.connectionState != ConnectionState.done)
        return const Center(child: CircularProgressIndicator());
      return Center(
        child: AspectRatio(
          aspectRatio: _video.value.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(_video),
              Align(
                alignment: Alignment.bottomCenter,
                child: VideoProgressIndicator(_video, allowScrubbing: true),
              ),
              Center(
                child: ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: _video,
                  builder: (context, value, _) => AppIconButton(
                    filled: true,
                    icon: value.isPlaying ? AppIcons.pause : AppIcons.play,
                    tooltip: value.isPlaying
                        ? AppLocalizations.of(context).dlPause
                        : AppLocalizations.of(context).musicPlay,
                    onPressed: value.isPlaying ? _pause : _play,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
