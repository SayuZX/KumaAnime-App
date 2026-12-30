import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import 'audio_text.dart';
import 'spatial_visualizer.dart';

Future<void> openAudioPage(BuildContext context, Widget page) async {
  FocusScope.of(context).unfocus();
  await Navigator.of(context).push<void>(
    AppAnimations.disabled(context)
        ? PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => page,
          )
        : MaterialPageRoute<void>(builder: (_) => page),
  );
}

/// Only visible routes keep native status polling alive.
class SpatialAudioObserver extends StatefulWidget {
  const SpatialAudioObserver({super.key, this.service, required this.builder});

  final SpatialAudioService? service;
  final Widget Function(BuildContext, SpatialAudioService) builder;

  @override
  State<SpatialAudioObserver> createState() => _SpatialAudioObserverState();
}

class _SpatialAudioObserverState extends State<SpatialAudioObserver> {
  SpatialAudioService? _observed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observe();
  }

  @override
  void didUpdateWidget(SpatialAudioObserver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.service != oldWidget.service) _observe();
  }

  SpatialAudioService get _service =>
      widget.service ?? SpatialAudioService.instance;

  void _observe() {
    final next = TickerMode.valuesOf(context).enabled ? _service : null;
    if (identical(next, _observed)) return;
    _observed?.unwatch();
    _observed = next;
    next?.watch();
  }

  @override
  void dispose() {
    _observed?.unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _observed ?? const AlwaysStoppedAnimation(false),
    builder: (context, _) => widget.builder(context, _service),
  );
}

class SpatialAudioPage extends StatefulWidget {
  const SpatialAudioPage({super.key, this.service});

  final SpatialAudioService? service;

  @override
  State<SpatialAudioPage> createState() => _SpatialAudioPageState();
}

class _SpatialAudioPageState extends State<SpatialAudioPage> {
  SpatialAudioService get _service =>
      widget.service ?? SpatialAudioService.instance;
  bool _picking = false;
  bool _fileError = false;

  @override
  void dispose() {
    unawaited(_service.stopPreview());
    super.dispose();
  }

  void _spatial() {
    if (!_service.settings.enabled) _service.select(SpatialAudioPreset.natural);
    _service.compareOriginal(false);
  }

  Future<void> _demo() async {
    if (_fileError) setState(() => _fileError = false);
    if (_service.previewing) {
      await _service.stopPreview();
      return;
    }
    _spatial();
    await _service.startDemo();
  }

  Future<void> _pick() async {
    const extensions = ['wav', 'mp3', 'aac', 'm4a', 'flac', 'ogg', 'opus'];
    setState(() {
      _picking = true;
      _fileError = false;
    });
    String? file;
    try {
      final selection = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: extensions,
      );
      if (!mounted || selection == null) return;
      file = selection.path;
      if (file == null ||
          !path.isAbsolute(file) ||
          file.startsWith('//') ||
          file.startsWith(r'\\') ||
          !extensions.contains(
            path.extension(file).toLowerCase().replaceFirst('.', ''),
          ) ||
          !await File(file).exists()) {
        _fileError = true;
        return;
      }
    } on Exception {
      _fileError = true;
      return;
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    _spatial();
    await _service.playLocal(file);
  }

  @override
  Widget build(BuildContext context) => SpatialAudioObserver(
    service: _service,
    builder: (context, service) {
      final text = AudioText.of(context);
      final colors = context.appColors;
      final settings = service.settings;
      final source = service.source;
      final active = service.status == SpatialAudioStatus.active;
      final caps = service.capabilities;
      final error = _fileError ? 'pick' : service.error;
      final blocked = _picking || service.busy;
      final previewing = service.previewing;
      final compare =
          previewing &&
          !blocked &&
          caps.available &&
          service.status != SpatialAudioStatus.unsupportedSource &&
          service.status != SpatialAudioStatus.unavailable;
      final original = service.original || !settings.enabled;
      final hint = switch (service.status) {
        _ when source == SpatialSource.youtube => text.youtube,
        SpatialAudioStatus.unsupportedSource => text.compatibility,
        SpatialAudioStatus.unsupportedDevice => text.unsupported,
        SpatialAudioStatus.unavailable => text.unavailable,
        _ when !settings.enabled && !previewing => text.startNatural,
        _ => text.headphones,
      };
      final stage = SpatialAudioVisualizer(
        angle: settings[SpatialParameter.angle],
        distance: settings[SpatialParameter.distance],
        active: active,
        onAngleChanged: (value) =>
            service.change(SpatialParameter.angle, value),
      );
      final preview = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              children: [
                if (service.status == SpatialAudioStatus.initializing)
                  const AppLoading(size: AppIconSize.sm)
                else
                  AppIcon(
                    active
                        ? AppIcons.audioWave01
                        : service.status == SpatialAudioStatus.inactive
                        ? AppIcons.headphones
                        : AppIcons.alertCircle,
                    color: active ? colors.success : colors.textSub,
                  ),
                Text(
                  text.status(service.status),
                  textAlign: TextAlign.center,
                  style: colors.typography.title,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${text.device(caps)} · ${text.source(source)}',
            textAlign: TextAlign.center,
            style: colors.typography.bodySub,
            semanticsLabel:
                '${text.currentOutput}: ${text.device(caps)}. ${text.sourceLabel}: ${text.source(source)}',
          ),
          const SizedBox(height: AppSpacing.md),
          _Actions(
            first: AppButton.primary(
              expand: true,
              label: previewing ? text.stop : text.demo,
              icon: previewing ? Icons.stop_rounded : AppIcons.play,
              loading: service.busy,
              onPressed: blocked || (!previewing && !caps.available)
                  ? null
                  : _demo,
            ),
            second: AppButton.secondary(
              expand: true,
              label: text.pick,
              icon: AppIcons.folder01,
              loading: _picking,
              onPressed: blocked || previewing || !caps.available
                  ? null
                  : _pick,
            ),
          ),
          if (previewing) ...[
            const SizedBox(height: AppSpacing.sm),
            _Actions(
              first: _Comparison(
                label: text.original,
                selected: original,
                onTap: compare ? () => service.compareOriginal(true) : null,
              ),
              second: _Comparison(
                label: text.spatial,
                selected: !original,
                onTap: compare ? _spatial : null,
              ),
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  text.error(error),
                  textAlign: TextAlign.center,
                  style: colors.typography.bodySub.copyWith(
                    color: colors.danger,
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: colors.typography.bodySub,
          ),
        ],
      );

      return SettingsDetail(
        title: text.spatial,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 640 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 18) {
                  return Row(
                    children: [
                      Expanded(child: stage),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(child: preview),
                    ],
                  );
                }
                return Column(
                  children: [
                    stage,
                    const SizedBox(height: AppSpacing.lg),
                    preview,
                  ],
                );
              },
            ),
          ),
          FluentOverline(text.presets),
          SettingsRows(
            indent: AppSpacing.md,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final preset in SpatialAudioPreset.values)
                      FluentChip(
                        label: text.preset(preset),
                        selected: service.preset == preset,
                        onTap: () => service.select(preset),
                      ),
                  ],
                ),
              ),
              _Parameter(service, SpatialParameter.intensity),
            ],
          ),
          FluentOverline(text.tuning),
          SettingsRows(
            indent: AppSpacing.md,
            children: [
              for (final p in [
                SpatialParameter.angle,
                SpatialParameter.distance,
                SpatialParameter.width,
                SpatialParameter.room,
                SpatialParameter.reverb,
                SpatialParameter.gain,
              ])
                _Parameter(service, p),
              Padding(
                padding: AppSpacing.cardInsets,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text.parameter(SpatialParameter.profile),
                      style: colors.typography.bodyStrong,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      children: [
                        for (final (index, name) in text.profiles.indexed)
                          FluentChip(
                            label: name,
                            selected:
                                settings[SpatialParameter.profile].round() ==
                                index,
                            onTap: () => service.change(
                              SpatialParameter.profile,
                              index.toDouble(),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: AppSpacing.cardInsets,
            child: AppButton.secondary(
              expand: true,
              icon: AppIcons.refresh,
              label: text.reset,
              onPressed: () async {
                final confirmed = await AppDialog.confirm(
                  context,
                  title: '${text.reset}?',
                  confirmLabel: text.id ? 'Atur ulang' : 'Reset',
                );
                if (confirmed && mounted) service.reset();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(
              [
                if (hint != text.compatibility) text.compatibility,
                if (hint != text.youtube) text.youtube,
                if (caps.systemSpatial) text.systemSpatial,
              ].join('\n\n'),
              style: colors.typography.bodySub,
            ),
          ),
        ],
      );
    },
  );
}

class _Actions extends StatelessWidget {
  const _Actions({required this.first, required this.second});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth <
          310 * MediaQuery.textScalerOf(context).scale(14) / 14) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            const SizedBox(height: AppSpacing.sm),
            second,
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: first),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: second),
        ],
      );
    },
  );
}

class _Comparison extends StatelessWidget {
  const _Comparison({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      selected: selected,
      button: true,
      enabled: onTap != null,
      child: Material(
        animationDuration: NovaMotion.duration(context, NovaMotion.micro),
        borderRadius: BorderRadius.circular(AppRadius.md),
        color: selected ? colors.accentSoft : colors.layer,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.touchTarget,
            ),
            child: Center(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style:
                    (selected
                            ? colors.typography.bodyStrong
                            : colors.typography.body)
                        .copyWith(
                          color: onTap == null
                              ? colors.disabled
                              : selected
                              ? colors.accent
                              : colors.text,
                        ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Parameter extends StatelessWidget {
  const _Parameter(this.service, this.parameter);

  final SpatialAudioService service;
  final SpatialParameter parameter;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = AudioText.of(context);
    final label = text.parameter(parameter);
    final value = service.settings[parameter];
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppSpacing.sm,
                children: [
                  Text(label, style: colors.typography.bodyStrong),
                  Text(
                    text.value(parameter, value),
                    style: colors.typography.body.copyWith(
                      color: colors.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Semantics(
            label: label,
            child: Slider(
              key: ValueKey(parameter),
              value: value,
              min: parameter.min,
              max: parameter.max,
              divisions: parameter.divisions,
              semanticFormatterCallback: (v) => text.value(parameter, v),
              onChanged: (v) => service.change(parameter, v),
            ),
          ),
        ],
      ),
    );
  }
}
