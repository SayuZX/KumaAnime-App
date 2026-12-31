import 'dart:async';

import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaEventCard, NovaQuestCard;
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/progression/badge_destinations.dart';
import 'package:kumaanime/features/progression/progression.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

import 'mission_routes.dart';
import 'mission_widgets.dart';
import 'period.dart';
import 'quest_repository.dart';

class MissionCenter extends StatelessWidget {
  const MissionCenter({super.key});

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    return ListenableBuilder(
      listenable: social.profileNotifier,
      builder: (context, _) {
        final owner = social.memberUid;
        final loc = AppLocalizations.of(context);
        if (owner == null)
          return Scaffold(
            appBar: FluentAppBar(title: loc.ncQuests),
            backgroundColor: context.appColors.background,
            body: AndroidStateView.empty(
              title: loc.novaQuestSignIn,
              scrollable: true,
            ),
          );
        return _Missions(key: ValueKey(owner), owner: owner);
      },
    );
  }
}

class _Missions extends StatefulWidget {
  const _Missions({super.key, required this.owner});
  final String owner;

  @override
  State<_Missions> createState() => _MissionsState();
}

class _MissionsState extends State<_Missions> with WidgetsBindingObserver {
  late final _repository = QuestRepository(widget.owner);
  StreamSubscription<QuestData>? _updates;
  MissionState? _state;
  final _past = <Mission>[];
  bool _history = false,
      _more = false,
      _busy = false,
      _loading = false,
      _failed = false;
  bool _refreshQueued = false;
  String _category = '', _sponsor = '';
  Timer? _reset;
  bool _foreground = true;
  bool get _current =>
      mounted && widget.owner == SocialService.instance.memberUid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ReferralService.instance.refreshConfig();
    _load();
    var primed = false;
    _updates = _repository.watch().listen(
      (_) {
        if (_current &&
            primed &&
            !_busy &&
            _foreground &&
            ModalRoute.isCurrentOf(context) == true)
          _load();
        primed = true;
      },
      onError: (Object error) {
        if (_current) setState(() => _failed = true);
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updates?.cancel();
    _reset?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && _current && !_busy) _load();
  }

  Future<void> _load({bool more = false}) async {
    if (!_current) return;
    if (_loading) {
      _refreshQueued = true;
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await _repository.load(before: more ? _past.last : null);
      if (!_current) return;
      _reset?.cancel();
      _reset = Timer(
        result.clock.until(result.nextChange) +
            const Duration(milliseconds: 250),
        _load,
      );
      setState(() {
        _state = result;
        if (!more) _past.clear();
        _past.addAll(result.history);
        _more = result.hasMore;
        if (!_more &&
            result.quests.any((item) => item.legacy && item.claimed)) {
          _past.addAll(
            result.quests.where((item) => item.legacy && item.claimed),
          );
          _past.sort(
            (a, b) => ((b.data['completedAt'] as int?) ?? 0).compareTo(
              (a.data['completedAt'] as int?) ?? 0,
            ),
          );
        }
        if (_sponsor.isNotEmpty &&
            !result.quests.any((item) => item.sponsor == _sponsor))
          _sponsor = '';
      });
    } on Exception {
      if (_current) setState(() => _failed = true);
    } finally {
      if (_current) {
        setState(() => _loading = false);
        if (_refreshQueued) {
          _refreshQueued = false;
          _load();
        }
      }
    }
  }

  Future<void> _act(
    MissionState state, {
    Mission? mission,
    bool all = false,
  }) async {
    if (!_current || _busy) return;
    setState(() => _busy = true);
    final loc = AppLocalizations.of(context);
    final claim = all || mission?.ready == true;
    final destination = mission?.destination ?? 'checkin';
    final checkIn = !claim && destination == 'checkin';
    int reward = 0;
    int skipped = 0;
    try {
      if (claim) {
        final items = all
            ? state.quests.where((q) => q.ready).toList()
            : [mission!];
        for (var start = 0; start < items.length && _current; start += 100) {
          final response = await _repository.claim(
            items.skip(start).take(100).toList(),
          );
          reward += response['rewardOrbs'] as int;
          skipped += (response['skipped'] as List?)?.length ?? 0;
        }
        if (_current && reward == 0 && skipped == 0) {
          AppNotification.info(loc.novaQuestClaimed);
        }
      } else if (checkIn) {
        await _repository.checkIn(state.day);
        if (_current) AppNotification.success(loc.novaQuestChecked);
      } else {
        await openMission(context, destination, widget.owner);
      }
    } on MonetizationException catch (error) {
      if (_current)
        AppNotification.error(
          error.reason == 'quest_expired'
              ? loc.novaQuestExpired
              : loc.novaQuestClaimError,
        );
    } on Exception {
      if (_current)
        AppNotification.error(
          claim || checkIn ? loc.novaQuestClaimError : loc.novaQuestUnable,
        );
    } finally {
      if (_current) {
        await _load();
        if (_current) setState(() => _busy = false);
      }
    }
    if (_current && reward > 0 && ModalRoute.isCurrentOf(context) == true) {
      await AppBottomSheet.show<void>(
        context,
        child: RewardReceipt(amount: reward),
      );
    }
    if (_current && skipped > 0) {
      final digits = NumberFormat.decimalPattern(loc.localeName);
      AppNotification.warning(loc.novaQuestPartial(digits.format(skipped)));
    }
  }

  Future<void> _filter(
    String title,
    Map<String, String> choices, {
    bool sponsors = false,
  }) async {
    final value = await AppBottomSheet.choose(
      context,
      title: title,
      choices: choices,
      selected: sponsors ? _sponsor : _category,
    );
    if (value != null && _current)
      setState(() {
        if (sponsors) {
          _sponsor = value;
        } else {
          _category = value;
        }
      });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final state = _state;
    final sponsors = {
      for (final q in state?.quests ?? const <Mission>[])
        if (q.sponsor.isNotEmpty) q.sponsor,
    };
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: _history ? loc.novaQuestHistory : loc.ncQuests,
        actions: [
          if (!_history)
            AppIconButton(
              icon: AppIcons.award01,
              tooltip: loc.accountRankEntry,
              onPressed: () async {
                await Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => const AchievementCenter(section: ProgressSection.challenges),
                ));
                if (_current) await _load();
              },
            ),
          if (!_history && sponsors.isNotEmpty)
            AppIconButton(
              icon: AppIcons.filter,
              tooltip: loc.ncFilter,
              isSelected: _sponsor.isNotEmpty,
              onPressed: () => _filter(loc.ncPromotedBy, {
                '': loc.msgFilterAll,
                for (final name in sponsors) name: name,
              }, sponsors: true),
            ),
          AppIconButton(
            icon: _history ? AppIcons.checkList : AppIcons.clock01,
            tooltip: _history ? loc.ncQuests : loc.novaQuestHistory,
            onPressed: () => setState(() => _history = !_history),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: state == null
            ? _failed
                  ? AndroidStateView.error(scrollable: true, onAction: _load)
                  : const Center(child: AppLoading())
            : ValueListenableBuilder(
                valueListenable: ReferralService.instance.config,
                builder: (context, config, _) => _body(
                  state,
                  loc,
                  config.isActive(
                    DateTime.fromMillisecondsSinceEpoch(state.clock.now),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _body(MissionState state, AppLocalizations loc, bool referralActive) {
    final digits = NumberFormat.decimalPattern(loc.localeName);
    final colors = context.appColors;
    final options = {'': loc.msgFilterAll, ...categories(loc)};
    final visible = state.quests
        .where(
          (q) =>
              (!q.referral || referralActive || q.complete) &&
              (_category.isEmpty || q.category == _category) &&
              (_sponsor.isEmpty || q.sponsor == _sponsor),
        )
        .toList();
    final active = [
      ...visible.where((q) => q.ready),
      ...visible.where((q) => !q.ready && !q.claimed),
      ...visible.where((q) => q.claimed),
    ];
    final ready = state.quests.where((q) => q.ready).length;
    final busy = _busy || _loading;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            key: PageStorageKey(_history),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (busy)
                const SliverToBoxAdapter(child: LinearProgressIndicator()),
              if (_failed)
                SliverToBoxAdapter(
                  child: AndroidStateView.error(compact: true, onAction: _load),
                ),
              if (!_history)
                SliverPadding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BadgeDestinations(onReturn: () => _load()),
                        const SizedBox(height: AppSpacing.md),
                        NovaEventCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const ExcludeSemantics(
                                    child: NovaBadge(id: 'nova_achievements_on_fire', size: 32),
                                  ),
                                  Text(
                                    loc.novaQuestStreak(state.streak),
                                    style: colors.typography.subtitle,
                                  ),
                                  FluentPill(
                                    label: missionOrbs(
                                      loc,
                                      digits,
                                      state.balance,
                                    ),
                                    icon: AppIcons.diamond01,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              PeriodCountdown(
                                clock: state.clock,
                                end: state.resetAt,
                              ),
                              Text(
                                loc.novaQuestSchedule,
                                style: colors.typography.caption,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.sm,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (!state.checkedIn)
                                    AppButton.primary(
                                      label: loc.novaQuestCheckIn,
                                      icon: AppIcons.calendar03,
                                      onPressed: busy
                                          ? null
                                          : () => _act(state),
                                    )
                                  else
                                    FluentPill(
                                      label: loc.novaQuestChecked,
                                      icon: AppIcons.checkmarkCircle01,
                                      color: colors.success,
                                    ),
                                  if (ready > 0)
                                    AppButton(
                                      label: loc.novaQuestClaimAll(
                                        digits.format(ready),
                                      ),
                                      icon: AppIcons.gift,
                                      variant: state.checkedIn
                                          ? AppButtonVariant.primary
                                          : AppButtonVariant.secondary,
                                      onPressed: busy
                                          ? null
                                          : () => _act(state, all: true),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              loc.ncQuestsSection,
                              style: colors.typography.bodyStrong,
                            ),
                            FluentChip(
                              label: options[_category]!,
                              icon: AppIcons.filterHorizontal,
                              selected: _category.isNotEmpty,
                              onTap: () =>
                                  _filter(loc.novaQuestCategory, options),
                            ),
                            if (_sponsor.isNotEmpty)
                              FluentChip(
                                label: _sponsor,
                                selected: true,
                                onTap: () => setState(() => _sponsor = ''),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              if (_history ? _past.isEmpty : active.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: AndroidStateView.empty(
                    compact: true,
                    title: _history
                        ? loc.novaQuestHistoryEmpty
                        : loc.ncNoQuests,
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  sliver: SliverList.builder(
                    itemCount: _history ? _past.length : active.length,
                    itemBuilder: (context, index) {
                      if (_history) {
                        final item = _past[index];
                        final at = item.data['completedAt'] as int?;
                        final live = state.quests
                            .where((q) => q.key == item.key)
                            .firstOrNull;
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.xs,
                          ),
                          child: NovaQuestCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title(loc),
                                  style: colors.typography.bodyStrong,
                                ),
                                if (at != null)
                                  Text(
                                    DateFormat.yMMMd(
                                      loc.localeName,
                                    ).add_jm().format(
                                      DateTime.fromMillisecondsSinceEpoch(at),
                                    ),
                                    style: colors.typography.caption,
                                  ),
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (item.reward > 0)
                                      Text(
                                        missionOrbs(loc, digits, item.reward),
                                        style: colors.typography.body,
                                      ),
                                    if (live?.ready == true)
                                      AppButton.text(
                                        label: loc.ncClaim,
                                        onPressed: busy
                                            ? null
                                            : () => _act(state, mission: live),
                                      )
                                    else
                                      Text(
                                        item.claimed
                                            ? loc.novaQuestClaimed
                                            : loc.novaQuestExpiredReward,
                                        style: colors.typography.caption,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final item = active[index];
                      return MissionCard(
                        key: ValueKey(item.id),
                        item: item,
                        state: state,
                        busy: busy,
                        onAction: () => _act(state, mission: item),
                      );
                    },
                  ),
                ),
              if (_history && _more)
                SliverToBoxAdapter(
                  child: AppButton.text(
                    label: loc.novaRankMore,
                    onPressed: busy ? null : () => _load(more: true),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
            ],
          ),
        ),
      ),
    );
  }
}
