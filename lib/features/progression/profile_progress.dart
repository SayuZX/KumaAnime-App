import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart'
    show ProfileRepository, ProfileSession;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'achievement_center.dart';
import 'progress_cards.dart';
import 'progression_controller.dart';
import 'progression_repository.dart';
import 'progress_text.dart';
import 'showcase.dart';
import 'visitor_event_badges.dart';

class ProfileProgress extends StatefulWidget {
  const ProfileProgress({
    super.key,
    required this.repository,
    required this.uid,
    required this.name,
    this.revision,
    this.onRank,
  });
  final ProgressionRepository repository;
  final String uid, name;
  final Object? revision;
  final VoidCallback? onRank;

  @override
  State<ProfileProgress> createState() => _ProfileProgressState();
}

class _ProfileProgressState extends State<ProfileProgress> {
  late ProgressionController _progress;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _progress = ProgressionController(
      widget.repository,
      subject: widget.uid,
    )..start();
  }

  @override
  void didUpdateWidget(ProfileProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.repository.owner != widget.repository.owner) {
      _progress.dispose();
      _start();
    } else if (!_progress.self && widget.revision != oldWidget.revision) {
      _progress.refresh();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  Future<void> _open({bool showcase = false}) async {
    if (_progress.self) {
      if (widget.onRank != null && !showcase) {
        widget.onRank!();
        return;
      }
      await AndroidRoutes.push<void>(
        context,
        AchievementCenter(
          section: showcase
              ? ProgressSection.achievements
              : ProgressSection.rank,
        ),
      );
    } else {
      final profile = ProfileRepository(widget.uid);
      if (profile.viewer != widget.repository.owner || !profile.current) return;
      await AndroidRoutes.push<void>(
        context,
        ProfileSession(
          repo: profile,
          child: _ComparePage(
            uid: widget.uid,
            name: widget.name,
            repository: _progress.repository,
          ),
        ),
      );
    }
    if (mounted) await _progress.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _progress,
      builder: (context, _) {
        final state = _progress.state;
        if (_progress.denied && !_progress.self) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_progress.error != null || state == null)
                NovaSyncIndicator(
                  syncing: _progress.busy,
                  error: _progress.error,
                  onRetry: _progress.refresh,
                  fallback: loc.progressFailed,
                ),
              if (state != null) ...[
                RankSummary(state: state, compact: true, onTap: _open),
                if (state.showcase.isNotEmpty || state.badges.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  AchievementShelf(state: state),
                ],
                if (!_progress.self && !_progress.busy && state.uid == widget.uid &&
                    const {'', 'everyone', 'friends'}.contains(state.privacy) && state.seasonal.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  VisitorEventBadges(
                    key: ValueKey((_progress.repository.owner, state.uid)),
                    state: state,
                  ),
                ],
              ],
              if (_progress.self || state != null)
                AppButton.text(
                  label: _progress.self
                      ? loc.accountRankEntry
                      : loc.comparisonLabel,
                  icon: _progress.self
                      ? AppIcons.award01
                      : AppIcons.chartBarLine,
                  onPressed: () => _open(showcase: _progress.self),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ComparePage extends StatefulWidget {
  const _ComparePage({
    required this.uid,
    required this.name,
    required this.repository,
  });
  final String uid, name;
  final ProgressionRepository repository;

  @override
  State<_ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<_ComparePage> {
  late final _peer = ProgressionController(
    widget.repository,
    subject: widget.uid,
  );
  late final _mine = ProgressionController(widget.repository);
  late final _updates = Listenable.merge([_peer, _mine]);

  @override
  void initState() {
    super.initState();
    _peer.start();
    _mine.start();
  }

  Future<void> _refresh() async {
    await Future.wait([_peer.refresh(), _mine.refresh()]);
  }

  @override
  void dispose() {
    _peer.dispose();
    _mine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.comparisonLabel),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListenableBuilder(
                listenable: _updates,
                builder: (context, _) {
                  final peer = _peer.state, mine = _mine.state;
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: AppSpacing.cardInsets,
                    children: [
                      if (_peer.denied)
                        NovaFeedback(message: loc.spHidden, icon: AppIcons.lock)
                      else ...[
                        NovaSyncIndicator(
                          syncing: _peer.busy || _mine.busy,
                          error: _peer.error ?? _mine.error,
                          onRetry: _refresh,
                          fallback: loc.progressFailed,
                        ),
                        if (peer != null && mine != null)
                          AchievementComparison(
                            peer: peer,
                            mine: mine,
                            name: widget.name,
                          ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
