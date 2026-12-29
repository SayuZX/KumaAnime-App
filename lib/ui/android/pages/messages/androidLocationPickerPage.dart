import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatMiniMap.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

/// Location slot of the attach menu. Drops a pin on the device position and
/// lets the sender drag the map before committing the point.
class AndroidLocationPickerPage extends StatefulWidget {
  const AndroidLocationPickerPage({super.key});

  static Future<NChatLocationData?> open(BuildContext context) {
    return Navigator.of(context).push<NChatLocationData>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const AndroidLocationPickerPage(),
      ),
    );
  }

  @override
  State<AndroidLocationPickerPage> createState() =>
      _AndroidLocationPickerPageState();
}

class _AndroidLocationPickerPageState extends State<AndroidLocationPickerPage> {
  static const int _zoom = 16;
  static const double _tile = 256;

  double? _lat;
  double? _lng;
  double _accuracy = 0;
  bool _loading = true;
  bool _moved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return;
      if (!serviceOn) {
        setState(() {
          _loading = false;
          _error = AppLocalizations.of(context).ncLocationDisabled;
        });
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          _loading = false;
          _error = AppLocalizations.of(context).ncLocationDenied;
        });
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      setState(() {
        _lat = position.latitude;
        _lng = position.longitude;
        _accuracy = position.accuracy;
        _moved = false;
        _loading = false;
      });
    } catch (err) {
      Logs.messages.log('location pick failed: $err');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppLocalizations.of(context).ncLocationFailed;
      });
    }
  }

  /// Converts a drag in logical pixels back into a latitude/longitude shift at
  /// the current zoom, so the pin stays under the centre of the viewport.
  void _pan(Offset delta) {
    final lat = _lat;
    final lng = _lng;
    if (lat == null || lng == null) return;
    final span = math.pow(2, _zoom).toDouble() * _tile;
    final x = (lng + 180.0) / 360.0 * span - delta.dx;
    final radians = lat * math.pi / 180.0;
    final y = (1.0 -
                math.log(math.tan(radians) + 1 / math.cos(radians)) / math.pi) /
            2.0 *
            span -
        delta.dy;
    final nextLng = (x / span) * 360.0 - 180.0;
    final n = math.pi - 2.0 * math.pi * (y / span);
    final nextLat =
        180.0 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
    setState(() {
      _lat = nextLat.clamp(-85.0, 85.0);
      _lng = ((nextLng + 180) % 360) - 180;
      _moved = true;
    });
  }

  void _send() {
    final lat = _lat;
    final lng = _lng;
    if (lat == null || lng == null) return;
    Navigator.of(context).pop(
      NChatLocationData(latitude: lat, longitude: lng),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final lat = _lat;
    final lng = _lng;
    final ready = lat != null && lng != null;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(title: loc.ncLocationTitle),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ready
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (d) => _pan(d.delta),
                          child: NChatMiniMap(
                            latitude: lat,
                            longitude: lng,
                            zoom: _zoom,
                          ),
                        )
                      : ColoredBox(
                          color: palette.layerAlt,
                          child: Center(
                            child: _loading
                                ? AppLoading(color: NChatTokens.accent)
                                : _errorBody(loc),
                          ),
                        ),
                ),
                if (ready)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: AppSpacing.md,
                    child: Center(child: _hintChip(loc.ncLocationDragHint)),
                  ),
                if (ready)
                  Positioned(
                    right: AppSpacing.lg,
                    bottom: AppSpacing.lg,
                    child: Material(
                      color: palette.sheet,
                      shape: const CircleBorder(),
                      elevation: 3,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _loading ? null : _locate,
                        child: SizedBox(
                          width: 46,
                          height: 46,
                          child: AppIcon(
                            AppIcons.gpsSignal01,
                            size: AppIconSize.md,
                            color: NChatTokens.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (ready) _sendCard(loc, lat, lng),
        ],
      ),
    );
  }

  Widget _hintChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppTokens.sheet.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(NChatTokens.pillRadius),
        border: Border.all(color: AppTokens.stroke),
      ),
      child: Text(label, style: AppTypography.caption),
    );
  }

  Widget _errorBody(AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            AppIcons.locationOffline01,
            size: AppIconSize.illustration,
            color: AppTokens.textSub,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            _error ?? loc.ncLocationFailed,
            textAlign: TextAlign.center,
            style: AppTypography.bodySub,
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton.secondary(
            label: loc.retry,
            icon: AppIcons.refresh,
            onPressed: _locate,
          ),
        ],
      ),
    );
  }

  Widget _sendCard(AppLocalizations loc, double lat, double lng) {
    final data = NChatLocationData(latitude: lat, longitude: lng);
    final subtitle = _moved || _accuracy <= 0
        ? data.coordinateLabel
        : '${data.coordinateLabel} · ${loc.ncLocationAccuracy(_accuracy.round().toString())}';
    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        MediaQuery.paddingOf(context).bottom + AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: AppTokens.background,
        border: Border(top: BorderSide(color: AppTokens.stroke)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: NChatTokens.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: AppIcon(
                  AppIcons.location01,
                  size: AppIconSize.md,
                  color: NChatTokens.accent,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _moved ? loc.ncLocationTitle : loc.ncLocationCurrent,
                      style: AppTypography.bodyStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton.primary(
            label: loc.ncLocationSend,
            icon: AppIcons.sent,
            expand: true,
            onPressed: _send,
          ),
        ],
      ),
    );
  }
}
