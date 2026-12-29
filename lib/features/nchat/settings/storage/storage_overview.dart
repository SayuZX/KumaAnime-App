part of 'storage_page.dart';

const _figures = [FontFeature.tabularFigures()];

extension _CacheLabel on CacheCategory {
  String title(AppLocalizations l) => switch (this) {
    CacheCategory.images => l.nstoreImages,
    CacheCategory.videos => l.nstoreVideos,
    CacheCategory.audio => l.nstoreAudio,
    CacheCategory.voice => l.nstoreVoice,
    CacheCategory.documents => l.nstoreDocuments,
    CacheCategory.stickers => l.nstoreStickers,
    CacheCategory.thumbnails => l.nstoreThumbnails,
    CacheCategory.temporary => l.nstoreTemp,
    CacheCategory.wallpapers => l.nstoreWallpapers,
    CacheCategory.database => l.nstoreDatabase,
  };

  Color color(AppColors colors) => switch (this) {
    CacheCategory.images => colors.sky,
    CacheCategory.videos => colors.iris,
    CacheCategory.audio => colors.peach,
    CacheCategory.voice => colors.success,
    CacheCategory.documents => colors.accent,
    CacheCategory.stickers => colors.warning,
    CacheCategory.thumbnails => colors.accentBorder,
    CacheCategory.temporary => colors.danger,
    CacheCategory.wallpapers => colors.textSub,
    CacheCategory.database => colors.strokeStrong,
  };
}

extension _OriginalLabel on OriginalKind {
  String title(AppLocalizations l) => category?.title(l) ?? l.nstoreFiles;
  Color color(AppColors colors) => category?.color(colors) ?? colors.secondary;
}

class _StorageSummary extends StatelessWidget {
  const _StorageSummary({required this.report, required this.removable});
  final StorageReport report;
  final int removable;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final text = colors.typography;
    final name =
        report.names[report.room] ??
        (report.room == null ? loc.nstoreTotalStorage : loc.nstoreChatStorage);
    final available = report.available;
    final totals = {...report.bytes};
    final originals = report.originals;
    if (originals != null) {
      totals[CacheCategory.temporary] =
          (totals[CacheCategory.temporary] ?? 0) + originals.stagingBytes;
      for (final entry in originals.bytes.entries) {
        final category = entry.key.category;
        if (category != null) {
          totals[category] = (totals[category] ?? 0) + entry.value;
        }
      }
    }
    final categories = [
      for (final c in CacheCategory.values)
        if ((totals[c] ?? 0) > 0) (totals[c]!, c.color(colors), c.title(loc)),
      if (originals?.bytes[OriginalKind.files] case final other?)
        (other, OriginalKind.files.color(colors), loc.nstoreFiles),
    ];
    return AppSurface(
      border: false,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name,
            style: text.bodyStrong,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            children: [
              Text(
                formatTraffic(context, report.total),
                style: text.display.copyWith(
                  fontSize: 30,
                  fontFeatures: _figures,
                ),
              ),
              Text(loc.nstoreUsedLabel, style: text.bodySub),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          NovaStorageIndicator(
            parts: [
              for (final (bytes, color, _) in categories) (bytes, color),
            ],
          ),
          if (categories.length == 1) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              '100% · ${categories.single.$3}',
              style: text.caption.copyWith(fontFeatures: _figures),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowSpacing: AppSpacing.sm,
            spacing: AppSpacing.lg,
            children: [
              _StorageMetric(
                label: loc.nstoreRemovableLabel,
                value: formatTraffic(context, removable),
                color: removable > 0 ? colors.success : colors.textSub,
              ),
              if (available != null)
                _StorageMetric(
                  label: loc.nstoreAvailableLabel,
                  value: formatTraffic(context, available),
                  color: colors.text,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StorageMetric extends StatelessWidget {
  const _StorageMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = context.appColors.typography;
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySub),
          Text(
            value,
            style: text.bodyStrong.copyWith(
              color: color,
              fontFeatures: _figures,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.amount,
    required this.color,
    this.removable,
    this.selected,
    this.onTap,
  });

  static const textInset = AppSpacing.lg + AppSpacing.itemLoose + AppSpacing.md;
  final String label;
  final int amount;
  final Color color;
  final int? removable;
  final bool? selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = colors.typography;
    final selectable = selected != null;
    final size = formatTraffic(context, amount);
    final sizeStyle = text.body.copyWith(
      color: selected == true ? colors.accent : colors.textSub,
      fontWeight: FontWeight.w500,
      fontFeatures: _figures,
    );
    return MergeSemantics(
      child: Material(
        color: selected == true ? colors.selected : Colors.transparent,
        animationDuration: NovaMotion.duration(context, NovaMotion.press),
        child: InkWell(
          onTap: onTap,
          canRequestFocus: false,
          excludeFromSemantics: true,
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.touchTarget,
            ),
            padding: EdgeInsetsDirectional.only(
              start: AppSpacing.lg,
              end: selectable ? 0 : AppSpacing.lg,
            ),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                  ),
                  child: const SizedBox.square(dimension: AppSpacing.itemLoose),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label, style: text.body),
                                if (removable != null && removable! < amount)
                                  Text(
                                    AppLocalizations.of(context).nstoreReclaim(
                                      formatTraffic(context, removable!),
                                    ),
                                    style: text.caption.copyWith(
                                      fontFeatures: _figures,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: constraints.maxWidth * .48,
                            ),
                            child: Text(
                              size,
                              textAlign: TextAlign.end,
                              style: sizeStyle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (selectable)
                  SizedBox.square(
                    dimension: AppSpacing.touchTarget,
                    child: Checkbox(
                      value: selected!,
                      onChanged: onTap == null ? null : (_) => onTap!(),
                      activeColor: colors.accent,
                      checkColor: colors.onAccent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppSpacing.xs),
                      ),
                      side: BorderSide(
                        width: 1.5,
                        color: onTap == null ? colors.disabled : colors.textSub,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CleanupAction extends StatelessWidget {
  const _CleanupAction({
    required this.label,
    required this.bytes,
    required this.onTap,
    required this.busy,
    this.primary = false,
  });

  final String label;
  final int bytes;
  final bool primary;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final enabled = onTap != null && bytes > 0;
    final ink = !enabled
        ? (busy ? colors.textSub : colors.disabled)
        : primary
        ? colors.onAccent
        : colors.danger;
    final style = colors.typography.bodyStrong.copyWith(color: ink);
    return Semantics(
      liveRegion: primary,
      button: true,
      enabled: enabled,
      child: AppPressable(
        excludeFromSemantics: true,
        onTap: enabled ? onTap : null,
        enabled: enabled,
        transparentSurface: !primary,
        color: primary ? colors.accent : Colors.transparent,
        disabledColor: primary ? colors.layer : null,
        constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            if (busy && ModalRoute.isCurrentOf(context) == true) ...[
              AppLoading(size: AppIconSize.inline, color: colors.textSub),
              const SizedBox(width: AppSpacing.sm),
            ],
            Expanded(
              child: OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                spacing: AppSpacing.md,
                overflowSpacing: AppSpacing.xs,
                children: [
                  Text(label, style: style),
                  Text(
                    formatTraffic(context, bytes),
                    style: style.copyWith(fontFeatures: _figures),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _CleanupResult { cancelled, completed, failed }

Future<_CleanupResult> _confirmFiles(
  BuildContext context,
  StorageReport report,
  Iterable<CacheFile> files,
  Future<int> Function(List<CacheFile>) remove,
) async {
  final loc = AppLocalizations.of(context);
  final manager = NChatDownloads.instance;
  final owner = storageOwner;
  final plan = StorageCleanup(files, manager.active);
  if (plan.total == 0) {
    AppNotification.info(loc.nstoreSkipped);
    return _CleanupResult.completed;
  }
  final approved = await AppBottomSheet.show<bool>(
    context,
    child: ListenableBuilder(
      listenable: manager,
      builder: (sheet, _) {
        if (!context.mounted || owner != storageOwner) {
          return NovaFeedback(message: loc.nstoreAccount);
        }
        final colors = sheet.appColors;
        void finish(bool approved) {
          if (ModalRoute.isCurrentOf(sheet) == true) {
            Navigator.pop(sheet, approved);
          }
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                loc.nstoreConfirm(formatTraffic(sheet, plan.total)),
                style: colors.typography.title.copyWith(fontFeatures: _figures),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              report.room == null
                  ? loc.nstoreClearAccount
                  : loc.nstoreClearRoom,
              style: colors.typography.body,
            ),
            const SizedBox(height: AppSpacing.md),
            for (final c in CacheCategory.values)
              if (plan.bytes[c] case final amount?)
                _CategoryTile(
                  label: c.title(loc),
                  color: c.color(colors),
                  amount: amount,
                ),
            const SizedBox(height: AppSpacing.md),
            AppButton.danger(
              expand: true,
              label: loc.nstoreClear,
              onPressed: () => finish(true),
            ),
            const SizedBox(height: AppSpacing.xs),
            AppButton.text(
              expand: true,
              label: loc.ncCancel,
              onPressed: () => finish(false),
            ),
          ],
        );
      },
    ),
  );
  if (approved != true || !context.mounted || owner != storageOwner) {
    return _CleanupResult.cancelled;
  }
  // Refresh even on error: earlier files in the batch may have been removed.
  _CleanupResult failure(Object error) {
    if (context.mounted && owner == storageOwner) {
      AppNotification.error(novaErrorText(loc, error, fallback: loc.nsMediaChangeFailed));
    }
    return _CleanupResult.failed;
  }

  try {
    final freed = await remove(plan.files);
    if (context.mounted && owner == storageOwner) {
      if (freed == 0) {
        AppNotification.info(loc.nstoreSkipped);
      } else {
        AppNotification.success(loc.nstoreFreed(formatTraffic(context, freed)));
      }
    }
    return _CleanupResult.completed;
  } on FileSystemException catch (error) {
    return failure(error);
  } on HiveError catch (error) {
    return failure(error);
  } on PlatformException catch (error) {
    return failure(error);
  }
}
