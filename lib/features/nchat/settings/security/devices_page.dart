import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../navigation/components.dart';
import '../navigation/setting_anchor.dart';
import 'session_client.dart';
import 'session_registry.dart';
import 'verification.dart';

class NChatDevicesPage extends StatefulWidget {
  const NChatDevicesPage({super.key});
  @override
  State<NChatDevicesPage> createState() => _NChatDevicesPageState();
}

class _NChatDevicesPageState extends State<NChatDevicesPage> {
  final _client = NChatSessionClient.instance;
  late final _uid = _client.owner;
  NChatSessionRegistry? _state;
  StreamSubscription<NChatSessionRegistry>? _updates;
  StreamSubscription<User?>? _account;
  bool _ended = false;
  bool _busy = false;
  Object? _failure;

  @override
  void initState() {
    super.initState();
    if (_uid == null) return;
    _account = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || (user?.uid == _uid && user?.isAnonymous == false)) return;
      _updates?.cancel();
      setState(() {
        _ended = true;
        _state = null;
      });
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _updates?.cancel();
    _account?.cancel();
    super.dispose();
  }

  bool get _current =>
      mounted && !_ended && _uid != null && _client.owner == _uid;

  void _watch() {
    _updates?.cancel();
    _updates = _client
        .watch(_uid!)
        .listen(
          (data) {
            if (_current && !_busy) {
              setState(() {
                _state = data;
                _failure = null;
              });
            }
          },
          onError: (Object error) {
            if (!_current || _busy) return;
            setState(() {
              if (error is FirebaseException &&
                  const {
                    'permission-denied',
                    'unauthenticated',
                  }.contains(error.code)) {
                _state = null;
              }
              _failure = error;
            });
          },
        );
  }

  Future<void> _load() async {
    if (_busy || _uid == null || !_current) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final data = await _client.register(_uid);
      if (!_current) return;
      setState(() => _state = data);
      _watch();
    } on Exception catch (error) {
      if (_current) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(
    String action,
    String title,
    Map<String, dynamic> data, {
    String? warning,
  }) async {
    if (_busy || _uid == null || !_current) return;
    final loc = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      if (warning != null &&
          !await AppDialog.confirm(
            context,
            title: title,
            body: warning,
            danger: true,
            confirmLabel: title,
            cancelLabel: loc.ncCancel,
          ))
        return;
      if (!mounted || !await verifyIdentity(context, _uid, title) || !mounted)
        return;
      final result = NChatSessionRegistry.parse(
        await _client.request(_uid, action, data),
      );
      if (!_current) return;
      setState(() {
        _state = result;
        _failure = null;
      });
      AppNotification.success(loc.nchatAccountSaved);
    } on Exception catch (error) {
      if (_current) AppNotification.error(securityError(loc, error));
    } finally {
      if (_current) {
        setState(() => _busy = false);
        _watch();
      }
    }
  }

  Future<void> _details(NChatDeviceSession row) async {
    final loc = AppLocalizations.of(context);
    final trusted = row.trusted;
    final trust = trusted ? loc.ahUntrust : loc.ahTrust;
    final action = await AppBottomSheet.show<String>(
      context,
      title: row.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          NChatSessionCard(session: row),
          const SizedBox(height: AppSpacing.lg),
          AppSheetOption(
            icon: AppIcons.edit02,
            label: loc.ahRename,
            selected: false,
            onTap: () => Navigator.pop(context, 'rename'),
          ),
          AppSheetOption(
            icon: AppIcons.securityCheck,
            label: trust,
            selected: trusted,
            onTap: () => Navigator.pop(context, 'trust'),
          ),
          if (!row.current)
            AppSheetOption(
              icon: AppIcons.logout01,
              label: loc.ahRevoke,
              selected: false,
              onTap: () => Navigator.pop(context, 'revoke'),
            ),
        ],
      ),
    );
    if (!_current || action == null) return;
    final payload = <String, dynamic>{'handle': row.handle};
    switch (action) {
      case 'rename':
        final name = (await AppDialog.input(
          context,
          title: loc.ahRename,
          initial: row.name,
          confirmLabel: loc.ncSave,
        ))?.trim();
        if (name == null || !_current || name == row.name) return;
        if (name.isEmpty ||
            name.runes.length > 48 ||
            name.contains(RegExp(r'[\r\n\t]'))) {
          AppNotification.error(loc.ahInvalidName);
          return;
        }
        await _change(action, loc.ahRename, {...payload, 'name': name});
      case 'trust':
        await _change(action, trust, {...payload, 'trusted': !trusted});
      case 'revoke':
        await _change(
          action,
          loc.ahRevoke,
          payload,
          warning: loc.ahRevokeBody(row.name),
        );
    }
  }

  Widget _device(NChatDeviceSession row) => NChatDeviceTile(
    key: ValueKey(row.handle),
    session: row,
    onTap: () => _details(row),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final state = _state;
    final events = <String, String>{
      'expired': loc.ahExpiredSession,
      'login': loc.ahLogin,
      'password_change': loc.nrPasswordUpdated,
      'password_reset': loc.nrPasswordUpdated,
      'google_connected': loc.nrGoogleLinked,
      'google_disconnected': loc.nrGoogleUnlinked,
      'leave': loc.ncLogOut,
      'others': loc.ahOthers,
      'revoke': loc.ahRevoke,
      'trust': loc.ahTrust,
      'untrust': loc.ahUntrust,
    };
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.normal;
    return HubScaffold(
      title: loc.ahDevices,
      busy: _busy,
      actions: [
        AppIconButton(
          icon: AppIcons.refresh,
          tooltip: loc.retry,
          onPressed: _busy || !_current ? null : _load,
        ),
      ],
      children: [
        if (!_current)
          Text(loc.ahSignInAgain)
        else ...[
          if (_failure != null)
            NovaErrorState(
              error: _failure!,
              onRetry: _load,
              compact: state != null,
              fallback: loc.ahDeviceLoadFailed,
            ),
          if (state != null) ...[
            HubSection(
              title: loc.ahCurrent,
              footer: loc.ahDeviceScope,
              children: [_device(state.current)],
            ),
            AppAnimatedSize(
              duration: duration,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: duration,
                child: HubSection(
                  key: ValueKey(state.others.length),
                  title: loc.ahActive,
                  children: [
                    if (state.others.isEmpty)
                      HubRow(
                        icon: AppIcons.securityCheck,
                        title: loc.ahNoOthers,
                      )
                    else ...[
                      for (final row in state.others) _device(row),
                    ],
                    if (state.others.isNotEmpty)
                      HubRow(
                        icon: AppIcons.logout01,
                        title: loc.ahOthers,
                        danger: true,
                        onTap: () => _change(
                          'others',
                          loc.ahOthers,
                          const {},
                          warning: loc.ahOthersBody,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SettingsAnchor(
              id: 'activity',
              child: HubSection(
                title: loc.ahActivity,
                children: [
                  SwitchListTile.adaptive(
                    title: Text(loc.ahAlerts, style: AppTypography.body),
                    subtitle: Text(
                      loc.ahAlertsBody,
                      style: AppTypography.caption,
                    ),
                    value: state.alerts,
                    onChanged: (enabled) =>
                        _change('alerts', loc.ahAlerts, {'enabled': enabled}),
                  ),
                  for (final entry in state.activity)
                    HubRow(
                      icon: AppIcons.clock01,
                      title:
                          '${events[entry.event] ?? loc.ahActivity} · ${entry.device}',
                      detail: _when(context, entry.at),
                    ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

String _when(BuildContext context, DateTime date) {
  final material = MaterialLocalizations.of(context);
  final time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${material.formatShortDate(date)} · $time';
}

class NChatDeviceTile extends StatelessWidget {
  const NChatDeviceTile({
    super.key,
    required this.session,
    required this.onTap,
  });
  final NChatDeviceSession session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final label = session.current ? loc.ahCurrent : loc.ahActiveSession;
    return HubRow(
      icon: session.trusted ? AppIcons.securityCheck : AppIcons.smartPhone01,
      title: session.name,
      detail:
          '${session.os} · $label\n${loc.ahLastActive}: ${_when(context, session.lastActive)}',
      onTap: onTap,
    );
  }
}

class NChatSessionCard extends StatelessWidget {
  const NChatSessionCard({super.key, required this.session});
  final NChatDeviceSession session;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = context.appColors.typography;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.sm,
      children: [
        Text(
          '${session.model} · ${session.platform}\n${session.os} · ${loc.ncAppVersion} ${session.version}',
          style: text.body,
        ),
        Text(
          '${loc.ahLogin}: ${_when(context, session.signedIn)}\n${loc.ahLastActive}: ${_when(context, session.lastActive)}',
          style: text.bodySub,
        ),
        if (!session.trusted) Text(loc.ahNotTrusted, style: text.caption),
      ],
    );
  }
}
