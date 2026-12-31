import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/profile/nova_banner_editor.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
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

mixin SpaceMediaDraft<T extends StatefulWidget> on State<T> {
  String? avatarDraft;
  String? bannerDraft;
  String get avatar => avatarDraft ?? '';
  String get banner => bannerDraft ?? '';
  bool? editingBanner;

  bool get canEditMedia;

  Future<void> editMedia(bool cover) async {
    if (editingBanner != null || !canEditMedia) return;
    FocusScope.of(context).unfocus();
    setState(() => editingBanner = cover);
    try {
      final result = await NovaBannerEditor.edit(
        context,
        current: cover ? banner : avatar,
        banner: cover,
        canEdit: () => mounted && canEditMedia,
      );
      if (!mounted || !canEditMedia || result == null) return;
      if (cover) {
        bannerDraft = result;
      } else {
        avatarDraft = result;
      }
    } finally {
      if (mounted) setState(() => editingBanner = null);
    }
  }
}

class SpaceEditorLayout extends StatelessWidget {
  const SpaceEditorLayout({
    super.key,
    required this.title,
    required this.name,
    required this.avatar,
    required this.banner,
    required this.saving,
    required this.onEdit,
    required this.children,
    this.accent,
    this.showSave = false,
    this.onSave,
  });

  final String title, name, avatar, banner;
  final Color? accent;
  final bool saving, showSave;
  final ValueChanged<bool>? onEdit;
  final VoidCallback? onSave;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final edit = onEdit;
    return Scaffold(
      backgroundColor: colors.background,
      body: AbsorbPointer(
        absorbing: saving,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            NovaCollapsibleAppBar(
              title: title,
              expandedTitle: title,
              actions: [
                if (showSave)
                  if (saving)
                    const SizedBox.square(
                      dimension: kMinInteractiveDimension,
                      child: Center(child: AppLoading(size: 20)),
                    )
                  else
                    AppIconButton(
                      icon: AppIcons.tick02,
                      size: kMinInteractiveDimension,
                      tooltip: AppLocalizations.of(context).ncSave,
                      onPressed: onSave,
                      color: colors.accent,
                    ),
              ],
            ),
            SliverToBoxAdapter(
              child: NovaSpaceIdentity(
                name: name,
                avatar: avatar,
                banner: banner,
                accent: accent ?? colors.accent,
                onEditBanner: edit == null ? null : () => edit(true),
                onEditAvatar: edit == null ? null : () => edit(false),
              ),
            ),
            SliverLayoutBuilder(
              builder: (context, geometry) {
                final inset = NovaProfileMetrics.inset(
                  context,
                  geometry.crossAxisExtent,
                );
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    AppSpacing.lg,
                    inset,
                    MediaQuery.paddingOf(context).bottom + AppSpacing.xxxl,
                  ),
                  sliver: SliverList.list(children: children),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
