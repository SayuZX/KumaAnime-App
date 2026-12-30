part of 'update_center.dart';

class _Versions extends StatelessWidget {
  const _Versions(this.current, this.latest, {this.local = false});
  final bool local;
  final String current;
  final String? latest;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      children: [
        for (final (label, value) in [
          (l.updateCurrent, current),
          if (latest != null && latest != current)
            (local ? l._targetVersion : l.updateLatest, latest!),
        ])
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: type.caption),
              Text(value, style: type.bodyStrong),
            ],
          ),
      ],
    );
  }
}

class _PackageSummary extends StatelessWidget {
  const _PackageSummary(this.size, this.fullSize, this.steps);
  final int size, fullSize, steps;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, bytes) in [
            if (steps > 0) (l._patchType(steps), size),
            if (fullSize > 0) (l._fullApk, fullSize),
          ])
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpacing.sm,
              children: [
                Text(label, style: type.bodySub),
                Text(l._bytes(bytes), style: type.bodyStrong),
              ],
            ),
          if (steps > 0 && size > 0 && fullSize > size) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                AppIcon(AppIcons.download01, color: colors.success, size: 18),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    l._savings(fullSize, size),
                    style: type.bodyStrong.copyWith(color: colors.success),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ImportPatch extends StatefulWidget {
  const _ImportPatch(this.updates);
  final UpdateController updates;

  @override
  State<_ImportPatch> createState() => _ImportPatchState();
}

class _ImportPatchState extends State<_ImportPatch> {
  bool picking = false;

  Future<void> _pick() async {
    if (picking) return;
    final updates = widget.updates;
    setState(() => picking = true);
    try {
      final info = await updates.pickLocalPatch();
      if (info == null) return;
      if (mounted && await _confirm(info) == true) {
        await updates.installLocalPatch(info);
      } else {
        await updates.discardLocalPatch();
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<bool?> _confirm(LocalPatchInfo info) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return AppBottomSheet.show<bool>(
      context,
      title: l._localPatch,
      description: 'Nova · ${info.architecture}',
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Versions(info.sourceVersion, info.targetVersion, local: true),
            _PackageSummary(info.size, info.fullSize, info.steps),
            if (info.notes.isNotEmpty) ...[
              _Heading(l.updateHighlights),
              Text(info.notes, style: type.body),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(l._confirmPatch, style: type.bodySub),
            const SizedBox(height: AppSpacing.lg),
            AppButton.primary(
              expand: true,
              label: l._apply,
              onPressed: () => Navigator.pop(context, true),
            ),
            AppButton.text(
              expand: true,
              label: l.dlCancel,
              onPressed: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final updates = widget.updates;
    return FluentTile(
      icon: AppIcons.securityCheck,
      title: l._localPatch,
      description: picking ? l._stageForImport : l._localHint,
      enabled: !picking && !updates.checking && !updates.core._inQueue,
      onTap: _pick,
    );
  }
}
