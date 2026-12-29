import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

class SettingsRows extends StatelessWidget {
  const SettingsRows({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    this.indent = 52,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  final double indent;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final line = 1 / MediaQuery.devicePixelRatioOf(context);
    return Padding(
      padding: margin,
      child: Material(
        color: palette.layer,
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i != 0)
                Divider(
                  height: line,
                  thickness: line,
                  indent: indent,
                  color: palette.hairline,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.tone,
    this.detail,
    this.onTap,
    this.trailing,
    this.selected = false,
    this.profile = false,
    this.toggle = false,
  });

  final String title;
  final Object? icon;
  final Widget? leading;
  final Color? tone;
  final String? detail;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool selected;
  final bool profile;
  final bool toggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final label = profile ? colors.typography.subtitle : colors.typography.body;
    final fill = tone ?? colors.accent;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final arrow = AppIcon(
      rtl ? AppIcons.arrowLeft01 : AppIcons.arrowRight01,
      size: 18,
      color: colors.textSub,
    );
    return Semantics(
      button: onTap == null || toggle ? null : true,
      selected: selected ? true : null,
      child: Ink(
        color: selected ? colors.accentSoft : null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                children: [
                  if (leading != null || icon != null) ...[
                    ExcludeSemantics(
                      child:
                          leading ??
                          Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: fill,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.sm,
                              ),
                            ),
                            child: AppIcon(
                              icon!,
                              size: 18,
                              color: AppColors.foreground(fill),
                            ),
                          ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                  ],
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: profile ? AppSpacing.md : AppSpacing.sm,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: label.copyWith(
                              color: selected ? colors.accent : colors.text,
                              fontWeight: selected || profile
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (detail != null && detail!.isNotEmpty)
                            Text(detail!, style: colors.typography.caption),
                        ],
                      ),
                    ),
                  ),
                  if (trailing != null || onTap != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    trailing ?? ExcludeSemantics(child: arrow),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.detail,
    this.icon,
    this.tone,
  });

  final String title;
  final String? detail;
  final Object? icon;
  final Color? tone;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return MergeSemantics(
      child: SettingsRow(
        icon: icon,
        tone: tone,
        title: title,
        detail: detail,
        toggle: true,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        trailing: SizedBox.square(
          dimension: AppSpacing.touchTarget,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Switch.adaptive(
              value: value,
              activeTrackColor: colors.accent,
              activeThumbColor: colors.onAccent,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    );
  }
}
