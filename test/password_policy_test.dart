import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/auth/services/password_policy.dart';

void main() {
  test('empty password is weak with zero progress', () {
    final r = PasswordPolicy.evaluate('');
    expect(r.strength, PasswordStrength.weak);
    expect(r.progress, 0);
    expect(r.meetsMinimum, isFalse);
  });

  test('short simple password is weak', () {
    final r = PasswordPolicy.evaluate('abc');
    expect(r.strength, PasswordStrength.weak);
    expect(r.meetsMinimum, isFalse);
  });

  test('eight lowercase chars meets minimum but stays low', () {
    final r = PasswordPolicy.evaluate('abcdefgh');
    expect(r.meetsMinimum, isTrue);
    expect(r.strength, PasswordStrength.weak);
  });

  test('mixed password is good', () {
    final r = PasswordPolicy.evaluate('Abcdefg1');
    expect(r.strength, PasswordStrength.good);
  });

  test('long full-variety password is strong', () {
    final r = PasswordPolicy.evaluate('Abcdefg1!xyz');
    expect(r.strength, PasswordStrength.strong);
    expect(r.progress, 1.0);
  });

  test('rules report each criterion independently', () {
    final r = PasswordPolicy.evaluate('ABC123');
    final byId = {for (final rule in r.rules) rule.id: rule.satisfied};
    expect(byId[PasswordPolicy.ruleUppercase], isTrue);
    expect(byId[PasswordPolicy.ruleNumber], isTrue);
    expect(byId[PasswordPolicy.ruleLowercase], isFalse);
    expect(byId[PasswordPolicy.ruleSymbol], isFalse);
  });
}
