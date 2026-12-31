import 'package:kumaanime/core/services/watchQuotaService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/standing/models.dart';
import 'package:kumaanime/features/nchat/standing/presentation.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/features/nchat/standing/standing_copy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

class AndroidStandingRestrictionPage extends StatelessWidget {
  const AndroidStandingRestrictionPage({super.key, required this.repository, required this.issue});
  final StandingRepository repository;
  final WatchStandingIssue issue;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: StandingView(
                repository: repository,
                builder: (context, controller) {
                  final state = controller.standing;
                  final level = state?.level;
                  final clear = state != null && !state.restricted.contains(StandingRestriction.watch);
                  final blocked = state == null ? issue == WatchStandingIssue.restricted : !clear;
                  final title = clear ? l.standingWatchAvailable : blocked ? l.standingRestricted : l.ncStandingFailed;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpacing.md,
                    children: [
                      if (!controller.current) NovaFeedback(error: true, message: l.reqDenied)
                      else ...[
                        if (level != null) Center(child: StandingEmblem(level))
                        else AppIcon(AppIcons.alertCircle, size: AppIconSize.xl, color: colors.warning),
                        Semantics(
                          liveRegion: true,
                          child: Text(title, textAlign: TextAlign.center, style: colors.typography.title),
                        ),
                        if (controller.loading) const LinearProgressIndicator(),
                        if (level != null && !clear)
                          Text(l.standingRestrictedDesc(standingLabel(l, level)),
                              textAlign: TextAlign.center, style: colors.typography.bodySub)
                        else if (level == null)
                          Text(l.ncStandingCheckWatch, textAlign: TextAlign.center, style: colors.typography.bodySub),
                        if (!clear)
                          AppButton.primary(
                            label: l.standingViewDetails,
                            expand: true,
                            onPressed: () async {
                              await AndroidRoutes.push(context, const AndroidNChatAccountPage(standing: true));
                              if (context.mounted) await controller.refresh();
                            },
                          ),
                        AppButton.secondary(
                          label: l.retry,
                          expand: true,
                          onPressed: () => Navigator.of(context).pop(true),
                        ),
                      ],
                      AppButton.text(label: l.ncCancel, expand: true, onPressed: () => Navigator.of(context).pop()),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
