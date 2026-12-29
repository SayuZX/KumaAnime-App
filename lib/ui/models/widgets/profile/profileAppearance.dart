import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

Color profileThemeColor(BuildContext context, int id) {
  final colors = context.appColors;
  if (id <= 1 || id > nchatAccentThemeIds.length) return colors.accent;
  final theme = nchatAccentThemes[nchatAccentThemeIds[id - 1]]!;
  return colors.isDark ? theme.dark : theme.light;
}

Color profileTint(BuildContext context, UserProfile profile) {
  final colors = context.appColors;
  final theme = profileThemeColor(context, profile.themeId);
  final accent = profile.usernameEffect.colorValue;
  return colors.tint(accent == null ? theme : Color.lerp(theme, accent, .42)!);
}

class ProfileDisplayName extends StatelessWidget {
  const ProfileDisplayName({
    super.key,
    required this.profile,
    required this.name,
    this.maxLines = 1,
    this.prominent = false,
  });

  final UserProfile profile;
  final String name;
  final int maxLines;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final accent = profile.usernameEffect.colorValue;
    final type = prominent
        ? colors.typography.display
        : colors.typography.title;
    final base = type.copyWith(
      fontWeight: profile.displayNameStyle == 'bold' ? FontWeight.w800 : null,
      fontFamily: switch (profile.fontStyle) {
        'serif' => 'PlayfairDisplay',
        'mono' => 'monospace',
        _ => null,
      },
      fontFeatures: profile.fontStyle == 'mono'
          ? const [FontFeature.tabularFigures()]
          : null,
      color: accent == null
          ? colors.text
          : Color.lerp(colors.text, accent, .25),
    );
    if (profile.displayNameStyle != 'gradient') {
      return Text(
        name,
        maxLines: maxLines,
        textWidthBasis: TextWidthBasis.longestLine,
        overflow: TextOverflow.ellipsis,
        style: base,
      );
    }
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        colors: [profileThemeColor(context, profile.themeId), base.color!],
      ).createShader(bounds),
      child: Text(
        name,
        maxLines: maxLines,
        textWidthBasis: TextWidthBasis.longestLine,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(color: Colors.white),
      ),
    );
  }
}

class ProfileSocialLinks extends StatelessWidget {
  const ProfileSocialLinks({
    super.key,
    required this.profile,
    this.preview = false,
  });

  final UserProfile profile;
  final bool preview;

  Future<void> _open(BuildContext context, Uri uri) async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: uri.host,
      body: uri.toString(),
      confirmLabel: MaterialLocalizations.of(context).okButtonLabel,
    );
    if (!confirmed || !context.mounted) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // A missing browser and an unhandled URL have the same recovery path.
    }
    AppNotification.error(loc.ncLinkInvalid);
  }

  @override
  Widget build(BuildContext context) {
    final links = profile.visibleSocialLinks;
    if (links.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: [
          for (final link in links)
            if (ProfileLinks.parse(link) case final uri?)
              Tooltip(
                message: link,
                child: FluentChip(
                  icon: AppIcons.link02,
                  label: uri.host,
                  selected: false,
                  onTap: preview ? null : () => _open(context, uri),
                ),
              ),
        ],
      ),
    );
  }
}
