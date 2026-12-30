import 'dart:async';

import 'package:intl/intl.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/quests/period.dart';
import 'package:kumaanime/features/nchat/quests/quest_repository.dart'
    show localizedQuestText;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatQuestsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

import 'rank_repository.dart';
import 'rank_widgets.dart';

class NovaLeaderboard extends StatelessWidget {
  const NovaLeaderboard({super.key, this.clans = false, this.seasonal = false});
  final bool clans, seasonal;

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: social.profileNotifier,
      builder: (context, _) {
        final uid = social.memberUid;
        if (uid == null)
          return Scaffold(
            appBar: FluentAppBar(title: loc.rankingTitle),
            backgroundColor: context.appColors.background,
            body: AndroidStateView.empty(
              title: loc.rankingOffline,
              scrollable: true,
            ),
          );
        return _Board(
          key: ValueKey(uid),
          uid: uid,
          clans: clans,
          seasonal: seasonal,
        );
      },
    );
  }
}

class _Board extends StatefulWidget {
  const _Board({
    super.key,
    required this.uid,
    required this.clans,
    required this.seasonal,
  });
  final String uid;
  final bool clans, seasonal;

  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> with WidgetsBindingObserver {
  late final _repository = RankRepository(widget.uid);
  late String _kind = widget.clans ? 'clan' : 'user';
  late String _metric = widget.clans ? 'xp' : 'score';
  late String _period = widget.seasonal ? 'seasonal' : 'all';
  String _scope = 'global', _term = '';
  final _search = TextEditingController();
  final _entries = <RankEntry>[];
  bool _busy = false, _dirty = false, _loading = false;
  Object? _error;
  int _generation = 0;
  Timer? _reset;
  StreamSubscription<NovaSnapshot>? _watch;
  bool _foreground = true;
  RankPage? _page;
  RankQuery get _query => (
    kind: _kind,
    metric: _metric,
    period: _period,
    scope: _scope,
    search: _term,
  );
  bool get _current =>
      mounted && widget.uid == SocialService.instance.memberUid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
    _load();
  }

  void _subscribe() {
    _watch?.cancel();
    if (!_foreground) return;
    final kind = _kind;
    _watch = _repository
        .revisions(kind)
        .listen(
          (_) {
            if (!_current || !_foreground || _kind != kind) return;
            if (_loading || ModalRoute.isCurrentOf(context) != true) {
              _dirty = true;
              return;
            }
            _load(live: true);
          },
          onError: (Object error) {
            if (_current && _kind == kind) {
              _failed(error);
            }
          },
        );
  }

  void _failed(Object error) {
    final denied = switch (error) {
      FirebaseException(code: 'permission-denied' || 'unauthenticated') ||
      NovaMemberException(
        code: 'permission-denied' || 'unauthenticated',
      ) => true,
      _ => false,
    };
    setState(() {
      _error = error;
      if (denied) {
        _entries.clear();
        _page = null;
        _reset?.cancel();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reset?.cancel();
    _watch?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_foreground == active) return;
    _foreground = active;
    _subscribe();
    if (active && _current) {
      if (_loading) {
        _dirty = true;
      } else {
        _load(live: true);
      }
    }
  }

  Future<void> _load({
    bool more = false,
    bool replace = false,
    bool live = false,
  }) async {
    if (!_current) return;
    _dirty = false;
    final generation = ++_generation;
    final offset = more ? _page?.next ?? 0 : 0;
    if (replace) _reset?.cancel();
    setState(() {
      if (replace) {
        _entries.clear();
        _page = null;
      }
      _loading = true;
      _busy = !live;
      _error = null;
    });
    try {
      final page = await _repository.load(_query, offset);
      if (!_current || generation != _generation) return;
      if (more) {
        final existing = _entries.map((item) => item.id).toSet();
        if (_page?.canAppend(page) != true ||
            page.rows.any((item) => existing.contains(item.id))) {
          await _load(replace: true);
          return;
        }
      }
      _reset?.cancel();
      if (page.resetAt > 0) {
        _reset = Timer(
          page.clock.until(page.resetAt) + const Duration(milliseconds: 250),
          _load,
        );
      }
      final retainPages =
          live &&
          page.revision.isNotEmpty &&
          _page?.canAppend(page) == true &&
          _entries.length > page.rows.length;
      if (retainPages) return;
      setState(() {
        if (!more) _entries.clear();
        _entries.addAll(page.rows);
        _page = page;
      });
    } on Exception catch (error) {
      if (_current && generation == _generation) _failed(error);
    } finally {
      if (_current && generation == _generation) {
        setState(() => _loading = _busy = false);
        if (_dirty && _foreground && ModalRoute.isCurrentOf(context) == true) {
          unawaited(_load(live: true));
        }
      }
    }
  }

  Future<void> _choose(
    String title,
    Map<String, String> values,
    String selected,
    ValueChanged<String> apply,
  ) async {
    final next = await AppBottomSheet.choose(
      context,
      title: title,
      choices: values,
      selected: selected,
    );
    if (!_current) return;
    if (next == null || next == selected) {
      if (_dirty) await _load(live: true);
      return;
    }
    apply(next);
    if (_period != 'all' && _metric == 'seniority') _metric = 'score';
    _load(replace: true);
  }

  Future<void> _visit(Future<void> route) async {
    await route;
    if (_current && _foreground) await _load(live: true);
  }

  Future<void> _open(RankEntry entry) async {
    if (!_current) return;
    switch (_kind) {
      case 'clan':
        await AndroidClanDetailPage.open(context, entry.id);
      case 'user':
        await AndroidUserProfileSheet.show(
          context,
          peerUid: entry.id,
          peerInfo: {
            'nickname': entry.name,
            'username': entry.handle,
            'avatar': entry.avatar,
          },
        );
      case 'community':
        final loc = AppLocalizations.of(context);
        try {
          final doc = await NovaStore.instance
              .doc('nchat_directory/${entry.id}')
              .get(serverOnly: true);
          if (!_current) return;
          final data = doc.data();
          if (data == null || data['visibility'] != 'public') {
            AppNotification.error(loc.ncInviteInvalid);
            return;
          }
          await openChatInvite(
            context,
            Conversation.fromMap({
              ...data,
              if (entry.mine) 'participants': [widget.uid],
            }, entry.id),
          );
        } on FirebaseException catch (error) {
          if (_current)
            AppNotification.error(
              novaErrorText(loc, error, fallback: loc.novaRankLoadFailed),
            );
        }
    }
  }

  void _rewards(RankPage page) {
    final loc = AppLocalizations.of(context);
    final digits = NumberFormat.decimalPattern(loc.localeName);
    _visit(
      AppBottomSheet.show<void>(
        context,
        title: loc.novaRankRewards,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (page.rewards.isEmpty)
              Text(
                loc.novaRankRewardEmpty,
                style: context.appColors.typography.body,
              ),
            for (final prize in page.rewards)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(
                  '${loc.novaRankPlace(digits.format(prize['rank']))} · ${localizedQuestText(loc, prize, 'title')}',
                  style: context.appColors.typography.bodyStrong,
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            RankScoring(page: page, kind: _kind, period: _period),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final digits = NumberFormat.decimalPattern(loc.localeName);
    final kinds = {
      'user': loc.novaRankUsers,
      'clan': loc.novaRankClans,
      'community': loc.novaRankCommunities,
    };
    final periods = rankingPeriods(loc);
    final scopes = {
      'global': loc.novaRankGlobal,
      'regional': loc.novaRankRegional,
      'friends': loc.novaRankFriends,
    };
    final metrics = rankMetrics(loc, _kind, _period);
    final page = _page;
    final podiumSize = _term.isEmpty
        ? (_entries.length < 3 ? _entries.length : 3)
        : 0;
    final showPodium =
        podiumSize > 0 && MediaQuery.textScalerOf(context).scale(16) <= 24;
    final skip = showPodium ? podiumSize : 0;
    final pin = page != null && MediaQuery.viewInsetsOf(context).bottom == 0;
    final compact =
        MediaQuery.sizeOf(context).height < 540 ||
        MediaQuery.textScalerOf(context).scale(16) > 22;
    final season = _period == 'seasonal' && page != null
        ? page.resetAt.toString()
        : '';
    return Scaffold(
      appBar: FluentAppBar(
        title: loc.rankingTitle,
        actions: [
          AppIconButton(
            icon: AppIcons.checkList,
            tooltip: loc.ncQuests,
            onPressed: () => _visit(
              NChatRoutes.push<void>(context, const AndroidNChatQuestsPage()),
            ),
          ),
          AppIconButton(
            icon: AppIcons.gift,
            tooltip: '${loc.novaRankRewards} · ${loc.novaRankScoring}',
            onPressed: page == null ? null : () => _rewards(page),
          ),
        ],
      ),
      backgroundColor: context.appColors.background,
      bottomNavigationBar: pin
          ? Material(
              color: context.appColors.layer,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: PersonalRank(
                    page: page,
                    digits: digits,
                    user: _kind == 'user',
                    season: season,
                    compact: compact,
                  ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FluentSegmented<String>(
                            values: kinds.keys.toList(),
                            labelOf: (kind) => kinds[kind]!,
                            selected: _kind,
                            margin: EdgeInsets.zero,
                            onChanged: (kind) {
                              if (_kind == kind) return;
                              _kind = kind;
                              _subscribe();
                              _metric = 'score';
                              _search.clear();
                              _term = '';
                              _load(replace: true);
                            },
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xs,
                            children: [
                              FluentChip(
                                label: periods[_period]!,
                                icon: AppIcons.calendar03,
                                onTap: () => _choose(
                                  loc.novaRankPeriod,
                                  periods,
                                  _period,
                                  (value) => _period = value,
                                ),
                              ),
                              FluentChip(
                                label: scopes[_scope]!,
                                icon: AppIcons.globe,
                                onTap: () => _choose(
                                  loc.novaRankScope,
                                  scopes,
                                  _scope,
                                  (value) => _scope = value,
                                ),
                              ),
                              FluentChip(
                                label: metrics[_metric]!,
                                selected: true,
                                icon: AppIcons.filter,
                                onTap: () => _choose(
                                  loc.novaRankMetric,
                                  metrics,
                                  _metric,
                                  (value) => _metric = value,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          AppSearchField(
                            controller: _search,
                            margin: EdgeInsets.zero,
                            hint: _kind == 'user'
                                ? loc.rankingSearchHint
                                : loc.novaRankSearch,
                            onChanged: (raw) {
                              final next = String.fromCharCodes(
                                raw.trim().runes.take(80),
                              );
                              if (next == _term) return;
                              _term = next;
                              _load(replace: true);
                            },
                          ),
                          if (page != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            if (!pin)
                              PersonalRank(
                                page: page,
                                digits: digits,
                                user: _kind == 'user',
                                season: season,
                              ),
                            if (page.resetAt > 0)
                              PeriodCountdown(
                                clock: page.clock,
                                end: page.resetAt,
                              ),
                          ],
                          if (_error case final error?)
                            AndroidStateView.error(
                              body: novaErrorText(
                                loc,
                                error,
                                fallback: loc.novaRankLoadFailed,
                              ),
                              compact: true,
                              onAction: () {
                                _subscribe();
                                return _load();
                              },
                            ),
                          if (_busy)
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: AppSpacing.md,
                              ),
                              child: LinearProgressIndicator(),
                            ),
                          if (showPodium)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.md,
                              ),
                              child: RankPodium(
                                items: _entries.take(skip).toList(),
                                season: season,
                                user: _kind == 'user',
                                digits: digits,
                                onOpen: (item) => _visit(_open(item)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (page != null && _entries.isEmpty && _error == null)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: AndroidStateView.empty(
                        compact: true,
                        title: _scope == 'regional' && page.region.isEmpty
                            ? loc.novaRankRegionMissing
                            : _term.isEmpty
                            ? loc.rankingEmpty
                            : loc.rankingSearchEmpty,
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      sliver: SliverList.builder(
                        itemCount: _entries.length - skip,
                        itemBuilder: (_, index) {
                          final item = _entries[index + skip];
                          return NovaLeaderboardTile(
                            key: ValueKey(item.id),
                            season: season,
                            entry: item,
                            digits: digits,
                            onOpen: () => _visit(_open(item)),
                            user: _kind == 'user',
                          );
                        },
                      ),
                    ),
                  if (page?.next != null)
                    SliverToBoxAdapter(
                      child: AppButton.text(
                        label: loc.novaRankMore,
                        loading: _busy,
                        onPressed: _busy ? null : () => _load(more: true),
                      ),
                    ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.xxl),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
