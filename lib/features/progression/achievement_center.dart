import 'dart:async';

import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/leaderboard/leaderboard.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart'
    show ProfileRepository, ProfileSession;
import 'package:kumaanime/features/nchat/quests/mission_center.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'achievement_detail.dart';
import 'badge_destinations.dart';
import 'progress_cards.dart';
import 'progress_report.dart';
import 'progress_state.dart';
import 'progress_text.dart';
import 'progression_controller.dart';
import 'progression_repository.dart';
import 'showcase.dart';

enum ProgressSection { rank, achievements, challenges, report }

class AchievementCenter extends StatelessWidget {
  const AchievementCenter({super.key, this.section = ProgressSection.rank});
  final ProgressSection section;

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    return ListenableBuilder(
      listenable: social.profileNotifier,
      builder: (context, _) {
        final owner = social.memberUid;
        final loc = AppLocalizations.of(context);
        if (owner == null) {
          return Scaffold(
            appBar: FluentAppBar(title: loc.rankAchievementsTitle),
            backgroundColor: context.appColors.background,
            body: Center(
              child: NovaFeedback(
                message: loc.novaQuestSignIn,
                icon: AppIcons.lock,
              ),
            ),
          );
        }
        return ProgressWorkspace(
          key: ValueKey(owner),
          repository: ProgressionRepository(owner),
          section: section,
        );
      },
    );
  }
}

class ProgressWorkspace extends StatefulWidget {
  const ProgressWorkspace({
    super.key,
    required this.repository,
    required this.section,
  });
  final ProgressionRepository repository;
  final ProgressSection section;

  @override
  State<ProgressWorkspace> createState() => _ProgressWorkspaceState();
}

class _ProgressWorkspaceState extends State<ProgressWorkspace> {
  late final _controller = ProgressionController(widget.repository);
  late final _profile = ProfileRepository(widget.repository.owner);
  late ProgressSection _section = widget.section;
  String _category = '';
  bool _presenting = false;
  final _pending = <String>{};
  ProgressState? _last;

  @override
  void initState() {
    super.initState();
    _pending.addAll(widget.repository.pending());
    _controller.addListener(_sync);
    _controller.start();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _sync() {
    final state = _controller.state;
    if (state == null || _controller.busy) return;
    if (!identical(state, _last)) {
      _last = state;
      _pending.addAll(state.fresh);
    }
    if (_pending.isNotEmpty && !_presenting) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  Future<void> _reveal() async {
    if (!mounted || _presenting || ModalRoute.isCurrentOf(context) != true)
      return;
    while (_pending.isNotEmpty && mounted && _profile.current) {
      final id = _pending.first;
      _pending.remove(id);
      final item = _controller.state?.achievement(id);
      if (item != null && item.completed) {
        await _detail(item, achievement: true, celebrate: true);
      }
      await widget.repository.acknowledge({id});
    }
  }

  Future<void> _detail(
    ProgressItem item, {
    bool achievement = false,
    bool celebrate = false,
  }) async {
    if (_presenting) return;
    _presenting = true;
    await AppBottomSheet.show<void>(
      context,
      child: ProfileSession(
        repo: _profile,
        child: AchievementDetail(
          controller: _controller,
          item: item,
          achievement: achievement,
          celebrate: celebrate,
        ),
      ),
    );
    _presenting = false;
    if (!celebrate) unawaited(_reveal());
  }

  Future<void> _edit(ProgressState state) async {
    await AppBottomSheet.show<void>(
      context,
      title: AppLocalizations.of(context).showcaseLabel,
      child: ProfileSession(
        repo: _profile,
        child: ShowcaseEditor(controller: _controller, initial: state),
      ),
    );
    unawaited(_reveal());
  }

  Future<void> _visit(Widget page) async {
    await AndroidRoutes.push<void>(context, page);
    if (mounted) await _controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final labels = {
      ProgressSection.rank: loc.rankLabel,
      ProgressSection.achievements: loc.novaRankAchievements,
      ProgressSection.challenges: loc.challenges,
      ProgressSection.report: loc.reportLabel,
    };
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: loc.rankAchievementsTitle,
        actions: [
          AppIconButton(
            icon: AppIcons.chartIncrease,
            tooltip: loc.rankingViewLeaderboard,
            onPressed: () => _visit(const NovaLeaderboard()),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                NovaTabBar<ProgressSection>(
                  values: ProgressSection.values,
                  selected: _section,
                  labelOf: (key) => labels[key]!,
                  onChanged: (section) => setState(() => _section = section),
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: _controller,
                    builder: (context, _) {
                      final state = _controller.state;
                      if (state == null && _controller.busy)
                        return const Center(child: AppLoading());
                      final content = [
                        if (_controller.error != null || _controller.busy)
                          NovaSyncIndicator(
                            syncing: _controller.busy,
                            error: _controller.error,
                            onRetry: _controller.refresh,
                            fallback: loc.progressFailed,
                          ),
                        if (state != null) ..._content(state, loc),
                      ];
                      return RefreshIndicator(
                        onRefresh: _controller.refresh,
                        child: ListView.separated(
                          key: ValueKey((_section, _category)),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: AppSpacing.cardInsets,
                          itemCount: content.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.md),
                          itemBuilder: (_, index) => content[index],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(ProgressState state, AppLocalizations loc) {
    final type = context.appColors.typography;
    final recommendation = state.achievement(state.recommended);
    switch (_section) {
      case ProgressSection.rank:
        return [
          RankSummary(state: state),
          if (state.ranks.where((item) => !item.completed).firstOrNull case final next?)
            NovaProgressIndicator(
              value: state.xp,
              target: next.target,
              label: '${next.title(loc)}  ·  ${loc.ncXpProgress(state.xp, next.target)}',
            )
          else
            Text(loc.rankMax, style: type.bodyStrong),
          if (recommendation != null) ...[
            Text(loc.nextAchievement, style: type.subtitle),
            _card(recommendation, achievement: true),
          ],
          AppButton.secondary(
            label: '${loc.ncLeaderboard} · ${loc.cbSeasonal}',
            icon: AppIcons.chartIncrease,
            onPressed: () => _visit(const NovaLeaderboard(seasonal: true)),
          ),
          Text(loc.novaRankRewards, style: type.title),
          for (final rank in state.ranks)
            _card(rank, current: rank.rank == state.rank),
        ];
      case ProgressSection.achievements:
        final categories = {
          '': loc.msgFilterAll,
          for (final item in state.achievements)
            item.category: loc.categoryName(item.category),
        };
        return [
          AchievementShelf(
            state: state,
            onSelect: (item) => _detail(item, achievement: true),
          ),
          BadgeDestinations(collectionOnly: true, onReturn: _controller.refresh),
          AppButton.secondary(
            label: '${loc.showcaseLabel} · ${loc.audience(state.privacy)}',
            icon: AppIcons.pin,
            onPressed: () => _edit(state),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${loc.unlockedLabel} · ${state.achievements.where((item) => item.completed).length} / ${state.achievements.length}',
                  style: type.subtitle,
                ),
              ),
              AppIconButton(
                icon: AppIcons.filter,
                tooltip: loc.ncFilter,
                isSelected: _category.isNotEmpty,
                onPressed: () async {
                  final selected = await AppBottomSheet.choose(
                    context,
                    title: loc.ncFilter,
                    choices: categories,
                    selected: _category,
                  );
                  if (mounted && selected != null)
                    setState(() => _category = selected);
                },
              ),
            ],
          ),
          if (_category.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FluentChip(
                selected: true,
                label: loc.msgFilterAll,
                onTap: () => setState(() => _category = ''),
              ),
            ),
          for (final item in state.achievements)
            if (_category.isEmpty || _category == item.category)
              _card(
                item,
                achievement: true,
                pinned: state.pinned.contains(item.id),
              ),
        ];
      case ProgressSection.challenges:
        return [
          Text(loc.novaQuestStreak(state.streak), style: type.title),
          BadgeDestinations(onReturn: _controller.refresh),
          AppButton.secondary(
            label: '${loc.ncQuests} · ${loc.ncOrbs}',
            icon: AppIcons.checkList,
            onPressed: () => _visit(const MissionCenter()),
          ),
          for (final item in state.missions) _card(item, mission: true),
        ];
      case ProgressSection.report:
        return [
          ProgressReport(state: state),
          for (final claim in state.rewards.claims.followedBy(
            _controller.older,
          ))
            ClaimReceipt(key: ValueKey(claim.key), claim: claim),
          if (_controller.historyError case final error?)
            NovaErrorState(
              error: error,
              onRetry: _controller.loadMore,
              compact: true,
            )
          else if (_controller.hasMore)
            AppButton.text(
              label: loc.novaRankMore,
              loading: _controller.loadingHistory,
              onPressed: _controller.busy ? null : _controller.loadMore,
            ),
        ];
    }
  }

  Widget _card(
    ProgressItem item, {
    bool achievement = false,
    bool mission = false,
    bool pinned = false,
    bool current = false,
  }) => NovaAchievementCard(
    key: ValueKey(item.key),
    item: item,
    mission: mission,
    pinned: pinned,
    current: current,
    onTap: () => _detail(item, achievement: achievement),
  );
}
