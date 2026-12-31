import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/nchat/settings/navigation/setting_anchor.dart';
import 'package:kumaanime/features/nchat/settings/widgets/preference.dart' show applySettings;
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';

class AndroidNChatAccessibilityPage extends StatefulWidget {
  const AndroidNChatAccessibilityPage({super.key});

  @override
  State<AndroidNChatAccessibilityPage> createState() =>
      _AndroidNChatAccessibilityPageState();
}

class _AndroidNChatAccessibilityPageState
    extends State<AndroidNChatAccessibilityPage> {
  static const double _contrastMin = 0.5;
  static const double _contrastMax = 1.5;
  static const double _contrastDefault = 1.0;

  final NChatPrefsService _service = NChatPrefsService.instance;

  NChatDisplayPrefs _prefs = const NChatDisplayPrefs();
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    if (!_loading) setState(() => _loading = true);
    var failed = false;
    try {
      if (!_service.isLoaded) await _service.load();
      failed = !_service.isLoaded;
    } catch (err) {
      failed = true;
      Logs.messages.log('[NCHAT] accessibility prefs load failed: $err');
    }
    if (!mounted) return;
    setState(() {
      _prefs = _service.prefs;
      _failed = failed;
      _loading = false;
    });
  }

  void _notifyFailure() {
    AppNotification.error(AppLocalizations.of(context).nchatAccountSaveFailed);
  }

  Future<void> _apply(NChatDisplayPrefs next) async {
    setState(() => _prefs = next);
    final ok = await _service.save(next);
    if (!mounted) return;
    if (ok || _prefs != next) return;
    setState(() => _prefs = _service.prefs);
    _notifyFailure();
  }

  void _resetContrast() {
    if (_prefs.contrast == _contrastDefault) return;
    _apply(_prefs.copyWith(contrast: _contrastDefault));
  }

  final _settings = NChatSettings.instance;
  late final _speedChanges = Listenable.merge([
    _settings.changes('disableAnimations'),
    _settings.changes('motionPercent'),
  ]);

  Future<void> _set(String key, Object value) async {
    if (!await _settings.update({key: value}) && mounted) _notifyFailure();
  }

  Future<void> _speed(AppLocalizations l) async {
    final percent = NumberFormat.percentPattern(l.localeName);
    final value = await AppBottomSheet.choose<int>(
      context,
      title: l.ahSpeed,
      choices: {
        for (final n in const [50, 75, 100, 125, 150])
          n: percent.format(n / 100),
      },
      selected: _settings.number('motionPercent'),
    );
    if (value != null && mounted) await _set('motionPercent', value);
  }

  String _roleColorLabel(NChatRoleColorMode mode, AppLocalizations loc) {
    switch (mode) {
      case NChatRoleColorMode.inName:
        return loc.ncRoleColorsInName;
      case NChatRoleColorMode.besideName:
        return loc.ncRoleColorsBeside;
      case NChatRoleColorMode.hidden:
        return loc.ncRoleColorsHidden;
    }
  }

  String _officialLabel(NChatOfficialStyle style, AppLocalizations loc) {
    switch (style) {
      case NChatOfficialStyle.normal:
        return loc.ncOfficialDefault;
      case NChatOfficialStyle.noTextColor:
        return loc.ncOfficialNoText;
      case NChatOfficialStyle.noBackground:
        return loc.ncOfficialNoBackground;
      case NChatOfficialStyle.noStyling:
        return loc.ncOfficialNoStyling;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    context.select<AppProvider, int>((app) => app.appearanceRevision);
    final app = context.read<AppProvider>();
    final labels = accessibilityLabels(loc);
    final system = View.of(context).platformDispatcher.accessibilityFeatures;
    if (_loading || _failed) {
      return Scaffold(
        appBar: FluentAppBar(title: loc.ahPerformanceAccessibility),
        body: SafeArea(
          child: _loading
              ? const Center(child: AppLoading())
              : AndroidStateView.error(onAction: _bootstrap),
        ),
      );
    }
    Widget toggle(
      String id, {
      bool? value,
      ValueChanged<bool>? change,
      bool forced = false,
    }) {
      Widget tile() => SwitchListTile.adaptive(
        title: Text(labels[id]!, style: AppTypography.body),
        subtitle: forced
            ? Text(loc.ahSystem, style: AppTypography.caption)
            : null,
        value: forced || (value ?? _settings.flag(id)),
        onChanged: forced ? null : change ?? (v) => _set(id, v),
      );
      return SettingsAnchor(
        id: id,
        child: value != null || forced
            ? tile()
            : ListenableBuilder(
                listenable: _settings.changes(id),
                builder: (_, _) => tile(),
              ),
      );
    }

    return HubScaffold(
      title: loc.ahPerformanceAccessibility,
      children: [
        const SettingsAnchor(id: 'performanceMode', child: _PerformanceModes()),
        HubSection(
          title: loc.apAnimation,
          footer: loc.apReduceMotionDesc,
          children: [
            toggle(
              'reduceMotion',
              value: _prefs.reduceChatMotion,
              forced: system.disableAnimations,
              change: (v) => _apply(_prefs.copyWith(reduceChatMotion: v)),
            ),
            toggle('disableAnimations', forced: system.disableAnimations),
            SettingsAnchor(
              id: 'motionPercent',
              child: ListenableBuilder(
                listenable: _speedChanges,
                builder: (context, _) {
                  final reduced = _prefs.reduceChatMotion ||
                      system.disableAnimations ||
                      _settings.flag('disableAnimations');
                  return HubRow(
                    icon: AppIcons.timer01,
                    title: loc.ahSpeed,
                    detail: reduced
                        ? loc.audioFxOff
                        : NumberFormat.percentPattern(loc.localeName)
                              .format(_settings.number('motionPercent') / 100),
                    onTap: reduced ? null : () => _speed(loc),
                  );
                },
              ),
            ),
            toggle('haptics'),
          ],
        ),
        HubSection(
          title: loc.ahReading,
          footer: loc.ahReader,
          children: [
            toggle('largeText'),
            toggle('boldText', forced: system.boldText),
            toggle('highContrast', forced: system.highContrast),
            toggle('reduceTransparency'),
            toggle('disableBlur'),
            toggle('simplifiedChat'),
          ],
        ),
        HubSection(
          title: loc.epCustomization,
          children: [
            toggle('disableAvatarAnimation'),
            toggle('disableProfileEffects'),
            toggle('disableSeasonal'),
            toggle(
              'styles',
              value: _prefs.displayNameStyles,
              change: (v) => _apply(_prefs.copyWith(displayNameStyles: v)),
            ),
          ],
          footer: loc.ncDisplayNameStylesHelp,
        ),
        SettingsAnchor(
          id: 'themeColor',
          child: HubSection(
            title: loc.ncThemeColor,
            footer: loc.ncThemeColorHelp,
            children: [_themeColorRow(loc, app)],
          ),
        ),
        SettingsAnchor(id: 'contrast', child: _contrastCard(loc)),
        SettingsAnchor(
          id: 'roleColors',
          child: HubSection(
            title: loc.ncRoleColors,
            footer: loc.ncRoleColorsHelp,
            action: TextButton(
              onPressed: () => openNovaPolicy(context, 'guidelines'),
              child: Text(loc.ncLearnMore),
            ),
            children: _roleColors(loc),
          ),
        ),
        SettingsAnchor(
          id: 'official',
          child: HubSection(
            title: loc.ncOfficialMessages,
            footer: loc.ncOfficialHelp,
            children: _official(loc),
          ),
        ),
      ],
    );
  }

  String _accentThemeLabel(String id, AppLocalizations loc) {
    switch (id) {
      case 'blue':
        return loc.ncThemeColorBlue;
      case 'purple':
        return loc.ncThemeColorPurple;
      case 'rose':
        return loc.ncThemeColorRose;
      case 'amber':
        return loc.ncThemeColorAmber;
      default:
        return loc.ncThemeColorTeal;
    }
  }

  Widget _themeColorRow(AppLocalizations loc, AppProvider appProvider) {
    final selected =
        appProvider.dynamicColors ||
            currentUserSettings?.accentColorValue != null
        ? ''
        : currentUserSettings?.accentTheme ??
              (appProvider.preset == ThemePreset.nova ? 'teal' : '');
    return NChatColorSwatchRow(
      selectedId: selected,
      onSelected: (id) {
        if (selected == id) return;
        appProvider.applyAccentTheme(id);
      },
      options: [
        for (final id in nchatAccentThemeIds)
          NChatColorSwatch(
            id: id,
            color: AppTokens.isDark
                ? nchatAccentThemes[id]!.dark
                : nchatAccentThemes[id]!.light,
            label: _accentThemeLabel(id, loc),
          ),
      ],
    );
  }

  List<Widget> _roleColors(AppLocalizations loc) {
    return [
      for (final mode in NChatRoleColorMode.values)
        AppRadioTile(
          label: _roleColorLabel(mode, loc),
          selected: _prefs.roleColors == mode,
          onTap: () {
            if (_prefs.roleColors == mode) return;
            _apply(_prefs.copyWith(roleColors: mode));
          },
        ),
    ];
  }

  List<Widget> _official(AppLocalizations loc) {
    return [
      for (final style in NChatOfficialStyle.values)
        AppRadioTile(
          label: _officialLabel(style, loc),
          selected: _prefs.officialStyle == style,
          onTap: () {
            if (_prefs.officialStyle == style) return;
            _apply(_prefs.copyWith(officialStyle: style));
          },
        ),
    ];
  }

  Widget _contrastCard(AppLocalizations loc) {
    final percent = NumberFormat.percentPattern(loc.localeName);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: AppSliderCard(
        title: loc.ncContrast,
        chipLabel: loc.ncBeta,
        formatValue: percent.format,
        value: _prefs.contrast,
        min: _contrastMin,
        max: _contrastMax,
        onChanged: (value) => _apply(_prefs.copyWith(contrast: value)),
        onReset: _resetContrast,
        resetLabel: loc.ncResetDefault,
      ),
    );
  }
}

class _PerformanceModes extends StatelessWidget {
  const _PerformanceModes();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final settings = NChatSettings.instance;
    const key = 'performanceMode';
    String label(NChatTier tier) => switch (tier) {
      NChatTier.lite => loc.ahLite,
      NChatTier.balanced => loc.ahBalanced,
      NChatTier.high => loc.nstoreHigh,
    };
    return ListenableBuilder(
      listenable: settings.changes(key),
      builder: (context, _) {
        final selected = settings.text(key);
        Widget option(String id, String title, String description) => AppRadioTile(
          label: title,
          description: description,
          selected: selected == id,
          onTap: () {
            if (settings.text(key) != id) applySettings(context, {key: id});
          },
        );
        return HubSection(
          title: loc.ahPerformanceMode,
          footer: loc.ahPerformanceDevice,
          children: [
            if (selected == 'automatic')
              ValueListenableBuilder(
                valueListenable: NChatPerformance.tier,
                builder: (_, tier, _) => option(
                  'automatic',
                  loc.nsAuto,
                  '${loc.ahPerformanceAuto}\n${loc.ahPerformanceActive(label(tier))}',
                ),
              )
            else
              option('automatic', loc.nsAuto, loc.ahPerformanceAuto),
            for (final tier in NChatTier.values)
              option(tier.name, label(tier), switch (tier) {
                NChatTier.lite => loc.ahLiteHelp,
                NChatTier.balanced => loc.ahBalancedHelp,
                NChatTier.high => loc.ahHighHelp,
              }),
          ],
        );
      },
    );
  }
}
