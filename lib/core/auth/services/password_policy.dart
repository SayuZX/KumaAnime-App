enum PasswordStrength { weak, fair, good, strong }

class PasswordRule {
  final String id;
  final bool satisfied;

  const PasswordRule(this.id, this.satisfied);
}

class PasswordReport {
  final PasswordStrength strength;
  final double progress;
  final List<PasswordRule> rules;

  const PasswordReport({
    required this.strength,
    required this.progress,
    required this.rules,
  });

  bool get meetsMinimum =>
      rules.firstWhere((r) => r.id == PasswordPolicy.ruleMinLength).satisfied;
}

class PasswordPolicy {
  PasswordPolicy._();

  static const int minLength = 8;

  static const String ruleMinLength = 'minLength';
  static const String ruleLowercase = 'lowercase';
  static const String ruleUppercase = 'uppercase';
  static const String ruleNumber = 'number';
  static const String ruleSymbol = 'symbol';

  static PasswordReport evaluate(String password) {
    final rules = <PasswordRule>[
      PasswordRule(ruleMinLength, password.length >= minLength),
      PasswordRule(ruleLowercase, RegExp(r'[a-z]').hasMatch(password)),
      PasswordRule(ruleUppercase, RegExp(r'[A-Z]').hasMatch(password)),
      PasswordRule(ruleNumber, RegExp(r'\d').hasMatch(password)),
      PasswordRule(
          ruleSymbol, RegExp(r'[^A-Za-z0-9]').hasMatch(password)),
    ];

    if (password.isEmpty) {
      return PasswordReport(
        strength: PasswordStrength.weak,
        progress: 0,
        rules: rules,
      );
    }

    var score = rules.where((r) => r.satisfied).length;
    if (password.length >= 12 && score >= 3) score += 1;

    final PasswordStrength strength;
    if (score <= 2) {
      strength = PasswordStrength.weak;
    } else if (score == 3) {
      strength = PasswordStrength.fair;
    } else if (score <= 5) {
      strength = PasswordStrength.good;
    } else {
      strength = PasswordStrength.strong;
    }

    final progress = (score / 6).clamp(0.08, 1.0).toDouble();
    return PasswordReport(
      strength: strength,
      progress: progress,
      rules: rules,
    );
  }
}
