import 'dart:async';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaSettingsCard;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/controllers/settings.dart';
import '../settings/security/device_protection.dart';
import '../settings/storage/controls.dart';
import '../settings/storage/downloads.dart';
import '../settings/storage/media_policy.dart';
import 'account.dart';
import 'archive.dart';
import 'codec.dart';
import 'controller.dart';
import 'drive.dart';
import 'policy.dart';

export 'controller.dart' show ChatBackup;
export 'drive.dart' show BackupFailure, BackupIssue;

part 'key_dialog.dart';
part 'widgets.dart';

String backupFailureText(AppLocalizations loc, Object error) => switch (error) {
  ScreenCaptureActive _ => loc.ntNativeCaptureBlocked,
  BackupFailure failure => switch (failure.issue) {
    BackupIssue.auth => loc.nbAuth,
    BackupIssue.connection => loc.nbNetworkError,
    BackupIssue.corrupt => loc.nbCorrupt,
    BackupIssue.locked => loc.nbInvalid,
    BackupIssue.quota => loc.nbQuota,
    BackupIssue.storage => loc.nbDeviceSpace,
    BackupIssue.account => loc.nstoreAccount,
    BackupIssue.paused => loc.nstorePaused,
    BackupIssue.conditions => loc.nbLimited,
    BackupIssue.missing => loc.nbMissing,
    BackupIssue.unsupported => loc.nbUnavailable,
    BackupIssue.busy => loc.nbChecking,
  },
  GoogleSignInException _ => loc.nbAuth,
  FileSystemException e when e.osError?.errorCode == 28 => loc.nbDeviceSpace,
  FormatException _ => loc.nbCorrupt,
  SocketException _ || HttpException _ || TimeoutException _ => loc.nbNetworkError,
  _ => novaErrorText(loc, error, fallback: loc.nbUnavailable),
};

class ChatBackupPage extends StatefulWidget {
  const ChatBackupPage({super.key, this.restore = false, this.owner});
  final bool restore;
  final String? owner;

  @override
  State<ChatBackupPage> createState() => _ChatBackupPageState();
}

class _ChatBackupPageState extends State<ChatBackupPage> {
  final _service = ChatBackup.instance;
  late final _owner = widget.owner ?? storageOwner;
  AppLocalizations get loc => AppLocalizations.of(context);
  bool get _active =>
      mounted &&
      _owner != null &&
      _owner == storageOwner &&
      _service.owner == _owner;

  @override
  void initState() {
    super.initState();
    final uid = _owner;
    if (uid != null &&
        uid == storageOwner &&
        BackupAccount.supported &&
        !_service.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && storageOwner == uid) _service.refresh(uid);
      });
    }
  }

  Future<void> _key({bool show = false}) async {
    final account = _service.account;
    if (account == null || !_active || _service.busy) return;
    final l = loc;
    final guard = DeviceProtection.instance;
    final enter = _service.locked;
    try {
      if (show && !await guard.verify(l.ahVerifyDevice)) {
        if (_active) AppNotification.error(l.ahVerifyDeviceError);
        return;
      }
      final value = enter
          ? null
          : (show ? await account.recovery() : await BackupKey.generate());
      if (!_active || _service.account?.id != account.id || (show && value == null))
        return;
      final confirmed = await guard.sensitive(() async {
        if (!_active || _service.account?.id != account.id) return null;
        ModalRoute<dynamic>? route;
        final result = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (overlay) {
            route = ModalRoute.of(overlay);
            return _KeyDialog(account: account, value: value, reveal: show);
          },
        );
        await route?.completed;
        return result;
      }, captureMessage: l.ntNativeCaptureBlocked);
      if (!_active ||
          confirmed == null ||
          show ||
          _service.account?.id != account.id ||
          _service.busy)
        return;
      await _service.unlock(account.owner, confirmed);
    } on Exception catch (error) {
      if (_active) AppNotification.error(backupFailureText(l, error));
    }
  }

  Future<void> _start() async {
    if (!_service.hasKey || _service.locked) {
      await _key();
      if (_service.failure != null) return;
    }
    if (!_active || _service.locked || !_service.hasKey) return;
    await _service.transfer(_owner!);
  }

  Future<void> _delete([BackupVersion? version]) async {
    final account = _service.account;
    if (!_active || account == null) return;
    final l = loc;
    final all = version == null;
    final confirmed = await AppDialog.confirm(
      context,
      title: all ? l.nbDeleteAll : l.nbDelete,
      body: all
          ? l.nbDeleteAllHint
          : '${_date(context, version.date)}\n${l.nbDeleteHint}',
      confirmLabel: l.ncDelete,
      cancelLabel: l.ncCancel,
      danger: true,
    );
    if (_active && confirmed && _service.account?.id == account.id)
      await _service.remove(_owner!, version: version);
  }

  Future<void> _disconnect() async {
    final account = _service.account;
    if (!_active || account == null) return;
    final l = loc;
    final confirmed = await AppDialog.confirm(
      context,
      title: l.nbDisconnect,
      body: l.nbDisconnectHint,
      confirmLabel: l.nbDisconnect,
      cancelLabel: l.ncCancel,
      danger: true,
    );
    if (_active && confirmed && _service.account?.id == account.id)
      await _service.disconnect(_owner!);
  }

  Future<void> _configure(BackupPolicy policy) async {
    if (!_active || _service.busy) return;
    if (policy.frequency != _service.policy.frequency &&
        policy.due(null, DateTime.now()) &&
        (!_service.hasKey || _service.locked)) {
      await _key();
      if (!_active || _service.locked || !_service.hasKey) return;
    }
    await _service.configure(_owner!, policy);
  }

  @override
  Widget build(BuildContext context) {
    final uid = _owner;
    final l = loc;
    final restore = widget.restore;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: restore ? l.nbRestoreTitle : l.nbTitle),
      body: ListenableBuilder(
        listenable: Listenable.merge([_service, NChatSettings.instance]),
        builder: (context, _) {
          if (uid == null || uid != storageOwner)
            return Center(child: Text(l.nstoreAccount));
          if (!BackupAccount.supported)
            return Center(child: Text(l.nbUnavailable));
          if (_service.owner != uid) return const Center(child: AppLoading());
          final account = _service.account;
          final busy = _service.busy;
          final latest = _service.history.firstOrNull;
          final reconnect = account?.needsConsent == true;
          final unlocked = !_service.locked && !reconnect;
          final idle = !busy && !_service.pending;
          return UsageBody(
            children: [
              if (restore) ...[
                Text(l.nbRestoreHint, style: context.appColors.typography.body),
                const SizedBox(height: AppSpacing.lg),
              ],
              NovaSettingsCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AppIcon(
                          AppIcons.cloudServer,
                          color: context.appColors.accent,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(
                            'Google Drive',
                            style: context.appColors.typography.subtitle,
                          ),
                        ),
                        if (account != null)
                          AppIconButton(
                            icon: AppIcons.refresh,
                            tooltip: l.cbRefresh,
                            onPressed: busy
                                ? null
                                : () => _service.refresh(uid),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (account == null)
                      Text(
                        l.nbIntro,
                        style: context.appColors.typography.bodySub,
                      )
                    else ...[
                      Text(
                        account.email,
                        style: context.appColors.typography.bodyStrong,
                      ),
                      if (!restore && unlocked && !busy) ...[
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          l.nbLast,
                          style: context.appColors.typography.bodySub,
                        ),
                        Text(
                          latest == null
                              ? l.nbEmpty
                              : _date(context, latest.date),
                          style: context.appColors.typography.bodyStrong,
                        ),
                      ],
                    ],
                    if (_service.failure case final error?) ...[
                      const SizedBox(height: AppSpacing.md),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          backupFailureText(l, error),
                          style: context.appColors.typography.body.copyWith(
                            color: context.appColors.danger,
                          ),
                        ),
                      ),
                    ],
                    _Progress(service: _service),
                    const SizedBox(height: AppSpacing.md),
                    if (account == null || reconnect)
                      AppButton.primary(
                        label: l.nbConnect,
                        expand: true,
                        onPressed: busy ? null : () => _service.connect(uid),
                      )
                    else if (!unlocked)
                      AppButton.primary(
                        label: l.nbUnlock,
                        expand: true,
                        onPressed: busy ? null : _key,
                      )
                    else if (_service.pending && !busy)
                      AppButton.primary(
                        label: l.nstoreResume,
                        expand: true,
                        onPressed: () => _service.resume(uid),
                      )
                    else if (!restore &&
                        !busy &&
                        _service.policy.frequency != BackupFrequency.never)
                      AppButton.primary(
                        label: l.nbNow,
                        expand: true,
                        onPressed: _start,
                      )
                    else if (restore && latest == null && !busy)
                      Text(
                        l.nbEmpty,
                        style: context.appColors.typography.bodySub,
                      ),
                  ],
                ),
              ),
              if (account != null && unlocked && latest != null && restore)
                _VersionDetails(
                  version: latest,
                  onRestore: idle
                      ? () => _service.transfer(uid, target: latest.head.id)
                      : null,
                ),
              if (restore)
                UsageSection(l.nbRestoreTitle, [
                  if (_service.progress.value.stage == BackupStage.restored &&
                      !busy)
                    NChatSettingsAction(
                      label: l.cbContinue,
                      onTap: () => Navigator.maybePop(context),
                    )
                  else ...[
                    NChatSettingsAction(
                      label: l.nbLater,
                      onTap: () => Navigator.maybePop(context),
                    ),
                    if (!busy)
                      NChatSettingsAction(
                        label: l.nbSkip,
                        onTap: () async {
                          try {
                            await _service.skip(uid);
                          } on Exception catch (error) {
                            if (_active)
                              AppNotification.error(
                                backupFailureText(l, error),
                              );
                          }
                          if (context.mounted) Navigator.maybePop(context);
                        },
                      ),
                  ],
                ]),
              if (restore &&
                  _service.progress.value.stage != BackupStage.restored)
                Text(
                  l.setupRestoreLater,
                  style: context.appColors.typography.bodySub,
                ),
              if (account != null) ...[
                UsageSection(l.nbAccount, [
                  if (_service.estimate case final size? when !restore)
                    NChatSettingsRow(
                      label: l.nbEstimate,
                      value: formatTraffic(context, size),
                    ),
                  if (!busy && unlocked)
                    NChatSettingsRow(
                      label: l.nbAvailable,
                      value: _service.available == null
                          ? l.nbUnlimited
                          : formatTraffic(context, _service.available!),
                    ),
                  if (!reconnect)
                    NChatSettingsAction(
                      label: l.nbSwitch,
                      icon: AppIcons.userSwitch,
                      onTap: busy ? null : () => _service.connect(uid),
                    ),
                  if (!restore)
                    NChatSettingsAction(
                      label: l.nbDisconnect,
                      destructive: true,
                      onTap: busy ? null : _disconnect,
                    ),
                ], note: l.nbIntro),
                if (!restore && unlocked)
                  BackupOptions(
                    policy: _service.policy,
                    onChanged: busy ? null : _configure,
                  ),
                if (!restore && (!reconnect || _service.hasKey))
                  UsageSection(l.nbEncryption, [
                    NChatSettingsAction(
                      icon: AppIcons.lock,
                      label: _service.locked
                          ? l.nbUnlock
                          : _service.hasKey
                          ? l.nbShow
                          : l.nbKey,
                      onTap: busy
                          ? null
                          : () => _key(show: !_service.locked && _service.hasKey),
                    ),
                  ], note: l.nbProtected),
                if (unlocked && latest != null)
                  UsageSection(l.nbHistory, [
                    for (final version in _service.history)
                      NChatSettingsRow(
                        label: _date(context, version.date),
                        value: formatTraffic(context, version.size),
                        onTap: busy ? null : () => _details(version),
                      ),
                  ]),
                if (!restore && _service.hasData)
                  UsageSection(l.nbManage, [
                    if (latest != null && unlocked)
                      NChatSettingsAction(
                        label: l.nbRestore,
                        icon: AppIcons.download01,
                        onTap: idle ? () => _details(latest) : null,
                      ),
                    NChatSettingsAction(
                      label: l.nbDeleteAll,
                      destructive: true,
                      onTap: busy ? null : _delete,
                    ),
                  ]),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _details(BackupVersion version) async {
    final action = await AppBottomSheet.show<bool>(
      context,
      title: loc.nbHistory,
      child: Builder(
        builder: (sheet) => _VersionDetails(
          version: version,
          onRestore: _service.pending ? null : () => Navigator.pop(sheet, true),
          onDelete: widget.restore ? null : () => Navigator.pop(sheet, false),
        ),
      ),
    );
    if (!_active || action == null || !_service.history.contains(version)) return;
    if (action) {
      await _service.transfer(_owner!, target: version.head.id);
    } else {
      await _delete(version);
    }
  }
}
