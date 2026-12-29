import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/features/world/nova_world_page.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanBrowsePage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanInvitePage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanLeaderboardPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCreateClanPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

/// Entry point: the user's own clan when they have one, otherwise the ways
/// to get one.
class AndroidClanPage extends StatefulWidget {
  const AndroidClanPage({super.key, this.fromWorld = false});

  final bool fromWorld;

  static Future<void> open(BuildContext context) =>
      NChatRoutes.push(context, const AndroidClanPage());

  @override
  State<AndroidClanPage> createState() => _AndroidClanPageState();
}

class _AndroidClanPageState extends State<AndroidClanPage> {
  final _service = ClanService.instance;
  final _link = TextEditingController();
  late Stream<String?> _me = _membership();
  StreamSubscription<User?>? _auth;
  String? _owner = ClanService.instance.uid;

  Stream<String?> _membership() => _service
      .watchUserLevel(_service.uid ?? '')
      .map((user) => user?.clanId)
      .distinct();
  ClanConfig _config = ClanService.instance.cachedConfig;

  @override
  void initState() {
    super.initState();
    if (_service.available) {
      _auth = FirebaseAuth.instance.userChanges().listen((user) {
        final owner = user?.isAnonymous == false ? user?.uid : null;
        if (!mounted || owner == _owner) return;
        _link.clear();
        setState(() {
          _owner = owner;
          _me = _membership();
        });
      });
    }
    _service.config().then((cfg) {
      if (mounted) setState(() => _config = cfg);
    });
  }

  @override
  void dispose() {
    unawaited(_auth?.cancel());
    _link.dispose();
    super.dispose();
  }

  bool get _signedIn {
    final user = _service.available ? FirebaseAuth.instance.currentUser : null;
    return user != null && !user.isAnonymous;
  }

  void _openLink() {
    final loc = AppLocalizations.of(context);
    final token = ClanInvite.parseToken(_link.text);
    if (token == null) {
      AppNotification.error(loc.clanErrInviteInvalid);
      return;
    }
    AndroidClanInvitePage.open(context, token);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    if (!_signedIn) {
      return Scaffold(
        backgroundColor: palette.background,
        appBar: FluentAppBar(title: loc.ncClan),
        body: AndroidEmptyClan(message: loc.clanErrLoginRequired),
      );
    }
    return StreamBuilder<String?>(
      key: ValueKey(_owner),
      stream: _me,
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(
            backgroundColor: palette.background,
            appBar: FluentAppBar(title: loc.ncClan),
            body: ClanRetry(onRetry: () => setState(() => _me = _membership())),
          );
        }
        final clanId = snap.data;
        if (clanId != null) {
          return AndroidClanDetailPage(
            key: ValueKey(clanId),
            clanId: clanId,
            popOnExit: false,
            fromWorld: widget.fromWorld,
          );
        }
        if (snap.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: palette.background,
            appBar: FluentAppBar(title: loc.ncClan),
            body: const Center(child: AppLoading()),
          );
        }
        return _empty(loc);
      },
    );
  }

  Widget _empty(AppLocalizations loc) {
    final palette = context.appColors;
    final id = loc.localeName.startsWith('id');
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.ncClan,
        subtitle: 'Guild · Nova World',
        actions: [
          AppIconButton(
            icon: AppIcons.ranking,
            tooltip: loc.ncLeaderboard,
            onPressed: () => AndroidClanLeaderboardPage.open(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          AppSurface(
            radius: AppRadius.xl,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                Text(
                  loc.clanEmptyTitle,
                  style: palette.typography.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  loc.clanEmptyBody,
                  style: palette.typography.bodySub,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton.primary(
                  label: id
                      ? 'Daftar klan di Guild'
                      : 'Register a clan at the Guild',
                  icon: AppIcons.add01,
                  expand: true,
                  onPressed: () => AndroidCreateClanPage.open(context),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  loc.clanCreateCost(_config.createCost),
                  style: palette.typography.caption,
                ),
                const SizedBox(height: AppSpacing.md),
                AppButton.secondary(
                  label: loc.clanBrowse,
                  icon: AppIcons.search01,
                  expand: true,
                  onPressed: () => AndroidClanBrowsePage.open(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (!widget.fromWorld && NovaWorldPage.supported) ...[
            AppSurface(
              padding: EdgeInsets.zero,
              radius: AppRadius.lg,
              child: FluentTile(
                icon: AppIcons.gameController03,
                title: 'Nova World',
                description: id
                    ? 'Kunjungi Guild untuk mendaftar di dunia game.'
                    : 'Visit the Guild to register in the game.',
                onTap: () => NChatRoutes.push(context, const NovaWorldPage()),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          FluentOverline(
            loc.clanJoinWithLink,
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          ),
          AppSurface(
            radius: AppRadius.lg,
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: AppTextField(
                    controller: _link,
                    hint: loc.clanInviteLinkHint,
                    prefixIcon: AppIcons.link01,
                    onSubmitted: (_) => _openLink(),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppIconButton(
                  icon: AppIcons.arrowRight01,
                  tooltip: loc.ncJoinClan,
                  filled: true,
                  onPressed: _openLink,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
