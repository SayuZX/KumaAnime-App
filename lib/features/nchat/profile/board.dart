import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatViewers.dart';

import 'comments.dart';
import 'content.dart';
import 'repository.dart';
import 'wishlist.dart';

class ProfileBoard extends StatelessWidget {
  const ProfileBoard({super.key, required this.repo, required this.revision});
  final ProfileRepository repo;
  final Object? revision;

  Future<void> _edit(
    BuildContext context,
    VoidCallback refresh, [
    ProfileData? item,
  ]) async {
    final loc = AppLocalizations.of(context);
    final saved = await AppBottomSheet.show<bool>(
      context,
      title: item == null ? loc.spPost : loc.spEditPost,
      isDismissible: false,
      child: _PostEditor(repo: repo, item: item),
    );
    if (saved == true && context.mounted) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ProfileFeed(
      repo: repo,
      revision: revision,
      action: 'board',
      builder: (context, items, footer, refresh) {
        return SliverMainAxisGroup(
          slivers: [
            if (repo.self)
              SliverToBoxAdapter(
                child: AppButton.primary(
                  label: loc.spPost,
                  icon: AppIcons.add01,
                  expand: true,
                  onPressed: () => _edit(context, refresh),
                ),
              ),
            if (items.isEmpty && footer == null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: AppSpacing.cardInsetsRoomy,
                  child: Center(child: Text(loc.spEmptyBoard)),
                ),
              ),
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                return _BoardPost(
                  key: ValueKey(item['id']),
                  repo: repo,
                  item: item,
                  refresh: refresh,
                  edit: () => _edit(context, refresh, item),
                );
              },
            ),
            if (footer != null) SliverToBoxAdapter(child: footer),
          ],
        );
      },
    );
  }
}

class _BoardMedia extends StatelessWidget {
  const _BoardMedia(this.media);
  final ProfileData media;
  @override
  Widget build(BuildContext context) {
    final video = media['kind'] == 'video';
    final url = media['url'] as String;
    final loc = AppLocalizations.of(context);
    if (video || NChatSettings.instance.flag('dataSaver')) {
      return AppButton.secondary(
        label: video ? loc.spVideo : loc.msgTabImage,
        icon: video ? AppIcons.playCircle : AppIcons.image01,
        onPressed: () => video
            ? NChatVideoViewer.open(context, url)
            : NChatImageViewer.open(context, url),
      );
    }
    return Semantics(
      button: true,
      label: loc.msgTabImage,
      child: InkWell(
        onTap: () => NChatImageViewer.open(context, url),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: FluentPoster(url: url),
        ),
      ),
    );
  }
}

class _PostEditor extends StatefulWidget {
  const _PostEditor({required this.repo, this.item});
  final ProfileRepository repo;
  final ProfileData? item;
  @override
  State<_PostEditor> createState() => _PostEditorState();
}

class _PostEditorState extends State<_PostEditor> {
  late String _body = widget.item?['body'] as String? ?? '';
  late String _privacy = widget.item?['privacy'] as String? ?? 'friends';
  late bool _pinned = widget.item?['pinned'] == true;
  late ProfileData? _media = widget.item?['media'] as ProfileData?;
  late ProfileData? _shared = widget.item?['shared'] as ProfileData?;
  bool _busy = false;
  Completer<void>? _upload;
  final _progress = ValueNotifier<double?>(null);

  void _cancelUpload() {
    final upload = _upload;
    if (upload != null && !upload.isCompleted) upload.complete();
  }

  @override
  void dispose() {
    _cancelUpload();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _pick(bool video) async {
    if (_busy || !widget.repo.current) return;
    final loc = AppLocalizations.of(context);
    final kind = video ? ChatMediaKind.video : ChatMediaKind.image;
    setState(() => _busy = true);
    try {
      final picker = ImagePicker();
      final file = video
          ? await picker.pickVideo(source: ImageSource.gallery)
          : await picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 2048,
              maxHeight: 2048,
            );
      if (!mounted || file == null || !widget.repo.current) return;
      if (await file.length() > kind.maxBytes) {
        AppNotification.error(loc.spInvalidMedia);
        return;
      }
      if (!mounted || !widget.repo.current) return;
      final upload = Completer<void>();
      setState(() => _upload = upload);
      final result = await MediaUploadService.upload(
        'profile_${widget.repo.uid}',
        file.path,
        kind: kind,
        cancel: upload.future,
        onProgress: (fraction) {
          if (mounted && !upload.isCompleted) _progress.value = fraction;
        },
      );
      if (!mounted || !widget.repo.current || upload.isCompleted) return;
      if (result.ok)
        _media = {'kind': kind.name, 'url': result.url};
      else
        AppNotification.error(loc.msgUploadFailed);
    } on Exception {
      if (mounted && widget.repo.current && _upload?.isCompleted != true)
        AppNotification.error(loc.msgUploadFailed);
    } finally {
      if (mounted) {
        _progress.value = null;
        setState(() {
          _upload = null;
          _busy = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy || !widget.repo.current) return;
    if (_body.trim().isEmpty && _media == null && _shared == null) {
      AppNotification.warning(AppLocalizations.of(context).spEmptyPost);
      return;
    }
    setState(() => _busy = true);
    final saved = await widget.repo.save(context, 'savePost', {
      if (widget.item case final item?) ...{
        'id': item['id'],
        'version': item['version'],
      },
      'body': _body,
      'pinned': _pinned,
      'privacy': _privacy,
      'media': _media,
      'shared': _shared,
    });
    if (!mounted) return;
    if (saved)
      Navigator.pop(context, true);
    else
      setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopScope(
      canPop: !_busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_upload != null) ...[
            ValueListenableBuilder<double?>(
              valueListenable: _progress,
              builder: (_, fraction, _) => LinearProgressIndicator(
                value: fraction,
                semanticsLabel: loc.accountUploading,
              ),
            ),
            TextButton(onPressed: _cancelUpload, child: Text(loc.msgCancel)),
          ],
          AbsorbPointer(
            absorbing: _busy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 3000,
                  initialValue: _body,
                  decoration: InputDecoration(labelText: loc.spWrite),
                  onChanged: (value) => _body = value,
                ),
                Wrap(
                  spacing: AppSpacing.xs,
                  children: [
                    AppIconButton(
                      icon: AppIcons.image01,
                      tooltip: loc.msgTabImage,
                      onPressed: () => _pick(false),
                    ),
                    AppIconButton(
                      icon: AppIcons.video01,
                      tooltip: loc.spVideo,
                      onPressed: () => _pick(true),
                    ),
                    AppIconButton(
                      icon: AppIcons.link02,
                      tooltip: loc.spNewWish,
                      onPressed: () async {
                        final result = await chooseContent(context);
                        if (mounted && result != null)
                          setState(() => _shared = result.shared);
                      },
                    ),
                  ],
                ),
                if (_media case final media?) ...[
                  _BoardMedia(media),
                  TextButton(
                    onPressed: () => setState(() => _media = null),
                    child: Text(loc.friendsRemove),
                  ),
                ],
                if (_shared case final shared?)
                  ContentTile(
                    shared: shared,
                    trailing: AppIconButton(
                      icon: AppIcons.cancel01,
                      tooltip: loc.friendsRemove,
                      onPressed: () => setState(() => _shared = null),
                    ),
                  ),
                FluentSwitchTile(
                  icon: AppIcons.pin,
                  title: loc.spPinned,
                  value: _pinned,
                  onChanged: (value) => setState(() => _pinned = value),
                ),
                PrivacyPicker(
                  value: _privacy,
                  onChanged: (value) => setState(() => _privacy = value),
                ),
                AppButton.primary(
                  expand: true,
                  label: loc.epSave,
                  loading: _busy,
                  onPressed: _busy ? null : _save,
                ),
                if (_upload == null)
                  AppButton.subtle(
                    label: loc.msgCancel,
                    onPressed: _busy ? null : () => Navigator.pop(context),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BoardPost extends StatefulWidget {
  const _BoardPost({
    super.key,
    required this.repo,
    required this.item,
    required this.refresh,
    required this.edit,
  });
  final ProfileRepository repo;
  final ProfileData item;
  final VoidCallback refresh, edit;
  @override
  State<_BoardPost> createState() => _BoardPostState();
}

class _BoardPostState extends State<_BoardPost> {
  bool? _reaction;

  Future<void> _react() async {
    if (_reaction != null || !widget.repo.current) return;
    final next = widget.item['reacted'] != true;
    setState(() => _reaction = next);
    final ok = await widget.repo.save(context, 'react', {
      'id': widget.item['id'],
      'active': next,
    });
    if (!mounted) return;
    if (ok) widget.refresh();
    setState(() => _reaction = null);
  }

  Future<void> _delete() async {
    if (!await confirmProfileDelete(context) || !mounted) return;
    final ok = await widget.repo.save(context, 'deletePost', {
      'id': widget.item['id'],
      'version': widget.item['version'],
    });
    if (mounted && ok) widget.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final item = widget.item;
    final date = DateFormat.yMMMd(loc.localeName)
        .add_jm()
        .format(DateTime.fromMillisecondsSinceEpoch(item['createdAt'] as int));
    final liked = _reaction ?? (item['reacted'] == true);
    final count =
        (item['reactionCount'] as int) +
        (liked == item['reacted']
            ? 0
            : liked
            ? 1
            : -1);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: NovaProfileCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (item['pinned'] == true)
                  Tooltip(
                    message: loc.spPinned,
                    child: const AppIcon(AppIcons.pin, size: AppIconSize.sm),
                  ),
                Expanded(
                  child: Text(
                    '$date · ${privacyText(loc, item['privacy'] as String)}',
                    style: context.appColors.typography.caption,
                  ),
                ),
                if (!widget.repo.self)
                  BoardReportButton(
                    repo: widget.repo,
                    post: item['id'] as String,
                  )
                else
                  PopupMenuButton<String>(
                    icon: const AppIcon(AppIcons.moreHorizontal),
                    onSelected: (value) {
                      if (value == 'edit')
                        widget.edit();
                      else
                        _delete();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', child: Text(loc.msgEdit)),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(loc.msgDelete),
                      ),
                    ],
                  ),
              ],
            ),
            if (item['body'] != '')
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: SelectableText(
                  item['body'] as String,
                  style: context.appColors.typography.body,
                ),
              ),
            if (item['media'] case final ProfileData media) _BoardMedia(media),
            if (item['shared'] case final ProfileData shared)
              ContentTile(
                shared: shared,
                trailing: AppIconButton(
                  icon: AppIcons.bookmarkAdd01,
                  tooltip: loc.spSaveWish,
                  onPressed: () {
                    if (!widget.repo.current) return;
                    editWish(
                      context,
                      ProfileRepository(widget.repo.viewer!),
                      selection: (
                        shared: shared,
                        progress: 0,
                        total: const {'movie', 'music'}.contains(shared['type'])
                            ? 1
                            : 0,
                      ),
                    );
                  },
                ),
              ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Tooltip(
                  message: liked ? loc.spUnreact : loc.spReact,
                  child: TextButton.icon(
                    onPressed: _reaction == null ? _react : null,
                    icon: AppIcon(
                      liked ? AppIcons.favourite : AppIcons.thumbsUp,
                      size: AppIconSize.sm,
                    ),
                    label: Text(
                      NumberFormat.decimalPattern(loc.localeName).format(count),
                    ),
                  ),
                ),
                TextButton.icon(
                  icon: const AppIcon(AppIcons.comment01, size: AppIconSize.sm),
                  label: Text(loc.spCommentCount(item['commentCount'] as int)),
                  onPressed: () => showProfileComments(
                    context,
                    widget.repo,
                    item['id'] as String,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
