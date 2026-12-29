import 'package:cached_network_image/cached_network_image.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatViewers.dart';
import 'package:material_ui/material_ui.dart';

String spaceHex(Color color) =>
    (color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0');

Color spaceColor(String hex, Color fallback) {
  final value = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
  return value == null ? fallback : Color(0xff000000 | value);
}

class SpaceColors extends StatelessWidget {
  const SpaceColors({
    super.key,
    required this.selected,
    required this.onChanged,
    this.allowDefault = false,
  });
  final String selected;
  final ValueChanged<String> onChanged;
  final bool allowDefault;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final labels = {
      'teal': loc.ncThemeColorTeal,
      'blue': loc.ncThemeColorBlue,
      'purple': loc.ncThemeColorPurple,
      'rose': loc.ncThemeColorRose,
      'amber': loc.ncThemeColorAmber,
    };
    final options = <NChatColorSwatch>[
      if (allowDefault)
        NChatColorSwatch(
          id: '',
          color: context.appColors.accent,
          label: context.spaceText('App theme', 'Tema aplikasi'),
        ),
      for (final theme in nchatAccentThemes.values)
        for (final color in [theme.light, theme.dark])
          NChatColorSwatch(
            id: spaceHex(color),
            color: color,
            label: '${labels[theme.id]} · #${spaceHex(color)}',
          ),
    ];
    final id = selected.toLowerCase();
    if (!options.any((option) => option.id == id)) {
      options.insert(
        0,
        NChatColorSwatch(
          id: id,
          color: spaceColor(id, context.appColors.accent),
          label: '#$id',
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: NChatColorSwatchRow(
        options: options,
        selectedId: id,
        onSelected: onChanged,
        size: 32,
      ),
    );
  }
}

class SpaceIdentity extends StatelessWidget {
  const SpaceIdentity({
    super.key,
    required this.name,
    required this.avatar,
    required this.banner,
    required this.theme,
    this.heroTag,
  });
  final Object? heroTag;
  final String name;
  final String avatar;
  final String banner;
  final String theme;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final accent = spaceColor(theme, colors.accent);
    final cover = banner.isNotEmpty;
    final photo = NChatSettingsPhoto(url: avatar, name: name, size: 64);
    return RepaintBoundary(
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          if (cover || theme.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: ColoredBox(
                color: colors.tint(accent),
                child: SizedBox(
                  width: double.infinity,
                  height: cover ? 112 : 54,
                  child: cover
                      ? Semantics(
                          button: true,
                          label: AppLocalizations.of(context).clanBanner,
                          child: GestureDetector(
                            onTap: () => NChatImageViewer.open(context, banner),
                            child: CachedNetworkImage(
                              imageUrl: banner,
                              fit: BoxFit.cover,
                              memCacheWidth: 1080,
                              fadeInDuration: Duration.zero,
                              fadeOutDuration: Duration.zero,
                              errorWidget: (_, _, _) => Center(
                                child: AppIcon(
                                  AppIcons.imageNotFound01,
                                  color: colors.textSub,
                                ),
                              ),
                            ),
                          ),
                        )
                      : null,
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(
              top: cover
                  ? 76
                  : theme.isEmpty
                  ? 0
                  : 18,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.background,
                border: Border.all(
                  color: theme.isEmpty ? colors.divider : accent,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Semantics(
                  button: avatar.isNotEmpty,
                  label: name,
                  child: GestureDetector(
                    onTap: avatar.isEmpty
                        ? null
                        : () => NChatImageViewer.open(context, avatar),
                    child: heroTag == null || AppAnimations.disabled(context)
                        ? photo
                        : Hero(tag: heroTag!, child: photo),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
