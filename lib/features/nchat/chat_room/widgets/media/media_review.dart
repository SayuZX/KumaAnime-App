import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_player.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMediaEditorPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<void> discardEditedPhoto(String path) async {
  if (!RegExp(r'^kuma_edit_\d+\.png$').hasMatch(p.basename(path))) return;
  try {
    final temporary = await getTemporaryDirectory();
    if (p.equals(temporary.path, p.dirname(path)) && !await FileSystemEntity.isLink(path)) {
      await File(path).delete();
    }
  } on PathNotFoundException {
    // The temporary directory can be cleared by the OS between screens.
  } on FileSystemException catch (error) {
    Logs.messages.log('Editor cleanup: ${error.osError?.errorCode}');
  }
}

typedef MediaSelection = ({String path, ChatMediaKind kind});
typedef MediaReview = ({
  List<MediaSelection> items,
  String caption,
  bool original,
  String? quality,
});

class NChatMediaReview extends StatefulWidget {
  const NChatMediaReview({
    super.key,
    required this.items,
    required this.caption,
    required this.original,
    this.room = '',
  });
  final String room;
  final List<MediaSelection> items;
  final String caption;
  final bool original;

  @override
  State<NChatMediaReview> createState() => _ReviewState();
}

class _ReviewState extends State<NChatMediaReview> {
  late final _items = widget.items.toList();
  late final _caption = TextEditingController(text: widget.caption);
  String? _quality;
  String get _selected => _quality ?? (widget.room.isEmpty && widget.original
      ? 'original'
      : MediaPreparation.quality(
          downloadOwner(widget.room) ?? '',
          widget.room,
          video: _items[_index].kind == ChatMediaKind.video,
        ));
  final _pages = PageController();
  int _index = 0;
  final _edited = <String>{};

  void _release(String path) {
    if (_edited.remove(path)) unawaited(discardEditedPhoto(path));
  }

  @override
  void dispose() {
    for (final path in _edited) {
      unawaited(discardEditedPhoto(path));
    }
    _pages.dispose();
    _caption.dispose();
    super.dispose();
  }

  Future<void> _edit() async {
    final source = _items[_index].path;
    final edited = await AndroidMediaEditorPage.open(
      context,
      sourcePath: source,
      initialCaption: _caption.text,
    );
    if (edited == null) return;
    if (!mounted) {
      if (source != edited.path) await discardEditedPhoto(edited.path);
      return;
    }
    if (source != edited.path) {
      _release(source);
      _edited.add(edited.path);
    }
    setState(() {
      _items[_index] = (path: edited.path, kind: ChatMediaKind.image);
      _caption.text = edited.caption;
      if (edited.original) _quality = 'original';
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final choices = {
      'standard': loc.novaSettingsStandard,
      'hd': loc.ncmHd,
      'original': loc.ncmOriginal,
    };
    final selected = _selected;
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
                  _release(_items.removeAt(_index).path);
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
                          ? NChatMediaPlayer.preview(
                              key: ValueKey(item.path),
                              file: File(item.path),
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
                        ListTile(
                          title: Text(choices[selected]!),
                          subtitle: selected == 'original' ? Text(loc.ncmOriginalPrivacy) : null,
                          trailing: const AppIcon(AppIcons.arrowRight01),
                          onTap: () async {
                            final choice = await AppBottomSheet.choose<String>(
                              context,
                              title: loc.nstoreUploadQuality,
                              selected: selected,
                              choices: choices,
                            );
                            if (mounted && choice != null) setState(() => _quality = choice);
                          },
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
                              onPressed: () {
                                _edited.clear();
                                Navigator.of(context).pop<MediaReview>((
                                    items: _items,
                                    caption: _caption.text.trim(),
                                    original: _quality == 'original' ||
                                        _quality == null && widget.room.isEmpty && widget.original,
                                    quality: _quality,
                                  ));
                              },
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
