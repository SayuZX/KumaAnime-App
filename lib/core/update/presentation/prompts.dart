part of 'update_center.dart';

Future<void> showUpdatePrompts(
  BuildContext context, {
  UpdateController? controller,
}) async {
  final updates = controller ?? UpdateController.instance;
  await updates.initialize();
  await updates.check(automatic: true);
  if (!context.mounted) return;
  if (updates.mandatory) {
    await _push<void>(context, UpdateCenterPage(controller: updates));
    return;
  }
  final record = updates.whatsNew;
  if (record != null) {
    await _push<void>(context, _WhatsNew(record));
    if (identical(updates.whatsNew, record)) await updates.markWhatsNewRead();
    return;
  }
  if (!updates.shouldNotify) return;
  final module = updates.core;
  if (module.status != UpdateStatus.available &&
      module.status != UpdateStatus.restartRequired)
    return;
  final channel = updates.preferences.channel;
  final external = updates.externalUpdate;
  final l = AppLocalizations.of(context);
  final type = context.appColors.typography;
  final action = await AppBottomSheet.show<_PromptAction>(
    context,
    child: Builder(
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const NovaMark(size: 52),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(l.updAvailableBadge, style: type.title),
                    ),
                    Text(
                      [
                        l.updateModuleName(module.id),
                        if (module.latestVersion case final version?) version,
                        if (module.downloadSize > 0 && module.fullSize == 0)
                          l._bytes(module.downloadSize),
                      ].join(' · '),
                      style: type.bodySub,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (module.fullApkOnly && module.status == UpdateStatus.available)
            Text(l._noPatch, style: type.bodySub),
          if (module.fullSize > 0) _PackageSummary(module.downloadSize),
          if (module.notes.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              module.notes,
              style: type.body,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            AppButton.subtle(
              expand: true,
              label: l.aiChangelog,
              onPressed: () => Navigator.pop(context, _PromptAction.notes),
            ),
          ] else
            const SizedBox(height: AppSpacing.lg),
          AppButton.primary(
            expand: true,
            label: external != null
                ? l._externalUpdate(external)
                : module.status == UpdateStatus.restartRequired
                ? l.usInstall
                : l._downloadLabel(module),
            onPressed: () => Navigator.pop(context, _PromptAction.update),
          ),
          AppButton.text(
            expand: true,
            label: l.updateLater,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    ),
  );
  if (updates.preferences.channel != channel ||
      updates.externalUpdate != external ||
      updates.core.latestVersion != module.latestVersion)
    return;
  if (action == null) {
    await updates.remindLater();
    return;
  }
  if (!context.mounted) return;
  if (action == _PromptAction.update) {
    if (external != null) {
      await updates.openExternalUpdate();
      return;
    }
    if (module.fullApkOnly && module.status == UpdateStatus.available) {
      unawaited(updates.downloadFullApk());
    } else {
      unawaited(updates.update(module.id));
    }
  }
  await _push<void>(
    context,
    UpdateCenterPage._(
      action == _PromptAction.notes ? _Section.changelog : _Section.overview,
      controller: updates,
    ),
  );
}

enum _PromptAction { update, notes }

class _MandatoryPage extends StatelessWidget {
  const _MandatoryPage(this.updates);
  final UpdateController updates;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final core = updates.core;
    final type = context.appColors.typography;
    return PopScope(
      canPop: false,
      child: _Page(
        title: l.updateRequired,
        back: false,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Text(
              core.mandatoryReason ?? l.updateRequiredReason,
              style: type.subtitle,
            ),
          ),
          if (updates.error case final error? when error != core.error)
            _Failure(l.updateError(error)),
          _ModuleCard(updates, core, summary: true),
          const SizedBox(height: AppSpacing.lg),
          _Group([
            if (updates.canImportPatch) _ImportPatch(updates),
            if (core.status == UpdateStatus.failed) _ClearCache(updates),
            _WifiOnly(updates),
            if (updates.preferences.chargingOnly)
              FluentSwitchTile(
                title: l.updateCharging,
                value: true,
                onChanged: (v) => updates.savePreferences(
                  updates.preferences.copyWith(chargingOnly: v),
                ),
              ),
          ]),
          _Check(updates, primary: false),
          if (core.notes.isNotEmpty) ...[
            _Heading(l.aiChangelog),
            Text(core.notes, style: type.body),
          ],
        ],
      ),
    );
  }
}

class _WhatsNew extends StatelessWidget {
  const _WhatsNew(this.record);
  final UpdateRecord record;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return _Page(
      title: l.updateHighlights,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: NovaMotion.duration(context, NovaMotion.complex),
          curve: AppAnimations.enter,
          builder: (context, value, child) => Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, 12 * (1 - value)),
              child: child,
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: AppSpacing.xxxl),
              const NovaMark(size: 76),
              const SizedBox(height: AppSpacing.lg),
              Text(
                l.updateModuleName(record.id),
                textAlign: TextAlign.center,
                style: type.display,
              ),
              Text(record.version, style: type.subtitle),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l.updateState(record.status),
                style: type.bodyStrong.copyWith(
                  color: context.appColors.success,
                ),
              ),
              const SizedBox(height: AppSpacing.xxxl),
            ],
          ),
        ),
        if (record.notes.isNotEmpty)
          AppCard(
            padding: AppSpacing.cardInsetsRoomy,
            margin: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Text(record.notes, style: type.body.copyWith(height: 1.6)),
          ),
        AppButton.primary(
          label: l.cbContinue,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

List<Widget> _changelog(AppLocalizations l, UpdateController updates) {
  final notes = updates.modules.where((m) => m.notes.isNotEmpty);
  return [
    if (notes.isEmpty)
      _Empty(updates.checking ? l.updChecking : l.updateNoNotes),
    for (final m in notes)
      _Release(
        id: m.id,
        date: m.releaseDate,
        version: m.latestVersion ?? m.installedVersion,
        notes: m.notes,
      ),
    _Check(updates),
  ];
}

List<Widget> _history(AppLocalizations l, UpdateController updates) => [
  if (updates.history.isEmpty) _Empty(l.updateNoHistory),
  for (final record in updates.history)
    _Release(
      id: record.id,
      date: record.date,
      version: record.version,
      notes: record.notes,
      status: record.status,
    ),
];

class _Release extends StatelessWidget {
  const _Release({
    required this.id,
    required this.date,
    required this.version,
    required this.notes,
    this.status,
  });
  final String id, notes;
  final DateTime? date;
  final String? version;
  final UpdateStatus? status;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return AppCard(
      padding: AppSpacing.cardInsets,
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(l.updateModuleName(id), style: type.subtitle),
          ),
          Text(
            [
              ?version,
              if (date != null) _date(context, date!, time: status != null),
              if (status != null) l.updateState(status!),
            ].join(' · '),
            style: type.bodySub,
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(notes, style: type.body),
          ],
        ],
      ),
    );
  }
}
