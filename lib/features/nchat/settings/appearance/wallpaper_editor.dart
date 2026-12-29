import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import 'appearance_config.dart';
import 'appearance_draft.dart';
import 'appearance_look.dart';
import 'editor_controls.dart';
import 'gallery.dart';
import 'selection_sheets.dart';
import 'wallpaper.dart';

class WallpaperEditor extends StatefulWidget {
  const WallpaperEditor({
    super.key,
    required this.draft,
    required this.dark,
    required this.onDark,
    required this.onApply,
    required this.onReset,
  });
  final AppearanceDraft draft;
  final bool dark;
  final ValueChanged<bool> onDark;
  final ValueChanged<bool> onApply;
  final VoidCallback onReset;

  @override
  State<WallpaperEditor> createState() => _WallpaperEditorState();
}

class _WallpaperEditorState extends State<WallpaperEditor> {
  bool _busy = false;
  AppearanceDraft get draft => widget.draft;
  String _key(String key) => AppearanceConfig.wallKey(widget.dark, key);

  Future<void> _choose(String id) async {
    final loc = AppLocalizations.of(context);
    final key = _key('wallpaper');
    final dark = widget.dark;
    switch (id) {
      case 'gallery':
        setState(() => _busy = true);
        try {
          final bytes = await GalleryWallpaper.pick(
            compact: NChatLook.of(context).dataSaver,
          );
          if (mounted && bytes != null && draft.ownerMatches)
            draft.useGallery(dark, bytes);
        } on PlatformException {
          AppNotification.error(loc.naPhotoError);
        } on FileSystemException {
          AppNotification.error(loc.naPhotoError);
        } on FormatException {
          AppNotification.error(loc.naPhotoError);
        } on UnsupportedError {
          AppNotification.error(loc.naPhotoError);
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      case 'anime':
        final url = await AppBottomSheet.show<String>(
          context,
          title: loc.naAnime,
          scrollable: false,
          child: const AnimeWallpaperPicker(),
        );
        if (mounted && url != null) draft.edit({key: id, _key('art'): url});
      default:
        draft.change(key, id);
    }
  }

  Widget _thumbnail(String id, String label, NChatLook look) {
    final selected = id == draft.get<String>(_key('wallpaper'));
    final emptyArt = id == 'anime' && draft.get<String>(_key('art')).isEmpty;
    final emptyFile =
        id == 'gallery' &&
        draft.image(widget.dark) == null &&
        draft.get<String>(draft.galleryKey(widget.dark)).isEmpty;
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: NChatTokens.wallpaperThumbnail,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: _busy ? null : () => _choose(id),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: selected ? .95 : 1,
                  duration: look.duration,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: SizedBox.square(
                      dimension: NChatTokens.wallpaperThumbnail,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (emptyFile || emptyArt)
                            ColoredBox(
                              color: look.surface,
                              child: Center(
                                child: AppIcon(
                                  emptyFile
                                      ? AppIcons.image01
                                      : AppIcons.sparkles,
                                  color: look.accent,
                                ),
                              ),
                            )
                          else
                            WallpaperSurface(
                              id: id,
                              look: look,
                              gallery: draft.image(widget.dark),
                            ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(
                                color: selected
                                    ? look.accent
                                    : look.colors.strokeStrong,
                                width: selected ? 2 : 1,
                              ),
                            ),
                          ),
                          if (selected)
                            Align(
                              alignment: AlignmentDirectional.topEnd,
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.sm),
                                child: CircleAvatar(
                                  radius: AppSpacing.md,
                                  backgroundColor: look.accent,
                                  child: AppIcon(
                                    AppIcons.tick02,
                                    size: AppIconSize.sm,
                                    color: look.colors.onAccent,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  label,
                  style: context.appColors.typography.bodySub,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controls = EditorControls(context, draft);
    final loc = controls.loc;
    final look = NChatLook.of(context);
    final active = draft.get<String>(_key('wallpaper'));
    final labels = {
      'dots': loc.naNova,
      'none': loc.naNone,
      'gallery': loc.naGallery,
      'solid': loc.naSolid,
      'gradient': loc.naGradient,
      'abstract': loc.naAbstract,
      'anime': loc.naAnime,
      'nature': loc.naNature,
      'minimal': loc.naMinimal,
      'dynamic': loc.naDynamic,
      'seasonal': loc.naSeasonal,
      'waves': loc.naWaves,
      'sakura': loc.naBlossom,
      'grid': loc.naGrid,
      'glow': loc.naGlow,
    };
    final gradient = const {
      'gradient',
      'abstract',
      'nature',
      'minimal',
      'dynamic',
      'seasonal',
    }.contains(active);
    final pattern = !const {
      'gradient',
      'solid',
      'gallery',
      'anime',
      'nature',
      'none',
    }.contains(active);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        controls.group(loc.naWallpaper, [
          NChatSettingsToggle(
            label: loc.naSeparate,
            value: draft.separate,
            onChanged: (v) {
              widget.onDark(false);
              draft.change('separate', v);
            },
          ),
          if (draft.separate)
            Padding(
              padding: AppSpacing.cardInsets,
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(loc.naLight)),
                  ButtonSegment(value: true, label: Text(loc.naDark)),
                ],
                selected: {widget.dark},
                onSelectionChanged: (v) => widget.onDark(v.single),
                showSelectedIcon: false,
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          Padding(
            padding: AppSpacing.cardInsets,
            child: Wrap(
              alignment: WrapAlignment.spaceEvenly,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.md,
              children: [
                for (final e in labels.entries)
                  _thumbnail(e.key, e.value, look),
              ],
            ),
          ),
          if (active == 'gallery')
            Padding(
              padding: AppSpacing.cardInsets,
              child: Text(
                loc.naLocalImage,
                style: context.appColors.typography.bodySub,
              ),
            ),
        ]),
        if (active != 'none')
          controls.group(loc.naAdjust, [
            if (active == 'solid' || gradient)
              controls.color(
                _key('start'),
                loc.naStart,
                gradient ? look.colors.accentSoft : look.background,
              ),
            if (gradient) ...[
              controls.color(
                _key('end'),
                loc.naEnd,
                look.colors.tint(
                  active == 'nature' ? look.colors.success : look.colors.iris,
                ),
              ),
              controls.slider(_key('direction'), loc.naDirection),
            ],
            if (pattern)
              controls.slider(_key('pattern'), loc.naPattern, percent: true),
            controls.slider(_key('zoom'), loc.naZoom, percent: true),
            if (active == 'anime' ||
                active == 'gallery' ||
                draft.get<int>(_key('zoom')) > 100) ...[
              controls.slider(_key('x'), loc.naHorizontal),
              controls.slider(_key('y'), loc.naVertical),
            ],
            if (!look.noBlur) controls.slider(_key('blur'), loc.naBlur),
            controls.slider(
              _key('brightness'),
              loc.naBrightness,
              percent: true,
            ),
            controls.slider(_key('dim'), loc.naDim, percent: true),
            controls.slider(
              _key('saturation'),
              loc.naSaturation,
              percent: true,
            ),
            if (look.animationIntensity > 0)
              controls.toggle(_key('parallax'), loc.naParallax),
          ]),
        controls.group(loc.naApply, [
          NChatSettingsRow(
            icon: AppIcons.userMultiple,
            label: loc.naAll,
            onTap: () => widget.onApply(true),
          ),
          NChatSettingsRow(
            icon: AppIcons.checkList,
            label: loc.naSelected,
            onTap: () => widget.onApply(false),
          ),
          NChatSettingsRow(
            icon: AppIcons.refresh,
            label: loc.naResetWallpaper,
            destructive: true,
            onTap: widget.onReset,
          ),
        ]),
      ],
    );
  }
}
