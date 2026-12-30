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
  const _PackageSummary(this.size, {this.local = false});
  final int size;
  final bool local;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: AppSpacing.sm,
        children: [
          Text(local ? l._fileSize : l.updateSize, style: type.bodySub),
          Text(l._bytes(size), style: type.bodyStrong),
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
            _PackageSummary(info.size, local: true),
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
