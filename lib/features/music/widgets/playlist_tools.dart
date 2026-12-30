import 'dart:io';

import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/services/music_playlist_service.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/musicErrors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class MusicPlaylistTools extends StatelessWidget {
  const MusicPlaylistTools({super.key});

  Future<void> _import(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    final id = await showDialog<String>(
      context: context,
      animationStyle: AppAnimations.disabled(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => const _ImportPlaylistDialog(),
    );
    if (id == null || !context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider.value(
          value: music,
          child: MusicCollectionPage(
            browseId: id,
            initialTitle: loc.plImportTitle,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Wrap(
      spacing: AppSpacing.sm,
      children: [
        TextButton.icon(
          icon: const Icon(Icons.link_rounded),
          label: Text(loc.plImportUrl),
          onPressed: () => _import(context),
        ),
        if (Platform.isAndroid || Platform.isIOS)
          TextButton.icon(
            icon: const Icon(Icons.account_circle_outlined),
            label: Text(loc.plYouTubeAccount),
            onPressed: () {
              final music = context.read<MusicController>();
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (context) {
                    final identity = context.select(
                      (AuthProvider? auth) =>
                          (auth?.user?.uid, auth?.isAnonymous),
                    );
                    return ChangeNotifierProvider.value(
                      value: music,
                      child: _AccountPlaylists(key: ValueKey(identity)),
                    );
                  },
                ),
              );
            },
          ),
      ],
    );
  }
}

class _ImportPlaylistDialog extends StatefulWidget {
  const _ImportPlaylistDialog();

  @override
  State<_ImportPlaylistDialog> createState() => _ImportPlaylistDialogState();
}

class _ImportPlaylistDialogState extends State<_ImportPlaylistDialog> {
  String? _id;
  bool _invalid = false;

  void _parse(String text) {
    final id = YouTubeDataApiClient.playlistId(text.trim());
    setState(() {
      _id = id;
      _invalid = text.trim().isNotEmpty && id == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(loc.plImportTitle),
      content: TextField(
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: loc.plUrlLabel,
          errorText: _invalid ? loc.plUrlError : null,
          errorMaxLines: 3,
        ),
        onChanged: _parse,
        onSubmitted: (text) {
          _parse(text);
          if (_id != null) Navigator.pop(context, _id);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.stgCancel),
        ),
        FilledButton(
          onPressed: _id == null ? null : () => Navigator.pop(context, _id),
          child: Text(loc.plPreview),
        ),
      ],
    );
  }
}

class _AccountPlaylists extends StatefulWidget {
  const _AccountPlaylists({super.key});

  @override
  State<_AccountPlaylists> createState() => _AccountPlaylistsState();
}

class _AccountPlaylistsState extends State<_AccountPlaylists> {
  late final _session = MusicPlaylistService(
    context.read<MusicController>().repository,
  );

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () {
        // Native account and consent sheets can themselves pause the app. Only
        // clear authenticated results, never interrupt the permission prompt.
        if (_session.connected) _session.unlink();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _session.dispose();
    super.dispose();
  }

  Future<void> _manage() async {
    final loc = AppLocalizations.of(context);
    final open = await AppDialog.confirm(
      context,
      title: loc.plManage,
      body: loc.plRevokeInfo,
      confirmLabel: loc.plOpenGoogle,
    );
    if (!open || !mounted) return;
    // Google can combine grants across clients. Programmatic disconnect or
    // revocation could also revoke Drive; let the user choose at Google.
    _session.unlink();
    try {
      if (await launchUrl(
        Uri.https('myaccount.google.com', '/connections'),
        mode: LaunchMode.externalApplication,
      ))
        return;
    } on Exception {
      // The current device has no usable external browser.
    }
    if (mounted) AppNotification.error(loc.plOpenFailed);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final width = MediaQuery.sizeOf(context).width;
    final gutter = width > 800 ? (width - 760) / 2 : AppSpacing.gutter(width);
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final account = _session.account;
        final detail = _session.detail;
        final error = _session.error;
        final actions = [
          if (_session.connected)
            AppIconButton(
              icon: AppIcons.refresh,
              tooltip: loc.plRefresh,
              onPressed: _session.loading ? null : _session.refresh,
            ),
          if (account != null || _session.loading)
            AppIconButton(
              icon: Icons.link_off_rounded,
              tooltip: loc.plUnlink,
              onPressed: _session.unlink,
            ),
        ];
        return PopScope(
          canPop: !_session.viewingDetail,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) _session.back();
          },
          child: detail != null
              ? MusicCollectionPage(
                  initialTitle: detail.title,
                  initialSubtitle: detail.artist,
                  initialThumbnail: detail.thumbnail,
                  initialTracks: detail.tracks,
                  initialCount: detail.trackCount,
                  accountBack: _session.back,
                  accountActions: actions,
                )
              : Scaffold(
                  appBar: FluentAppBar(
                    title: loc.plYouTubeAccount,
                    subtitle: account,
                    actions: actions,
                    onBack: _session.viewingDetail ? _session.back : null,
                  ),
                  body: SafeArea(
                    top: false,
                    child: CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.symmetric(
                            horizontal: gutter,
                            vertical: AppSpacing.md,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: AppSpacing.md,
                              children: [
                                if (!_session.connected)
                                  Text(
                                    account == null
                                        ? loc.plConnectInfo
                                        : loc.plAccessNeeded,
                                    style: colors.typography.body,
                                  ),
                                Text(
                                  loc.plSessionInfo,
                                  style: colors.typography.bodySub,
                                ),
                                if (_session.loading)
                                  const Center(child: AppLoading())
                                else ...[
                                  if (error != null)
                                    NovaFeedback(
                                      icon: NovaIcons.music,
                                      error: true,
                                      compact: true,
                                      message:
                                          error is YouTubeApiException &&
                                              error.kind ==
                                                  YouTubeApiErrorKind
                                                      .authenticationRequired
                                          ? loc.plAccessNeeded
                                          : musicErrorMessage(loc, error),
                                      actionLabel: account == null
                                          ? null
                                          : loc.retry,
                                      onAction: account == null
                                          ? null
                                          : _session.refresh,
                                    )
                                  else if (_session.connected &&
                                      _session.albums.isEmpty)
                                    Text(
                                      loc.plNoPlaylists,
                                      style: colors.typography.body,
                                    ),
                                  if (!_session.connected)
                                    FilledButton.icon(
                                      icon: const Icon(
                                        Icons.account_circle_outlined,
                                      ),
                                      onPressed: account == null
                                          ? _session.selectAccount
                                          : _session.connect,
                                      label: Text(
                                        account == null
                                            ? loc.plConnect
                                            : loc.plYouTubeAccount,
                                      ),
                                    ),
                                  TextButton.icon(
                                    icon: const Icon(Icons.open_in_new_rounded),
                                    onPressed: _manage,
                                    label: Text(loc.plManage),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (!_session.viewingDetail && !_session.loading)
                          SliverList.builder(
                            itemCount: _session.albums.length,
                            itemBuilder: (context, index) {
                              final item = _session.albums[index];
                              return ListTile(
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: gutter,
                                ),
                                leading: MusicAccountCover(
                                  url: item.thumbnail,
                                  size: 52,
                                ),
                                title: Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  [
                                    if (item.artist.isNotEmpty) item.artist,
                                    if (item.trackCount case final count?)
                                      loc.musicSongCount(count),
                                  ].join(' · '),
                                ),
                                onTap: () => _session.open(item.id),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
