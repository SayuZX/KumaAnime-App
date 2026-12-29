import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

/// The pill is visual; its entire 48-point slot remains interactive.
class InboxFilters extends StatelessWidget {
  const InboxFilters({
    super.key,
    required this.selected,
    required this.unread,
    required this.onSelected,
    required this.folders,
    required this.folderId,
    required this.onFolder,
    this.counts = const {},
    this.hidden = const {},
  });

  final NChatInboxFilter selected;
  final int unread;
  final ValueChanged<NChatInboxFilter> onSelected;
  final List<NChatFolder> folders;
  final String? folderId;
  final ValueChanged<String>? onFolder;
  final Map<String, int> counts;
  final Set<String> hidden;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final height = (scale.scale(13) * 1.4 + AppSpacing.xxl).clamp(
      AppSpacing.touchTarget,
      double.infinity,
    );
    return SizedBox(
      height: height,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: AppSpacing.sm,
          children: [
            for (final filter in NChatInboxFilter.values)
              if (!hidden.contains('filter:${filter.name}'))
                _Filter(
                  key: ValueKey(filter),
                  label: filter.label(loc),
                  count: filter == NChatInboxFilter.all
                      ? 0
                      : filter == NChatInboxFilter.unread
                      ? unread
                      : counts[filter.name] ?? 0,
                  active: folderId == null && selected == filter,
                  onTap: () => onSelected(filter),
                ),
            for (final folder in folders)
              _Filter(
                key: ValueKey(folder.id),
                label: folder.emoji.isEmpty
                    ? folder.name
                    : '${folder.emoji} ${folder.name}',
                count: counts[folder.id] ?? 0,
                active: folderId == folder.id,
                onTap: () => onFolder!(folder.id),
              ),
          ],
        ),
      ),
    );
  }
}

class _Filter extends StatefulWidget {
  const _Filter({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.count = 0,
  });
  final String label;
  final bool active;
  final int count;
  final VoidCallback onTap;

  @override
  State<_Filter> createState() => _FilterState();
}

class _FilterState extends State<_Filter> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _reveal();
  }

  @override
  void didUpdateWidget(_Filter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      Scrollable.of(context).position.ensureVisible(
        context.findRenderObject()!,
        alignment: .5,
        duration:
            NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppAnimations.normal,
        curve: AppAnimations.curve,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final count = widget.count;
    final label = widget.label;
    final palette = context.appColors;
    final motion =
        !NChatTokens.reduceMotion && !MediaQuery.disableAnimationsOf(context);
    return Semantics(
      selected: active,
      child: Center(
        child: TextButton(
          style: TextButton.styleFrom(
            backgroundColor: active ? palette.accentSoft : palette.layerAlt,
            foregroundColor: active ? palette.accent : palette.textSub,
            minimumSize: const Size(AppSpacing.touchTarget, 30),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            shape: const StadiumBorder(),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.padded,
            animationDuration: motion ? AppAnimations.fast : Duration.zero,
            textStyle: palette.typography.bodySub.copyWith(
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          onPressed: widget.onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .75,
            ),
            child: Text(
              count > 0 ? '$label ($count)' : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }
}

class InboxArchiveLink extends StatelessWidget {
  const InboxArchiveLink({
    super.key,
    required this.onTap,
    required this.unread,
  });
  final VoidCallback onTap;
  final int unread;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return AppPressable(
      color: palette.background,
      borderRadius: BorderRadius.zero,
      enableScale: false,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Row(
          children: [
            SizedBox.square(
              dimension: AppSpacing.touchTarget,
              child: Center(
                child: AppIcon(
                  AppIcons.archive,
                  size: AppIconSize.lg,
                  color: palette.textSub,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                AppLocalizations.of(context).ncArchived,
                style: palette.typography.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (unread > 0) ...[
              const SizedBox(width: AppSpacing.sm),
              Text(
                '$unread',
                style: palette.typography.bodyStrong.copyWith(
                  color: palette.accent,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
