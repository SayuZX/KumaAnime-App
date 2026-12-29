import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';

class AndroidStandingRestrictionPage extends StatelessWidget {
  final NChatStanding standing;

  const AndroidStandingRestrictionPage({super.key, required this.standing});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final tint = NChatStandingTrack.colorOf(standing);

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
                vertical: AppSpacing.xxxl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: AppIcon(
                      AppIcons.alertCircle,
                      size: AppIconSize.xl,
                      color: tint,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                  Text(
                    loc.standingRestricted,
                    textAlign: TextAlign.center,
                    style: palette.typography.title,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    loc.standingRestrictedDesc(_standingLabel(loc)),
                    textAlign: TextAlign.center,
                    style: palette.typography.bodySub.copyWith(height: 1.55),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  AppSurface(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            AppIcon(
                              AppIcons.informationCircle,
                              size: AppIconSize.inline,
                              color: tint,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                _standingLabel(loc),
                                style: palette.typography.bodyStrong.copyWith(
                                  color: tint,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          _standingDescription(loc),
                          style: palette.typography.bodySub.copyWith(
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                  AppButton.primary(
                    label: loc.standingViewDetails,
                    icon: AppIcons.award01,
                    onPressed: () => _openAccountStanding(context),
                    expand: true,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppButton.secondary(
                    label: loc.ncCancel,
                    onPressed: () => Navigator.of(context).pop(),
                    expand: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _standingLabel(AppLocalizations loc) {
    switch (standing) {
      case NChatStanding.allGood:
        return loc.ncStandingAllGood;
      case NChatStanding.limited:
        return loc.ncStandingLimited;
      case NChatStanding.veryLimited:
        return loc.ncStandingVeryLimited;
      case NChatStanding.atRisk:
        return loc.ncStandingAtRisk;
      case NChatStanding.suspended:
        return loc.ncStandingSuspended;
    }
  }

  String _standingDescription(AppLocalizations loc) {
    switch (standing) {
      case NChatStanding.allGood:
        return '';
      case NChatStanding.limited:
        return loc.standingLimitedDesc;
      case NChatStanding.veryLimited:
        return loc.standingVeryLimitedDesc;
      case NChatStanding.atRisk:
        return loc.standingAtRiskDesc;
      case NChatStanding.suspended:
        return loc.standingSuspendedDesc;
    }
  }

  Future<void> _openAccountStanding(BuildContext context) async {
    await AndroidRoutes.push(
      context,
      const AndroidNChatAccountPage(standing: true),
    );
  }
}
