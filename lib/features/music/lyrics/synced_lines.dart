part of '../../../ui/pages/music/musicFullPlayer.dart';

class _SyncedLines extends StatefulWidget {
  const _SyncedLines(this.music, this.lyrics, this.style, this.align);
  final MusicController music;
  final LyricsData lyrics;
  final TextStyle style;
  final TextAlign align;

  @override
  State<_SyncedLines> createState() => _SyncedLinesState();
}

class _SyncedLinesState extends State<_SyncedLines> {
  static const _anchor = .085;
  static const _center = ValueKey('current-verse');
  final _scroll = ScrollController(keepScrollOffset: false);
  final _rows = <int, GlobalKey>{};
  Timer? _resumeTimer;
  bool _following = true;
  late int _index;
  late int _origin;
  Key _viewport = UniqueKey();

  int get _active => widget.lyrics.activeLineIndex(
    widget.music.position.value,
    offsetMs: widget.music.lyricsOffsetMs,
  );

  @override
  void initState() {
    super.initState();
    _index = _active;
    _origin = math.max(0, _index);
    widget.music.position.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Wrapping can change after a resize even when playback is paused.
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    if (_following && _rows.isNotEmpty) _recenter();
  }

  @override
  void didUpdateWidget(_SyncedLines oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.music != oldWidget.music) {
      oldWidget.music.position.removeListener(_sync);
      widget.music.position.addListener(_sync);
    }
    final index = _active;
    if (widget.lyrics != oldWidget.lyrics) {
      _resumeTimer?.cancel();
      _following = true;
      _index = index;
      _recenter();
    } else if (_index != index || widget.style != oldWidget.style) {
      _index = index;
      if (_following) _reveal();
    }
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    widget.music.position.removeListener(_sync);
    _scroll.dispose();
    super.dispose();
  }

  void _sync() {
    final index = _active;
    if (index == _index) return;
    setState(() => _index = index);
    if (_following) _reveal();
  }

  // The two lazy slivers grow outwards from this cue. A distant seek never
  // needs to guess the heights of wrapped lines or build every skipped row.
  void _recenter() {
    _origin = math.max(0, _index);
    _viewport = UniqueKey();
    _rows.clear();
  }

  void _reveal() {
    final target = math.max(0, _index);
    if (_rows[target]?.currentContext == null) {
      _recenter();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_following || target != math.max(0, _index)) return;
      final row = _rows[target]?.currentContext?.findRenderObject();
      if (row == null) {
        setState(_recenter);
        return;
      }
      // The viewport anchor already supplies the leading inset.
      _scroll.position.ensureVisible(
        row,
        duration: AppAnimations.disabled(context)
            ? Duration.zero
            : AppAnimations.page,
        curve: AppAnimations.curve,
      );
    });
  }

  void _resume() {
    _resumeTimer?.cancel();
    setState(() => _following = true);
    _reveal();
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    if ((event is ScrollStartNotification && event.dragDetails != null) ||
        (event is UserScrollNotification &&
            event.direction != ScrollDirection.idle)) {
      _resumeTimer?.cancel();
      if (_following) setState(() => _following = false);
    } else if (!_following && event is ScrollEndNotification) {
      _resumeTimer?.cancel();
      _resumeTimer = Timer(const Duration(seconds: 3), _resume);
    }
    return false;
  }

  void _seek(int index) {
    final music = widget.music;
    final line = widget.lyrics.syncedLines[index];
    // Keep the provider's clock authoritative, even for a clamped seek.
    _resumeTimer?.cancel();
    if (!_following) setState(() => _following = true);
    if (index == _index) _reveal();
    music.seek(line.timeMs - music.lyricsOffsetMs);
  }

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    final lines = widget.lyrics.syncedLines;
    final colors = context.appColors;
    final reduce = AppAnimations.disabled(context);
    final timing = reduce ? Duration.zero : AppAnimations.normal;
    final centered = widget.align == TextAlign.center;
    final canSeek = !music.failed && music.duration > 0;
    final gap = AppLocalizations.of(context).musicInstrumental;
    final muted = widget.style.copyWith(
      color: colors.text.withValues(
        alpha: MediaQuery.highContrastOf(context) ? .9 : .64,
      ),
    );
    final emphasis = widget.style.copyWith(
      shadows: [
        Shadow(color: colors.text.withValues(alpha: .28), blurRadius: 9),
      ],
    );
    Widget row(int i) {
      final active = i == _index;
      final line = lines[i];
      return Semantics(
        key: _rows.putIfAbsent(i, GlobalKey.new),
        selected: active,
        button: canSeek,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: canSeek ? () => _seek(i) : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xxl,
              vertical: 10,
            ),
            child: AnimatedScale(
              scale: active ? 1 : .94,
              alignment: centered ? Alignment.center : Alignment.centerLeft,
              duration: timing,
              curve: AppAnimations.curve,
              child: AnimatedDefaultTextStyle(
                duration: timing,
                curve: AppAnimations.curve,
                style: active ? emphasis : muted,
                child: Text(
                  line.text.isEmpty ? '•••' : line.text,
                  semanticsLabel: line.text.isEmpty ? gap : null,
                  textAlign: widget.align,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: LayoutBuilder(
            builder: (context, bounds) => CustomScrollView(
              key: _viewport,
              controller: _scroll,
              center: _center,
              anchor: _anchor,
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(height: bounds.maxHeight * _anchor),
                ),
                SliverList.builder(
                  itemCount: _origin,
                  itemBuilder: (_, i) => row(_origin - i - 1),
                ),
                SliverList.builder(
                  key: _center,
                  itemCount: lines.length - _origin,
                  itemBuilder: (_, i) => row(_origin + i),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(height: bounds.maxHeight * (1 - _anchor)),
                ),
              ],
            ),
          ),
        ),
        if (!_following)
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: AppButton.secondary(
                icon: Icons.sync_rounded,
                onPressed: _resume,
                label: Localizations.localeOf(context).languageCode == 'id'
                    ? 'Ikuti lirik'
                    : 'Follow lyrics',
              ),
            ),
          ),
      ],
    );
  }
}
