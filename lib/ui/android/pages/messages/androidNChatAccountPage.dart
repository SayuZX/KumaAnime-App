import 'package:hive/hive.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/nchat/settings/navigation/member_account.dart';
import 'package:kumaanime/features/nchat/settings/navigation/router.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AndroidNChatAccountPage extends StatefulWidget {
  const AndroidNChatAccountPage({super.key, this.standing = false});
  final bool standing;
  @override
  State<AndroidNChatAccountPage> createState() =>
      _AndroidNChatAccountPageState();
}

class _AndroidNChatAccountPageState extends State<AndroidNChatAccountPage> {
  final _service = NChatAccountService.instance;
  final _changes = hubChanges();
  final _social = SocialService.instance;
  bool _saving = false;
  bool _loadFailed = false;
  String? _owner;
  StandingRepository? _standing;

  @override
  void initState() {
    super.initState();
    _social.profileNotifier.addListener(_bind);
    _bind();
  }

  void _bind() {
    final owner = _social.memberUid;
    if (owner == _owner) return;
    _owner = owner;
    _standing = owner == null ? null : StandingRepository.member(owner);
    _loadFailed = false;
    if (owner != null && !_service.isLoadedFor(owner)) _load();
  }

  @override
  void dispose() {
    _social.profileNotifier.removeListener(_bind);
    super.dispose();
  }

  Future<void> _load() async {
    final owner = _owner;
    if (_loadFailed) setState(() => _loadFailed = false);
    var failed = false;
    try {
      await _service.load();
    } on HiveError {
      failed = true;
    } on Exception {
      failed = true;
    }
    if (mounted && owner == _owner) setState(() => _loadFailed = failed);
  }

  Future<void> _status(String uid, NChatPresence selected) async {
    if (_saving ||
        _social.memberUid != uid ||
        !_service.isLoadedFor(uid) ||
        selected == _service.prefs.presence) {
      return;
    }
    setState(() => _saving = true);
    final ok = await _service.setPresence(selected);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok && _social.memberUid == uid) {
      final l = AppLocalizations.of(context);
      final error = NChatSettings.instance.syncError;
      AppNotification.error(error == null ? l.nchatAccountSaveFailed :
          novaErrorText(l, error, fallback: l.nchatAccountSaveFailed));
    }
  }

  Future<void> _signOut(AuthProvider auth) async {
    if (_saving) return;
    setState(() => _saving = true);
    final ok = await confirmSignOut(context, auth);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _open(HubEntry entry) async {
    await openHubEntry(context, entry);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final auth = context.watch<AuthProvider?>();
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final uid = _social.memberUid;
        final user = NChatSessionClient.instance.user;
        final standing = _standing;
        if (uid == null || user == null || user.uid != uid || standing == null || standing.owner != uid) {
          return HubScaffold(
            title: l.nchatAccountTitle,
            children: [
              FluentTileGroup(
                margin: EdgeInsets.zero,
                children: [
                  FluentNavTile(
                    icon: AppIcons.login03,
                    title: l.loginSubmit,
                    description: l.accountGuestHint,
                    onTap: () =>
                        AndroidRoutes.push(context, const SessionPage()),
                  ),
                ],
              ),
            ],
          );
        }
        return NChatMemberAccount(
          key: ValueKey(uid),
          uid: uid,
          profile: _social.profile,
          displayName: _social.nickname,
          email: user.email,
          phone: user.phoneNumber,
          subscribed: _social.hasActiveSubscription,
          catalog: hubCatalog(l, null),
          busy: _saving,
          initialStanding: widget.standing,
          presence: _service.isLoadedFor(uid) ? _service.prefs.presence : null,
          onRetry: _loadFailed ? _load : null,
          onPresence: (value) => _status(uid, value),
          onOpen: _open,
          standingRepository: standing,
          onSignOut: auth != null && auth.isLoggedIn
              ? () => _signOut(auth)
              : null,
        );
      },
    );
  }
}
