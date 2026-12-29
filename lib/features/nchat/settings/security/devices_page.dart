import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../navigation/components.dart';
import '../navigation/setting_anchor.dart';
import 'session_client.dart';
import 'verification.dart';

class NChatDevicesPage extends StatefulWidget {
  const NChatDevicesPage({super.key});
  @override
  State<NChatDevicesPage> createState() => _NChatDevicesPageState();
}

class _NChatDevicesPageState extends State<NChatDevicesPage> {
  final _client = NChatSessionClient.instance;
  late final _uid = _client.owner;
  Map<String, dynamic>? _state;
  bool _busy = false;
  Object? _failure;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_busy || _uid == null) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final data = await _client.register(_uid);
      if (mounted) setState(() => _state = data);
    } on Exception catch (error) {
      if (mounted) setState(() => _failure = error);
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
    if (_busy || _uid == null || _client.owner != _uid) return;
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
      final result = await _client.request(_uid, action, data);
      if (!mounted) return;
      setState(() {
        _state = result;
        _failure = null;
      });
      AppNotification.success(loc.nchatAccountSaved);
    } on Exception catch (error) {
      if (mounted) AppNotification.error(securityError(loc, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _when(dynamic ms) {
    final date = DateTime.fromMillisecondsSinceEpoch(ms as int);
    final material = MaterialLocalizations.of(context);
    return '${material.formatShortDate(date)} · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
  }

  String _name(Map row) =>
      row['name'] == '' ? row['model'] as String : row['name'] as String;

  Future<void> _details(Map row) async {
    final loc = AppLocalizations.of(context);
    final trusted = row['trusted'] == true;
    final trust = trusted ? loc.ahUntrust : loc.ahTrust;
    final action = await AppBottomSheet.show<String>(
      context,
      title: _name(row),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${row['model']} · ${row['platform']}\n${row['os']} · ${loc.ncAppVersion} ${row['version']}',
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${loc.ahLogin}: ${_when(row['signedIn'])}\n${loc.ahLastActive}: ${_when(row['lastActive'])}',
            style: AppTypography.bodySub,
          ),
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
          if (row['current'] != true)
            AppSheetOption(
              icon: AppIcons.logout01,
              label: loc.ahRevoke,
              selected: false,
              onTap: () => Navigator.pop(context, 'revoke'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    final payload = <String, dynamic>{'handle': row['handle']};
    switch (action) {
      case 'rename':
        final name = await AppDialog.input(
          context,
          title: loc.ahRename,
          initial: _name(row),
          confirmLabel: loc.ncSave,
        );
        if (name == null || !mounted || name == _name(row)) return;
        if (name.isEmpty || name.runes.length > 48) {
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
          warning: loc.ahRevokeBody(_name(row)),
        );
    }
  }

  Widget _device(Map row, AppLocalizations loc) => HubRow(
    key: ValueKey(row['handle']),
    icon: row['trusted'] == true
        ? AppIcons.securityCheck
        : AppIcons.smartPhone01,
    title: _name(row),
    detail: '${row['os']} · ${_when(row['lastActive'])}',
    attention: row['trusted'] == true ? null : loc.ahNotTrusted,
    onTap: () => _details(row),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final rows = (_state?['rows'] as List? ?? const []).whereType<Map>();
    final others = rows.where((row) => row['current'] != true);
    final events = <String, String>{
      'login': loc.ahLogin,
      'leave': loc.ncLogOut,
      'others': loc.ahOthers,
      'revoke': loc.ahRevoke,
      'trust': loc.ahTrust,
      'untrust': loc.ahUntrust,
    };
    final activity = (_state?['activity'] as List? ?? const [])
        .whereType<Map>();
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
          onPressed: _busy ? null : _load,
        ),
      ],
      children: [
        if (_uid == null || _client.owner != _uid)
          Text(loc.ahSignInAgain)
        else ...[
          if (_failure != null)
            HubRow(
              title: securityError(loc, _failure!),
              icon: AppIcons.refresh,
              detail: loc.retry,
              onTap: _load,
            ),
          if (_state != null) ...[
            HubSection(
              title: loc.ahCurrent,
              footer: loc.ahDeviceScope,
              children: [
                for (final row in rows.where((row) => row['current'] == true))
                  _device(row, loc),
              ],
            ),
            AppAnimatedSize(
              duration: duration,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: duration,
                child: HubSection(
                  key: ValueKey(others.length),
                  title: loc.ahActive,
                  children: [
                    if (others.isEmpty)
                      HubRow(
                        icon: AppIcons.securityCheck,
                        title: loc.ahNoOthers,
                      )
                    else ...[
                      for (final row in others) _device(row, loc),
                    ],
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
                    value: _state?['alerts'] == true,
                    onChanged: (enabled) =>
                        _change('alerts', loc.ahAlerts, {'enabled': enabled}),
                  ),
                  for (final entry in activity)
                    HubRow(
                      icon: AppIcons.clock01,
                      title:
                          '${events[entry['event']] ?? loc.ahActivity} · ${entry['device']}',
                      detail: _when(entry['at']),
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
