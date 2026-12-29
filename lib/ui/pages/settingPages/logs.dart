import 'dart:io';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/downloader/downloaderHelper.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:material_ui/material_ui.dart';

class LogScreen extends StatefulWidget {
  final int initialTabBarIndex;
  const LogScreen({super.key, this.initialTabBarIndex = 0});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  final _loggers = [Logs.app, Logs.downloader, Logs.player];
  late int _selected = widget.initialTabBarIndex >= 0 && widget.initialTabBarIndex < _loggers.length
      ? widget.initialTabBarIndex : 0;
  bool _saving = false;

  Future<void> _save(AppLocalizations loc) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final downloadPath = await DownloaderHelper().getDownloadsPath();
      final dir = Directory('$downloadPath/logs/${Logs.app.session}/');
      await dir.create(recursive: true);
      for (final logger in _loggers) {
        logger.log('Saving ${logger.tag} log');
        await File('${dir.path}/${logger.tag}.txt').writeAsString(
          logger.logNotifier.value.join('\n'), mode: FileMode.append,
        );
      }
      if (mounted) AppNotification.success(loc.logSavedToDownloads);
    } on FileSystemException catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.nsLogSaveFailed));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final logger = _loggers[_selected];
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(title: loc.logTitle, actions: [
        AppIconButton(
          icon: _saving ? AppIcons.hourglass : AppIcons.download04,
          tooltip: loc.logSaveTooltip,
          onPressed: _saving ? null : () => _save(loc),
        ),
      ]),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(children: [
                FluentSegmented<int>(
                  margin: EdgeInsets.zero,
                  selected: _selected,
                  values: const [0, 1, 2],
                  labelOf: (index) => _loggers[index].tag,
                  onChanged: (index) => setState(() => _selected = index),
                ),
                const SizedBox(height: AppSpacing.md),
                Expanded(child: AppSurface(
                  child: ValueListenableBuilder<List<String>>(
                    valueListenable: logger.logNotifier,
                    builder: (context, logs, _) {
                      if (logs.isEmpty) {
                        return Center(child: Text(loc.logNoLogsYet, style: palette.typography.bodySub));
                      }
                      return ListView.builder(
                        key: PageStorageKey(logger.tag),
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        itemCount: logs.length + 1,
                        itemBuilder: (_, index) {
                          if (index == 0) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                              child: Text(loc.logEntryCount(logs.length), style: palette.typography.caption),
                            );
                          }
                          return SelectableText(logs[index - 1],
                              style: palette.typography.body.copyWith(fontFamily: 'monospace', fontSize: 13));
                        },
                      );
                    },
                  ),
                )),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
