import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/downloader/downloaderHelper.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class AndroidLogsPage extends StatefulWidget {
  final int initialTab;
  const AndroidLogsPage({super.key, this.initialTab = 0});

  @override
  State<AndroidLogsPage> createState() => _AndroidLogsPageState();
}

class _AndroidLogsPageState extends State<AndroidLogsPage> {
  final List<Logbook> _loggers = [
    Logs.app,
    Logs.messages,
    Logs.player,
    Logs.downloader,
    Logs.subtitle,
  ];

  final ScrollController _scroll = ScrollController();
  final TextEditingController _filterCtrl = TextEditingController();

  late String _selectedTag;
  String _query = '';
  bool _follow = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final idx = (widget.initialTab >= 0 && widget.initialTab < _loggers.length)
        ? widget.initialTab
        : 0;
    _selectedTag = _loggers[idx].tag;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _filterCtrl.dispose();
    super.dispose();
  }

  Logbook get _selected =>
      _loggers.firstWhere((l) => l.tag == _selectedTag, orElse: () => Logs.app);

  List<String> _visible(List<String> logs) {
    if (_query.isEmpty) return logs;
    return logs
        .where((line) => line.toLowerCase().contains(_query))
        .toList(growable: false);
  }

  bool _isError(String line) {
    final l = line.toLowerCase();
    return l.contains('error') ||
        l.contains('failed') ||
        l.contains('exception');
  }

  void _autoScroll() {
    if (!_follow || !_scroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_follow || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _enableLogging() async {
    if (!await saveSettings(SettingsModal(enableLogging: true))) return;
    if (mounted) setState(() {});
  }

  Future<void> _copyAll(AppLocalizations loc) async {
    final logs = _visible(_selected.logNotifier.value);
    if (logs.isEmpty) {
      AppNotification.info(_selected.logNotifier.value.isEmpty
          ? loc.logNoLogsYet
          : loc.logNoMatches);
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: logs.join('\n')));
      if (mounted) AppNotification.success(loc.logCopied);
    } on PlatformException {
      if (mounted) AppNotification.error(loc.nsLogCopyFailed);
    } on MissingPluginException {
      if (mounted) AppNotification.error(loc.nsLogCopyFailed);
    }
  }

  void _clear(AppLocalizations loc) {
    _selected.clearLog();
    AppNotification.success(loc.logCleared);
  }

  Future<void> _saveLogs() async {
    if (_saving) return;
    final loc = AppLocalizations.of(context);
    final snapshots = {
      for (final logger in _loggers)
        if (logger.logNotifier.value.isNotEmpty)
          logger.tag: logger.logNotifier.value,
    };
    if (snapshots.isEmpty) {
      AppNotification.info(loc.logNoLogsYet);
      return;
    }
    setState(() => _saving = true);
    try {
      final downloadPath = await DownloaderHelper().getDownloadsPath();
      final dir = Directory('$downloadPath/logs/${Logs.app.session}/');
      await dir.create(recursive: true);
      for (final entry in snapshots.entries) {
        await File('${dir.path}${entry.key}.txt').writeAsString(
          entry.value.join('\n'),
        );
      }
      if (mounted) AppNotification.success(loc.logSavedToDownloads);
    } on FileSystemException catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.nsLogSaveFailed));
    } on PlatformException catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.nsLogSaveFailed));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final loggingOn = currentUserSettings?.enableLogging ?? false;
    final padding = MediaQuery.paddingOf(context);
    final width = MediaQuery.sizeOf(context).width - padding.horizontal;
    final inset = ((width - 900) / 2).clamp(
      AppSpacing.gutter(width),
      double.infinity,
    );

    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.logTitle,
        actions: [
          AppIconButton(
            icon: _follow ? AppIcons.arrowDown01 : AppIcons.pause,
            tooltip: loc.logFollowTooltip,
            onPressed: () => setState(() => _follow = !_follow),
          ),
          AppIconButton(
            icon: AppIcons.copy01,
            tooltip: loc.logCopyTooltip,
            onPressed: () => _copyAll(loc),
          ),
          AppIconButton(
            icon: AppIcons.delete02,
            tooltip: loc.logClearTooltip,
            onPressed: () => _clear(loc),
          ),
          AppIconButton(
            icon: _saving ? AppIcons.hourglass : AppIcons.download04,
            tooltip: loc.logSaveTooltip,
            onPressed: _saving ? null : _saveLogs,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * 0.6,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: inset,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!loggingOn)
                        AppAnimatedCard(
                          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                          color: Color.alphaBlend(
                            palette.warningSoft,
                            palette.layer,
                          ),
                          padding: const EdgeInsets.all(AppSpacing.md),
                          onTap: _enableLogging,
                          child: Row(
                            children: [
                              AppIcon(
                                AppIcons.alert02,
                                size: AppIconSize.md,
                                color: palette.warning,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      loc.logDisabledTitle,
                                      style: palette.typography.bodyStrong,
                                    ),
                                    Text(
                                      loc.logDisabledBody,
                                      style: palette.typography.caption,
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      loc.logDisabledAction,
                                      style: palette.typography.bodyStrong,
                                    ),
                                  ],
                                ),
                              ),
                              AppIcon(
                                AppIcons.arrowRight01,
                                size: AppIconSize.md,
                                color: palette.textSub,
                              ),
                            ],
                          ),
                        ),
                      SizedBox(
                        height:
                            kMinInteractiveDimension +
                            (MediaQuery.textScalerOf(context).scale(14) - 14)
                                .clamp(0, 40),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.zero,
                          itemCount: _loggers.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, i) {
                            final logger = _loggers[i];
                            return FluentChip(
                              label: logger.tag,
                              selected: logger.tag == _selectedTag,
                              onTap: () =>
                                  setState(() => _selectedTag = logger.tag),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AppSearchField(
                        compact: true,
                        margin: EdgeInsets.zero,
                        controller: _filterCtrl,
                        hint: loc.logSearchHint,
                        debounce: Duration.zero,
                        onChanged: (v) =>
                            setState(() => _query = v.trim().toLowerCase()),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: AppSurface(
                  margin: EdgeInsets.fromLTRB(inset, 0, inset, AppSpacing.lg),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: ValueListenableBuilder<List<String>>(
                    valueListenable: _selected.logNotifier,
                    builder: (context, logs, child) {
                      final visible = _visible(logs);
                      if (logs.isEmpty) {
                        return Center(
                          child: Text(
                            loc.logNoLogsYet,
                            style: palette.typography.body.copyWith(
                              color: palette.textSub,
                            ),
                          ),
                        );
                      }
                      if (visible.isEmpty) {
                        return Center(
                          child: Text(
                            loc.logNoMatches,
                            style: palette.typography.body.copyWith(
                              color: palette.textSub,
                            ),
                          ),
                        );
                      }
                      _autoScroll();
                      return ListView.builder(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: visible.length + 1,
                        itemBuilder: (ctx, index) {
                          if (index == 0) {
                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              child: Text(
                                loc.logEntryCount(visible.length),
                                style: palette.typography.caption,
                              ),
                            );
                          }
                          final line = visible[index - 1];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: SelectableText(
                              line,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: _isError(line)
                                    ? palette.danger
                                    : palette.text,
                                fontFamily: 'monospace',
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
