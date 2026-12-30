import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/services/watchQuotaService.dart';
import 'package:kumaanime/core/messages/nchatStandingService.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/ui/android/pages/watch/androidStandingRestrictionPage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';

class AndroidWatchQuotaPage extends StatefulWidget {
  final bool unavailable;

  const AndroidWatchQuotaPage({super.key, this.unavailable = false});

  @override
  State<AndroidWatchQuotaPage> createState() => _AndroidWatchQuotaPageState();
}

class _AndroidWatchQuotaPageState extends State<AndroidWatchQuotaPage> {
  bool _retrying = false;
  late bool _unavailable = widget.unavailable;
  WatchQuotaStatus? _status;

  @override
  void initState() {
    super.initState();
    _status = WatchQuotaService.instance.lastKnown;
    unawaited(SubscriptionAccess.instance.refresh());
  }

  String _resetLabel(AppLocalizations loc) {
    final left =
        (_status ?? WatchQuotaService.instance.lastKnown)?.timeUntilReset ??
        WatchQuotaService.instance.timeUntilReset;
    if (left <= Duration.zero) return loc.watchQuotaResetSoon;
    final hours = left.inHours;
    final minutes = left.inMinutes % 60;
    final value = hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m';
    return loc.watchQuotaResetsIn(value);
  }

  Future<void> _retry(AppLocalizations loc) async {
    setState(() => _retrying = true);
    final owner = NChatStandingService.instance.memberUid;
    final status = await WatchQuotaService.instance.fetchStatus();
    if (!mounted) return;
    if (owner != NChatStandingService.instance.memberUid || ModalRoute.of(context)?.isCurrent != true) {
      setState(() => _retrying = false);
      return;
    }
    if (status.standingIssue case final issue? when owner != null) {
      final retry = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => AndroidStandingRestrictionPage(repository: StandingRepository.member(owner), issue: issue),
      ));
      if (!mounted) return;
      setState(() => _retrying = false);
      if (retry == true) await _retry(loc);
      return;
    }
    if (status.fromServer && status.allowed) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _status = status;
      _retrying = false;
      _unavailable = !status.fromServer;
    });
    if (_unavailable) {
      AppNotification.error(loc.watchQuotaUnavailableBody);
    } else {
      AppNotification.warning(loc.watchQuotaExhausted);
    }
  }

  Future<void> _openSupportChat() => NChatRoutes.push<void>(
    context,
    const AndroidSupportPage(connectOnOpen: true),
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final quota = WatchQuotaService.instance;
    final status = _status ?? quota.lastKnown;
    final guest = quota.isGuest;
    final limit = status?.limit ?? quota.dailyLimit;
    final exhausted = !_unavailable && (status == null || !status.allowed);
    final used =
        status?.used ?? (exhausted && limit > 0 ? limit : quota.usedToday);
    final progress = limit <= 0 ? 0.0 : (used / limit).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: loc.imGoBack,
          icon: AppIcon(
            AppIcons.arrowLeft01,
            color: palette.text,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(loc.watchLimitTitle, style: palette.typography.subtitle),
        actions: [
          NChatOverflowMenuButton(
            entriesBuilder: () => [
              NChatMenuEntry(
                icon: AppIcons.message02,
                label: loc.watchLimitOpenSupport,
                onTap: _openSupportChat,
              ),
              NChatMenuEntry(
                icon: AppIcons.helpCircle,
                label: loc.watchLimitHelp,
                onTap: () =>
                    NChatRoutes.push<void>(context, const AndroidSupportPage()),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _hero(loc),
                  const SizedBox(height: 28),
                  if (!_unavailable)
                    _usageCard(
                      loc,
                      used: used,
                      limit: limit,
                      progress: progress,
                    )
                  else
                    _unavailableCard(loc),
                  const SizedBox(height: 16),
                  _aboutCard(loc),
                  if (!_unavailable && guest) ...[
                    const SizedBox(height: 16),
                    _guestCard(loc),
                  ],
                  const SizedBox(height: 28),
                  ..._actions(loc, guest),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  int get _displayLimit =>
      _status?.limit ?? WatchQuotaService.instance.dailyLimit;

  Widget _hero(AppLocalizations loc) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: _unavailable
                ? AppTokens.warningSoft
                : AppTokens.accentSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: AppIcon(
            _unavailable
                ? AppIcons.cloudServer
                : AppIcons.clock01,
            size: AppIconSize.lg,
            color: _unavailable ? AppTokens.warning : AppTokens.accent,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          _unavailable ? loc.watchQuotaUnavailable : loc.watchQuotaExhausted,
          style: AppTypography.display.copyWith(fontSize: 28),
        ),
        const SizedBox(height: 10),
        Text(
          _unavailable
              ? loc.watchQuotaUnavailableBody
              : loc.watchQuotaBody(_displayLimit),
          style: AppTypography.bodySub.copyWith(fontSize: 15, height: 1.55),
        ),
      ],
    );
  }

  Widget _usageCard(
    AppLocalizations loc, {
    required int used,
    required int limit,
    required double progress,
  }) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  loc.watchLimitDailyUsage,
                  style: AppTypography.bodyStrong,
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: AppTypography.bodyStrong.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: AppTokens.layerAlt,
              valueColor: AlwaysStoppedAnimation<Color>(AppTokens.accent),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            loc.watchLimitUsed(used.clamp(0, limit), limit),
            style: AppTypography.caption,
          ),
          const SizedBox(height: 18),
          Divider(height: 1, color: AppTokens.stroke),
          const SizedBox(height: 16),
          Row(
            children: [
              AppIcon(
                AppIcons.refresh,
                size: AppIconSize.inline,
                color: AppTokens.textSub,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(_resetLabel(loc), style: AppTypography.body)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _unavailableCard(AppLocalizations loc) {
    return _card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(
            AppIcons.informationCircle,
            size: AppIconSize.md,
            color: AppTokens.warning,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              loc.watchQuotaUnavailableBody,
              style: AppTypography.body.copyWith(height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _aboutCard(AppLocalizations loc) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.watchLimitAbout, style: AppTypography.bodyStrong),
          const SizedBox(height: 8),
          Text(
            loc.watchLimitAboutBody,
            style: AppTypography.bodySub.copyWith(height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _guestCard(AppLocalizations loc) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTokens.accentSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(
            AppIcons.userCircle,
            size: AppIconSize.md,
            color: AppTokens.accent,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              loc.watchQuotaGuestBody,
              style: AppTypography.body.copyWith(height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return AppSurface(padding: const EdgeInsets.all(16), child: child);
  }

  List<Widget> _actions(AppLocalizations loc, bool guest) {
    return [
      if (_unavailable) ...[
        AppButton.primary(
          label: loc.watchQuotaRetry,
          icon: AppIcons.refresh,
          loading: _retrying,
          expand: true,
          onPressed: _retrying ? null : () => _retry(loc),
        ),
        const SizedBox(height: 12),
      ],
      if (!_unavailable && guest) ...[
        AppButton.primary(
          label: loc.watchQuotaLogin,
          icon: AppIcons.userCircle,
          expand: true,
          onPressed: () async {
            final signedIn = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => const SessionPage()),
            );
            if (mounted && signedIn == true) await _retry(loc);
          },
        ),
        const SizedBox(height: 12),
      ],
      if (!_unavailable && !guest)
        ValueListenableBuilder<SubscriptionAccessState>(
          valueListenable: SubscriptionAccess.instance.state,
          builder: (context, access, _) => access.visible
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppButton.primary(
                    label: loc.watchQuotaPlans,
                    icon: AppIcons.crown,
                    expand: true,
                    loading: _retrying,
                    onPressed: _retrying ? null : () async {
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const AndroidSubscriptionPage()),
                      );
                      if (mounted) await _retry(loc);
                    },
                  ),
                )
              : const SizedBox.shrink(),
        ),
      AppButton.secondary(
        label: loc.ncCancel,
        expand: true,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ];
  }
}
