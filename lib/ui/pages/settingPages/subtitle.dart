import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart' show HiveError;
import 'package:kumaanime/core/data/preferences.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/widgets/player/playerUtils.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleFontResolver.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleText.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitleChoices.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class SubtitleSettingPage extends StatefulWidget {
  const SubtitleSettingPage({
    super.key,
    this.fromWatchPage = false,
    this.android = false,
  });

  final bool fromWatchPage;
  final bool android;

  @override
  State<SubtitleSettingPage> createState() => _SubtitleSettingPageState();
}

class _SubtitleSettingPageState extends State<SubtitleSettingPage> {
  _SubtitleDraft? _draft;
  HiveError? _loadError;
  bool _preview = false;
  int _sample = 0;

  @override
  void initState() {
    super.initState();
    if (widget.fromWatchPage) restoreAppViewport();
    _load();
  }

  Future<void> _load() async {
    if (_loadError != null) setState(() => _loadError = null);
    try {
      final preferences = await UserPreferences.getUserPreferences();
      if (!mounted) return;
      setState(
        () => _draft = _SubtitleDraft(
          preferences.subtitleSettings ?? const SubtitleSettings(),
        ),
      );
    } on HiveError catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  @override
  void dispose() {
    if (!widget.fromWatchPage && _preview) restoreAppViewport();
    _draft?.dispose();
    super.dispose();
  }

  void _togglePreview() {
    setState(() => _preview = !_preview);
    SystemChrome.setPreferredOrientations([
      if (!_preview) DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeRight,
      DeviceOrientation.landscapeLeft,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final draft = _draft;
    final title = loc.subSettingsTitle;
    if (_loadError case final error?) {
      return SettingsDetail(
        title: title,
        children: [NovaErrorState(error: error, onRetry: _load)],
      );
    }
    if (draft == null) {
      return widget.android
          ? SettingsDetail(
              title: title,
              children: const [
                KumaShimmer(
                  child: Column(
                    children: [
                      ShimmerBox(
                        height: 120,
                        margin: EdgeInsets.all(AppSpacing.lg),
                      ),
                      ShimmerBox(
                        height: 200,
                        margin: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Scaffold(
              backgroundColor: context.appColors.background,
              appBar: FluentAppBar(title: title),
              body: const SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: KumaShimmer(child: ShimmerBox(height: 160)),
                ),
              ),
            );
    }
    final samples = [loc.subSample1, loc.subSample2, loc.subSample3];
    final sample = _Sample(
      text: samples[_sample],
      android: widget.android,
      fullscreen: _preview,
    );
    return ChangeNotifierProvider.value(
      value: draft,
      child: PopScope(
        canPop: !_preview,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _preview) _togglePreview();
        },
        child: _preview
            ? _fullscreen(loc, sample, samples.length)
            : _editor(loc, sample),
      ),
    );
  }

  Widget _fullscreen(AppLocalizations loc, Widget sample, int count) =>
      Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            sample,
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            loc.subPreviewMode,
                            style: AppTypography.subtitle.copyWith(
                              color: AppTokens.overlayIcon,
                            ),
                          ),
                        ),
                        AppIconButton(
                          tooltip: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          color: AppTokens.overlayIcon,
                          onPressed: _togglePreview,
                          icon: AppIcons.cancel01,
                        ),
                      ],
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: AppSpacing.sm,
                          children: [
                            for (var i = 0; i < count; i++)
                              FluentChip(
                                label: '${i + 1}',
                                selected: i == _sample,
                                onTap: () => setState(() => _sample = i),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  Widget _editor(AppLocalizations loc, Widget sample) {
    final android = widget.android;
    final stage = Stack(
      children: [
        sample,
        PositionedDirectional(
          top: android ? 4 : 0,
          end: android ? 4 : 0,
          child: AppIconButton(
            icon: AppIcons.maximize01,
            tooltip: loc.subPreviewMode,
            color: android ? Colors.white : AppTokens.overlayIcon,
            size: android ? 44 : AppSpacing.touchTarget,
            onPressed: _togglePreview,
          ),
        ),
      ],
    );
    final sliders = [
      for (final field in _Adjustment.values) _Slider(field, android: android),
    ];
    final choices = _Choices(android: android);
    if (android) {
      return SettingsDetail(
        title: loc.subSettingsTitle,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: stage,
            ),
          ),
          choices,
          ...sliders,
        ],
      );
    }
    final card = AppSurface(color: Colors.black, child: stage);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.subSettingsTitle),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >= 860 && constraints.maxHeight >= 320;
            final limit = wide ? 1120 : 720;
            final gutter = ((constraints.maxWidth - limit) / 2).clamp(
              AppSpacing.gutter(constraints.maxWidth),
              double.infinity,
            );
            final controls = ListView(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
              children: [
                if (!wide) card,
                choices,
                const SizedBox(height: AppSpacing.md),
                FluentTileGroup(margin: EdgeInsets.zero, children: sliders),
              ],
            );
            return Padding(
              padding: EdgeInsets.fromLTRB(gutter, AppSpacing.sm, gutter, 0),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: SingleChildScrollView(child: card)),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(child: controls),
                      ],
                    )
                  : controls,
            );
          },
        ),
      ),
    );
  }
}

class _SubtitleDraft extends ValueNotifier<SubtitleSettings> {
  _SubtitleDraft(SubtitleSettings initial) : _stored = initial, super(initial);
  SubtitleSettings _stored;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void apply(SubtitleSettings next) {
    value = next;
    save();
  }

  Future<void> save() async {
    final next = value;
    if (await UserPreferences.saveUserPreferences(
      UserPreferencesModal(subtitleSettings: next),
    )) {
      _stored = next;
    } else if (!_disposed && identical(next, value)) {
      value = _stored;
      AppNotification.error(noticeStrings().nvpSaveFailed);
    }
  }
}

class _Sample extends StatelessWidget {
  const _Sample({
    required this.text,
    required this.android,
    required this.fullscreen,
  });
  final String text;
  final bool android;
  final bool fullscreen;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<_SubtitleDraft>().value;
    final family = settings.fontFamily ?? 'Rubik';
    final desktop = !android && (Platform.isWindows || Platform.isLinux);
    final subtitle = SubtitleText(
      text: text,
      style: TextStyle(
        fontSize: settings.fontSize * (desktop ? 1.5 : 1),
        fontFamily: android ? SubtitleFontResolver.resolve(family) : family,
        color: settings.textColor.withValues(alpha: settings.opacity),
        fontWeight: settings.bold ? FontWeight.w700 : FontWeight.w500,
        fontFamilyFallback: android
            ? SubtitleFontResolver.fallbacks(family)
            : const ['Poppins'],
      ),
      strokeColor: settings.strokeColor,
      strokeWidth: settings.strokeWidth,
      backgroundColor: settings.backgroundColor,
      backgroundTransparency: settings.backgroundTransparency,
      enableShadows: settings.enableShadows,
    );
    final narrow = android || fullscreen;
    return RepaintBoundary(
      child: Container(
        alignment: Alignment.bottomCenter,
        padding: narrow
            ? EdgeInsets.only(top: 20, bottom: settings.bottomMargin)
            : EdgeInsets.fromLTRB(16, 48, 16, settings.bottomMargin),
        color: fullscreen
            ? Colors.black
            : android
            ? const Color(0xFF0F0F12)
            : null,
        constraints: fullscreen
            ? null
            : BoxConstraints(minHeight: android ? 170 : 152),
        height: fullscreen ? MediaQuery.sizeOf(context).height : null,
        width: double.infinity,
        child: narrow
            ? Container(
                width: MediaQuery.sizeOf(context).width / 1.6,
                margin: fullscreen
                    ? EdgeInsets.only(
                        bottom: MediaQuery.paddingOf(context).bottom,
                      )
                    : null,
                alignment: fullscreen ? Alignment.bottomCenter : null,
                child: subtitle,
              )
            : subtitle,
      ),
    );
  }
}

class _Choices extends StatelessWidget {
  const _Choices({required this.android});
  final bool android;
  static const _fonts = [
    'Rubik',
    'Poppins',
    'NotoSans',
    'NunitoSans',
    'Inter',
    'OpenSans',
  ];
  static const _text = [
    Colors.white,
    Colors.yellow,
    Colors.cyan,
    Colors.greenAccent,
    Colors.redAccent,
    Colors.pinkAccent,
  ];
  static const _stroke = [
    Colors.black,
    Colors.grey,
    Colors.white,
    Colors.red,
    Colors.blue,
  ];
  static const _background = [
    Colors.black,
    Colors.grey,
    Colors.blueGrey,
    Colors.indigo,
    Colors.transparent,
  ];

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final draft = context.read<_SubtitleDraft>();
    final (
      language,
      text,
      stroke,
      background,
      font,
      embedded,
      bold,
      shadows,
    ) = context.select((_SubtitleDraft draft) {
      final s = draft.value;
      return (
        s.defaultLanguage,
        s.textColor,
        s.strokeColor,
        s.backgroundColor,
        s.fontFamily,
        s.useEmbeddedStyles,
        s.bold,
        s.enableShadows,
      );
    });
    final gutter = android ? AppSpacing.lg : 0.0;
    Widget title(String label) => android
        ? FluentOverline(label)
        : FluentOverline(
            label,
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          );
    Widget inset(Widget child) => Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: child,
    );
    final languages = {
      'Indonesia': loc.subIndo,
      'Jepang': loc.localeName == 'id' ? 'Jepang' : 'Japanese',
      'English': loc.subEng,
    };
    final switches = [
      if (android)
        FluentSwitchTile(
          icon: Icons.style_rounded,
          title: loc.subEmbeddedStyles,
          description: loc.subEmbeddedStylesBody,
          value: embedded,
          onChanged: (v) =>
              draft.apply(draft.value.copyWith(useEmbeddedStyles: v)),
        ),
      FluentSwitchTile(
        icon: android ? Icons.format_bold_rounded : AppIcons.subtitle,
        title: loc.subBold,
        value: bold,
        onChanged: (v) => draft.apply(draft.value.copyWith(bold: v)),
      ),
      FluentSwitchTile(
        icon: android ? Icons.blur_on_rounded : AppIcons.layers01,
        title: loc.subShadows,
        value: shadows,
        onChanged: (v) => draft.apply(draft.value.copyWith(enableShadows: v)),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title(loc.subSettingsDefaultLang),
        inset(
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final entry in languages.entries)
                FluentChip(
                  label: entry.value,
                  selected: language == entry.key,
                  onTap: () => draft.apply(
                    draft.value.copyWith(defaultLanguage: entry.key),
                  ),
                ),
            ],
          ),
        ),
        title(loc.subSettingsTextColor),
        inset(
          SubtitleColors(
            colors: _text,
            selected: text,
            onSelected: (v) => draft.apply(draft.value.copyWith(textColor: v)),
          ),
        ),
        title(loc.subSettingsStrokeColor),
        inset(
          SubtitleColors(
            colors: _stroke,
            selected: stroke,
            onSelected: (v) =>
                draft.apply(draft.value.copyWith(strokeColor: v)),
          ),
        ),
        title(loc.subSettingsBgColor),
        inset(
          SubtitleColors(
            colors: _background,
            selected: background,
            onSelected: (v) =>
                draft.apply(draft.value.copyWith(backgroundColor: v)),
          ),
        ),
        title(loc.subFontFamily),
        inset(
          SubtitleFonts(
            fonts: android ? const [..._fonts, 'PlayfairDisplay'] : _fonts,
            selected: font,
            onSelected: (v) => draft.apply(draft.value.copyWith(fontFamily: v)),
          ),
        ),
        SizedBox(height: android ? 12 : AppSpacing.md),
        if (android)
          FluentTileGroup(children: switches)
        else
          FluentTileGroup(margin: EdgeInsets.zero, children: switches),
      ],
    );
  }
}

enum _Adjustment {
  size(15, 30, 15, Icons.format_size_rounded),
  opacity(0, 1, 10, Icons.opacity_rounded),
  stroke(0, 6, 12, Icons.border_color_rounded),
  background(0, 1, 10, Icons.gradient_rounded),
  offset(-5, 5, 100, Icons.timer_outlined),
  margin(0, 50, 50, Icons.vertical_align_bottom_rounded);

  const _Adjustment(this.min, this.max, this.divisions, this.icon);
  final double min, max;
  final int divisions;
  final IconData icon;

  double read(SubtitleSettings s) => switch (this) {
    size => s.fontSize,
    opacity => s.opacity,
    stroke => s.strokeWidth,
    background => s.backgroundTransparency,
    offset => s.offset,
    margin => s.bottomMargin,
  };

  SubtitleSettings update(SubtitleSettings s, double v) => switch (this) {
    size => s.copyWith(fontSize: v),
    opacity => s.copyWith(opacity: v),
    stroke => s.copyWith(strokeWidth: v),
    background => s.copyWith(backgroundTransparency: v),
    offset => s.copyWith(offset: v),
    margin => s.copyWith(bottomMargin: v),
  };

  String label(AppLocalizations loc) => switch (this) {
    size => loc.subFontSize,
    opacity => loc.subSettingsTextOpacity,
    stroke => loc.subStrokeWidth,
    background => loc.subBackgroundOpacity,
    offset => loc.subSettingsOffset,
    margin => loc.subBottomMargin,
  };

  String format(double v) => switch (this) {
    opacity || background => '${(v * 100).round()}%',
    offset => '${v.toStringAsFixed(1)}s',
    stroke => v.toStringAsFixed(1),
    size || margin => v.round().toString(),
  };
}

class _Slider extends StatelessWidget {
  const _Slider(this.field, {required this.android});
  final _Adjustment field;
  final bool android;

  @override
  Widget build(BuildContext context) {
    final draft = context.read<_SubtitleDraft>();
    final value = context.select(
      (_SubtitleDraft draft) => field.read(draft.value),
    );
    return FluentSliderTile(
      icon: android ? field.icon : AppIcons.slidersHorizontal,
      title: field.label(AppLocalizations.of(context)),
      valueLabel: android
          ? field.format(value)
          : value.toStringAsFixed(value == value.round() ? 0 : 1),
      value: value,
      min: field.min,
      max: field.max,
      divisions: field.divisions,
      onChanged: (v) =>
          draft.value = field.update(draft.value, (v * 10).round() / 10),
      onChangeEnd: (_) => draft.save(),
    );
  }
}
