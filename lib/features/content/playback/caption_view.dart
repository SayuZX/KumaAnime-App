import 'package:kumaanime/core/design_system/design_system.dart' show NovaCard;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/player/controls/player_chrome_frame.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleFontResolver.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleText.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitleChoices.dart';
import 'package:material_ui/material_ui.dart';

import '../browse/presentation.dart' show openSource;
import 'captions.dart';

class CaptionLayer extends StatelessWidget {
  const CaptionLayer(
    this.captions, {
    super.key,
    required this.pip,
    this.controlsVisible = false,
  });
  final CatalogCaptions captions;
  final bool pip;
  final bool controlsVisible;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: ListenableBuilder(
        listenable: Listenable.merge([captions, captions.current]),
        builder: (context, _) {
          final lines = captions.current.value;
          if (lines.isEmpty) return const SizedBox.shrink();
          final grouped = <SubtitleAlignment, List<Subtitle>>{};
          for (final line in lines) {
            (grouped[line.alignment] ??= []).add(line);
          }
          final insets = MediaQuery.paddingOf(context);
          return SafeArea(
            child: LayoutBuilder(
              builder: (context, box) {
                final clearance = controlsVisible
                    ? PlayerChromeLayout.captionClearance(box.biggest, insets)
                    : 0.0;
                final margin = pip
                    ? AppSpacing.xs
                    : captions.style.bottomMargin.clamp(
                        clearance.clamp(0.0, box.maxHeight * .4),
                        box.maxHeight * .4,
                      );
                final compact = PlayerChromeLayout.isCompact(
                  box.biggest,
                  insets,
                );
                final center = (box.maxHeight + insets.bottom - insets.top) / 2;
                final lineSpace =
                    box.maxHeight - margin - center - (compact ? 28 : 34);
                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: pip ? AppSpacing.xs : AppSpacing.lg,
                    vertical: margin,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final group in grouped.entries)
                        Align(
                          alignment: Alignment(
                            (group.key.index % 3 - 1).toDouble(),
                            (1 - group.key.index ~/ 3).toDouble(),
                          ),
                          child: ConstrainedBox(
                            constraints: controlsVisible && group.key.index < 3
                                ? BoxConstraints(
                                    maxHeight: lineSpace.clamp(
                                      16.0,
                                      double.infinity,
                                    ),
                                  )
                                : const BoxConstraints(),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SizedBox(
                                width: box.maxWidth * .92,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final line in group.value)
                                      _CaptionText(
                                        style: pip
                                            ? captions.style.copyWith(
                                                fontSize: 12,
                                              )
                                            : captions.style,
                                        text: line.dialogue,
                                        embedded: line.style,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    ),
  );
}

class _CaptionText extends StatelessWidget {
  const _CaptionText({required this.style, required this.text, this.embedded});
  final SubtitleSettings style;
  final String text;
  final SubtitleStyle? embedded;
  @override
  Widget build(BuildContext context) {
    final inline = style.useEmbeddedStyles ? embedded : null;
    final family = SubtitleFontResolver.resolve(
      inline?.fontFamily ?? style.fontFamily,
    );
    final color = inline?.primaryColor != null
        ? Color(inline!.primaryColor!)
        : style.textColor;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: SubtitleText(
        text: text,
        style: TextStyle(
          fontFamily: family,
          fontFamilyFallback: SubtitleFontResolver.fallbacks(family),
          fontSize: style.fontSize,
          color: color.withValues(alpha: style.opacity),
          fontWeight: (inline?.bold ?? style.bold)
              ? FontWeight.bold
              : FontWeight.w500,
          fontStyle: inline?.italic == true
              ? FontStyle.italic
              : FontStyle.normal,
          decoration: inline?.underline == true
              ? TextDecoration.underline
              : TextDecoration.none,
        ),
        strokeColor: inline?.outlineColor != null
            ? Color(inline!.outlineColor!)
            : style.strokeColor,
        strokeWidth: style.strokeWidth,
        enableShadows: style.enableShadows,
        backgroundColor: style.backgroundColor,
        backgroundTransparency: style.backgroundTransparency,
      ),
    );
  }
}

class CaptionSheet extends StatelessWidget {
  const CaptionSheet(this.captions, {super.key});
  final CatalogCaptions captions;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: captions,
    builder: (context, _) {
      final l = AppLocalizations.of(context);
      final colors = context.appColors;
      final s = captions.style;
      final update = captions.update;
      Widget label(String title) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Text(title, style: colors.typography.bodyStrong),
      );
      Widget slider(
        String title,
        double value,
        double min,
        double max,
        int divisions,
        ValueChanged<double> onChanged, {
        String? unit,
      }) {
        final reading =
            unit ??
            value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: label(title)),
                Text(reading, style: colors.typography.caption),
              ],
            ),
            Semantics(
              label: title,
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                label: reading,
                onChanged: onChanged,
              ),
            ),
          ],
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NovaCard(
            child: SwitchListTile(
              title: Text(l.nvpOverride, style: colors.typography.bodyStrong),
              subtitle: Text(
                captions.localStyle ? l.nvpOverrideOn : l.nvpOverrideOff,
                style: colors.typography.caption,
              ),
              value: captions.localStyle,
              onChanged: captions.setOverride,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (captions.tracks.length <= 1)
            Text(l.subSelectorUnavailable, style: colors.typography.bodySub),
          for (final track in captions.tracks)
            AppSheetOption(
              label: track.label,
              selected: captions.selected == track.id,
              icon: AppIcons.closedCaption,
              trailing: captions.busy && track.id == captions.selected
                  ? const AppLoading(size: 18)
                  : null,
              onTap: () => captions.select(track),
            ),
          if (captions.credit case final String credit when credit.isNotEmpty)
            SelectableText(credit, style: colors.typography.caption),
          if (captions.creditUrl case final String url when url.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => openSource(context, url),
                child: Text(l.cbSource),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          NovaCard(
            color: Colors.black,
            seasonal: false,
            padding: AppSpacing.cardInsets,
            child: Center(
              child: _CaptionText(style: s, text: l.subSample1),
            ),
          ),
          slider(
            l.nvpSync,
            s.offset,
            -5,
            5,
            100,
            (v) => update(s.copyWith(offset: v)),
            unit: '${s.offset > 0 ? '+' : ''}${s.offset.toStringAsFixed(1)} s',
          ),
          Text(l.nvpSyncHelp, style: colors.typography.caption),
          slider(
            l.subFontSize,
            s.fontSize,
            12,
            36,
            24,
            (v) => update(s.copyWith(fontSize: v)),
          ),
          slider(
            l.subBottomMargin,
            s.bottomMargin,
            0,
            100,
            50,
            (v) => update(s.copyWith(bottomMargin: v)),
          ),
          slider(
            l.subBackgroundOpacity,
            s.backgroundTransparency,
            0,
            1,
            20,
            (v) => update(s.copyWith(backgroundTransparency: v)),
            unit: '${(s.backgroundTransparency * 100).round()}%',
          ),
          slider(
            l.subStrokeWidth,
            s.strokeWidth,
            0,
            6,
            12,
            (v) => update(s.copyWith(strokeWidth: v)),
          ),
          label(l.subFontFamily),
          SubtitleFonts(
            fonts: SubtitleFontResolver.bundled.toList(),
            selected: s.fontFamily,
            onSelected: (v) => update(s.copyWith(fontFamily: v)),
          ),
          label(l.subSettingsTextColor),
          SubtitleColors(
            colors: const [
              Colors.white,
              Colors.yellow,
              Colors.cyan,
              Colors.greenAccent,
              Colors.redAccent,
              Colors.pinkAccent,
            ],
            selected: s.textColor,
            onSelected: (v) => update(s.copyWith(textColor: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.subBold),
            value: s.bold,
            onChanged: (v) => update(s.copyWith(bold: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.subShadows),
            value: s.enableShadows,
            onChanged: (v) => update(s.copyWith(enableShadows: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.subEmbeddedStyles),
            subtitle: Text(l.subEmbeddedStylesBody),
            value: s.useEmbeddedStyles,
            onChanged: (v) => update(s.copyWith(useEmbeddedStyles: v)),
          ),
        ],
      );
    },
  );
}
