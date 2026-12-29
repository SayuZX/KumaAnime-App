import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart' show NovaMemberException;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/logic/cosmetics.dart';

enum CosmeticPickerKind { frame, tag }

Future<String?> showCosmeticPicker(
  BuildContext context, {
  required String title,
  required List<CosmeticItem> items,
  required String selectedId,
  CosmeticPickerKind kind = CosmeticPickerKind.tag,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 680),
    backgroundColor: Colors.transparent,
    barrierColor: AppTokens.scrim,
    builder: (ctx) => _CosmeticPickerSheet(
      title: title,
      items: items,
      selectedId: selectedId,
      kind: kind,
    ),
  );
}

class _CosmeticPickerSheet extends StatefulWidget {
  final String title;
  final List<CosmeticItem> items;
  final String selectedId;
  final CosmeticPickerKind kind;

  const _CosmeticPickerSheet({
    required this.title,
    required this.items,
    required this.selectedId,
    required this.kind,
  });

  @override
  State<_CosmeticPickerSheet> createState() => _CosmeticPickerSheetState();
}

class _CosmeticPickerSheetState extends State<_CosmeticPickerSheet> {
  static const int _premiumCost = 250;
  late String _preview = widget.selectedId;
  bool _unlocking = false;

  Future<void> _tryUnlock(AppLocalizations loc, CosmeticItem item) async {
    final social = SocialService.instance;
    final owner = social.memberUid;
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.epUnlock,
      body: '${item.emoji} ${item.name}\n${loc.epUnlockCost} $_premiumCost 💎',
      confirmLabel: loc.epUnlock,
    );
    if (!confirmed || !mounted || owner != social.memberUid) return;
    setState(() => _unlocking = true);
    try {
      await social.unlockCosmetic(item.id);
      if (!mounted || owner != social.memberUid) return;
      AppNotification.success(loc.epUnlocked);
      Navigator.of(context).pop(item.id);
    } on Exception catch (error) {
      if (!mounted || owner != social.memberUid) return;
      AppNotification.warning(switch (error) {
        NovaMemberException(message: 'insufficient_orbs') => loc.epNotEnoughOrbs,
        _ => novaErrorText(loc, error, fallback: loc.epApplyFailed),
      });
    } finally {
      if (mounted) setState(() => _unlocking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final height = MediaQuery.sizeOf(context).height * 0.9;
    final item = cosmeticById(widget.items, _preview);

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: palette.sheet,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.xl),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: AppSpacing.sm),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: palette.strokeStrong,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            style: palette.typography.subtitle,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppSwap(
                          child: KeyedSubtree(
                            key: ValueKey(item.id),
                            child: _previewBlock(loc, item),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  sliver: _grid(loc),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: AppButton.primary(
                loading: _unlocking,
                label:
                    (!item.premium ||
                        SocialService.instance.ownsCosmetic(item.id))
                    ? loc.epSave
                    : loc.epUnlock,
                expand: true,
                onPressed: _unlocking
                    ? null
                    : () async {
                        if (!item.premium ||
                            SocialService.instance.ownsCosmetic(item.id)) {
                          Navigator.of(context).pop(item.id);
                        } else {
                          await _tryUnlock(loc, item);
                        }
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewBlock(AppLocalizations loc, CosmeticItem item) {
    return Column(
      children: [
        _previewVisual(item),
        const SizedBox(height: AppSpacing.md),
        Text(item.name, style: AppTypography.bodyStrong.copyWith(fontSize: 17)),
        const SizedBox(height: 2),
        Text(
          (!item.premium || SocialService.instance.ownsCosmetic(item.id))
              ? loc.epPreview
              : '${loc.epUnlockCost} $_premiumCost 💎',
          textAlign: TextAlign.center,
          style: AppTypography.caption,
        ),
      ],
    );
  }

  Widget _previewVisual(CosmeticItem item) {
    switch (widget.kind) {
      case CosmeticPickerKind.frame:
        return FluentAvatar(
          userId: SocialService.instance.uid,
          onProfile: true,
          draftPhoto: true,
          avatar: SocialService.instance.avatar,
          name: SocialService.instance.nickname,
          size: 88,
          frameId: item.id,
        );
      case CosmeticPickerKind.tag:
        return Container(
          width: 108,
          height: 108,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTokens.accentSoft,
            shape: BoxShape.circle,
            border: Border.all(color: AppTokens.accentBorder, width: 2),
          ),
          child: Text(item.emoji, style: const TextStyle(fontSize: 52)),
        );
    }
  }

  Widget _gridVisual(CosmeticItem item) {
    switch (widget.kind) {
      case CosmeticPickerKind.frame:
        return FluentAvatar(
          userId: SocialService.instance.uid,
          onProfile: true,
          draftPhoto: true,
          avatar: SocialService.instance.avatar,
          name: SocialService.instance.nickname,
          size: 40,
          frameId: item.id,
        );
      case CosmeticPickerKind.tag:
        return Text(item.emoji, style: const TextStyle(fontSize: 34));
    }
  }

  Widget _grid(AppLocalizations loc) {
    final captionHeight = MediaQuery.textScalerOf(context).scale(13) * 1.4;
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: captionHeight > 22 ? 188 : 144,
        crossAxisSpacing: AppSpacing.md,
        mainAxisSpacing: AppSpacing.md,
        mainAxisExtent: 72 + captionHeight * 2,
      ),
      itemCount: widget.items.length,
      itemBuilder: (context, index) {
        final item = widget.items[index];
        final selected = item.id == _preview;
        final owned =
            !item.premium || SocialService.instance.ownsCosmetic(item.id);
        return AppAnimatedCard(
          selected: selected,
          selectedBorderColor: AppTokens.accent,
          enabled: !_unlocking,
          onTap: () {
            if (!selected) setState(() => _preview = item.id);
          },
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Column(
                  children: [
                    Expanded(child: Center(child: _gridVisual(item))),
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: AppTypography.caption,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                ),
              ),
              if (!owned || selected)
                PositionedDirectional(
                  top: AppSpacing.sm,
                  end: AppSpacing.sm,
                  child: AppIcon(
                    !owned ? AppIcons.squareLock02 : AppIcons.checkmarkCircle02,
                    size: AppIconSize.sm,
                    semanticLabel: !owned ? loc.epUnlock : null,
                    color: !owned ? AppTokens.text : AppTokens.accent,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
