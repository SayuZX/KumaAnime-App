import 'dart:io';

import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaSettingsCard;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../tracking/tracking.dart';
import 'controller.dart';
import 'display.dart';
import 'reading.dart';

class ReaderPreferences extends StatefulWidget {
  const ReaderPreferences({
    super.key,
    required this.reader,
    required this.display,
    required this.timer,
    required this.setTimer,
  });
  final NovaReaderController reader;
  final ReaderDisplay display;
  final int timer;
  final ValueChanged<int> setTimer;
  @override
  State<ReaderPreferences> createState() => _ReaderPreferencesState();
}

class _ReaderPreferencesState extends State<ReaderPreferences> {
  late final _settings = widget.reader.settings;
  late int _timer = widget.timer;

  void _change(VoidCallback change) {
    setState(change);
    widget.reader.savePreferences();
  }

  Widget _choose<T extends Object>(
    String title,
    T current,
    Map<T, String> choices,
    ValueChanged<T> apply,
  ) => ListTile(
    title: Text(title),
    subtitle: Text(choices[current]!),
    trailing: const AppIcon(AppIcons.arrowDown01),
    onTap: () async {
      final value = await AppBottomSheet.choose<T>(
        context,
        title: title,
        choices: choices,
        selected: current,
      );
      if (mounted && value != null && value != current)
        _change(() => apply(value));
    },
  );
  Widget _toggle(String label, bool value, ValueChanged<bool> apply) =>
      SwitchListTile(
        title: Text(label),
        value: value,
        onChanged: (yes) => _change(() => apply(yes)),
      );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final styles = context.appColors.typography;
    final brightness = widget.display.brightness;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NovaSettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _choose(loc.readerLayout, _settings.mode, {
                ReadingMode.horizontal: loc.readerHorizontal,
                ReadingMode.vertical: loc.readerVertical,
                ReadingMode.continuous: loc.readerContinuous,
                ReadingMode.webtoon: loc.readerWebtoon,
                ReadingMode.spread: loc.readerSpread,
              }, (v) => _settings.mode = v),
              if (_settings.mode.horizontalAxis)
                _choose(loc.readerDirection, _settings.rtl, {
                  false: loc.readerLtr,
                  true: loc.readerRtl,
                }, (v) => _settings.rtl = v),
              _toggle(
                loc.readerAuto,
                _settings.autoNext,
                (v) => _settings.autoNext = v,
              ),
              if (Platform.isAndroid)
                _toggle(
                  loc.readerVolume,
                  _settings.volume,
                  (v) => _settings.volume = v,
                ),
              if (widget.display.mobile)
                _choose(loc.readerOrientation, _settings.lock, {
                  ReaderLock.system: loc.readerSystem,
                  ReaderLock.portrait: loc.readerPortrait,
                  ReaderLock.landscape: loc.readerLandscape,
                }, (v) => _settings.lock = v),
              _toggle(
                loc.readerAwake,
                _settings.awake,
                (v) => _settings.awake = v,
              ),
              _choose(
                loc.readerTimer,
                _timer,
                {
                  0: loc.readerOff,
                  for (final minutes in [10, 20, 30, 45, 60])
                    minutes: loc.readerMinutes(minutes),
                },
                (v) {
                  _timer = v;
                  widget.setTimer(v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        NovaSettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (brightness != null) ...[
                ListTile(
                  title: Text(loc.readerBrightness),
                  trailing: Text(
                    NumberFormat.percentPattern(loc.localeName)
                        .format(brightness),
                  ),
                ),
                Slider(
                  value: brightness.clamp(.05, 1),
                  min: .05,
                  semanticFormatterCallback: NumberFormat.percentPattern(
                    loc.localeName,
                  ).format,
                  onChanged: (v) =>
                      setState(() => widget.display.setBrightness(v)),
                ),
              ],
              _toggle(
                loc.readerNight,
                _settings.night,
                (v) => _settings.night = v,
              ),
              _choose(loc.readerPaper, _settings.paper, {
                ReaderPaper.theme: loc.readerSystem,
                ReaderPaper.white: loc.readerWhite,
                ReaderPaper.black: loc.readerBlack,
                ReaderPaper.warm: loc.readerWarm,
              }, (v) => _settings.paper = v),
              if (_settings.mode != ReadingMode.webtoon) ...[
                ListTile(
                  title: Text(loc.readerSpacing),
                  trailing: Text(
                    NumberFormat.decimalPattern(loc.localeName)
                        .format(_settings.spacing),
                  ),
                ),
                Slider(
                  value: _settings.spacing,
                  max: 24,
                  divisions: 12,
                  onChanged: (v) => setState(() => _settings.spacing = v),
                  onChangeEnd: (_) => widget.reader.savePreferences(),
                ),
              ],
              _toggle(
                loc.readerCrop,
                _settings.crop,
                (v) => _settings.crop = v,
              ),
              _choose(loc.readerResolution, _settings.quality, {
                ReaderQuality.economical: loc.readerEconomical,
                ReaderQuality.automatic: loc.readerAutomatic,
                ReaderQuality.high: loc.readerHigh,
              }, (v) => _settings.quality = v),
            ],
          ),
        ),
        ListenableBuilder(
          listenable: ContentTracking.instance,
          builder: (context, _) {
            final tracking = ContentTracking.instance;
            final item = widget.reader.item;
            if (tracking.owner != widget.reader.owner || !tracking.ready) {
              return const SizedBox.shrink();
            }
            return NovaSettingsCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    title: Text(loc.trackingHistory),
                    subtitle: Text(
                      tracking.member
                          ? loc.trackingSyncHint
                          : loc.trackingLocalHint,
                    ),
                    value: tracking.enabled,
                    onChanged: tracking.diskError ? null : tracking.setHistory,
                  ),
                  if (tracking.member)
                    SwitchListTile.adaptive(
                      title: Text(loc.trackingFollow),
                      value: tracking.following(item.id),
                      onChanged: tracking.diskError
                          ? null
                          : (value) => tracking.follow(item, value),
                    ),
                  if (tracking.diskError || tracking.offline)
                    ListTile(
                      title: Text(
                        tracking.diskError
                            ? loc.trackingDiskError
                            : loc.trackingOffline,
                      ),
                      trailing: TextButton(
                        onPressed: tracking.syncing ? null : tracking.sync,
                        child: Text(loc.readerRetry),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        Padding(
          padding: AppSpacing.cardInsets,
          child: Text(loc.readerGestures, style: styles.bodySub),
        ),
      ],
    );
  }
}
