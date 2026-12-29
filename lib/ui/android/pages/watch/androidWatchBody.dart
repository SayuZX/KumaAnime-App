import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/database/nova_store.dart';

import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/watch/androidWatchSocialTabs.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';

class AndroidWatchBody extends StatefulWidget {
  final bool youtube;
  final PlayerDataProvider dataProvider;
  final Widget player;
  final VoidCallback onDownload;
  final Future<void> Function(int index) onChangeEpisode;
  final bool loadingEpisode;

  const AndroidWatchBody({
    super.key,
    required this.youtube,
    required this.dataProvider,
    required this.player,
    required this.onDownload,
    required this.onChangeEpisode,
    required this.loadingEpisode,
  });

  @override
  State<AndroidWatchBody> createState() => _AndroidWatchBodyState();
}

class _AndroidWatchBodyState extends State<AndroidWatchBody> {
  double _minimizeDrag = 0;
  bool _minimizeDragging = false;
  int? _accessIndex;
  bool _earlyAccess = false;
  final _episodes = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.dataProvider.addListener(_onEpisodeChanged);
    _selectEpisode(widget.dataProvider.state.currentEpIndex);
  }

  @override
  void didUpdateWidget(covariant AndroidWatchBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.youtube && widget.youtube) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealEpisode(widget.dataProvider.state.currentEpIndex);
      });
    }
    if (oldWidget.dataProvider != widget.dataProvider) {
      oldWidget.dataProvider.removeListener(_onEpisodeChanged);
      widget.dataProvider.addListener(_onEpisodeChanged);
      _selectEpisode(widget.dataProvider.state.currentEpIndex);
    }
  }

  @override
  void dispose() {
    widget.dataProvider.removeListener(_onEpisodeChanged);
    _episodes.dispose();
    super.dispose();
  }

  void _onEpisodeChanged() {
    final index = widget.dataProvider.state.currentEpIndex;
    if (_accessIndex == index) return;
    setState(() => _selectEpisode(index));
  }

  void _selectEpisode(int index) {
    _accessIndex = index;
    _earlyAccess = false;
    _loadAccess(index);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealEpisode(index));
  }

  double get _extent => MediaQuery.textScalerOf(context).scale(32) + 48;

  void _revealEpisode(int index) {
    if (!mounted || !_episodes.hasClients || _accessIndex != index) return;
    final position = _episodes.position;
    final start = 16 + index * _extent;
    if (start >= position.pixels && start + _extent <= position.pixels + position.viewportDimension) return;
    final target = (start - (position.viewportDimension - _extent) / 2).clamp(0.0, position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context) || AppAnimations.normal == Duration.zero) {
      _episodes.jumpTo(target);
    } else {
      _episodes.animateTo(target, duration: AppAnimations.normal, curve: AppAnimations.curve);
    }
  }

  Future<void> _loadAccess(int index) async {
    try {
      final snap = await NovaStore.instance
          .collection('content_access')
          .doc(widget.dataProvider.contentAccessDocId(index))
          .get();
      final data = snap.data();
      final release = data?['releaseAt'];
      final releaseAt = release is Timestamp ? release.toDate() : null;
      final marked = data?['earlyAccess'] == true &&
          (releaseAt == null || releaseAt.isAfter(DateTime.now()));
      if (!mounted || _accessIndex != index) return;
      setState(() => _earlyAccess = marked);
    } catch (_) {
      if (!mounted || _accessIndex != index) return;
      setState(() => _earlyAccess = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.youtube) return widget.player;

    final loc = AppLocalizations.of(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final reduced = AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);

    return AnimatedContainer(
      duration: _minimizeDragging || reduced ? Duration.zero : AppAnimations.normal,
      curve: AppAnimations.curve,
      transform: reduced ? null : (Matrix4.translationValues(0, _minimizeDrag, 0)
        ..scaleByDouble(1 - (_minimizeDrag / screenHeight) * 0.12,
            1 - (_minimizeDrag / screenHeight) * 0.12, 1, 1)),
      transformAlignment: Alignment.topCenter,
      child: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final video = _playerFrame(screenHeight);
          final details = AndroidWatchSocialTabs(
            animeId: widget.dataProvider.showId,
            title: widget.dataProvider.showTitle,
            onDownload: widget.onDownload,
            header: _header(loc),
          );
          if (constraints.maxWidth >= 560 && constraints.maxWidth > constraints.maxHeight) {
            return Row(children: [
              Expanded(child: Center(child: video)),
              SizedBox(width: (constraints.maxWidth * .4).clamp(232.0, 340.0), child: details),
            ]);
          }
          return Column(children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight * .54),
              child: video,
            ),
            Expanded(child: details),
          ]);
        }),
      ),
    );
  }

  Widget _playerFrame(double screenHeight) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (details) => setState(() => _minimizeDragging = true),
      onVerticalDragUpdate: (details) {
        setState(() => _minimizeDrag = (_minimizeDrag + details.delta.dy).clamp(0.0, screenHeight));
      },
      onVerticalDragEnd: (details) {
        final fling = (details.primaryVelocity ?? 0) > 700;
        if (_minimizeDrag > 140 || fling) {
          Navigator.of(context).maybePop();
        } else {
          setState(() {
            _minimizeDragging = false;
            _minimizeDrag = 0;
          });
        }
      },
      onVerticalDragCancel: () => setState(() {
        _minimizeDragging = false;
        _minimizeDrag = 0;
      }),
      child: Container(
        color: AppTokens.scrim.withValues(alpha: 1),
        child: ClipRect(
          child: AspectRatio(aspectRatio: 16 / 9, child: widget.player),
        ),
      ),
    );
  }

  Widget _header(AppLocalizations loc) {
    final dp = widget.dataProvider;
    final i = dp.state.currentEpIndex;
    final movie = dp.contentKind == ContentKind.movie && dp.epLinks.length <= 1;
    final episode = dp.epLinks.elementAtOrNull(i);
    final title = episode?.episodeTitle?.trim() ?? '';
    final caption = movie ? loc.tcMovieLabel : episode == null ? '' : loc.tcEpisodeNumber(episode.episodeNumber);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Icon(Icons.graphic_eq_rounded, size: 18, color: AppTokens.accent),
            Text(loc.pcNowPlaying, style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700)),
            if (caption.isNotEmpty) Text(caption, style: AppTypography.bodyStrong),
            if (_earlyAccess) FluentPill(label: loc.earlyAccessBadge, color: AppTokens.warning),
            if (widget.loadingEpisode) AppLoading(size: 16, color: AppTokens.accent),
          ]),
        ),
        if (!movie && title.isNotEmpty && title != dp.showTitle && title != caption)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTypography.bodySub),
          ),
        if (dp.epLinks.length > 1) ...[
          const SizedBox(height: 12),
          Semantics(label: loc.pcEpisodeStrip, child: _episodeStrip()),
        ],
      ]),
    );
  }

  Widget _episodeStrip() {
    final dp = widget.dataProvider;
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(20) + 32,
      child: ListView.builder(
        controller: _episodes,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemExtent: _extent,
        itemCount: dp.epLinks.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: EpisodeButton(
            number: dp.epLinks[index].episodeNumber,
            selected: index == dp.state.currentEpIndex,
            onPressed: widget.loadingEpisode ? null : () => widget.onChangeEpisode(index),
          ),
        ),
      ),
    );
  }
}
