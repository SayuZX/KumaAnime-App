import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_actions.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show mediaExtension;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

enum NChatFileKind {
  document,
  pdf,
  archive,
  spreadsheet,
  presentation,
  audio,
  image,
  video,
  other;

  static NChatFileKind of(ChatMessage message) {
    if (message.type == MessageType.audio) return audio;
    if (message.type == MessageType.video) return video;
    if (isNChatVisual(message)) return image;
    return switch (mediaExtension(message)) {
      'doc' || 'docx' || 'odt' || 'txt' || 'md' || 'rtf' => document,
      'pdf' => pdf,
      'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'bz2' || 'xz' => archive,
      'csv' || 'xls' || 'xlsx' || 'ods' => spreadsheet,
      'ppt' || 'pptx' || 'odp' => presentation,
      'mp3' || 'm4a' || 'aac' || 'flac' || 'ogg' || 'wav' || 'opus' => audio,
      'jpg' || 'jpeg' || 'gif' || 'png' || 'webp' => image,
      'mp4' || 'mov' || 'mkv' || 'webm' => video,
      _ => other,
    };
  }

  Object get icon => switch (this) {
    document => AppIcons.stickyNote01,
    pdf => AppIcons.fileImport,
    archive => AppIcons.archive,
    spreadsheet => AppIcons.grid,
    presentation => AppIcons.chartBarLine,
    audio => AppIcons.headphones,
    image => AppIcons.image01,
    video => AppIcons.video01,
    other => AppIcons.file01,
  };

  String label(AppLocalizations l) => switch (this) {
    document => l.ncmDocs,
    pdf => l.ncmPdf,
    archive => l.ncmArchives,
    spreadsheet => l.ncmSheets,
    presentation => l.ncmSlides,
    audio => l.ncmAudio,
    image => l.ncmPhotos,
    video => l.ncmVideos,
    other => l.ncmOther,
  };
}

class NChatFileTile extends StatelessWidget {
  const NChatFileTile({
    super.key,
    required this.room,
    required this.message,
    required this.sender,
    required this.onJump,
    this.onSelect,
    this.selected = false,
    this.selecting = false,
    this.child,
  });
  final Conversation room;
  final ChatMessage message;
  final String sender;
  final VoidCallback onJump;
  final VoidCallback? onSelect;
  final bool selected, selecting;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final name = mediaName(message);
    final size = nchatFileSizeOf(message);
    final category = NChatFileKind.of(message);
    final ext = mediaExtension(message);
    final title = name.isNotEmpty
        ? name
        : isNChatVoice(message)
        ? l.ncVoiceNote
        : category.label(l);
    final stamp = [
      if (ext.isNotEmpty && ext != 'bin' && ext.length <= 8) ext.toUpperCase(),
      if (size > 0) nchatFileSizeLabel(size),
      mediaStamp(context, message, sender),
    ].join(' · ');
    final task = NChatDownloads.instance.task(room.id, message);
    void open() => openDownloaded(context, task);
    return Semantics(
      selected: selected,
      child: NovaMediaCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          onLongPress: onSelect,
          onTap: selecting ? onSelect : open,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.sm,
              AppSpacing.sm,
              0,
              AppSpacing.sm,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (selecting)
                      AppIcon(
                        selected ? AppIcons.checkmarkCircle01 : AppIcons.circle,
                        color: selected ? colors.accent : colors.textSub,
                      )
                    else
                      NChatTransferButton(
                        task: task,
                        readyIcon: category.icon,
                        onOpen: open,
                      ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: colors.typography.bodyStrong,
                          ),
                          Text(
                            stamp,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: colors.typography.caption,
                          ),
                          if (!selecting) _Progress(task: task),
                        ],
                      ),
                    ),
                    if (!selecting)
                      NChatOverflowMenuButton(
                        entriesBuilder: () => attachmentActions(
                          context,
                          room,
                          (message: message, uri: Uri.parse(message.mediaUrl)),
                          link: false,
                          jump: onJump,
                          select: onSelect,
                          sender: sender,
                          open: open,
                        ),
                      ),
                  ],
                ),
                if (child != null)
                  IgnorePointer(ignoring: selecting, child: child!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NChatTransferButton extends StatelessWidget {
  const NChatTransferButton({
    super.key,
    required this.task,
    required this.onOpen,
    this.readyIcon = AppIcons.cloudSavingDone01,
  });
  final NChatDownload task;
  final VoidCallback onOpen;
  final Object readyIcon;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: task,
      builder: (_, _) {
        final ready = task.file != null;
        return AppIconButton(
          icon: ready
              ? readyIcon
              : task.running
              ? AppIcons.pause
              : task.paused
              ? AppIcons.play
              : task.failed
              ? AppIcons.repeat
              : AppIcons.download04,
          tonal: true,
          tooltip: ready
              ? l.ncOpen
              : task.running
              ? l.ncmPause
              : task.paused
              ? l.ncmResume
              : task.failed
              ? l.retry
              : l.ncmDownload,
          onPressed: ready
              ? onOpen
              : task.running
              ? task.pause
              : () => task.start(),
        );
      },
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.task});
  final NChatDownload task;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: task,
    builder: (context, _) {
      if (task.file != null || !(task.paused || task.running || task.failed))
        return const SizedBox.shrink();
      final l = AppLocalizations.of(context);
      final value = task.progress;
      final label = task.failed
          ? l.ncmDownloadFailed
          : task.paused
          ? l.ncmPaused
          : l.ncmDownloading;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              label,
              if (value != null)
                NumberFormat.percentPattern(l.localeName).format(value),
            ].join(' · '),
            style: context.appColors.typography.caption,
          ),
          if (task.running)
            LinearProgressIndicator(
              value: value ?? (NChatTokens.reduceMotion ? 0 : null),
            ),
        ],
      );
    },
  );
}

Future<void> showNChatDownloads(BuildContext context, Conversation room) async {
  final manager = NChatDownloads.instance;
  final l = AppLocalizations.of(context);
  final cutoff = room.clearedAt[downloadOwner(room.id)];
  await AppBottomSheet.show<void>(
    context,
    title: l.ncmDownloads,
    scrollable: false,
    child: ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final tasks = manager
            .tasksFor(room.id)
            .where(
              (t) =>
                  !t.thumbnail &&
                  !t.message.deleted &&
                  !t.message.isHiddenFor(t.uid) &&
                  (t.running || t.paused || t.failed || t.file != null) &&
                  (cutoff == null ||
                      t.message.createdAt?.isAfter(cutoff) == true),
            )
            .toList(growable: false);
        if (tasks.isEmpty)
          return Padding(
            padding: AppSpacing.cardInsets,
            child: Text(l.ncmNoDownloads),
          );
        return ListView.builder(
          shrinkWrap: true,
          itemCount: tasks.length,
          itemBuilder: (context, index) {
            final task = tasks[index];
            final name = mediaName(task.message);
            return Row(
              children: [
                NChatTransferButton(
                  task: task,
                  onOpen: () => openDownloaded(context, task),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty
                            ? NChatFileKind.of(task.message).label(l)
                            : name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      _Progress(task: task),
                    ],
                  ),
                ),
                if (task.file == null)
                  AppIconButton(
                    icon: AppIcons.cancel01,
                    tooltip: l.ncCancel,
                    onPressed: task.cancel,
                  )
                else
                  AppIconButton(
                    icon: AppIcons.delete02,
                    tooltip: l.ncmClear,
                    onPressed: () => clearNChatDownload(context, task),
                  ),
              ],
            );
          },
        );
      },
    ),
  );
}
