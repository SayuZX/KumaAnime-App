import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:kumaanime/core/design_system/design_system.dart' show NovaCard;
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/pages/watch/androidWatchQuotaPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

import '../admin/admin.dart' show reportContent;
import '../content.dart';
import 'controls.dart';
import 'selectors.dart';
import 'session.dart';

export 'selectors.dart' show NovaProviderSelector, NovaQualitySelector;
export 'session.dart' show PartyClock, PartyPublisher;

class NovaPlaybackPage extends StatefulWidget {
  const NovaPlaybackPage({
    super.key,
    required this.item,
    required this.unit,
    required this.units,
    this.nextPage,
    this.season,
    this.repository,
    this.partySync,
    this.onPartyState,
  });
  final ContentItem item;
  final ContentUnit unit;
  final List<ContentUnit> units;
  final int? nextPage, season;
  final ContentRepository? repository;
  final ValueListenable<PartyClock>? partySync;
  final PartyPublisher? onPartyState;
  @override
  State<NovaPlaybackPage> createState() => _PlaybackState();
}

class _PlaybackState extends State<NovaPlaybackPage>
    with WidgetsBindingObserver {
  CatalogSession? _session;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_session == null && !_unavailable) _init();
  }

  void _init() {
    try {
      MediaKit.ensureInitialized();
    } on Exception {
      _unavailable = true;
      return;
    } on ArgumentError {
      _unavailable = true;
      return;
    } on UnsupportedError {
      _unavailable = true;
      return;
    }
    _unavailable = false;
    final session = _session = CatalogSession(
      item: widget.item,
      initial: widget.unit,
      episodes: widget.units,
      nextPage: widget.nextPage,
      season: widget.season,
      repository: widget.repository,
      strings: AppLocalizations.of(context),
      sync: widget.partySync,
      publish: widget.onPartyState,
    );
    unawaited(session.start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(_session?.lifecycle(state));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final l = AppLocalizations.of(context);
    if (s == null)
      return Scaffold(
        appBar: AppBar(title: Text(widget.item.title)),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: AppSpacing.cardInsets,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.nvpFormat, style: context.appColors.typography.body),
                  const SizedBox(height: AppSpacing.md),
                  AppButton.secondary(
                    label: l.retry,
                    onPressed: () => setState(_init),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    return CatalogPlaybackView(s);
  }
}

class CatalogPlaybackView extends StatelessWidget {
  const CatalogPlaybackView(this.s, {super.key});
  final CatalogSession s;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: s.controls.fullscreen,
      builder: (context, full, child) => PopScope(
        canPop: !full,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && full) unawaited(s.controls.setFullscreen(false));
        },
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: ListenableBuilder(
          listenable: s,
          child: RepaintBoundary(child: s.engine.buildVideoSurface(context)),
          builder: (context, video) {
            final ready = !s.loading && s.failure == null;
            return Stack(
              fit: StackFit.expand,
              children: [
                Offstage(offstage: !ready, child: video),
                if (ready) CatalogControls(s),
                IgnorePointer(
                  ignoring: ready,
                  child: AnimatedSwitcher(
                    duration: NovaPlayerMotion.overlayFade(context),
                    switchInCurve: AppAnimations.enter,
                    switchOutCurve: AppAnimations.curve,
                    child: ready
                        ? const SizedBox.shrink()
                        : s.loading
                        ? _Preparing(
                            s,
                            key: ValueKey((s.unit.id, s.active?.url)),
                          )
                        : _Failure(s, key: ValueKey(s.failure)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Preparing extends StatelessWidget {
  const _Preparing(this.s, {super.key});
  final CatalogSession s;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final style = context.appColors.typography;
    return SizedBox.expand(
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!s.offlineOnly && s.item.banner.isNotEmpty)
              ExcludeSemantics(
                child: FluentPoster(url: s.item.banner, radius: 0),
              ),
            const ColoredBox(color: Colors.black87),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: AppSpacing.cardInsetsRoomy,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppLoading(color: AppTokens.overlayIcon),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        s.item.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: style.subtitle.copyWith(
                          color: AppTokens.overlayIcon,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      if (s.item.silentEdition)
                        Text(
                          l.nvpAudioEmpty,
                          textAlign: TextAlign.center,
                          style: style.body.copyWith(color: AppTokens.overlayIcon),
                        ),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          s.active == null
                              ? l.filmLoadingStream
                              : '${s.serverName(s.active!)} · ${s.qualityLabel(s.active!)}',
                          textAlign: TextAlign.center,
                          style: style.bodySub.copyWith(
                            color: AppTokens.overlayIcon,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: AppIconButton(
                  icon: AppIcons.arrowLeft01,
                  tooltip: l.nsBack,
                  color: AppTokens.overlayIcon,
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String playbackFailureMessage(AppLocalizations l, String? failure, {bool offline = false}) => switch (failure) {
      'unauthenticated' => l.nvpInterrupted,
      'quota' => l.watchQuotaExhausted,
      'standing_restricted' => l.standingRestricted,
      'standing_unavailable' => l.ncStandingFailed,
      'early' => l.nvpEarly,
      'access' => l.watchQuotaUnavailableBody,
      'expired' when offline => l.nvpNoCopy,
      'expired' => l.nvpExpired,
      'offline' => l.nvpNoCopy,
      'region' || 'geo-restricted' => l.nvpRegion,
      'rights' || 'permission-denied' || 'not-found' => l.nvpRights,
      'maintenance' || 'resource-exhausted' => l.nvpMaintenance,
      'format' => l.nvpFormat,
      'invalid' => l.nvpInvalid,
      'deadline-exceeded' => l.nvpTimeout,
      _ => l.nvpUnavailable,
    };

class _Failure extends StatelessWidget {
  const _Failure(this.s, {super.key});
  final CatalogSession s;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final message = playbackFailureMessage(l, s.failure, offline: s.offlineOnly);
    return SizedBox.expand(
      child: ColoredBox(
        color: colors.background,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: AppSpacing.cardInsetsRoomy,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AppIconButton(
                        icon: AppIcons.arrowLeft01,
                        tooltip: l.nsBack,
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ),
                    NovaCard(
                      padding: AppSpacing.cardInsetsRoomy,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.item.title, style: colors.typography.subtitle),
                          const SizedBox(height: AppSpacing.sm),
                          Semantics(
                            liveRegion: true,
                            child: Text(message, style: colors.typography.body),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              if (s.canRetry)
                                AppButton.primary(
                                  label: l.retry,
                                  icon: AppIcons.refresh,
                                  onPressed: () =>
                                      s.open(s.unit, refresh: !s.offlineOnly),
                                ),
                              if (s.failure == 'standing_restricted' || s.failure == 'standing_unavailable')
                                AppButton.secondary(
                                  label: l.standingViewDetails,
                                  expand: true,
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(builder: (_) => const AndroidNChatAccountPage(standing: true)),
                                  ),
                                ),
                              if (s.failure == 'quota')
                                AppButton.primary(
                                  label: l.watchQuotaPlans,
                                  onPressed: () => Navigator.of(context)
                                      .pushReplacement(
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              const AndroidWatchQuotaPage(),
                                        ),
                                      ),
                                ),
                              if (s.failure == 'early' &&
                                  SubscriptionAccess
                                      .instance
                                      .state
                                      .value
                                      .visible)
                                AppButton.primary(
                                  label: l.watchQuotaPlans,
                                  onPressed: () => Navigator.of(context)
                                      .pushReplacement(
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              const AndroidSubscriptionPage(),
                                        ),
                                      ),
                                ),
                              if (!s.offlineOnly && s.canRetry && s.failure != 'standing_restricted' && s.failure != 'standing_unavailable')
                                AppButton.secondary(
                                  label: l.ahIssues,
                                  icon: AppIcons.flag02,
                                  onPressed: () => reportContent(
                                    context,
                                    s.item,
                                    unit: s.unit,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (s.choices.length > 1 && s.canRetry) ...[
                      const SizedBox(height: AppSpacing.lg),
                      NovaProviderSelector(
                        sources: s.choices,
                        active: s.active,
                        providerName: s.providerName,
                        onSelected: (source) =>
                            s.open(s.unit, selected: source),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
