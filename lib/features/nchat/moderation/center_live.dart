part of 'center.dart';

/// One authenticated read per visible route. A changing search, page or
/// session invalidates the in-flight result, including its action permissions.
class _LiveView extends StatefulWidget {
  const _LiveView({
    required this.repository,
    required this.title,
    required this.action,
    this.fields = const {},
    this.header,
    required this.builder,
  });
  final ModerationRepository repository;
  final String title, action;
  final ModRow fields;
  final Widget? header;
  final Widget Function(BuildContext, _LiveViewState, ModRow) builder;

  @override
  State<_LiveView> createState() => _LiveViewState();
}

class _LiveViewState extends State<_LiveView> with WidgetsBindingObserver {
  StreamSubscription<void>? _subscription;
  Timer? _timer;
  ModRow? _result;
  Object? _error;
  int _generation = 0;
  bool _visible = false, _paused = false, _loading = false, _dirty = false;
  bool _signedOut = false, _saving = false;

  _LiveView get request => widget;
  bool get _current => !_signedOut && widget.repository.current();
  bool get _emptyQuery =>
      widget.action == 'users' && widget.fields['query'] == '';
  bool get _active => mounted && _visible && !_paused;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Opaque routes mute their predecessors. Menus and text selection
    // overlays leave them active, so they must not erase the current draft.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _visible) return;
    _visible = visible;
    _restart();
  }

  @override
  void didUpdateWidget(_LiveView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ownerChanged = widget.repository != oldWidget.repository;
    if (ownerChanged) _signedOut = false;
    if (ownerChanged ||
        widget.action != oldWidget.action ||
        !mapEquals(widget.fields, oldWidget.fields)) {
      _restart();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && state != AppLifecycleState.paused)
      return;
    _paused = state == AppLifecycleState.paused;
    setState(_restart);
  }

  void _stop() {
    _generation++;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _loading = _dirty = _saving = false;
  }

  void _restart() {
    _stop();
    _result = null;
    _error = null;
    if (!_active || _emptyQuery) return;
    _refresh();
  }

  void setSaving(bool saving) {
    setState(() {
      _saving = saving;
      _dirty = false;
    });
  }

  void _refresh() {
    if (!_active || _emptyQuery) return;
    if (!_current) {
      _stop();
      setState(() {
        _signedOut = true;
        _result = null;
      });
      return;
    }
    if (_loading || _saving) {
      _dirty = true;
      return;
    }
    _timer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    _subscription ??= widget.repository.changes().listen(
      (_) => _refresh(),
      onError: (Object error) {
        if (!_active) return;
        // A demoted viewer may lose the live grant before the read finishes.
        if (error is NovaMemberException &&
            const {
              'permission-denied',
              'unauthenticated',
            }.contains(error.code)) {
          _signedOut = true;
        }
        _refresh();
      },
      onDone: () {
        _subscription = null;
        if (_active && !_current) _refresh();
      },
    );
    _load(_generation);
  }

  Future<void> _load(int generation) async {
    ModRow? result;
    Object? failure;
    try {
      result = await widget.repository.request(widget.action, widget.fields);
    } on Exception catch (error) {
      failure = error;
    }
    if (!_active || generation != _generation) return;
    if (!_current) {
      _refresh();
      return;
    }
    if (failure is NovaMemberException &&
        const {'unauthenticated', 'permission-denied'}.contains(failure.code)) {
      _signedOut = true;
      _stop();
    } else if (_dirty) {
      _dirty = false;
      _load(generation);
      return;
    } else if (result != null) {
      _schedule(result);
    }
    setState(() {
      _error = failure;
      _result = result;
      _loading = false;
    });
  }

  void _schedule(ModRow data) {
    // Use the server's clock for expiring restrictions, never the phone's.
    var wait = const Duration(seconds: 45);
    if (data['serverTimeMs'] case final int now) {
      final rows = data['violations'] ?? data['rows'];
      if (rows is List) {
        for (final row in rows) {
          if (row['status'] != 'active') continue;
          final end = row['expiresAt'];
          if (end is int && end > now && end - now < wait.inMilliseconds) {
            wait = Duration(milliseconds: end - now);
          }
        }
      }
    }
    _timer = Timer(wait, _refresh);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  List<Widget> get _actions => [
    if (_current && !_emptyQuery)
      AppIconButton(
        icon: AppIcons.refresh,
        tooltip: AppLocalizations.of(context).plRefresh,
        onPressed: _loading || _saving ? null : _refresh,
      ),
  ];

  Widget hub(List<Widget> children) => HubScaffold(
    title: widget.title,
    actions: _actions,
    busy: _saving,
    children: [
      if (_loading)
        const LinearProgressIndicator()
      else
        const SizedBox.shrink(),
      ...children,
    ],
  );

  Widget list({
    int count = 0,
    Widget Function(int)? item,
    Widget? intro,
    Widget? footer,
    Widget? feedback,
    String? section,
  }) {
    final colors = context.appColors;
    final l = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: FluentAppBar(title: widget.title, actions: _actions),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
              ),
              child: CustomScrollView(
                key: ValueKey((
                  section,
                  widget.fields['queue'],
                  widget.fields['cursor'],
                )),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: AppSpacing.md),
                        if (_current && widget.header != null) widget.header!,
                        if (_loading && _result != null)
                          const LinearProgressIndicator(),
                        ?intro,
                        const SizedBox(height: AppSpacing.sm),
                      ],
                    ),
                  ),
                  if (count == 0)
                    SliverToBoxAdapter(
                      child:
                          feedback ??
                          NovaFeedback(message: l.modLabel('noResults')),
                    )
                  else
                    SliverList.separated(
                      itemCount: count,
                      itemBuilder: (_, i) => item!(i),
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: colors.divider),
                    ),
                  if (footer != null) SliverToBoxAdapter(child: footer),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.xxxl),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final result = _result;
    if (_current && result != null)
      return widget.builder(context, this, result);
    final feedback = !_current
        ? NovaFeedback(error: true, message: l.reqDenied)
        : _emptyQuery || !_active
        ? const SizedBox.shrink()
        : _error == null
        ? const Center(child: AppLoading())
        : NovaFeedback(
            error: true,
            message: standingError(l, _error),
            actionLabel: l.retry,
            onAction: _refresh,
          );
    return widget.header == null ? hub([feedback]) : list(feedback: feedback);
  }
}
