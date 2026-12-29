import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class HubSection extends StatelessWidget {
  const HubSection({
    super.key,
    required this.title,
    required this.children,
    this.action,
    this.footer,
  });
  final String title;
  final List<Widget> children;
  final Widget? action;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return NovaSection(
      title: title,
      action: action,
      footer: footer == null
          ? null
          : Text(footer!, style: colors.typography.caption),
      child: FluentTileGroup(margin: EdgeInsets.zero, children: children),
    );
  }
}

class HubRow extends StatelessWidget {
  const HubRow({
    super.key,
    required this.title,
    required this.icon,
    this.detail,
    this.onTap,
    this.danger = false,
    this.attention,
    this.trailing,
    this.query = '',
  });
  final String title, query;
  final Object icon;
  final String? detail, attention;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final matched = query.trim().isEmpty
        ? null
        : RegExp(
            query.trim().split(RegExp(r'\s+')).map(RegExp.escape).join('|'),
            caseSensitive: false,
          );
    Widget label(String value, TextStyle style) {
      if (matched == null) return Text(value, style: style);
      final children = <InlineSpan>[];
      value.splitMapJoin(
        matched,
        onMatch: (match) {
          children.add(
            TextSpan(
              text: match[0],
              style: style.copyWith(
                fontWeight: FontWeight.bold,
                color: colors.accent,
                backgroundColor: colors.accentSoft,
              ),
            ),
          );
          return '';
        },
        onNonMatch: (part) {
          children.add(TextSpan(text: part));
          return '';
        },
      );
      return Text.rich(TextSpan(children: children), style: style);
    }

    return FluentTile(
      title: title,
      icon: icon,
      iconColor: danger ? colors.danger : colors.textSub,
      onTap: onTap,
      titleBuilder: (_) => label(
        title,
        colors.typography.body.copyWith(
          color: danger ? colors.danger : colors.text,
        ),
      ),
      supporting: detail?.isNotEmpty == true || attention != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (detail?.isNotEmpty == true)
                  label(detail!, colors.typography.caption),
                if (attention != null)
                  Text(
                    attention!,
                    style: colors.typography.caption.copyWith(
                      color: colors.danger,
                    ),
                  ),
              ],
            )
          : null,
      trailing:
          trailing ??
          (onTap == null
              ? null
              : AppIcon(
                  Directionality.of(context) == TextDirection.rtl
                      ? NovaIcons.chevronLeft
                      : NovaIcons.chevronRight,
                  color: colors.muted,
                  size: AppIconSize.sm,
                )),
    );
  }
}

class HubScaffold extends StatelessWidget {
  const HubScaffold({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.busy = false,
  });
  final String title;
  final List<Widget> children, actions;
  final bool busy;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.appColors.background,
    appBar: FluentAppBar(title: title, actions: actions),
    body: SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NChatTokens.maxComposerWidth,
          ),
          child: Column(
            children: [
              if (busy) const LinearProgressIndicator(),
              Expanded(
                child: AbsorbPointer(
                  absorbing: busy,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.gutter(
                        MediaQuery.sizeOf(context).width,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...children,
                        const SizedBox(height: AppSpacing.xxxl),
                      ],
                    ),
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
