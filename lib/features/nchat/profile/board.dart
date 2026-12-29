import 'dart:async';
import 'dart:math';

import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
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
    BuildContext context, {
    ProfileData? item,
    bool image = false,
  }) async {
    if (!repo.current || !repo.self) return;
    final loc = AppLocalizations.of(context);
    await AppBottomSheet.show<bool>(
      context,
      title: item == null ? loc.spPost : loc.spEditPost,
      isDismissible: false,
      child: ProfileSession(
        repo: repo,
        child: _PostEditor(repo: repo, item: item, image: image),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ProfileFeed(
      repo: repo,
      revision: revision,
      action: 'board',
      restricted: (feedback) => SliverToBoxAdapter(child: feedback),
      builder: (context, items, footer, refresh) {
        return SliverMainAxisGroup(
          slivers: [
            if (repo.self && repo.current)
              SliverToBoxAdapter(
                child: AppSurface(
                  border: false,
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _edit(context),
                          child: Padding(
                            padding: AppSpacing.cardInsets,
                            child: Row(
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: context.appColors.selected,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.sm,
                                    ),
                                    child: AppIcon(
                                      AppIcons.edit02,
                                      color: context.appColors.accent,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        loc.spPost,
                                        style: context
                                            .appColors
                                            .typography
                                            .bodyStrong,
                                      ),
                                      Text(
                                        loc.spWrite,
                                        style: context
                                            .appColors
                                            .typography
                                            .caption,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      AppIconButton(
                        icon: AppIcons.image01,
                        tooltip: loc.msgTabImage,
                        onPressed: () => _edit(context, image: true),
                        color: context.appColors.textSub,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                  ),
                ),
              ),
            if (items.isNotEmpty)
              SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: FluentOverline(
                        loc.spPostsHeader,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                    AppIconButton(
                      icon: AppIcons.refresh,
                      tooltip: loc.cbRefresh,
                      onPressed: refresh,
                    ),
                  ],
                ),
              ),
            if (items.isEmpty && footer == null)
              SliverToBoxAdapter(
                child: NovaFeedback(
                  icon: AppIcons.message01,
                  title: loc.spEmptyBoard,
                  message: !repo.self ? '' : loc.spFirstPostHint,
                  actionLabel: loc.cbRefresh,
                  actionIcon: AppIcons.refresh,
                  onAction: refresh,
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
                  edit: () => _edit(context, item: item),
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
  const _PostEditor({required this.repo, this.item, required this.image});
  final bool image;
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
  bool _confirming = false;
  String? _failure;
  late final String _clientPostId = _draftId();
  Completer<void>? _upload;
  final _progress = ValueNotifier<double?>(null);

  static String _draftId() {
    final random = Random.secure();
    const alphabet =
        '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
    return String.fromCharCodes(
      List.generate(
        20,
        (_) => alphabet.codeUnitAt(random.nextInt(alphabet.length)),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.image) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pick(false);
      });
    }
  }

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

  Future<void> _cancel() async {
    if (_busy || _confirming) return;
    if (_failure != null) {
      final loc = AppLocalizations.of(context);
      _confirming = true;
      final discard = await AppDialog.confirm(
        context,
        title: loc.epDiscardQuestion,
        confirmLabel: loc.epDiscard,
        cancelLabel: loc.msgCancel,
        danger: true,
      );
      _confirming = false;
      if (!discard || !mounted) return;
    }
    Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_busy || !widget.repo.current) return;
    final loc = AppLocalizations.of(context);
    if (_body.length > 3000 && _body.runes.length > 3000) {
      setState(() => _failure = loc.epTextTooLong);
      return;
    }
    if (_body.trim().isEmpty && _media == null && _shared == null) {
      setState(() => _failure = loc.spEmptyPost);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _failure = null;
    });
    final saved = await widget.repo.save(context, 'savePost', {
      if (widget.item case final item?) ...{
        'id': item['id'],
        'version': item['version'],
      } else
        'clientPostId': _clientPostId,
      'body': _body,
      'pinned': _pinned,
      'privacy': _privacy,
      'media': _media,
      'shared': _shared,
    }, onFailure: (message) => _failure = message);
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
      canPop: !_busy && _failure == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy) _cancel();
      },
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
                  autofocus: !widget.image,
                  readOnly: _busy,
                  textCapitalization: TextCapitalization.sentences,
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
                        final result = await chooseContent(
                          context,
                          forPost: true,
                        );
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
                if (_failure case final message?)
                  NovaFeedback(message: message, error: true, compact: true),
                AppButton.primary(
                  expand: true,
                  label: widget.item != null ? loc.epSave : loc.spPublishPost,
                  loading: _busy,
                  onPressed: _busy ? null : _save,
                ),
                if (_upload == null)
                  AppButton.subtle(
                    label: loc.msgCancel,
                    onPressed: _busy ? null : _cancel,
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
    required this.edit,
  });
  final ProfileRepository repo;
  final ProfileData item;
  final VoidCallback edit;
  @override
  State<_BoardPost> createState() => _BoardPostState();
}

class _BoardPostState extends State<_BoardPost> {
  bool? _reaction;
  bool _deleting = false;

  Future<void> _react() async {
    if (_reaction != null || !widget.repo.current) return;
    final next = widget.item['reacted'] != true;
    setState(() => _reaction = next);
    await widget.repo.save(context, 'react', {
      'id': widget.item['id'],
      'active': next,
    });
    if (mounted) setState(() => _reaction = null);
  }

  Future<void> _delete() async {
    if (_deleting || !await confirmProfileDelete(context) || !mounted) return;
    setState(() => _deleting = true);
    await widget.repo.save(context, 'deletePost', {
      'id': widget.item['id'],
      'version': widget.item['version'],
    });
    if (mounted) setState(() => _deleting = false);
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
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppSurface(
        border: false,
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.sm,
          AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (item['pinned'] == true) ...[
                            AppIcon(
                              AppIcons.pin,
                              size: AppIconSize.sm,
                              color: colors.accent,
                            ),
                            Text(
                              loc.reqCommentPinned,
                              style: colors.typography.bodyStrong.copyWith(
                                color: colors.accent,
                              ),
                            ),
                          ],
                          Text(
                            privacyText(loc, item['privacy'] as String),
                            style: colors.typography.bodyStrong,
                          ),
                        ],
                      ),
                      Text(date, style: colors.typography.caption),
                    ],
                  ),
                ),
                if (!widget.repo.self)
                  BoardReportButton(
                    repo: widget.repo,
                    post: item['id'] as String,
                  )
                else
                  PopupMenuButton<String>(
                    enabled: !_deleting,
                    icon: _deleting
                        ? const AppLoading(size: 20)
                        : const AppIcon(AppIcons.moreHorizontal),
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
                padding: const EdgeInsetsDirectional.only(
                  top: AppSpacing.sm,
                  end: AppSpacing.sm,
                  bottom: AppSpacing.sm,
                ),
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
                        total:
                            shared['type'] == 'movie' ||
                                shared['type'] == 'nova' &&
                                    shared['source'] == 'movie' ||
                                shared['type'] == 'music' &&
                                    shared['source'] != 'youtube-playlist'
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
                    style: TextButton.styleFrom(
                      minimumSize: const Size.square(AppSpacing.touchTarget),
                      foregroundColor: liked ? colors.accent : colors.textSub,
                    ),
                    onPressed: _reaction == null && !_deleting ? _react : null,
                    icon: AppIcon(
                      AppIcons.favourite,
                      active: liked,
                      color: liked ? colors.accent : colors.textSub,
                      size: AppIconSize.sm,
                    ),
                    label: Text(
                      NumberFormat.decimalPattern(loc.localeName).format(count),
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(AppSpacing.touchTarget),
                    foregroundColor: colors.textSub,
                  ),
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
