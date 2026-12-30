import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/google_identity.dart';
import 'package:kumaanime/core/auth/services/nova_auth_api.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/features/registration/email_verification.dart';
import 'package:firebase_auth/firebase_auth.dart'
    show FirebaseAuth, User, TotpMultiFactorInfo, FirebaseAuthException;
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../navigation/components.dart';
import '../navigation/setting_anchor.dart';
import 'device_protection.dart';
import 'devices_page.dart';
import 'session_client.dart';
import 'verification.dart';
import 'totp.dart';

class NChatSecurityPage extends StatefulWidget {
  const NChatSecurityPage({super.key});
  @override
  State<NChatSecurityPage> createState() => _NChatSecurityPageState();
}

class _NChatSecurityPageState extends State<NChatSecurityPage> {
  final _client = NChatSessionClient.instance;
  final _guard = DeviceProtection.instance;
  final _settings = NChatSettings.instance;
  late final _uid = _client.owner;
  bool _busy = false;
  late Future<bool> _enrolled = _hasAuthenticator();
  StreamSubscription<User?>? _account;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    if (_uid == null) return;
    _account = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || (user?.uid == _uid && user?.isAnonymous == false)) return;
      setState(() => _ended = true);
    });
  }

  @override
  void dispose() {
    _account?.cancel();
    super.dispose();
  }

  bool get _current => mounted && !_ended && _uid != null && _uid == _client.owner;
  Future<bool> _hasAuthenticator() async {
    final user = _client.user;
    if (user == null || !_guard.supported) return false;
    return (await user.multiFactor.getEnrolledFactors())
        .whereType<TotpMultiFactorInfo>()
        .isNotEmpty;
  }

  Future<void> _authenticator(String uid, AppLocalizations loc) async {
    final user = _client.user!;
    await user.reload();
    if (!mounted || _client.owner != uid) return;
    final current = _client.user!;
    final factors = (await current.multiFactor.getEnrolledFactors())
        .whereType<TotpMultiFactorInfo>()
        .toList();
    if (!mounted || _client.owner != uid) return;
    final adding = factors.isEmpty;
    if (adding &&
        !RemoteFlags.instance.getBool(RemoteFlagKeys.authenticatorEnrollment))
      throw FirebaseAuthException(code: 'operation-not-allowed');
    if (adding && !current.emailVerified)
      throw FirebaseAuthException(code: 'unverified-email');
    final title = adding ? loc.nsAuthenticatorAdd : loc.ncRemoveAuthenticator;
    final factorId = await chooseAuthenticator(context, factors, title);
    if (!mounted || !_current || (!adding && factorId == null))
      return;
    if (!await AppDialog.confirm(
          context,
          title: title,
          body: adding ? loc.nsAuthenticatorConfirm : loc.nsAuthenticatorRemove,
          confirmLabel: loc.ahVerify,
          cancelLabel: loc.ncCancel,
          danger: !adding,
        ) ||
        !mounted ||
        _client.owner != uid)
      return;
    if (!await verifyIdentity(context, uid, title) ||
        !mounted ||
        _client.owner != uid)
      return;
    if (adding) {
      if (!await enrollAuthenticator(context, _client.user!)) return;
    } else {
      await _client.user!.multiFactor.unenroll(factorUid: factorId!);
    }
    if (!_current) return;
    setState(() => _enrolled = _hasAuthenticator());
    final token = await SessionTokens.read(_client.user!, refresh: true);
    if (!_current) return;
    if (token == null || token.isEmpty) throw FirebaseAuthException(code: 'user-token-expired');
    await _client.refresh();
    if (!_current) return;
    AppNotification.success(
      adding ? loc.nsAuthenticatorEnabled : loc.nsAuthenticatorRemoved,
    );
  }

  Future<void> _run(
    Future<void> Function(String, AppLocalizations) task,
  ) async {
    if (_busy || !_current) return;
    final loc = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await task(_uid!, loc);
    } on Exception catch (e) {
      if (_current) AppNotification.error(securityError(loc, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset(String uid, AppLocalizations loc) async {
    final email = _client.user!.email!;
    final auth = context.read<AuthProvider>();
    if (!await AppDialog.confirm(
          context,
          title: loc.ahRecovery,
          body: loc.ahRecoveryBody(email),
          confirmLabel: loc.ahEmailLink,
          cancelLabel: loc.ncCancel,
        ) ||
        !mounted ||
        uid != _client.owner)
      return;
    if (await auth.sendPasswordReset(email)) {
      AppNotification.success(loc.loginResetSent);
    } else {
      AppNotification.error(loc.loginErrorGeneric);
    }
  }

  Future<void> _verifyEmail(String uid, AppLocalizations loc) async {
    final user = _client.user!;
    await user.reload();
    if (!mounted || uid != _client.owner) return;
    if (_client.user!.emailVerified) {
      AppNotification.success(loc.ahVerified);
      return;
    }
    if (!await AppDialog.confirm(
          context,
          title: loc.ahVerifyEmail,
          body: user.email,
          confirmLabel: loc.ahEmailLink,
          cancelLabel: loc.ncCancel,
        ) ||
        !mounted ||
        uid != _client.owner)
      return;
    await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => NovaEmailVerificationView(email: user.email!, uid: uid, member: true),
    ));
  }

  Future<void> _password(String uid, AppLocalizations loc) async {
    final linked = _client.user!.providerData.any((p) => p.providerId == 'password');
    if (!await verifyIdentity(context, uid, linked ? loc.ahPassword : loc.nrAddPassword,
        passwordChange: true)) return;
    AppNotification.success(loc.nrPasswordUpdated);
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _google(String uid, AppLocalizations loc) async {
    final user = _client.user!;
    final linked = user.providerData.any((p) => p.providerId == 'google.com');
    if (!user.emailVerified) return _verifyEmail(uid, loc);
    final title = linked ? loc.nrGoogleUnlink : loc.nrGoogleLink;
    if (!await AppDialog.confirm(context, title: title,
        body: linked ? loc.nrGoogleUnlinkHint : loc.nrGoogleMismatch,
        confirmLabel: loc.ahVerify, cancelLabel: loc.ncCancel, danger: linked) ||
        !mounted || _client.owner != uid) return;
    final token = linked ? null : await pickGoogleToken();
    if ((!linked && token == null) || !mounted || _client.owner != uid) return;
    if (!await verifyIdentity(context, uid, title, credentials: true) ||
        !mounted || _client.owner != uid) return;
    if (linked) {
      await NovaAuthApi.unlinkGoogle(_client.user!);
      AppNotification.success(loc.nrGoogleUnlinked);
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      await NovaAuthApi.linkGoogle(_client.user!, token!);
      if (mounted && _client.owner == uid) AppNotification.success(loc.nrGoogleLinked);
    }
  }

  Future<void> _export(String uid, AppLocalizations loc) async {
    if (!await AppDialog.confirm(
          context,
          title: loc.ahExport,
          body: loc.ahExportBody,
          confirmLabel: loc.ahExport,
          cancelLabel: loc.ncCancel,
        ) ||
        !mounted)
      return;
    if (!await verifyIdentity(context, uid, loc.ahExport) || !mounted) return;
    final data = await _client.request(uid, 'export');
    if (!mounted || uid != _client.owner) return;
    final origin = MediaQuery.sizeOf(context).center(Offset.zero);
    final bytes = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert(data)),
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'application/json')],
        fileNameOverrides: const ['NChat-account.json'],
        sharePositionOrigin: Rect.fromCenter(
          center: origin,
          width: 1,
          height: 1,
        ),
      ),
    );
  }

  Future<void> _delete(String uid, AppLocalizations loc) async {
    final auth = context.read<AuthProvider>();
    final confirm = await AppDialog.confirmWithOption(
      context,
      title: loc.ncDeleteAccount,
      body: loc.ahDeleteBody(_client.user!.email!),
      danger: true,
      optionLabel: loc.ahPermanent,
      confirmLabel: loc.ncDeleteAccount,
      cancelLabel: loc.ncCancel,
    );
    if (!mounted || !confirm.confirmed) return;
    if (!confirm.option) {
      AppNotification.warning(loc.ahPermanent);
      return;
    }
    if (!await verifyIdentity(context, uid, loc.ncDeleteAccount) || !mounted)
      return;
    final result = await _client.request(uid, 'delete', {'confirm': true});
    if (_client.owner != uid) return;
    if (result['deleted'] != true)
      throw const FormatException('invalid_response');
    await auth.logout();
    AppNotification.success(loc.ahDeleted);
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _lock(String title, LockPolicy next) => _run((uid, loc) async {
    if (!await AppDialog.confirm(
          context,
          title: title,
          body: loc.ahLockBody,
          confirmLabel: loc.ncSave,
          cancelLabel: loc.ncCancel,
        ) ||
        !mounted ||
        _client.owner != uid)
      return;
    if (!await _guard.verify(loc.ahVerifyDevice) ||
        !mounted ||
        _client.owner != uid) {
      if (mounted) AppNotification.error(loc.ahVerifyDeviceError);
      return;
    }
    if ((next.app || next.chat) && !_settings.flag('hidePreview')) {
      if (_settings.owner != uid ||
          !await _settings.update({'hidePreview': true})) {
        AppNotification.error(loc.nchatAccountSaveFailed);
        return;
      }
    }
    await _guard.save(uid, next);
    await _client.refresh();
    if (mounted) AppNotification.success(loc.nchatAccountSaved);
  });

  Future<void> _timer(AppLocalizations loc) async {
    final delay = await AppBottomSheet.choose(
      context,
      title: loc.ahAutoLock,
      choices: {for (final d in LockPolicy.delays) d: loc.ahMinutes(d)},
      selected: _guard.policy.delay,
    );
    if (delay != null && mounted && delay != _guard.policy.delay)
      await _lock(loc.ahAutoLock, _guard.policy.copyWith(delay: delay));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final user = _client.user;
    if (_ended || user == null || _uid != user.uid)
      return HubScaffold(
        title: loc.ncSecurity,
        children: [Text(loc.ahSignInAgain)],
      );
    final password =
        user.email != null &&
        user.providerData.any((info) => info.providerId == 'password');
    final google = user.providerData.any((info) => info.providerId == 'google.com');
    Widget toggle(
      String id,
      String label,
      bool value,
      ValueChanged<bool>? onChanged, {
      String? detail,
    }) => SettingsAnchor(
      id: id,
      child: SwitchListTile.adaptive(
        value: value,
        onChanged: onChanged,
        title: Text(label, style: AppTypography.body),
        subtitle: detail == null
            ? null
            : Text(detail, style: AppTypography.caption),
      ),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([
        _settings,
        _guard,
        RemoteFlags.instance.revision,
      ]),
      builder: (context, _) {
        final p = _guard.policy;
        return HubScaffold(
          title: loc.ncSecurity,
          busy: _busy,
          children: [
            HubSection(
              title: loc.ncHowYouSignIn,
              children: [
                if (password || google) ...[
                  SettingsAnchor(
                    id: 'password',
                    child: HubRow(
                      title: password ? loc.ahPassword : loc.nrAddPassword,
                      icon: AppIcons.squareLockPassword,
                      onTap: () => _run(_password),
                    ),
                  ),
                  SettingsAnchor(
                    id: 'google',
                    child: HubRow(
                      title: google ? loc.nrGoogleUnlink : loc.nrGoogleLink,
                      detail: password ? null : loc.nrGoogleOnly,
                      icon: AppIcons.link02,
                      onTap: password ? () => _run(_google) : null,
                    ),
                  ),
                  SettingsAnchor(
                    id: 'email',
                    child: HubRow(
                      title: loc.ahRecoveryEmail,
                      icon: AppIcons.mailAtSign01,
                      detail: user.email,
                      attention: user.emailVerified ? null : loc.ahVerifyEmail,
                      onTap: user.emailVerified
                          ? null
                          : () => _run(_verifyEmail),
                    ),
                  ),
                  if (_guard.supported)
                    FutureBuilder<bool>(
                      future: _enrolled,
                      builder: (context, state) {
                        if (state.hasError)
                          return HubRow(
                            icon: AppIcons.shieldKey,
                            title: loc.nsTwoFactor,
                            detail: loc.retry,
                            onTap: () =>
                                setState(() => _enrolled = _hasAuthenticator()),
                          );
                        if (!state.hasData ||
                            state.data != true &&
                                !RemoteFlags.instance.getBool(
                                  RemoteFlagKeys.authenticatorEnrollment,
                                ))
                          return const SizedBox.shrink();
                        return SettingsAnchor(
                          id: 'authenticator',
                          child: HubRow(
                            title: loc.nsTwoFactor,
                            icon: AppIcons.shieldKey,
                            detail: state.data == true
                                ? loc.ncRemoveAuthenticator
                                : loc.nsAuthenticatorAdd,
                            onTap: () => _run(_authenticator),
                          ),
                        );
                      },
                    ),
                  if (password) SettingsAnchor(
                    id: 'recovery',
                    child: HubRow(
                      title: loc.ahRecovery,
                      icon: AppIcons.mailOpen01,
                      onTap: () => _run(_reset),
                    ),
                  ),
                ],
                HubRow(
                  icon: AppIcons.smartPhone01,
                  title: loc.ahDevices,
                  detail: loc.ahSessions,
                  onTap: () =>
                      NChatRoutes.push(context, const NChatDevicesPage()),
                ),
              ],
            ),
            HubSection(
              title: loc.ahDeviceSecurity,
              footer: _guard.supported ? loc.ahLockBody : null,
              children: [
                if (_guard.supported) ...[
                  toggle(
                    'appLock',
                    loc.ahAppLock,
                    p.app,
                    (v) => _lock(loc.ahAppLock, p.copyWith(app: v)),
                    detail: loc.ahBio,
                  ),
                  toggle(
                    'chatLock',
                    loc.ahChatLock,
                    p.chat,
                    (v) => _lock(loc.ahChatLock, p.copyWith(chat: v)),
                  ),
                  if (_guard.protected)
                    HubRow(
                      icon: AppIcons.timer01,
                      title: loc.ahAutoLock,
                      detail: loc.ahMinutes(p.delay),
                      onTap: () => _timer(loc),
                    ),
                  toggle(
                    'recents',
                    loc.ahHideRecents,
                    p.recents,
                    (v) => _lock(loc.ahHideRecents, p.copyWith(recents: v)),
                    detail: Platform.isAndroid ? loc.ahSecureScreen : null,
                  ),
                ],
                toggle(
                  'hidePreview',
                  loc.nsHidePreview,
                  _guard.protected || _settings.flag('hidePreview'),
                  _guard.protected
                      ? null
                      : (v) => _run((uid, l) async {
                          final saved = await _settings.update({
                            'hidePreview': v,
                          });
                          if (!mounted || _client.owner != uid) return;
                          if (!saved) {
                            final error = _settings.syncError;
                            AppNotification.error(
                              error == null
                                  ? l.nchatAccountSaveFailed
                                  : novaErrorText(
                                      l,
                                      error,
                                      fallback: l.nchatAccountSaveFailed,
                                    ),
                            );
                          } else if (_settings.syncing) {
                            AppNotification.info(l.nsOfflinePending);
                          }
                        }),
                ),
              ],
            ),
            if (password || google)
              HubSection(
                title: loc.ncAccountManagement,
                children: [
                  SettingsAnchor(
                    id: 'export',
                    child: HubRow(
                      icon: AppIcons.download01,
                      title: loc.ahExport,
                      onTap: () => _run(_export),
                    ),
                  ),
                  SettingsAnchor(
                    id: 'delete',
                    child: HubRow(
                      icon: AppIcons.delete02,
                      title: loc.ncDeleteAccount,
                      danger: true,
                      onTap: () => _run(_delete),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
