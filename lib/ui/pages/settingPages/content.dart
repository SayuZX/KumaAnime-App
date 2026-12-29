import 'package:intl/intl.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class ContentSetting extends StatelessWidget {
  const ContentSetting({
    super.key,
    this.embedded = false,
    this.android = false,
  });
  final bool embedded;
  final bool android;

  static const _genres = [
    'Action',
    'Adventure',
    'Comedy',
    'Drama',
    'Ecchi',
    'Fantasy',
    'Horror',
    'Romance',
    'Sci-Fi',
    'Slice of Life',
    'Sports',
    'Supernatural',
  ];

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    context.select<AppProvider, int>((app) => app.appearanceRevision);
    final app = context.read<AppProvider>();
    final save = app.updateAppearance;
    final s = currentUserSettings;
    final blocked = s?.blockedGenres ?? const <String>[];
    final percent = NumberFormat.percentPattern(l.localeName);
    const margin = EdgeInsets.symmetric(horizontal: AppSpacing.lg);
    return SettingsDetail(
      title: l.novaSettingsPersonalization,
      embedded: embedded,
      children: [
        FluentOverline(l.uiVisualCustomization),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.translate,
              tone: colors.sky,
              title: l.uiPreferNativeTitles,
              value: s?.nativeTitle ?? false,
              onChanged: (v) => save(SettingsModal(nativeTitle: v)),
            ),
            if (!android)
              SettingsSwitch(
                icon: AppIcons.layers01,
                tone: colors.iris,
                title: l.apLiquidNavbar,
                detail: l.apLiquidNavbarDesc,
                value: !(s?.useOldNavbar ?? false),
                onChanged: (v) => save(SettingsModal(useOldNavbar: !v)),
              ),
            SettingsSwitch(
              icon: AppIcons.image02,
              tone: colors.peach,
              title: l.apBlurHero,
              value: s?.heroBlur ?? true,
              onChanged: (v) => save(SettingsModal(heroBlur: v)),
            ),
          ],
        ),
        FluentOverline(l.apAnimeListLayout),
        FluentSegmented<String>(
          margin: margin,
          values: const ['grid', 'list', 'compact'],
          selected: s?.listLayout ?? 'grid',
          labelOf: (v) => switch (v) {
            'list' => l.layoutList,
            'compact' => l.layoutCompact,
            _ => l.layoutGrid,
          },
          onChanged: (v) => save(SettingsModal(listLayout: v)),
        ),
        FluentOverline(l.apCardSize),
        FluentSegmented<double>(
          margin: margin,
          values: const [.9, 1, 1.15],
          selected: s?.cardScale ?? 1,
          labelOf: (v) => v < 1
              ? l.sizeSmall
              : v > 1
              ? l.sizeLarge
              : l.sizeMedium,
          onChanged: (v) => save(SettingsModal(cardScale: v)),
        ),
        if (android) ...[
          FluentOverline('${l.filmTitle} · ${l.layoutGrid}'),
          FluentSegmented<int>(
            margin: margin,
            values: const [2, 3, 4],
            selected: s?.filmGridColumns ?? 2,
            labelOf: (v) =>
                '$v · ${v == 2
                    ? l.sizeLarge
                    : v == 3
                    ? l.sizeMedium
                    : l.sizeSmall}',
            onChanged: (v) => save(SettingsModal(filmGridColumns: v)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: AppSliderCard(
              title: '${l.filmTitle} · ${l.apCardSize}',
              value: s?.filmGridScale ?? 1,
              min: .7,
              max: 1.4,
              formatValue: percent.format,
              resetLabel: l.ncResetDefault,
              onChanged: (v) => save(SettingsModal(filmGridScale: v)),
              onReset: () => save(SettingsModal(filmGridScale: 1)),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: AppSliderCard(
            title: l.uiNavbarTransparency,
            value: s?.navbarTranslucency ?? 1,
            min: 0,
            max: 1,
            formatValue: percent.format,
            resetLabel: l.ncResetDefault,
            onChanged: (v) => save(SettingsModal(navbarTranslucency: v)),
            onReset: () => save(SettingsModal(navbarTranslucency: 1)),
          ),
        ),
        FluentOverline(l.genresFilters),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.viewOffSlash,
              tone: colors.danger,
              title: l.ctShowAdultContent,
              detail: l.ctRequiresAgeVerification,
              value: s?.showAdultContent ?? false,
              onChanged: (enabled) async {
                if (enabled &&
                    !await AppDialog.confirm(
                      context,
                      title: l.ctAgeVerification,
                      body: l.ctAgeVerificationBody,
                      confirmLabel: l.ctIAm18Plus,
                      cancelLabel: l.ctCancel,
                    ))
                  return;
                if (context.mounted)
                  await save(SettingsModal(showAdultContent: enabled));
              },
            ),
          ],
        ),
        FluentOverline(l.ctBlockedGenres),
        Padding(
          padding: margin,
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final genre in _genres)
                FluentChip(
                  label: genre,
                  selected: blocked.contains(genre),
                  icon: blocked.contains(genre) ? AppIcons.cancelCircle : null,
                  onTap: () {
                    final next = List<String>.of(blocked);
                    if (!next.remove(genre)) next.add(genre);
                    save(SettingsModal(blockedGenres: next));
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        resetCategoryButton(context, l.ctResetContent, () async {
          if (!await saveSettings(SettingsModal(), reset: const [
            'showAdultContent',
            'blockedGenres',
          ])) return;
          app.justRefresh();
          if (context.mounted)
            AppNotification.success(l.ctContentSettingsReset);
        }),
      ],
    );
  }
}
