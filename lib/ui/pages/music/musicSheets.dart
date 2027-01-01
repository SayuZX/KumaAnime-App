import 'dart:io';

import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

Future<void> showSleepTimerSheet(BuildContext context, MusicController music) {
  final loc = AppLocalizations.of(context);
  final id = Localizations.localeOf(context).languageCode == 'id';
  return AppBottomSheet.show<void>(
    context,
    title: loc.musicSleepTimer,
    child: Builder(
      builder: (sheet) {
        final colors = sheet.appColors;
        void choose(int minutes) {
          music.preferences.feedback();
          if (minutes == 0) {
            music.setSleepTimerEndOfTrack();
          } else {
            music.setSleepTimer(Duration(minutes: minutes));
          }
          Navigator.of(sheet).pop();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<SleepTimerState>(
              valueListenable: music.sleepTimer,
              builder: (context, timer, _) {
                if (!timer.active) return const SizedBox.shrink();
                final remaining = timer.remaining;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      if (!timer.endOfTrack) ...[
                        SizedBox.square(
                          dimension: 32,
                          child: CircularProgressIndicator(
                            value:
                                (remaining.inMilliseconds /
                                        music.sleepDuration.inMilliseconds)
                                    .clamp(0, 1),
                            color: colors.accent,
                            backgroundColor: colors.layerAlt,
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          timer.endOfTrack
                              ? (id ? 'Akhir lagu' : 'End of track')
                              : musicTime(remaining.inSeconds),
                          style: colors.typography.title,
                        ),
                      ),
                      if (!timer.endOfTrack)
                        TextButton(
                          onPressed: music.extendSleepTimer,
                          child: Text(id ? '+5 mnt' : '+5 min'),
                        ),
                      IconButton(
                        tooltip: loc.stgCancel,
                        icon: const Icon(Icons.timer_off_outlined),
                        onPressed: music.cancelSleepTimer,
                      ),
                    ],
                  ),
                );
              },
            ),
            if (Platform.isAndroid)
              ListenableBuilder(
                listenable: music.preferences,
                builder: (_, _) => FluentSwitchTile(
                  title: id ? 'Redupkan suara' : 'Wind down',
                  description: id
                      ? 'Turunkan volume sebelum berhenti.'
                      : 'Lower the volume before stopping.',
                  value: music.preferences.windDown,
                  onChanged: (v) => music.preferences.windDown = v,
                ),
              ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns =
                    constraints.maxWidth >= 310 &&
                        MediaQuery.textScalerOf(context).scale(14) < 21
                    ? 3
                    : 2;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final minutes in [10, 15, 30, 45, 60, 90])
                      SizedBox(
                        width:
                            (constraints.maxWidth - (columns - 1) * 8) /
                            columns,
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 58),
                            padding: const EdgeInsets.all(8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                          ),
                          onPressed: () => choose(minutes),
                          child: Text(id ? '$minutes mnt' : '$minutes min'),
                        ),
                      ),
                  ],
                );
              },
            ),
            if (music.current != null)
              ListTile(
                leading: Icon(Icons.skip_next_rounded, color: colors.accent),
                title: Text(
                  id ? 'Akhir lagu ini' : 'End of current track',
                  style: colors.typography.bodyStrong,
                ),
                onTap: () => choose(0),
              ),
          ],
        );
      },
    ),
  );
}

Future<void> showPlaylistPickerSheet(
  BuildContext context,
  MusicController music,
  MusicTrack track,
) {
  return AppBottomSheet.show<void>(
    context,
    title: AppLocalizations.of(context).musicAdd,
    titleTrailing: Builder(
      builder: (sheet) => TextButton(
        onPressed: () => Navigator.pop(sheet),
        child: Text(AppLocalizations.of(context).sheetDone),
      ),
    ),
    child: ListenableBuilder(
      listenable: music,
      builder: (context, _) {
        final id = Localizations.localeOf(context).languageCode == 'id';
        final names = music.playlists.keys.toList()..sort();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.appColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(Icons.add_rounded, color: context.appColors.accent),
              ),
              title: Text(
                AppLocalizations.of(context).musicNew,
                style: context.appColors.typography.bodyStrong,
              ),
              onTap: () async {
                final created = await showCreatePlaylistDialog(context, music);
                if (context.mounted && created != null) {
                  music.createPlaylist(created, [track]);
                }
              },
            ),
            if (names.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  id
                      ? 'Buat daftar putar untuk menyimpan lagu ini.'
                      : 'Create a playlist to save this song.',
                  style: context.appColors.typography.bodySub,
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final name in names)
                Builder(
                  builder: (context) {
                    final list = music.playlists[name] ?? const [];
                    final inList = list.any(
                      (t) => t.id == track.id && t.provider == track.provider,
                    );
                    return ListTile(
                      selected: inList,
                      leading: Icon(
                        inList
                            ? Icons.check_circle_rounded
                            : Icons.playlist_play_rounded,
                        color: inList
                            ? context.appColors.accent
                            : context.appColors.textSub,
                      ),
                      title: Text(
                        name,
                        style: context.appColors.typography.body,
                      ),
                      subtitle: Text(
                        id
                            ? '${list.length} lagu'
                            : '${list.length} track${list.length == 1 ? '' : 's'}',
                        style: context.appColors.typography.caption,
                      ),
                      onTap: () {
                        music.preferences.feedback();
                        music.editPlaylist(name, track, remove: inList);
                      },
                    );
                  },
                ),
            const SizedBox(height: AppSpacing.md),
          ],
        );
      },
    ),
  );
}

Future<String?> showCreatePlaylistDialog(
  BuildContext context,
  MusicController music, {
  String initialValue = '',
  String? rename,
}) {
  final loc = AppLocalizations.of(context);
  var name = rename ?? initialValue;
  return showDialog<String>(
    context: context,
    animationStyle: AppAnimations.disabled(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final trimmed = name.trim();
        bool duplicate(String value) =>
            value != rename && music.playlists.containsKey(value);
        bool valid(String value) =>
            value.isNotEmpty && value != rename && !duplicate(value);
        void submit(String value) {
          final next = value.trim();
          if (valid(next)) Navigator.of(context).pop(next);
        }

        return AlertDialog(
          scrollable: true,
          title: Text(rename == null ? loc.musicNew : loc.musicPlaylistRename),
          content: TextFormField(
            initialValue: rename ?? initialValue,
            autofocus: true,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: loc.musicName,
              errorText: duplicate(trimmed) ? loc.musicDuplicateName : null,
              errorMaxLines: 3,
            ),
            onChanged: (value) => update(() => name = value),
            onFieldSubmitted: submit,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(loc.stgCancel),
            ),
            FilledButton(
              onPressed: valid(trimmed) ? () => submit(name) : null,
              child: Text(loc.accountSave),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showTrackContextSheet(
  BuildContext context,
  MusicController music,
  MusicTrack track, {
  String? playlistName,
  int? playlistIndex,
}) {
  final liked = music.liked(track);
  final queued = music.queue.any(
    (item) => item.id == track.id && item.provider == track.provider,
  );
  final id = Localizations.localeOf(context).languageCode == 'id';
  final loc = AppLocalizations.of(context);

  return AppBottomSheet.show<void>(
    context,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Row(
            children: [
              TrackCover(track, size: 52),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      style: context.appColors.typography.bodyStrong,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      musicByline(loc, track),
                      style: context.appColors.typography.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (track.seconds > 0)
                Text(
                  musicTime(track.seconds),
                  style: context.appColors.typography.caption,
                ),
            ],
          ),
        ),
        if (!track.playable) ...[
          ListTile(
            leading: const Icon(Icons.find_replace_rounded),
            title: Text(loc.plReplace),
            subtitle: Text(loc.plReplaceHint),
            onTap: () {
              Navigator.pop(context);
              chooseMusicReplacement(context, music, track);
            },
          ),
          if (liked)
            ListTile(
              leading: const Icon(Icons.favorite_border_rounded),
              title: Text(loc.musicUnfavorite),
              onTap: () {
                Navigator.pop(context);
                music.favorite(track);
              },
            ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              children: [
                _QuickActionTile(
                  icon: liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  label: id
                      ? (liked ? 'Disukai' : 'Suka')
                      : (liked ? 'Liked' : 'Like'),
                  active: liked,
                  onTap: () {
                    music.favorite(track);
                    Navigator.of(context).pop();
                  },
                ),
                const SizedBox(width: AppSpacing.sm),
                _QuickActionTile(
                  icon: Icons.playlist_play_rounded,
                  label: loc.musicNextInQueue,
                  onTap: () {
                    music.playNext(track);
                    Navigator.of(context).pop();
                  },
                ),
                const SizedBox(width: AppSpacing.sm),
                _QuickActionTile(
                  icon: Icons.playlist_add_rounded,
                  label: loc.musicPlaylists,
                  onTap: () {
                    Navigator.of(context).pop();
                    showPlaylistPickerSheet(context, music, track);
                  },
                ),
                if (track.isYouTube) ...[
                  const SizedBox(width: AppSpacing.sm),
                  _QuickActionTile(
                    icon: Icons.share_rounded,
                    label: id ? 'Bagikan' : 'Share',
                    onTap: () async {
                      final box = context.findRenderObject() as RenderBox?;
                      final origin = box == null
                          ? null
                          : box.localToGlobal(Offset.zero) & box.size;
                      Navigator.of(context).pop();
                      try {
                        final result = await SharePlus.instance.share(
                          ShareParams(
                            text:
                                '${track.title} — ${track.artist}\n${track.source}',
                            sharePositionOrigin: origin,
                          ),
                        );
                        if (result.status == ShareResultStatus.unavailable) {
                          AppNotification.error(loc.musicLinkError);
                        }
                      } on Exception {
                        AppNotification.error(loc.musicLinkError);
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: AppSpacing.lg),
          if (track.isYouTube)
            ListTile(
              leading: const Icon(Icons.radio_rounded),
              title: Text(
                id ? 'Mulai radio' : 'Start radio',
                style: context.appColors.typography.body,
              ),
              subtitle: Text(
                id
                    ? 'Antrekan lagu serupa secara otomatis'
                    : 'Auto-queue similar tracks',
                style: context.appColors.typography.caption,
              ),
              onTap: () {
                Navigator.of(context).pop();
                music.startRadio(track);
              },
            ),
          ListTile(
            leading: Icon(
              queued
                  ? Icons.playlist_add_check_rounded
                  : Icons.queue_music_rounded,
            ),
            enabled: !queued,
            title: Text(
              queued
                  ? (id ? 'Sudah dalam antrean' : 'Already in queue')
                  : loc.musicEnqueue,
            ),
            onTap: queued
                ? null
                : () {
                    music.append(track);
                    Navigator.of(context).pop();
                    AppNotification.success(
                      '${loc.musicQueue} · ${track.title}',
                    );
                  },
          ),
          if (track.isYouTube)
            ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: Text(
                loc.musicArtistPage,
                style: context.appColors.typography.body,
              ),
              subtitle: Text(
                track.artist,
                style: context.appColors.typography.caption,
              ),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MusicArtistPage(
                      artistId: track.artistId ?? '',
                      artistName: track.artist,
                      thumbnail: track.art,
                    ),
                  ),
                );
              },
            ),
          if (track.isYouTube &&
              track.albumId != null &&
              track.albumId!.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.album_outlined),
              title: Text(
                loc.musicAlbumPage,
                style: context.appColors.typography.body,
              ),
              subtitle: track.albumTitle != null
                  ? Text(
                      track.albumTitle!,
                      style: context.appColors.typography.caption,
                    )
                  : null,
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MusicCollectionPage(
                      browseId: track.albumId!,
                      initialTitle: track.albumTitle ?? 'Album',
                      initialSubtitle: track.artist,
                      initialThumbnail: track.art,
                    ),
                  ),
                );
              },
            ),
          if (track.isYouTube && !track.madeForKids)
            ListTile(
              leading: const Icon(Icons.not_interested_rounded),
              title: Text(loc.plNotInterested),
              onTap: () {
                Navigator.pop(context);
                music.taste.notInterested(track);
                AppNotification.success(loc.plNotInterestedSaved);
              },
            ),
        ],
        if (playlistName != null)
          ListTile(
            leading: Icon(
              Icons.remove_circle_outline_rounded,
              color: context.appColors.danger,
            ),
            title: Text(
              id ? 'Hapus dari $playlistName' : 'Remove from $playlistName',
              style: context.appColors.typography.body.copyWith(
                color: context.appColors.danger,
              ),
            ),
            onTap: () {
              if (playlistIndex != null) {
                music.removePlaylistTrack(playlistName, playlistIndex);
              } else {
                music.editPlaylist(playlistName, track, remove: true);
              }
              Navigator.of(context).pop();
            },
          ),
        if (track.isNative &&
            music.audioLibrary.any(
              (item) => item.id == track.id && item.provider == track.provider,
            ))
          ListTile(
            leading: const Icon(Icons.remove_circle_outline_rounded),
            title: Text(loc.musicForgetAudio),
            onTap: () async {
              Navigator.of(context).pop();
              final remove = await AppDialog.confirm(
                context,
                title: loc.musicForgetAudio,
                body: '${track.title}\n\n${loc.musicForgetHint}',
                confirmLabel: loc.musicForgetAudio,
                danger: true,
              );
              if (!remove || !context.mounted) return;
              try {
                await music.forgetAudio(track);
              } on Exception {
                if (context.mounted) AppNotification.error(loc.musicSaveError);
              }
            },
          ),
        if (track.playable && music.current != null)
          ListTile(
            leading: const Icon(Icons.bedtime_outlined),
            title: Text(
              loc.musicSleepTimer,
              style: context.appColors.typography.body,
            ),
            onTap: () {
              Navigator.of(context).pop();
              showSleepTimerSheet(context, music);
            },
          ),
        if (track.isYouTube)
          ListTile(
            leading: const Icon(Icons.open_in_new_rounded),
            title: Text(
              loc.musicWatchYouTube,
              style: context.appColors.typography.body,
            ),
            onTap: () {
              Navigator.of(context).pop();
              openTrackSource(context, track);
            },
          ),
        const SizedBox(height: AppSpacing.md),
      ],
    ),
  );
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: active
            ? context.appColors.accentSoft
            : context.appColors.layerAlt,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  icon,
                  active: active,
                  size: AppIconSize.md,
                  color: active
                      ? context.appColors.accent
                      : context.appColors.text,
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  style: context.appColors.typography.caption.copyWith(
                    color: active
                        ? context.appColors.accent
                        : context.appColors.text,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
