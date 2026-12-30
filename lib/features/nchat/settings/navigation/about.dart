import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/settings/androidLogsPage.dart';
import 'package:kumaanime/ui/pages/settingPages/novaSummary.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'components.dart';

String buildLabel(PackageInfo? info) => info == null
    ? ''
    : info.buildNumber.isEmpty
    ? info.version
    : '${info.version} (${info.buildNumber})';

Future<void> showCommunityGuidelines(BuildContext context) async {
  final l = AppLocalizations.of(context);
  final sections = [
    (l.chatpSec1Title, l.chatpSec1Body),
    (l.chatpSec2Title, l.chatpSec2Body),
    (l.chatpSec3Title, l.chatpSec3Body),
    (l.chatpSec4Title, l.chatpSec4Body),
    (l.chatpSec5Title, l.chatpSec5Body),
    (l.chatpSec6Title, l.chatpSec6Body),
    (l.chatpSec7Title, l.chatpSec7Body),
  ];
  await AppBottomSheet.show<void>(
    context,
    title: l.ncCommunityGuidelines,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (title, detail) in sections) ...[
          Text(title, style: AppTypography.bodyStrong),
          const SizedBox(height: AppSpacing.xs),
          Text(detail, style: AppTypography.bodySub),
          const SizedBox(height: AppSpacing.lg),
        ],
      ],
    ),
  );
}

class NChatAboutPage extends StatefulWidget {
  const NChatAboutPage({super.key, this.package});
  final PackageInfo? package;
  @override
  State<NChatAboutPage> createState() => _NChatAboutPageState();
}

class _NChatAboutPageState extends State<NChatAboutPage> {
  final _service = NChatPrefsService.instance;
  late PackageInfo? _package = widget.package;
  String _device =
      '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
  bool _failed = false;
  final _clock = Stopwatch();
  int _taps = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      _package ??= await PackageInfo.fromPlatform();
      if (!_service.isLoaded) await _service.load();
      _failed = !_service.isLoaded;
      if (Platform.isAndroid) {
        final android = await DeviceInfoPlugin().androidInfo;
        _device =
            '${android.manufacturer} ${android.model} · Android ${android.version.release}';
      }
    } on Exception {
      _failed = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _tap() async {
    if (_clock.elapsed > const Duration(seconds: 2)) _taps = 0;
    _clock
      ..reset()
      ..start();
    if (++_taps < 7) return;
    _taps = 0;
    final prefs = _service.prefs;
    final ok = await _service.save(
      prefs.copyWith(developerMode: !prefs.developerMode),
    );
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    if (!ok) {
      AppNotification.error(l.nchatAccountSaveFailed);
      return;
    }
    setState(() {});
    AppNotification.success(
      '${l.ncDeveloperMode}: ${_service.prefs.developerMode ? l.audioFxOn : l.audioFxOff}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return HubScaffold(
      title: l.ahAbout,
      children: [
        HubSection(
          title: l.settingsAppInfo,
          children: [
            if (_failed)
              HubRow(
                title: l.nsAboutFailed,
                detail: l.retry,
                icon: AppIcons.refresh,
                onTap: _load,
              ),
            if (_package != null)
              HubRow(
                icon: AppIcons.informationCircle,
                title: _package!.appName,
                detail: '${l.ncAppVersion} ${buildLabel(_package)}',
                onTap: _service.isLoaded ? _tap : null,
                trailing: const SizedBox.shrink(),
              ),
            HubRow(
              title: l.ncWhatsNew,
              icon: AppIcons.news,
              onTap: () =>
                  NovaLinks.open(context, '${NovaLinks.repository}/releases'),
            ),
            HubRow(
              title: l.ncAcknowledgements,
              icon: AppIcons.award01,
              onTap: () => showLicensePage(
                context: context,
                applicationName: _package?.appName,
                applicationVersion: _package?.version,
              ),
            ),
            HubRow(
              title: l.ncCommunityGuidelines,
              icon: AppIcons.shieldUser,
              onTap: () => showCommunityGuidelines(context),
            ),
            HubRow(
              title: l.ncTermsOfService,
              icon: AppIcons.file01,
              onTap: () => AppBottomSheet.show<void>(
                context,
                title: l.ncTermsOfService,
                child: Text(l.aiTermsBody, style: AppTypography.bodySub),
              ),
            ),
          ],
        ),
        if (_service.prefs.developerMode)
          HubSection(
            title: l.ncDeveloperSettings,
            children: [
              HubRow(
                icon: AppIcons.smartPhone01,
                title: l.ncDeviceInfo,
                detail: _device,
              ),
              if (_package != null)
                HubRow(
                  icon: AppIcons.sourceCode,
                  title: l.ncClientInfo,
                  detail: _package!.packageName,
                ),
              HubRow(
                icon: AppIcons.file01,
                title: l.ncLogs,
                onTap: () => NChatRoutes.push(
                  context,
                  const AndroidLogsPage(initialTab: 1),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
