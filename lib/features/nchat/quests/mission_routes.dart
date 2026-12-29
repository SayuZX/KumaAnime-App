import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/communities/discovery_sliver.dart';
import 'package:kumaanime/features/world/nova_world_page.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidRankingPage.dart';
import 'package:kumaanime/ui/android/pages/home/androidHomePage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openMission(
  BuildContext context,
  String destination,
  String owner,
) async {
  if (SocialService.instance.memberUid != owner) return;
  switch (destination) {
    case 'verified':
      final id = await VerifiedClaimService.instance.openBotChat();
      if (!context.mounted || SocialService.instance.memberUid != owner) return;
      if (id == null) throw const FormatException('bot_unavailable');
      await NChatRoutes.push<void>(
        context,
        AndroidChatRoomPage(
          conversationId: id,
          peerInfo: const {
            'uid': VerifiedClaimService.botUid,
            'nickname': VerifiedClaimService.botName,
            'verified': 'true',
          },
        ),
      );
    case 'referral':
      await MonetizationRoutes.open<void>(
        context,
        MonetizationRoutes.orbsEvent,
      );
    case 'clan':
      await AndroidClanPage.open(context);
    case 'chat' || 'community':
      await NChatRoutes.push<void>(
        context,
        Scaffold(
          backgroundColor: context.appColors.background,
          body: AndroidMessagesPage(
            onBack: () => Navigator.of(context).maybePop(),
            workspaceBuilder: destination == 'chat'
                ? null
                : (context, uid) => Scaffold(
                    backgroundColor: context.appColors.background,
                    appBar: FluentAppBar(
                      title: AppLocalizations.of(context).novaRankCommunities,
                    ),
                    body: SafeArea(
                      top: false,
                      child: CustomScrollView(
                        slivers: [
                          DiscoverySliver(
                            uid: uid,
                            kind: 'community',
                            query: '',
                            visible: true,
                            joined: const {},
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      );
    case 'watch':
      await NChatRoutes.push<void>(
        context,
        Scaffold(
          appBar: FluentAppBar(title: AppLocalizations.of(context).ncWatch),
          body: const AndroidHomePage(useLegacyNavigation: true),
        ),
      );
    case 'world':
      if (!NovaWorldPage.supported)
        throw const FormatException('world_unavailable');
      await NChatRoutes.push<void>(context, const NovaWorldPage());
    case 'ranking':
      await NChatRoutes.push<void>(context, const AndroidRankingPage());
    default:
      throw const FormatException('invalid_mission');
  }
}
