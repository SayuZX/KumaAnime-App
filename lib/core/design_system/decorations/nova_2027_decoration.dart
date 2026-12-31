import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/seasonal/services/seasonal_scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Home's original wide wordmark is an independent campaign, not a collectible.
class Nova2027Decoration extends StatefulWidget {
  const Nova2027Decoration({super.key});

  static const artwork = AssetImage('assets/img/Nova-2027-Mobile.webp');
  static Future<({String start, String end})>? _loading;
  static ({String start, String end})? _window;

  static Future<({String start, String end})> loadWindow() =>
      _loading ??= _load();

  static Future<({String start, String end})> _load() async {
    final json = await rootBundle.loadString('assets/seasonal/events.json');
    final data = jsonDecode(json) as Map;
    final event = (data['events'] as List).singleWhere(
      (e) => e['id'] == 'nova_2027',
    );
    return _window = (
      start: (event['startsAt'] as String).substring(0, 10),
      end: (event['endsAt'] as String).substring(0, 10),
    );
  }

  @override
  State<Nova2027Decoration> createState() => _Nova2027DecorationState();
}

class _Nova2027DecorationState extends State<Nova2027Decoration> {
  final _key = UniqueKey();
  final _settings = NChatSettings.instance;
  late final _preferences = Listenable.merge([
    for (final key in ['disableNova2027', 'disableDecorations', 'dataSaver'])
      _settings.changes(key),
    RemoteFlags.instance.revision,
  ]);
  bool _visible = false;

  @override
  void dispose() {
    VisibilityDetectorController.instance.forget(_key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = SeasonalScheduler.maybeOf(context);
    if (clock == null) return const SizedBox.shrink();
    final width = (MediaQuery.sizeOf(context).width * .2).clamp(72.0, 88.0);
    final margin = width < 80 ? AppSpacing.itemLoose : AppSpacing.md;
    return Positioned(
      left: margin,
      top: margin,
      child: FutureBuilder(
        initialData: Nova2027Decoration._window,
        future: Nova2027Decoration.loadWindow(),
        builder: (context, snapshot) {
          final window = snapshot.data;
          if (window == null) return const SizedBox.shrink();
          return ListenableBuilder(
            listenable: Listenable.merge([
              clock.day,
              clock.primary,
              clock.animate,
              _preferences,
            ]),
            builder: (context, _) {
              final day = clock.day.value.$2;
              if (clock.primary.value != null ||
                  day.compareTo(window.start) < 0 ||
                  day.compareTo(window.end) >= 0 ||
                  _settings.flag('disableNova2027') ||
                  _settings.flag('dataSaver') ||
                  _settings.flag('disableDecorations') ||
                  !RemoteFlags.instance.getBool(
                    RemoteFlagKeys.nova2027Enabled,
                  )) {
                return const SizedBox.shrink();
              }
              return VisibilityDetector(
                key: _key,
                onVisibilityChanged: (info) {
                  final visible = !info.visibleBounds.isEmpty;
                  if (mounted && visible != _visible)
                    setState(() => _visible = visible);
                },
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: TickerMode(
                      enabled:
                          _visible &&
                          clock.animate.value &&
                          !AppAnimations.disabled(context) &&
                          !MediaQuery.accessibleNavigationOf(context) &&
                          NChatPerformance.watch(context) != NChatTier.lite &&
                          (ModalRoute.isCurrentOf(context) ?? true),
                      child: Image(
                        image: Nova2027Decoration.artwork,
                        width: width,
                        height: width * 108 / 288,
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
