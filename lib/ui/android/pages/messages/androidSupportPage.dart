import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

class AndroidSupportPage extends StatefulWidget {
  const AndroidSupportPage({super.key, this.connectOnOpen = false});

  final bool connectOnOpen;

  @override
  State<AndroidSupportPage> createState() => _AndroidSupportPageState();
}

class _AndroidSupportPageState extends State<AndroidSupportPage> {
  bool _connecting = false;
  SupportChatException? _error;

  @override
  void initState() {
    super.initState();
    if (widget.connectOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_connect());
      });
    }
  }

  Future<void> _connect() async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final conversation = await SupportChatService.instance.openConversation();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await NChatRoutes.replace<void>(
        context,
        AndroidChatRoomPage(
          conversationId: conversation.id,
          kind: NChatKind.support,
          peerInfo: {
            'uid': 'support-bot',
            'nickname': conversation.name,
            'description': conversation.description,
            'avatar': conversation.avatar,
            'kind': conversation.kind,
            'verified': 'true',
          },
        ),
      );
    } on SupportChatException catch (error) {
      if (mounted) setState(() => _error = error);
    } catch (error) {
      if (mounted) {
        setState(() => _error = SupportChatException('unavailable', '$error'));
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  String _failureText(AppLocalizations loc, SupportChatException error) {
    if (error.isNotDeployed) return loc.supportServiceNotDeployed;
    if (error.code == 'unavailable') return loc.supportChatUnavailable;
    return novaErrorText(
      loc,
      FirebaseException(plugin: 'support', code: error.code, message: error.message),
      fallback: loc.supportChatUnavailable,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(title: loc.ncSupport),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppEntrance(
                    child: AppSurface(
                      shadowLevel: 1,
                      border: false,
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              AppSurface(
                                color: palette.accentSoft,
                                border: false,
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: AppIcon(
                                  AppIcons.customerSupport,
                                  color: palette.accent,
                                  size: AppIconSize.lg,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(child: Text(loc.supportChatTitle, style: palette.typography.title)),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(loc.supportChatGuestBody, style: palette.typography.bodySub),
                          if (_error != null) ...[
                          const SizedBox(height: 16),
                          Semantics(
                            liveRegion: true,
                            child: AppSurface(
                              color: palette.warningSoft,
                              border: false,
                              radius: AppRadius.md,
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AppIcon(
                                    AppIcons.informationCircle,
                                    color: palette.warning,
                                    size: AppIconSize.nav,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _failureText(loc, _error!),
                                    style: palette.typography.body,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        AppButton.primary(
                          label: _connecting
                              ? loc.ncCallConnecting
                              : _error == null
                                  ? loc.supportChatOpen
                                  : loc.watchQuotaRetry,
                          icon: _error == null ? AppIcons.message02 : AppIcons.refresh,
                          loading: _connecting,
                          expand: true,
                          onPressed: _connecting ? null : _connect,
                        ),
                      ],
                    ),
                  ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Text(loc.watchLimitHelp, style: palette.typography.subtitle),
                  const SizedBox(height: 14),
                  _helpCard(
                    title: loc.watchLimitAbout,
                    body: loc.watchLimitAboutBody,
                  ),
                  const SizedBox(height: 12),
                  _helpCard(
                    title: loc.watchQuotaUnavailable,
                    body: loc.watchQuotaUnavailableBody,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _helpCard({required String title, required String body}) {
    return AppSurface(
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedAlignment: AlignmentDirectional.centerStart,
        iconColor: AppTokens.accent,
        collapsedIconColor: AppTokens.textSub,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(title, style: AppTypography.bodyStrong),
        children: [Text(body, style: AppTypography.bodySub)],
      ),
    );
  }
}
