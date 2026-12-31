import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

/// Preview of a clan reached through `kumaanime://clan?invite=<token>`.
class AndroidClanInvitePage extends StatefulWidget {
  const AndroidClanInvitePage({super.key, required this.token});

  final String token;

  static Future<void> open(BuildContext context, String token) =>
      NChatRoutes.push(context, AndroidClanInvitePage(token: token));

  @override
  State<AndroidClanInvitePage> createState() => _AndroidClanInvitePageState();
}

class _AndroidClanInvitePageState extends State<AndroidClanInvitePage> {
  final _service = ClanService.instance;
  ClanInvite? _invite;
  Clan? _clan;
  ClanConfig _config = ClanService.instance.cachedConfig;
  bool _loading = true;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final invite = await _service.resolveInvite(widget.token);
    final clan = invite == null ? null : await _service.getClan(invite.clanId);
    final cfg = await _service.config();
    if (!mounted) return;
    setState(() {
      _invite = invite;
      _clan = clan;
      _config = cfg;
      _loading = false;
    });
  }

  Future<void> _join() async {
    final loc = AppLocalizations.of(context);
    setState(() => _joining = true);
    try {
      final clanId = await _service.joinWithInvite(widget.token);
      AppNotification.success(loc.clanJoined);
      if (!mounted) return;
      NChatRoutes.replace<void>(context, AndroidClanDetailPage(clanId: clanId));
    } catch (err) {
      clanShowError(loc, err);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final invite = _invite;
    final clan = _clan;
    Widget body;
    if (_loading) {
      body = const Center(child: AppLoading());
    } else if (invite == null ||
        clan == null ||
        clan.privacy == ClanPrivacy.closed) {
      body = AndroidEmptyClan(message: loc.clanErrInviteInvalid);
    } else if (invite.expired) {
      body = AndroidEmptyClan(message: loc.clanErrInviteExpired);
    } else {
      return Scaffold(
        backgroundColor: context.appColors.background,
        body: CustomScrollView(
          slivers: [
            NovaCollapsibleAppBar(
              title: clan.name,
              expandedTitle: loc.clanInvitePreviewTitle,
            ),
            SliverToBoxAdapter(child: ClanHeaderCard(clan: clan, config: _config)),
            SliverLayoutBuilder(
              builder: (context, box) => SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: NovaProfileMetrics.inset(context, box.crossAxisExtent),
                  vertical: AppSpacing.lg,
                ),
                sliver: SliverList.list(children: [
          AppButton.primary(
            label: loc.ncJoinClan,
            icon: AppIcons.userAdd01,
            expand: true,
            loading: _joining,
            onPressed: _joining ? null : _join,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton.text(
            label: loc.clanOpenClanPage,
            expand: true,
            onPressed: () => AndroidClanDetailPage.open(context, clan.id),
          ),
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
                ]),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.clanInvitePreviewTitle),
      body: body,
    );
  }
}
