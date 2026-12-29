import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/design_system/cards/nova_settings_card.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

const double _kRowMinHeight = AppSpacing.touchTarget;
const double _kIconSlot = AppIconSize.xl;
const double _kGutter = AppSpacing.lg;

class NChatText {
  NChatText._();

  static TextStyle get row =>
      AppTypography.body.copyWith(fontSize: 15, height: 1.25);
  static TextStyle get rowLarge => AppTypography.subtitle;
  static TextStyle get value => AppTypography.bodySub.copyWith(
    color: NChatTokens.accent,
    fontFamilyFallback: AppTokens.emojiFallback,
  );
  static TextStyle get groupLabel => AppTypography.bodyStrong;
  static TextStyle get helper => AppTypography.bodySub;
  static TextStyle get title => AppTypography.title;
  static TextStyle get field => AppTypography.body;
}

class NChatSettingsBar extends StatelessWidget implements PreferredSizeWidget {
  const NChatSettingsBar({
    super.key,
    required this.title,
    this.onSave,
    this.busy = false,
    this.showSave = true,
  });

  final String title;
  final VoidCallback? onSave;
  final bool busy;
  final bool showSave;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    return FluentAppBar(
      title: title,
      actions: [
        if (showSave)
          if (busy)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SizedBox.square(
                dimension: 20,
                child: AppLoading(
                  size: AppIconSize.md,
                  color: NChatTokens.accent,
                ),
              ),
            )
          else
            AppIconButton(
              icon: AppIcons.tick02,
              size: kMinInteractiveDimension,
              tooltip: AppLocalizations.of(context).ncSave,
              onPressed: onSave,
              color: NChatTokens.accent,
              tonal: true,
            ),
      ],
    );
  }
}

class NChatSettingsSection extends StatelessWidget {
  const NChatSettingsSection({
    super.key,
    this.label,
    required this.children,
    this.footer,
    this.dividerInset = true,
    this.dividerIndent = _kGutter,
  });

  final String? label;
  final List<Widget> children;
  final String? footer;
  final bool dividerInset;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null && label!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              0,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(label!, style: NChatText.groupLabel),
            ),
          ),
        NovaSettingsCard(
          color: context.appColors.layer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    thickness: .5,
                    color: context.appColors.hairline,
                    indent: dividerInset ? dividerIndent : 0,
                    endIndent: dividerInset ? _kGutter : 0,
                  ),
                children[index],
              ],
            ],
          ),
        ),
        if (footer != null && footer!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.xs,
              0,
            ),
            child: Text(footer!, style: NChatText.helper),
          ),
      ],
    );
  }
}

class NChatSettingsRow extends StatelessWidget {
  const NChatSettingsRow({
    super.key,
    this.icon,
    required this.label,
    this.value,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  final Object? icon;
  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final ink = destructive ? palette.danger : palette.text;
    final title = Text(label, style: NChatText.row.copyWith(color: ink));
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: _kRowMinHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: _kGutter,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              if (icon != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: destructive
                          ? palette.dangerSoft
                          : palette.accentSoft,
                      borderRadius: BorderRadius.circular(AppSpacing.sm),
                    ),
                    child: SizedBox.square(
                      dimension: _kIconSlot,
                      child: AppIcon(
                        icon!,
                        size: 18,
                        color: destructive
                            ? palette.danger
                            : NChatTokens.accent,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: value == null || value!.isEmpty
                    ? title
                    : OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        overflowAlignment: OverflowBarAlignment.start,
                        spacing: AppSpacing.md,
                        children: [
                          title,
                          Text(value!, style: NChatText.value),
                        ],
                      ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.itemLoose),
                trailing!,
              ] else if (onTap != null && !destructive) ...[
                const SizedBox(width: AppSpacing.sm),
                AppIcon(
                  Directionality.of(context) == TextDirection.rtl
                      ? NovaIcons.chevronLeft
                      : NovaIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: palette.textSub,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class NChatSettingsToggle extends StatelessWidget {
  const NChatSettingsToggle({
    super.key,
    this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final Object? icon;
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: NChatSettingsRow(
        icon: icon,
        label: label,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        trailing: Switch.adaptive(
          value: value,
          onChanged: onChanged,
          activeTrackColor: NChatTokens.accent,
          activeThumbColor: NChatTokens.onAccent,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }
}

class NChatSettingsChoice extends StatelessWidget {
  const NChatSettingsChoice({
    super.key,
    required this.label,
    this.description,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? description;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      enabled: onTap != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: _kRowMinHeight),
            padding: const EdgeInsets.symmetric(
              horizontal: _kGutter,
              vertical: AppSpacing.md,
            ),
            child: Row(
              children: [
                _NChatRadio(selected: selected),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: NChatText.rowLarge),
                      if (description != null && description!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text(description!, style: NChatText.helper),
                        ),
                    ],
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

class _NChatRadio extends StatelessWidget {
  const _NChatRadio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.fast;
    return AnimatedContainer(
      duration: duration,
      width: AppIconSize.lg,
      height: AppIconSize.lg,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? NChatTokens.accent : context.appColors.textSub,
          width: 2,
        ),
      ),
      child: Center(
        child: AnimatedScale(
          duration: duration,
          curve: AppAnimations.curve,
          scale: selected ? 1.0 : 0.0,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: NChatTokens.accent,
            ),
          ),
        ),
      ),
    );
  }
}

class NChatSettingsField extends StatelessWidget {
  const NChatSettingsField({
    super.key,
    required this.controller,
    this.hint,
    this.prefix,
    this.onChanged,
    this.enabled = true,
    this.underline = false,
    this.maxLines = 1,
    this.suffix,
  });

  final TextEditingController controller;
  final String? hint;
  final String? prefix;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final bool underline;
  final int maxLines;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final line = underline
        ? UnderlineInputBorder(borderSide: BorderSide(color: palette.stroke))
        : InputBorder.none;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_kGutter, 4, _kGutter, 14),
      child: TextField(
        controller: controller,
        enabled: enabled,
        onChanged: onChanged,
        maxLines: maxLines,
        cursorColor: NChatTokens.accent,
        style: NChatText.field,
        decoration: InputDecoration(
          isDense: true,
          prefixText: prefix,
          prefixStyle: NChatText.field.copyWith(color: palette.textSub),
          suffixIcon: suffix,
          hintText: hint,
          hintStyle: NChatText.helper,
          border: line,
          enabledBorder: line,
          disabledBorder: InputBorder.none,
          focusedBorder: underline
              ? UnderlineInputBorder(
                  borderSide: BorderSide(color: NChatTokens.accent),
                )
              : InputBorder.none,
          contentPadding: EdgeInsets.only(bottom: underline ? 6 : 0),
        ),
      ),
    );
  }
}

class NChatSettingsAction extends StatelessWidget {
  const NChatSettingsAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.destructive = false,
    this.busy = false,
    this.badge,
  });

  final String label;
  final VoidCallback? onTap;
  final Object? icon;
  final bool destructive;
  final bool busy;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final enabled = !busy && onTap != null;
    final hasBadge = badge != null && badge!.isNotEmpty;
    final ink = !enabled && !busy
        ? palette.textSub
        : destructive
        ? palette.danger
        : palette.accent;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: _kRowMinHeight),
            padding: const EdgeInsets.symmetric(
              horizontal: _kGutter,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                if (icon != null || busy) ...[
                  SizedBox.square(
                    dimension: _kIconSlot,
                    child: busy
                        ? Center(
                            child: AppLoading(
                              size: AppIconSize.inline,
                              color: ink,
                            ),
                          )
                        : AppIcon(icon!, size: AppIconSize.nav, color: ink),
                  ),
                  const SizedBox(width: AppSpacing.md),
                ],
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      Text(label, style: NChatText.row.copyWith(color: ink)),
                      if (hasBadge) FluentBadge(label: badge!),
                    ],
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

class NChatSettingsPhoto extends StatelessWidget {
  const NChatSettingsPhoto({
    super.key,
    required this.url,
    required this.name,
    this.size = 56,
    this.userId,
  });

  final String url;
  final String name;
  final double size;
  final String? userId;

  @override
  Widget build(BuildContext context) => FluentAvatar(
    avatar: url,
    name: name,
    size: size,
    userId: userId,
    inChat: true,
  );
}

enum NChatCreateChoice { newMessage, group, channel, community }

class NChatCreateSheet extends StatelessWidget {
  const NChatCreateSheet({super.key});

  static Future<NChatCreateChoice?> show(BuildContext context) {
    return AppBottomSheet.show<NChatCreateChoice>(
      context,
      title: AppLocalizations.of(context).ncNewChat,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: const NChatCreateSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FluentTileGroup(
      margin: EdgeInsets.zero,
      children: [
        _row(
          context,
          AppIcons.edit02,
          loc.ncCreateNewMessage,
          NChatCreateChoice.newMessage,
        ),
        _row(
          context,
          AppIcons.userGroup,
          loc.ncCreateNewGroup,
          NChatCreateChoice.group,
        ),
        _row(
          context,
          AppIcons.megaphone01,
          loc.ncCreateNewChannel,
          NChatCreateChoice.channel,
        ),
        _row(
          context,
          AppIcons.global,
          loc.ncCreateNewCommunity,
          NChatCreateChoice.community,
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    Object icon,
    String label,
    NChatCreateChoice choice,
  ) {
    return FluentTile(
      icon: icon,
      title: label,
      onTap: () => Navigator.of(context).pop(choice),
    );
  }
}
