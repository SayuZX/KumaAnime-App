import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/design_system/design_system.dart' show NovaCard;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/admin.dart';
import '../browse/presentation.dart';
import '../content.dart';
import 'controller.dart';
import 'controls.dart';
import 'display.dart';
import 'preferences.dart';
import 'reading.dart';
import 'viewport.dart';

export 'controller.dart' show NovaReaderController;

class NovaReaderPage extends StatefulWidget {
  const NovaReaderPage({
    super.key,
    required this.item,
    required this.unit,
    required this.units,
    this.nextPage,
    this.repository,
  });
  final ContentRepository? repository;
  final ContentItem item;
  final ContentUnit unit;
  final List<ContentUnit> units;
  final int? nextPage;
  @override
  State<NovaReaderPage> createState() => _NovaReaderPageState();
}

class _NovaReaderPageState extends State<NovaReaderPage>
    with WidgetsBindingObserver {
  late final _reader = NovaReaderController(
    item: widget.item,
    unit: widget.unit,
    units: widget.units,
    nextPage: widget.nextPage,
    repository: widget.repository,
  );
  late final _display = ReaderDisplay(_step, () {
    if (mounted)
      AppNotification.warning(AppLocalizations.of(context).readerDeviceFailed);
  });
  final _elapsed = ValueNotifier<int>(0);
  final _clock = Stopwatch();
  Timer? _tick;
  int _reminder = 0, _due = 0;
  bool _foreground = true,
      _chrome = true,
      _drawer = false,
      _sheet = false,
      _ready = false;
  GlobalKey<ReaderViewportState> _view = GlobalKey();
  Object? _layout;
  bool get _reading =>
      _foreground && _reader.active != null && !_drawer && !_sheet;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reader.onSaveError = () {
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).readerSaveFailed);
    };
    _reader.addListener(_changed);
    unawaited(_start());
  }

  Future<void> _start() async {
    await _display.start();
    if (!mounted) return;
    _ready = true;
    await _reader.start();
  }

  void _changed() {
    if (!mounted) return;
    if (_reader.active == null) {
      _display.release();
      if (_reader.error != null) _chrome = true;
    }
    _sync();
    setState(() {});
  }

  void _sync() {
    if (!_ready) return;
    if (_reading && !_clock.isRunning) {
      _clock.start();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        _elapsed.value = _clock.elapsed.inMinutes;
        if (_reminder > 0 && _clock.elapsed.inSeconds >= _due) {
          _reminder = 0;
          _show(true);
          AppNotification.info(AppLocalizations.of(context).readerBreak);
        }
      });
    } else if (!_reading && _clock.isRunning) {
      _clock.stop();
      _tick?.cancel();
    }
    _display.apply(
      _reader.settings,
      active:
          _foreground &&
          (_reader.active != null || _reader.loading && _layout != null),
      immersive: _reading && !_chrome,
      intercept: _reading,
    );
  }

  void _show(bool yes) {
    setState(() => _chrome = yes);
    _sync();
  }

  void _step(int delta) {
    if (!_reading || ModalRoute.of(context)?.isCurrent != true) return;
    _view.currentState?.step(delta);
  }

  void _boundary(int direction) {
    if (!_reading || _reader.loadingMore) return;
    if (direction > 0 &&
        _reader.settings.autoNext &&
        _reader.next &&
        _reader.complete) {
      unawaited(_nextChapter());
      return;
    }
    _show(true);
    if (direction > 0) {
      final loc = AppLocalizations.of(context);
      AppNotification.info(
        _reader.complete ? loc.readerEnd : loc.readerPageError,
      );
    }
  }

  Future<void> _nextChapter() async {
    final chapter = _reader.active;
    await _reader.adjacent(1);
    if (!mounted || !_reading || _reader.active != chapter) return;
    _show(true);
    final loc = AppLocalizations.of(context);
    if (_reader.moreFailed) {
      AppNotification.error(loc.readerError);
    } else if (!_reader.next) {
      AppNotification.info(loc.readerEnd);
    }
  }

  Future<void> _options() async {
    _sheet = true;
    _sync();
    await AppBottomSheet.show<void>(
      context,
      title: AppLocalizations.of(context).readerOptions,
      child: ReaderPreferences(
        reader: _reader,
        display: _display,
        timer: _reminder,
        setTimer: (minutes) {
          _reminder = minutes;
          _due = _clock.elapsed.inSeconds + minutes * 60;
        },
      ),
    );
    if (!mounted) return;
    _sheet = false;
    _sync();
  }

  @override
  void didHaveMemoryPressure() {
    _display.release();
    if (!_display.lowMemory) setState(() => _display.lowMemory = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active == _foreground) return;
    _foreground = active;
    if (active) {
      _reader.checkAccess();
      _display.resume();
    } else {
      _reader.flush();
      _display.pause();
    }
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reader.removeListener(_changed);
    _tick?.cancel();
    _clock.stop();
    _elapsed.dispose();
    _display.close(_reader.settings);
    _reader.dispose();
    super.dispose();
  }

  Widget _failure(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final unit = _reader.requested;
    final url = unit.url.isEmpty ? widget.item.url : unit.url;
    final error = _reader.error;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 72, 16, 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: NovaCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppIcon(
                  AppIcons.imageNotFound01,
                  size: AppIconSize.illustration,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  switch (error) {
                    'missing_download' => loc.readerMissing,
                    'expired' => loc.readerExpired,
                    'account' => loc.readerAccount,
                    'rights' || 'permission-denied' => loc.readerRights,
                    _ => loc.readerError,
                  },
                  textAlign: TextAlign.center,
                  style: context.appColors.typography.bodyStrong,
                ),
                const SizedBox(height: AppSpacing.md),
                if (error != 'account')
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () => _reader.open(unit, refresh: true),
                        icon: const AppIcon(AppIcons.refresh),
                        label: Text(loc.readerRetry),
                      ),
                      if (url.isNotEmpty && widget.item.data['offline'] != true)
                        TextButton(
                          onPressed: () => openSource(context, url),
                          child: Text(loc.cbSource),
                        ),
                      TextButton(
                        onPressed: () =>
                            reportContent(context, widget.item, unit: unit),
                        child: Text(loc.cbReport),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _art(BuildContext context, Size size, bool reduce) {
    final settings = _reader.settings;
    final unit = _reader.active!;
    final budget = ReaderBudget(
      low:
          _display.lowMemory ||
          isLowBattery ||
          NChatSettings.instance.flag('dataSaver'),
      quality: settings.quality,
    );
    final layout = (
      unit,
      size,
      settings.mode,
      settings.reverse,
      settings.gap,
      settings.crop,
      budget.pixels,
      captionScale: unit.data['pageCaptions'] == null
          ? null
          : MediaQuery.textScalerOf(context),
    );
    if (_layout != layout) {
      _layout = layout;
      _view = GlobalKey();
    }
    final direction = _reader.direction * (_reader.settings.reverse ? -1 : 1);
    return TweenAnimationBuilder<double>(
      key: ObjectKey(unit),
      tween: Tween(begin: 1, end: 0),
      duration: reduce ? Duration.zero : AppAnimations.page,
      curve: AppAnimations.enter,
      builder: (context, t, child) => FractionalTranslation(
        translation: settings.mode.horizontalAxis
            ? Offset(direction * .13 * t, 0)
            : Offset(0, direction * .12 * t),
        child: child,
      ),
      child: ReaderViewport(
        key: _view,
        reader: _reader,
        budget: budget,
        onChrome: () => _show(!_chrome),
        onBoundary: _boundary,
        urls: unit.pages,
        local: _reader.local,
      ),
    );
  }

  Widget _toolbar(Widget child, bool visible, bool reduce, {required bool top}) =>
      Align(
        alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : Offset(0, top ? -1 : 1),
            duration: reduce ? Duration.zero : AppAnimations.normal,
            curve: AppAnimations.curve,
            child: child,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final settings = _reader.settings;
    final colors = context.appColors;
    final ready = _reader.active != null;
    final visible = !ready || _chrome;
    final illustrated = _reader.active?.data['pageCaptions'] != null;
    final reduce = AppAnimations.disabled(context);
    final paper = switch (settings.paper) {
      ReaderPaper.black => AppColors.amoled.background,
      ReaderPaper.white => AppColors.light.background,
      ReaderPaper.warm => Color.alphaBlend(
        AppColors.light.peach.withValues(alpha: .18),
        AppColors.light.background,
      ),
      ReaderPaper.theme => colors.background,
    };
    final reverse = settings.reverse;
    final bar = ReaderBar(
      reader: _reader,
      settings: _options,
      hide: () => _show(false),
    );
    final footer = ReaderFooter(
      key: ObjectKey(_reader.active),
      reader: _reader,
      elapsed: _elapsed,
      step: _step,
      jump: (index) => _view.currentState?.jump(index),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _step(reverse ? 1 : -1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _step(reverse ? -1 : 1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (!(_view.currentState?.resetZoom() ?? false)) _show(true);
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: ready ? paper : colors.background,
          drawerEnableOpenDragGesture: false,
          drawer: _reader.error == 'account'
              ? null
              : ReaderDrawer(
                  reader: _reader,
                  onJump: (index) => _view.currentState?.jump(index),
                ),
          onDrawerChanged: (open) {
            _drawer = open;
            _sync();
          },
          body: Column(
            children: [
              if (illustrated) Offstage(offstage: !visible, child: bar),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (ready)
                      LayoutBuilder(
                        builder: (context, box) =>
                            _art(context, box.biggest, reduce),
                      )
                    else if (_reader.loading)
                      const Center(child: AppLoading())
                    else
                      _failure(context),
                    if (ready && settings.night)
                      IgnorePointer(
                        child: ColoredBox(
                          color: AppColors.amoled.background.withValues(alpha: .34),
                        ),
                      ),
                    if (!illustrated) ...[
                      _toolbar(bar, visible, reduce, top: true),
                      if (ready) _toolbar(footer, visible, reduce, top: false),
                    ],
                  ],
                ),
              ),
              if (illustrated && visible)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .48,
                  ),
                  child: footer,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
