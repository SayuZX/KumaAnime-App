import 'dart:io';
import 'dart:typed_data';

import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../preparation.dart';
import 'video_edit.dart';

class VideoTrim extends StatefulWidget {
  const VideoTrim({
    super.key,
    required this.source,
    required this.durationMs,
    required this.edit,
  });

  final String source;
  final int durationMs;
  final VideoEdit edit;

  @override
  State<VideoTrim> createState() => _VideoTrimState();
}

class _VideoTrimState extends State<VideoTrim> {
  late final _seconds = (widget.durationMs / 1000).ceil();
  late int _start = widget.edit.start;
  late int _end = widget.edit.end ?? _seconds;
  late bool _muted = widget.edit.muted;
  late Future<Uint8List?> _frame = _read(_start);
  int _dragStart = 0;

  Future<Uint8List?> _read(int second) => MediaPreparation.videoFrame(
    File(widget.source),
    Duration(seconds: second),
  );

  String _label(double value) => nchatElapsedLabel(value.round() * 1000);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_seconds > 1) ...[
          SizedBox(
            height: 128,
            child: FutureBuilder<Uint8List?>(
              future: _frame,
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes != null)
                  return Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                  );
                if (snapshot.connectionState == ConnectionState.done)
                  return Center(child: Text(loc.roomNoPreview));
                return const Center(child: AppLoading());
              },
            ),
          ),
          RangeSlider(
            min: 0,
            max: _seconds.toDouble(),
            values: RangeValues(_start.toDouble(), _end.toDouble()),
            divisions: _seconds <= 60 ? _seconds : null,
            semanticFormatterCallback: _label,
            onChanged: (values) {
              final start = values.start.round();
              final end = values.end.round();
              if (end <= start || start == _start && end == _end) return;
              setState(() {
                _start = start;
                _end = end;
              });
            },
            onChangeStart: (_) => _dragStart = _start,
            onChangeEnd: (_) => setState(() {
              _frame = _read(_dragStart != _start ? _start : _end - 1);
            }),
          ),
        ],
        Row(
          children: [
            AppIconButton(
              icon: _muted ? AppIcons.volumeOff : AppIcons.volumeHigh,
              isSelected: _muted,
              tonal: _muted,
              tooltip: _muted ? loc.ncmUnmute : loc.ncMute,
              onPressed: () => setState(() => _muted = !_muted),
            ),
            Expanded(
              child: Text(
                '${_label(_start.toDouble())} – ${_label(_end.toDouble())}',
                textAlign: TextAlign.center,
                style: colors.typography.bodyStrong,
              ),
            ),
            AppIconButton(
              icon: AppIcons.refresh,
              tooltip: loc.cbReset,
              onPressed: () => setState(() {
                _start = 0;
                _end = _seconds;
                _muted = false;
                _frame = _read(0);
              }),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton.primary(
          label: loc.ncSave,
          expand: true,
          onPressed: () => Navigator.pop(
            context,
            VideoEdit(
              start: _start,
              end: _end == _seconds ? null : _end,
              muted: _muted,
            ),
          ),
        ),
      ],
    );
  }
}
