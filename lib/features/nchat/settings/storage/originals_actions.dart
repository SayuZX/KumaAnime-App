part of 'storage_page.dart';

enum _Recovery { download, backup, resend }

enum _RemoteCopy { available, unavailable, unknown }

class _OriginalActions {
  const _OriginalActions(this.context, this.vault, this.active);
  final BuildContext context;
  final LocalMedia vault;
  final bool Function() active;

  Future<_RemoteCopy> _availability(MediaEntry item) async {
    // The original sender has no recipient envelope on this device.
    if (item.sent) return _RemoteCopy.unavailable;
    try {
      final found = await MediaCoordinator.instance
          .available(vault.owner, item.id)
          .timeout(const Duration(seconds: 5));
      return found ? _RemoteCopy.available : _RemoteCopy.unavailable;
    } on NovaMemberException catch (error) {
      if (error.code == 'not-found' || error.code == 'permission-denied') {
        return _RemoteCopy.unavailable;
      }
      return _RemoteCopy.unknown;
    } on TimeoutException {
      return _RemoteCopy.unknown;
    } on IOException {
      return _RemoteCopy.unknown;
    } on PlatformException {
      return _RemoteCopy.unknown;
    }
  }

  Future<String?> _warning(List<MediaEntry> selection, AppLocalizations loc) async {
    final unprotected = selection.where((e) => !e.backedUp);
    if (unprotected.isEmpty) return null;
    if (unprotected.any((e) => e.sent)) return loc.nstoreLoss;
    // Don't fan out unbounded status requests or delay offline cleanup. A copy
    // we cannot verify is never presented as recoverable.
    final elapsed = Stopwatch()..start();
    for (final item in unprotected) {
      if (!active() || elapsed.elapsed >= const Duration(seconds: 5)) {
        return loc.nstoreUnknownCopy;
      }
      switch (await _availability(item)) {
        case _RemoteCopy.unavailable:
          return loc.nstoreLoss;
        case _RemoteCopy.unknown:
          return loc.nstoreUnknownCopy;
        case _RemoteCopy.available:
          break;
      }
    }
    return loc.nstoreTemporaryCopy;
  }

  Future<bool> delete(List<MediaEntry> selection) async {
    final loc = AppLocalizations.of(context);
    final warning = await _warning(selection, loc);
    if (!active() || !context.mounted || ModalRoute.isCurrentOf(context) != true) {
      return false;
    }
    final approved = await AppBottomSheet.show<bool>(
      context,
      child: ListenableBuilder(
        listenable: NChatDownloads.instance,
        builder: (sheet, _) {
          if (!active()) return NovaFeedback(message: loc.nstoreAccount);
          final colors = sheet.appColors;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(loc.nstoreDeleteOriginals, style: colors.typography.title),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(loc.ncSelected(selection.length), style: colors.typography.bodyStrong),
              const SizedBox(height: AppSpacing.sm),
              Text(loc.nstoreDeleteNote, style: colors.typography.body),
              if (warning != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(warning, style: colors.typography.bodyStrong.copyWith(color: colors.danger)),
              ],
              const SizedBox(height: AppSpacing.lg),
              AppButton.danger(
                label: loc.ncDelete,
                expand: true,
                onPressed: () => Navigator.pop(sheet, true),
              ),
              AppButton.text(
                label: loc.ncCancel,
                expand: true,
                onPressed: () => Navigator.pop(sheet, false),
              ),
            ],
          );
        },
      ),
    );
    if (approved != true || !active()) return false;
    var removed = 0;
    for (final item in selection) {
      if (!active()) break;
      if (await vault.remove(item)) {
        await NChatDownloads.instance.holdOriginal(item.owner, item.id);
        removed++;
      }
    }
    if (active()) {
      if (removed == selection.length) {
        AppNotification.success(loc.nstoreRemoved);
      } else {
        AppNotification.warning(removed == 0 ? loc.nstoreSkipped : loc.nstorePartial);
      }
    }
    return true;
  }

  Future<bool> recover(MediaEntry item) async {
    final loc = AppLocalizations.of(context);
    final message = ChatMessage.fromMap(item.metadata, item.messageId);
    if (message.deleted || message.isHiddenFor(vault.owner) ||
        mediaIdOf(message.mediaUrl) != item.id) {
      AppNotification.error(loc.ncmExpired);
      return false;
    }
    final state = await _availability(item);
    if (!active() || !context.mounted || ModalRoute.isCurrentOf(context) != true) {
      return false;
    }
    final action = await AppBottomSheet.show<_Recovery>(
      context,
      child: ListenableBuilder(
        listenable: NChatDownloads.instance,
        builder: (sheet, _) {
          if (!active()) return NovaFeedback(message: loc.nstoreAccount);
          final title = mediaName(message);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title.isEmpty ? loc.nstoreMissing : title,
                  style: sheet.appColors.typography.subtitle),
              const SizedBox(height: AppSpacing.sm),
              if (state != _RemoteCopy.available && (!item.sent || title.isNotEmpty))
                Text(
                  state == _RemoteCopy.unknown
                      ? loc.nbNetworkError
                      : item.sent ? loc.nstoreMissing : loc.ncmExpired,
                  style: sheet.appColors.typography.bodySub,
                ),
              if (state == _RemoteCopy.available)
                NChatSettingsAction(
                  label: loc.nstoreDownloadAgain,
                  icon: AppIcons.download01,
                  onTap: () => Navigator.pop(sheet, _Recovery.download),
                ),
              NChatSettingsAction(
                label: loc.nstoreRestoreMedia,
                icon: AppIcons.cloudSavingDone01,
                onTap: () => Navigator.pop(sheet, _Recovery.backup),
              ),
              if (!item.sent && message.senderId != vault.owner && state != _RemoteCopy.available)
                NChatSettingsAction(
                  label: loc.ncmRequestResend,
                  icon: AppIcons.repeat,
                  onTap: () => Navigator.pop(sheet, _Recovery.resend),
                ),
              AppButton.text(
                label: loc.ncCancel,
                expand: true,
                onPressed: () => Navigator.pop(sheet),
              ),
            ],
          );
        },
      ),
    );
    if (action == null || !active()) return false;
    try {
      switch (action) {
        case _Recovery.download:
          final task = NChatDownloads.instance.task(item.room, message);
          final file = await task.start();
          if (file == null) {
            if (active()) AppNotification.error(task.expired ? loc.ncmExpired : loc.nstoreRecoverFailed);
            return true;
          }
        case _Recovery.backup:
          try {
            await ChatBackup.instance.restoreMedia(vault.owner, item.id);
          } on BackupFailure catch (error) {
            if (active()) {
              final needsAccount = error.issue == BackupIssue.auth || error.issue == BackupIssue.locked;
              AppNotification.error(
                backupFailureText(loc, error),
                actionLabel: needsAccount ? loc.nbTitle : null,
                onAction: !needsAccount ? null : () {
                  if (active() && context.mounted) {
                    NChatRoutes.push<void>(context, const ChatBackupPage());
                  }
                },
              );
            }
            return true;
          } on Exception catch (error) {
            if (active()) AppNotification.error(backupFailureText(loc, error));
            return true;
          }
        case _Recovery.resend:
          await MediaCoordinator.instance.requestResend(vault.owner, item.room, message);
          if (active()) AppNotification.success(loc.ncmResendRequested);
          return false;
      }
      if (!active()) return true;
      final local = await vault.find(item.room, item.id);
      if (active()) {
        if (local == null) {
          AppNotification.error(loc.nstoreRecoverFailed);
        } else {
          AppNotification.success(loc.nstoreRecovered);
        }
      }
    } on NovaMemberException catch (error) {
      if (active()) AppNotification.error(novaErrorText(loc, error, fallback: loc.nstoreRecoverFailed));
    }
    return true;
  }
}
