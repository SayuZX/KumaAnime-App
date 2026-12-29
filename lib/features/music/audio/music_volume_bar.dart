import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

/// One subscription per visible volume control, including hardware-key updates.
class MusicVolumeBar extends StatefulWidget {
  const MusicVolumeBar({super.key});

  @override
  State<MusicVolumeBar> createState() => _MusicVolumeBarState();
}

class _MusicVolumeBarState extends State<MusicVolumeBar> {
  static const _events = EventChannel('app.kumaanime/music/volume');
  static const _commands = MethodChannel('app.kumaanime/music');
  static final _volume = _events.receiveBroadcastStream().cast<double>();
  double? _drag;
  bool _available = true;
  bool _sending = false;
  double? _next;

  Future<void> _set(double value) async {
    _next = value;
    if (_sending) return;
    _sending = true;
    try {
      while (_next != null && mounted) {
        final target = _next;
        _next = null;
        await _commands.invokeMethod<void>('setDeviceVolume', target);
      }
    } on PlatformException {
      if (mounted) setState(() => _available = false);
    } on MissingPluginException {
      if (mounted) setState(() => _available = false);
    } finally {
      _sending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid ||
        !_available ||
        ModalRoute.isCurrentOf(context) == false) {
      return const SizedBox.shrink();
    }
    final color = context.appColors.text;
    return StreamBuilder<double>(
      stream: _volume,
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.hasError)
          return const SizedBox.shrink();
        final value = _drag ?? snapshot.requireData;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Icon(
                value == 0
                    ? Icons.volume_off_rounded
                    : Icons.volume_down_rounded,
                color: color.withValues(alpha: .8),
                size: 18,
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    activeTrackColor: color,
                    inactiveTrackColor: color.withValues(alpha: .22),
                    trackShape: const RoundedRectSliderTrackShape(),
                    thumbColor: color,
                    thumbShape: RoundSliderThumbShape(
                      enabledThumbRadius: _drag == null ? 2 : 6,
                    ),
                  ),
                  child: Slider(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    value: value,
                    semanticFormatterCallback: (v) =>
                        'Volume ${(v * 100).round()}%',
                    onChanged: (v) {
                      setState(() => _drag = v);
                      _set(v);
                    },
                    onChangeEnd: (_) => setState(() => _drag = null),
                  ),
                ),
              ),
              Icon(
                Icons.volume_up_rounded,
                color: color.withValues(alpha: .8),
                size: 18,
              ),
            ],
          ),
        );
      },
    );
  }
}
