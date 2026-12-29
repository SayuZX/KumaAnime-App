import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

Set<String> _parameters(String message) {
  // The braces after a selector delimit translated text, not a variable.
  final body = message.replaceAll(
    RegExp(r'(?:=\d+|\b(?:zero|one|two|few|many|other))\s*\{'),
    ' ',
  );
  return RegExp(r'\{([a-zA-Z_]\w*)\s*(?=[},])')
      .allMatches(body)
      .map((m) => m[1]!)
      .toSet();
}

void main() {
  test(
    'each translation preserves keys, nonempty messages and ICU parameters',
    () {
      Map<String, dynamic> catalog(String code) =>
          jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync())
              as Map<String, dynamic>;
      final source = catalog('en');
      Set<String> keys(Map<String, dynamic> values) =>
          values.keys.where((k) => !k.startsWith('@')).toSet();
      final sourceKeys = keys(source);
      for (final locale in AppLocalizations.supportedLocales) {
        final translated = catalog(locale.languageCode);
        expect(keys(translated), sourceKeys, reason: locale.toString());
        for (final key in sourceKeys) {
          final description = '$locale: $key';
          final value = translated[key] as String;
          expect(value.trim(), isNotEmpty, reason: description);
          final parameters = _parameters(source[key] as String);
          expect(_parameters(value), parameters, reason: description);
          final localSpec = translated['@$key']?['placeholders'] as Map?;
          if (localSpec == null) continue;
          final templateSpec = source['@$key']?['placeholders'] as Map?;
          expect(localSpec.keys.toSet(), parameters, reason: description);
          for (final arg in parameters) {
            expect(
              localSpec[arg]['type'],
              templateSpec?[arg]?['type'],
              reason: '$description: $arg',
            );
          }
        }
      }
    },
  );

  test('unread badge announces zero, singular and an uncapped count', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final id = lookupAppLocalizations(const Locale('id'));
    expect([0, 1, 125].map(en.ncUnreadCount), [
      '0 unread messages',
      '1 unread message',
      '125 unread messages',
    ]);
    expect([0, 1, 125].map(id.ncUnreadCount), [
      '0 pesan belum dibaca',
      '1 pesan belum dibaca',
      '125 pesan belum dibaca',
    ]);
  });
}
