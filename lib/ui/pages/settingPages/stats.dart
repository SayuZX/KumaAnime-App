import 'dart:math';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class UserStats extends StatefulWidget {
  final UserModal userModal;
  const UserStats({super.key, required this.userModal});

  @override
  State<UserStats> createState() => _UserStatsState();
}

class _UserStatsState extends State<UserStats> {
  AnilistUserStats? _stats;
  bool _failed = false;
  Future<String?>? _banner;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final queries = AnilistQueries();
      final result = await queries.getUserStats(widget.userModal.name);
      if (!mounted) return;
      setState(() {
        _stats = result;
        if (result.genres.isNotEmpty) {
          _banner = queries.getGenreThumbnail(result.genres.first.genre).then(
              (images) => images.isEmpty ? null : images[Random().nextInt(images.length)]);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _failed = true);
      if (currentUserSettings?.showErrors ?? false) {
        AppNotification.error(error.toString());
      }
    }
  }

  void _showTime(AppLocalizations loc, int minutes) {
    const day = 60 * 24;
    const month = day * 30;
    const year = day * 365;
    showDialog<void>(context: context, builder: (context) => AlertDialog(
      backgroundColor: AppTokens.sheet,
      content: Text(loc.stTimeSpentDetail(minutes ~/ year, minutes % year ~/ month,
          minutes % year % month ~/ day, minutes % day ~/ 60, minutes % 60),
          style: AppTypography.body),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(loc.stAight))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final stats = _stats;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(title: loc.stStats),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth >= 880 && MediaQuery.textScalerOf(context).scale(15) <= 20;
          final limit = wide ? 1120 : 720;
          final inset = ((constraints.maxWidth - limit) / 2)
              .clamp(AppSpacing.gutter(constraints.maxWidth), double.infinity);
          final padding = EdgeInsets.fromLTRB(inset, AppSpacing.md, inset, AppSpacing.xxl);
          if (_failed) {
            return ListView(padding: padding, children: [
              AppSurface(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(children: [
                  Text(loc.stateErrorGeneric, style: palette.typography.bodyStrong),
                  const SizedBox(height: AppSpacing.md),
                  AppButton.secondary(label: loc.retry, icon: AppIcons.refresh, onPressed: _load),
                ]),
              ),
            ]);
          }
          if (stats == null) return const StatsPageSkeleton();
          final profile = AppEntrance(index: 0, child: _profile(loc, stats));
          final genres = _genres(loc, stats.genres);
          return Padding(
            padding: padding,
            child: wide ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 2, child: SingleChildScrollView(child: profile)),
              const SizedBox(width: AppSpacing.lg),
              Expanded(flex: 3, child: CustomScrollView(slivers: [genres])),
            ]) : CustomScrollView(slivers: [
              SliverToBoxAdapter(child: profile),
              SliverPadding(padding: const EdgeInsets.only(top: AppSpacing.md), sliver: genres),
            ]),
          );
        }),
      ),
    );
  }

  Widget _profile(AppLocalizations loc, AnilistUserStats stats) {
    final user = widget.userModal;
    final genre = stats.genres.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppSurface(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            FluentAvatar(
              userId: user.id == storedUserData?.id ? SocialService.instance.uid : null,
              onProfile: true,
              draftPhoto: true,
              avatar: user.avatar ?? '',
              name: user.name,
              size: 56,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: Text(user.name, style: AppTypography.title)),
          ]),
          Divider(height: AppSpacing.xxl, color: AppTokens.stroke),
          _stat(loc.stAnimesWatched, '${stats.notInPlanned}'),
          _stat(loc.stEpisodesWatched, '${stats.episodesWatched}'),
          Row(children: [
            Expanded(child: _stat(loc.stTotalTime, loc.stMinutesValue(stats.minutesWatched))),
            AppIconButton(icon: AppIcons.informationCircle, tooltip: loc.stTotalTime,
                onPressed: () => _showTime(loc, stats.minutesWatched)),
          ]),
        ]),
      ),
      FluentOverline(loc.stMostWatchedGenre, padding: const EdgeInsets.fromLTRB(4, 16, 4, 8)),
      AppSurface(
        color: Color.alphaBlend(AppTokens.accentSoft, AppTokens.layer),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_banner != null) FutureBuilder<String?>(
            future: _banner,
            builder: (context, snapshot) {
              final image = fluentImageProvider(snapshot.data);
              if (image == null) return const SizedBox.shrink();
              return Image(image: image, height: 104, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink());
            },
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(genre?.genre ?? loc.stNoGenreData, style: AppTypography.title),
              if (genre != null) ...[
                _stat(loc.stWatchedLabel, '${genre.count}'),
                _stat(loc.stTimeSpent, loc.stMinValue(genre.minutesWatched)),
              ],
            ]),
          ),
        ]),
      ),
    ]);
  }

  Widget _stat(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: AppSpacing.sm, children: [
      Text(label, style: AppTypography.bodySub),
      Text(value, style: AppTypography.bodyStrong),
    ]),
  );

  Widget _genres(AppLocalizations loc, List<GenreWatchStats> genres) {
    return SliverList.builder(
      itemCount: genres.isEmpty ? 0 : genres.length + 1,
      itemBuilder: (context, index) {
        final genre = index == 0 ? null : genres[index - 1];
        final style = genre == null ? AppTypography.caption : AppTypography.bodyStrong;
        return AppSurface(
          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.md),
          color: genre == null ? AppTokens.layerAlt : AppTokens.layer,
          radius: AppRadius.md,
          child: Row(children: [
            Expanded(flex: 3, child: Text(genre?.genre ?? loc.stGenre, style: style)),
            Expanded(flex: 2, child: Text(genre == null ? loc.stWatched : '${genre.count}',
                style: style, textAlign: TextAlign.center)),
            Expanded(flex: 2, child: Text(genre == null ? loc.stMinutes : '${genre.minutesWatched}',
                style: style, textAlign: TextAlign.end)),
          ]),
        );
      },
    );
  }
}
