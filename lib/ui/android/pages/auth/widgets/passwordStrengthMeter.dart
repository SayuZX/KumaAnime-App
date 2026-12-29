import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/auth/services/password_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class PasswordStrengthMeter extends StatelessWidget {
  final String password;

  const PasswordStrengthMeter({super.key, required this.password});

  Color _colorFor(PasswordStrength strength) {
    switch (strength) {
      case PasswordStrength.weak:
        return AppTokens.danger;
      case PasswordStrength.fair:
        return AppTokens.warning;
      case PasswordStrength.good:
        return AppTokens.accent;
      case PasswordStrength.strong:
        return AppTokens.success;
    }
  }

  String _labelFor(PasswordStrength strength, AppLocalizations loc) {
    switch (strength) {
      case PasswordStrength.weak:
        return loc.passwordStrengthWeak;
      case PasswordStrength.fair:
        return loc.passwordStrengthFair;
      case PasswordStrength.good:
        return loc.passwordStrengthGood;
      case PasswordStrength.strong:
        return loc.passwordStrengthStrong;
    }
  }

  String _ruleLabel(String id, AppLocalizations loc) {
    switch (id) {
      case PasswordPolicy.ruleMinLength:
        return loc.passwordRuleMinLength(PasswordPolicy.minLength);
      case PasswordPolicy.ruleLowercase:
        return loc.passwordRuleLowercase;
      case PasswordPolicy.ruleUppercase:
        return loc.passwordRuleUppercase;
      case PasswordPolicy.ruleNumber:
        return loc.passwordRuleNumber;
      default:
        return loc.passwordRuleSymbol;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final report = PasswordPolicy.evaluate(password);
    final color = _colorFor(report.strength);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero : AppAnimations.normal;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(loc.passwordStrengthLabel,
                    style: palette.typography.caption),
              ),
              AnimatedDefaultTextStyle(
                duration: duration,
                style: palette.typography.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
                child: Text(
                  password.isEmpty ? '' : _labelFor(report.strength, loc),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: report.progress),
            duration: duration,
            curve: AppAnimations.curve,
            builder: (context, value, _) =>
                FluentProgressBar(value: value, height: 6, color: color),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: 6,
            children: report.rules
                .map((rule) => _RuleChip(
                      label: _ruleLabel(rule.id, loc),
                      satisfied: rule.satisfied,
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _RuleChip extends StatelessWidget {
  final String label;
  final bool satisfied;

  const _RuleChip({required this.label, required this.satisfied});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final color = satisfied ? palette.success : palette.textSub;
    return Semantics(
      checked: satisfied,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            satisfied
                ? AppIcons.checkmarkCircle02
                : AppIcons.circle,
            size: AppIconSize.sm,
            color: color,
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(child: Text(label, style: palette.typography.caption.copyWith(color: color))),
        ],
      ),
    );
  }
}
