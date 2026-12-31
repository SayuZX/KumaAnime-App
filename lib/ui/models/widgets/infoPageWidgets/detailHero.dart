import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/watch_launch.dart';

/// The header grows with the title and the user's text size, independently of
/// the artwork. Only the navigation bar follows the scroll position.
class DetailView extends StatefulWidget {
  const DetailView({
    super.key,
    required this.title,
    required this.hero,
    required this.slivers,
    this.onSaveBanner,
  });

  final String title;
  final Widget hero;
  final List<Widget> slivers;
  final VoidCallback? onSaveBanner;

  @override
  State<DetailView> createState() => _DetailViewState();
}

class _DetailViewState extends State<DetailView> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final inset = (_detailGutter(width) - AppSpacing.lg).clamp(
      0.0,
      double.infinity,
    );
    final reduce =
        AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: palette.background,
      child: Stack(
        children: [
          CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(child: widget.hero),
              SliverSafeArea(
                top: false,
                sliver: SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      ...widget.slivers,
                      const SliverToBoxAdapter(
                        child: SizedBox(height: AppSpacing.xxxl),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          ListenableBuilder(
            listenable: _scroll,
            child: Text(
              widget.title,
              style: palette.typography.bodyStrong,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            builder: (context, title) {
              final offset = _scroll.hasClients ? _scroll.offset : 0.0;
              final opacity = reduce
                  ? (offset >= 120 ? 1.0 : 0.0)
                  : ((offset - 72) / 72).clamp(0.0, 1.0);
              final barRow = SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: inset + AppSpacing.md,
                    vertical: AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      AppIconButton(
                        backgroundColor: opacity > .5
                            ? palette.layer
                            : NovaPalette.mediaScrim,
                        tooltip: loc.imGoBack,
                        color: opacity > 0.5
                            ? palette.text
                            : AppTokens.overlayIcon,
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Directionality.of(context) == TextDirection.rtl
                            ? AppIcons.arrowRight01
                            : AppIcons.arrowLeft01,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Opacity(opacity: opacity, child: title),
                      ),
                      WatchLaunch(
                        title: widget.title,
                        backgroundColor: opacity > .5 ? palette.layer : NovaPalette.mediaScrim,
                        color: opacity > .5 ? palette.text : AppTokens.overlayIcon,
                      ),
                      if (widget.onSaveBanner != null)
                        AppIconButton(
                          backgroundColor: opacity > .5
                              ? palette.layer
                              : NovaPalette.mediaScrim,
                          tooltip: loc.imBannerTitle(widget.title),
                          color: opacity > 0.5
                              ? palette.text
                              : AppTokens.overlayIcon,
                          onPressed: widget.onSaveBanner,
                          icon: Icons.image_outlined,
                        ),
                    ],
                  ),
                ),
              );
              if (opacity <= 0.02) return barRow;
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.background.withValues(alpha: opacity),
                  border: Border(
                    bottom: BorderSide(
                      color: palette.stroke.withValues(alpha: opacity),
                    ),
                  ),
                ),
                child: barRow,
              );
            },
          ),
        ],
      ),
    );
  }
}

double _detailGutter(double width) =>
    width > 1088 ? (width - 1024) / 2 : AppSpacing.gutter(width);

class DetailHero extends StatelessWidget {
  const DetailHero({
    super.key,
    required this.title,
    required this.poster,
    required this.metadata,
    required this.actions,
    this.banner,
    this.subtitle,
    this.rating,
    this.onLongPress,
  });

  final String title;
  final String poster;
  final String? banner;
  final String? subtitle;
  final String? rating;
  final List<String?> metadata;
  final Widget actions;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final bg = palette.background;
    final hasBanner = banner?.trim().isNotEmpty ?? false;
    final score = rating?.trim() ?? '';
    final facts = metadata
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .join('  ·  ');
    final alternate = subtitle?.trim() ?? '';
    final hasPoster = poster.trim().isNotEmpty;
    final hasArt = hasBanner || hasPoster;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final wide = width >= 720;
        final gutter = _detailGutter(width);
        final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
        final reveal = !hasArt
            ? AppSpacing.md
            : wide
            ? 48.0
            : (width * .32).clamp(84.0, 164.0);
        final showPoster =
            hasPoster &&
            width >= 320 &&
            (wide || MediaQuery.textScalerOf(context).scale(16) < 24);
        final posterWidth = wide ? 148.0 : (width * .23).clamp(76.0, 112.0);
        final headline = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: palette.typography.display.copyWith(
                  fontSize: wide ? 34 : 24,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.6,
                ),
              ),
            ),
            if (alternate.isNotEmpty && alternate != title) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(alternate, style: palette.typography.bodySub),
            ],
            if (score.isNotEmpty || facts.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (score.isNotEmpty)
                    AppSurface(
                      radius: AppRadius.sm,
                      border: false,
                      color: Color.alphaBlend(
                        palette.warningSoft,
                        palette.layer,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.star_rounded,
                            color: palette.warning,
                            size: 16,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(
                              score,
                              semanticsLabel:
                                  '${AppLocalizations.of(context).imRating}: $score',
                              style: palette.typography.caption.copyWith(
                                color: palette.text,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (facts.isNotEmpty)
                    Text(
                      facts,
                      style: palette.typography.caption.copyWith(height: 1.45),
                    ),
                ],
              ),
            ],
            if (wide) ...[
              const SizedBox(height: AppSpacing.lg),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: actions,
              ),
            ],
          ],
        );
        return Stack(
          children: [
            if (hasArt)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: wide ? 0 : null,
                height: wide ? null : top + reveal + 80,
                child: GestureDetector(
                  onLongPress: onLongPress,
                  child: ExcludeSemantics(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FluentPoster(
                          url: hasBanner ? banner : poster,
                          width: width,
                          radius: 0,
                          alignment: hasBanner
                              ? Alignment.center
                              : const Alignment(0, -.68),
                        ),
                        if (wide)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: AlignmentDirectional.centerStart,
                                end: AlignmentDirectional.centerEnd,
                                colors: [
                                  bg,
                                  bg.withValues(alpha: .94),
                                  bg.withValues(alpha: 0),
                                ],
                                stops: const [0, .64, 1],
                              ),
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black38,
                                bg.withValues(alpha: 0),
                                bg.withValues(alpha: wide ? .5 : .96),
                                bg,
                              ],
                              stops: wide
                                  ? const [0, .28, .8, 1]
                                  : const [0, .34, .72, 1],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  gutter,
                  kToolbarHeight + reveal,
                  gutter,
                  AppSpacing.sm,
                ),
                child: AppEntrance(
                  index: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showPoster) ...[
                            ExcludeSemantics(
                              child: AppSurface(
                                radius: AppRadius.md,
                                shadowLevel: 2,
                                border: false,
                                child: FluentPoster(
                                  url: poster,
                                  width: posterWidth,
                                  height: posterWidth * 1.5,
                                  radius: 0,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: wide ? AppSpacing.xxl : AppSpacing.md,
                            ),
                          ],
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: hasArt && !wide ? AppSpacing.xl : 0,
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: wide
                                        ? width * .44
                                        : double.infinity,
                                  ),
                                  child: headline,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (!wide) ...[
                        const SizedBox(height: AppSpacing.md),
                        actions,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class EpisodeButton extends StatelessWidget {
  const EpisodeButton({
    super.key,
    required this.number,
    required this.selected,
    required this.onPressed,
    this.watched = false,
  });

  final int number;
  final bool selected;
  final bool watched;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final label = [
      loc.tcEpisodeNumber(number),
      if (watched) selected ? loc.adLastWatched : loc.langWatched,
    ];
    final foreground = selected ? palette.onAccent : palette.text;
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: foreground,
          disabledForegroundColor: foreground.withValues(alpha: .65),
          backgroundColor: selected
              ? palette.accent
              : watched
              ? Color.alphaBlend(palette.accentSoft, palette.layer)
              : palette.layer,
          side: BorderSide(color: selected ? palette.accent : palette.stroke),
          minimumSize: const Size(56, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected || watched) ...[
              Icon(
                selected ? Icons.play_arrow_rounded : Icons.check_rounded,
                size: 16,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                '$number',
                semanticsLabel: label.join(', '),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DetailSynopsis extends StatefulWidget {
  const DetailSynopsis({super.key, required this.text, required this.title});
  final String text;
  final String title;

  @override
  State<DetailSynopsis> createState() => _DetailSynopsisState();
}

class _DetailSynopsisState extends State<DetailSynopsis> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    if (widget.text.trim().isEmpty) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    final style = palette.typography.bodySub.copyWith(height: 1.55);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final measure = TextPainter(
              text: TextSpan(
                text: widget.text,
                style: DefaultTextStyle.of(context).style.merge(style),
              ),
              maxLines: 3,
              textScaler: MediaQuery.textScalerOf(context),
              textDirection: Directionality.of(context),
            )..layout(maxWidth: constraints.maxWidth);
            final canExpand = measure.didExceedMaxLines;
            measure.dispose();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(widget.title, style: palette.typography.subtitle),
                ),
                const SizedBox(height: 8),
                AppAnimatedSize(
                  duration: AppAnimations.normal,
                  alignment: Alignment.topCenter,
                  child: Text(
                    widget.text,
                    style: style,
                    maxLines: _expanded ? null : 3,
                    overflow: _expanded
                        ? TextOverflow.clip
                        : TextOverflow.ellipsis,
                  ),
                ),
                if (canExpand)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: palette.text,
                      minimumSize: const Size(48, 48),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: AppSwap(
                      child: Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        key: ValueKey(_expanded),
                      ),
                    ),
                    label: Text(_expanded ? loc.imShowLess : loc.imShowMore),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
