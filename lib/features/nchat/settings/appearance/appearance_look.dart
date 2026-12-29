import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import '../controllers/settings.dart';
import 'appearance_config.dart';
import 'appearance_store.dart';

class NChatBubbleLook {
  const NChatBubbleLook._({
    required this.fill,
    required this.end,
    required this.text,
    required this.timestamp,
    required this.receipt,
    required this.reply,
    required this.border,
    required this.shadow,
    required this.adjusted,
  });

  final Color fill;
  final Color? end;
  final Color text;
  final Color timestamp;
  final Color receipt;
  final Color reply;
  final Border? border;
  final List<BoxShadow>? shadow;
  final bool adjusted;

  BoxDecoration decoration(BorderRadius radius) => BoxDecoration(
    color: end == null ? fill : null,
    gradient: end == null
        ? null
        : LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [fill, end!],
          ),
    border: border,
    borderRadius: radius,
    boxShadow: shadow,
  );

  /// Bound every gradient channel against arbitrary wallpaper pixels. Testing
  /// just the two opaque stops misses both translucent and mid-gradient failures.
  static (double, double) _bounds(Color a, Color b, double alpha) {
    Color extreme(double Function(double, double) channel, double backdrop) =>
        Color.from(
          alpha: 1,
          red: channel(a.r, b.r) * alpha + backdrop,
          green: channel(a.g, b.g) * alpha + backdrop,
          blue: channel(a.b, b.b) * alpha + backdrop,
        );
    return (
      extreme(math.min, 0).computeLuminance(),
      extreme(math.max, 1 - alpha).computeLuminance(),
    );
  }

  static bool _passes(Color ink, (double, double) bounds, double target) {
    final value = ink.computeLuminance() + .05;
    return value >= (bounds.$2 + .05) * target ||
        (bounds.$1 + .05) >= value * target;
  }

  factory NChatBubbleLook.resolve({
    required Color start,
    required Color? finish,
    required Color text,
    required Color timestamp,
    required Color receipt,
    required Color reply,
    required int opacity,
    required bool highContrast,
    Border? border,
    List<BoxShadow>? shadow,
  }) {
    final target = highContrast ? 7.0 : 4.5;
    final opaqueInk = AppColors.foreground(start);
    var base = start;
    if (highContrast) {
      final surface = opaqueInk == Colors.white ? Colors.black : Colors.white;
      for (
        var step = 1;
        step <= 10 && !_passes(opaqueInk, _bounds(base, base, 1), target);
        step++
      ) {
        base = Color.lerp(start, surface, step / 10)!;
      }
    }
    var end = finish ?? base;
    var alpha = highContrast ? 1.0 : opacity / 100;
    var bounds = _bounds(base, end, alpha);
    for (
      var step = 0;
      step < 10 && !_passes(opaqueInk, bounds, target);
      step++
    ) {
      if (finish != null) end = Color.lerp(finish, base, (step + 1) / 10)!;
      alpha = math.min(1.0, alpha + .05);
      bounds = _bounds(base, end, alpha);
    }
    Color accessible(Color ink) =>
        _passes(ink, bounds, target) ? ink : opaqueInk;
    final foreground = accessible(text);
    final time = accessible(timestamp);
    final status = accessible(receipt);
    final quote = accessible(reply);
    return NChatBubbleLook._(
      fill: base.withValues(alpha: alpha),
      end: finish == null ? null : end.withValues(alpha: alpha),
      text: foreground,
      timestamp: time,
      receipt: status,
      reply: quote,
      border: border,
      shadow: shadow,
      adjusted:
          foreground != text ||
          base != start ||
          alpha != opacity / 100 ||
          (finish != null && finish != end),
    );
  }
}

class NChatLook {
  NChatLook(
    this.values,
    this.colors, {
    this.highContrast = false,
    this.simple = false,
    this.opaque = false,
    this.noBlur = false,
    this.reduceMotion = false,
    this.dataSaver = false,
  });

  final Map<String, Object> values;
  final AppColors colors;
  final bool highContrast;
  final bool simple;
  final bool opaque;
  final bool noBlur;
  final bool reduceMotion;
  final bool dataSaver;

  static NChatLook of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LookScope>()?.look ??
      NChatLook(
        const {},
        context.appColors,
        reduceMotion: NChatTokens.reduceMotion,
      );

  T get<T>(String key) => (values[key] ?? AppearanceConfig.initial(key)) as T;
  Color color(String key, Color fallback) {
    final value = values[key];
    return value is int && value != 0 ? Color(value) : fallback;
  }

  Color get accent => colors.accent;
  Color get background => color('background', colors.background);
  Color get surface => colors.layer;
  Color get onSurface => colors.text;
  Color get onSurfaceVariant => colors.textSub;
  late final Color reactionBackground = _reactionFill();

  Color _reactionFill() {
    final chosen = color('reaction', colors.accentSoft);
    final ink = accent.computeLuminance() + .05;
    for (var i = 0; i < 10; i++) {
      final fill = i == 0
          ? chosen
          : Color.lerp(chosen, colors.accentSoft, i / 10)!;
      final luminance = fill.computeLuminance() + .05;
      if (math.max(ink, luminance) / math.min(ink, luminance) >= 4.5)
        return fill;
    }
    return colors.accentSoft;
  }

  double get avatarSize =>
      (values['avatar'] as int?)?.toDouble() ?? NChatTokens.avatarSize;
  double get fontSize => get<int>('fontSize').toDouble();
  String? get fontFamily =>
      get<String>('font').isEmpty ? null : get<String>('font');
  String get navigation => get('navigation');
  String get icons => get('icons');
  int get listDensity => get('density');
  int get animationIntensity => reduceMotion || simple ? 0 : get('intensity');
  Duration get duration => NChatTokens.normal * (animationIntensity / 100);
  bool get groupMessages => get('group');
  bool get showTail => get('tail');
  bool get compactLinks => get('compactLinks');
  double get radius => get<int>('bubbleRadius') == 0
      ? NChatTokens.bubbleRadius
      : get<int>('bubbleRadius').toDouble();
  double get spacing => math.max(
    1.0,
    ((values['spacing'] as int?)?.toDouble() ?? NChatTokens.bubbleSpacing) +
        get<int>('messageDensity') * 2,
  );
  double get padding => math.max(
    4.0,
    ((values['padding'] as int?)?.toDouble() ?? NChatTokens.bubblePadding) +
        get<int>('messageDensity') * 2,
  );
  bool get darkPaper => colors.isDark && get<bool>('separate');
  String paperKey(String key) => AppearanceConfig.wallKey(darkPaper, key);
  T paper<T>(String key) => get<T>(paperKey(key));
  String get paperId => simple ? 'none' : paper<String>('wallpaper');

  late final _incoming = _resolve(false);
  late final _outgoing = _resolve(true);
  NChatBubbleLook bubble(bool mine) => mine ? _outgoing : _incoming;

  NChatBubbleLook _resolve(bool mine) {
    final delta = NChatTokens.contrast - 1;
    final natural = mine
        ? Color.alphaBlend(
            accent.withValues(alpha: colors.isDark ? .23 : .20),
            surface,
          )
        : colors.isDark
        ? colors.sheet
        : surface;
    final adjusted = delta == 0
        ? natural
        : Color.alphaBlend(
            (delta > 0 ? colors.text : colors.background).withValues(
              alpha: delta.abs() * .16,
            ),
            natural,
          );
    final base = color(mine ? 'outgoingColor' : 'incomingColor', adjusted);
    final endKey = mine ? 'outgoingEnd' : 'incomingEnd';
    final gradient = get<bool>('gradient') || get<int>(endKey) != 0;
    final width = get<int>('borderWidth');
    final shadow = get<int>('shadow');
    return NChatBubbleLook.resolve(
      start: base,
      finish: gradient && !simple
          ? color(
              endKey,
              Color.alphaBlend(
                (mine ? colors.iris : colors.sky).withValues(alpha: .24),
                base,
              ),
            )
          : null,
      text: color('text', colors.text),
      timestamp: color('timestamp', colors.textSub),
      receipt: color('receipt', accent),
      reply: color('reply', accent),
      opacity: opaque || simple ? 100 : get('opacity'),
      highContrast: highContrast,
      border: width == 0
          ? null
          : Border.all(
              color: color('border', colors.strokeStrong),
              width: width.toDouble(),
            ),
      shadow: shadow == 0 || simple
          ? null
          : [
              BoxShadow(
                color: Colors.black.withValues(alpha: shadow / 100),
                offset: const Offset(0, AppSpacing.xs / 2),
                blurRadius: NChatTokens.shadowBlur,
              ),
            ],
    );
  }
}

class NChatAppearanceScope extends StatefulWidget {
  const NChatAppearanceScope({
    super.key,
    this.room,
    this.preview,
    this.previewDark,
    this.themeContent = true,
    required this.child,
  });
  final bool themeContent;
  final String? room;
  final Map<String, Object>? preview;
  final bool? previewDark;
  final Widget child;

  @override
  State<NChatAppearanceScope> createState() => _AppearanceScopeState();
}

class _AppearanceScopeState extends State<NChatAppearanceScope> {
  static final _settings = NChatSettings.instance;
  late final _listenable = Listenable.merge([
    NChatPrefsService.instance,
    for (final key in {
      ...AppearanceConfig.scalarKeys,
      ...AppearanceConfig.localKeys,
      'appearance',
      'highContrast',
      'simplifiedChat',
      'disableBlur',
      'reduceTransparency',
      'disableAnimations',
      'motionPercent',
      'dataSaver',
      'lowBandwidth',
      'quickReaction',
    })
      _settings.changes(key),
  ]);
  NChatLook? _look;
  Object? _environment;
  ThemeData? _theme;
  Object? _themeKey;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _listenable,
    child: widget.child,
    builder: (context, child) {
      final values = widget.preview ?? AppearanceStore.read(widget.room);
      final base = context.appColors;
      final platform = MediaQuery.platformBrightnessOf(context);
      final mode = values['mode'] ?? 'app';
      final dark =
          widget.previewDark ??
          switch (mode) {
            'system' => platform == Brightness.dark,
            'light' => false,
            'dark' || 'amoled' => true,
            'custom'
                when values['background'] is int && values['background'] != 0 =>
              Color(values['background'] as int).computeLuminance() < .18,
            _ => base.isDark,
          };
      final useDynamic = values['dynamicAccent'] != false;
      final raw = values['accent'];
      final accent = useDynamic
          ? base.accent
          : raw is int && raw != 0
          ? Color(raw)
          : null;
      final amoled = mode == 'amoled' || (mode == 'app' && base.isAmoled);
      final themeKey = (base, dark, amoled, accent, values['font']);
      final high =
          MediaQuery.highContrastOf(context) || _settings.flag('highContrast');
      final simple = _settings.flag('simplifiedChat');
      final noBlur = _settings.flag('disableBlur');
      final opaque = _settings.flag('reduceTransparency');
      final reduce =
          MediaQuery.disableAnimationsOf(context) || NChatTokens.reduceMotion;
      final saver =
          _settings.flag('dataSaver') || _settings.flag('lowBandwidth');
      final environment = (
        themeKey,
        high,
        simple,
        noBlur,
        opaque,
        reduce,
        saver,
        NChatTokens.contrast,
        _settings.number('motionPercent'),
        _settings.owner,
      );
      if (_environment != environment || !mapEquals(_look?.values, values)) {
        _environment = environment;
        final colors = _themeKey == themeKey && _look != null
            ? _look!.colors
            : base.isDark == dark &&
                  base.isAmoled == amoled &&
                  base.accent == accent
            ? base
            : AppColors.create(
                brightness: dark ? Brightness.dark : Brightness.light,
                pureBlack: amoled,
                accent: accent,
              );
        _look = NChatLook(
          values,
          colors,
          highContrast: high,
          simple: simple,
          opaque: opaque,
          noBlur: noBlur,
          reduceMotion: reduce,
          dataSaver: saver,
        );
      }
      final look = _look!;
      if (!widget.themeContent) {
        _themeKey = themeKey;
        _theme = null;
        return _LookScope(look: look, child: child!);
      }
      if (_themeKey != themeKey || _theme == null) {
        _themeKey = themeKey;
        _theme = AppTheme.build(look.colors, fontFamily: look.fontFamily);
      }
      return _LookScope(
        look: look,
        child: AnimatedTheme(
          data: _theme!,
          duration: look.duration,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: look.animationIntensity == 0),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontFamily: look.fontFamily,
                color: look.onSurface,
              ),
              child: child!,
            ),
          ),
        ),
      );
    },
  );
}

class _LookScope extends InheritedWidget {
  const _LookScope({required this.look, required super.child});
  final NChatLook look;
  @override
  bool updateShouldNotify(_LookScope oldWidget) => look != oldWidget.look;
}
