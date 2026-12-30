import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'details.dart';
import 'models.dart';
import 'presentation.dart';
import 'repository.dart';

class StandingPanel extends StatelessWidget {
  const StandingPanel({super.key, required this.uid, required this.repository});
  final String uid;
  final StandingRepository repository;

  Future<void> _open(
    BuildContext context,
    StandingController controller,
    StandingViolation item,
  ) async {
    await AndroidRoutes.push(
      context,
      StandingDetails(repository: repository, id: item.id),
    );
    if (context.mounted) await controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        if (uid != repository.owner)
          NovaFeedback(error: true, message: l.reqDenied)
        else
          StandingView(
            repository: repository,
            builder: (context, controller) {
              final state = controller.standing;
              if (state == null) return StandingFeedback(controller);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Summary(state: state, controller: controller),
                  if (state.restricted.isNotEmpty)
                    StandingRestrictions(state.restricted),
                  StandingHistory(
                    rows: state.violations,
                    onOpen: (item) => _open(context, controller, item),
                  ),
                ],
              );
            },
          ),
        HubSection(
          title: l.aiSectionPolicies,
          children: [
            HubRow(
              icon: AppIcons.shieldUser,
              title: l.ncCommunityGuidelines,
              onTap: () =>
                  openStandingPolicy(context, l.ncCommunityGuidelines, [
                    (l.chatpSec1Title, l.chatpSec1Body),
                    (l.chatpSec2Title, l.chatpSec2Body),
                    (l.chatpSec3Title, l.chatpSec3Body),
                    (l.chatpSec4Title, l.chatpSec4Body),
                    (l.chatpSec5Title, l.chatpSec5Body),
                    (l.chatpSec6Title, l.chatpSec6Body),
                    (l.chatpSec7Title, l.chatpSec7Body),
                  ]),
            ),
            HubRow(
              icon: AppIcons.file01,
              title: l.ncTermsOfService,
              onTap: () => openStandingPolicy(context, l.ncTermsOfService, [
                (l.aiTerms, l.aiTermsBody),
              ]),
            ),
            HubRow(
              icon: AppIcons.userQuestion01,
              title: l.ncStandingAppeal,
              onTap: () => openAppealPolicy(context),
            ),
          ],
        ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.state, required this.controller});
  final StandingSnapshot state;
  final StandingController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    final level = state.level;
    final clear = level == NChatStanding.allGood;
    return AppSurface(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              StandingEmblem(level),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: controller.loading
                    ? const SizedBox.square(
                        dimension: AppSpacing.touchTarget,
                        child: Center(child: AppLoading(size: AppIconSize.md)),
                      )
                    : AppIconButton(
                        icon: AppIcons.refresh,
                        tooltip: l.plRefresh,
                        onPressed: controller.refresh,
                      ),
              ),
            ],
          ),
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              l.ncStandingHeadline(standingLabel(l, level)),
              style: type.title,
              textAlign: TextAlign.center,
            ),
          ),
          NChatStandingTrack(
            standing: level,
            labels: [
              for (final step in NChatStanding.values) standingLabel(l, step),
            ],
          ),
          if (clear)
            Text(
              l.ncStandingClear,
              style: type.bodyStrong,
              textAlign: TextAlign.center,
            ),
          Text(
            clear ? l.ncStandingBody : l.ncStandingRestored,
            style: type.bodySub,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
