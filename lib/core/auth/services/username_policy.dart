import 'package:kumaanime/core/social/userFields.dart';

enum UsernameIssue {
  empty,
  tooShort,
  tooLong,
  invalidChars,
  reserved,
  inappropriate,
  taken,
  cooldown,
  unknown,
}

class UsernameCheck {
  final bool ok;
  final UsernameIssue? issue;

  const UsernameCheck.valid()
      : ok = true,
        issue = null;

  const UsernameCheck.invalid(this.issue) : ok = false;
}

class UsernamePolicy {
  UsernamePolicy._();

  static const int minLength = 3;
  static const int maxLength = 20;
  static const Duration changeCooldown = Duration(days: 14);

  static final RegExp _allowed = RegExp(r'^[a-z0-9._]+$');

  static const Set<String> reservedRoots = {
    'kumanime',
    'kumaanime',
    'kuma',
    'nchat',
    'official',
    'officialnchat',
    'officialkumanime',
    'admin',
    'administrator',
    'moderator',
    'mod',
    'staff',
    'support',
    'helpdesk',
    'team',
    'system',
    'root',
    'owner',
    'founder',
    'developer',
    'dev',
    'verified',
    'security',
    'billing',
    'payment',
    'noreply',
    'nobody',
    'null',
    'undefined',
    'me',
    'you',
    'everyone',
    'here',
    'bot',
  };

  static const Set<String> impersonationPrefixes = {
    'kumanime',
    'kumaanime',
    'nchat',
    'official',
    'admin',
    'moderator',
    'support',
    'staff',
  };

  static const Set<String> blockedWords = {
    'anjing',
    'bangsat',
    'bajingan',
    'kontol',
    'memek',
    'ngentot',
    'pepek',
    'jancok',
    'jancuk',
    'asu',
    'babi',
    'tolol',
    'goblok',
    'pantek',
    'pukimak',
    'fuck',
    'shit',
    'bitch',
    'cunt',
    'dick',
    'pussy',
    'nigger',
    'nigga',
    'faggot',
    'rape',
    'nazi',
    'hitler',
    'pedo',
    'pedophile',
    'porn',
    'sex',
    'xxx',
    'whore',
    'slut',
    'retard',
  };

  static const Map<String, String> _leet = {
    '0': 'o',
    '1': 'i',
    '3': 'e',
    '4': 'a',
    '5': 's',
    '6': 'g',
    '7': 't',
    '8': 'b',
    '9': 'g',
    '\$': 's',
    '@': 'a',
    '!': 'i',
    '+': 't',
  };

  static final RegExp _invisible =
      RegExp(r'[\u200B-\u200F\u2060\uFEFF\u00AD\u180E]');

  static String normalize(String raw) {
    var value = raw.trim().toLowerCase();
    value = value.replaceAll(_invisible, '');
    return value.replaceAll(RegExp(r'\s+'), '');
  }

  static String canonical(String raw) {
    final normalized = normalize(raw);
    final buffer = StringBuffer();
    for (final rune in normalized.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_leet[char] ?? char);
    }
    return buffer.toString().replaceAll(RegExp(r'[^a-z]'), '');
  }

  static bool isReserved(String raw) {
    final flat = canonical(raw);
    if (flat.isEmpty) return false;
    for (final root in reservedRoots) {
      if (flat == root) return true;
    }
    for (final root in reservedRoots) {
      if (root.length < 5) continue;
      if (!flat.contains(root)) continue;
      final extra = flat.length - root.length;
      if (extra <= 4) return true;
    }
    for (final prefix in impersonationPrefixes) {
      if (flat.startsWith(prefix) && flat.length <= prefix.length + 6) {
        return true;
      }
    }
    return false;
  }

  static bool isInappropriate(String raw) {
    final flat = canonical(raw);
    if (flat.isEmpty) return false;
    for (final word in blockedWords) {
      if (flat.contains(word)) return true;
    }
    return false;
  }

  static UsernameCheck validateFormat(String raw) {
    final handle = normalize(raw);
    if (handle.isEmpty) return const UsernameCheck.invalid(UsernameIssue.empty);
    if (handle.length < minLength) {
      return const UsernameCheck.invalid(UsernameIssue.tooShort);
    }
    if (handle.length > maxLength) {
      return const UsernameCheck.invalid(UsernameIssue.tooLong);
    }
    if (!_allowed.hasMatch(handle)) {
      return const UsernameCheck.invalid(UsernameIssue.invalidChars);
    }
    if (isReserved(handle)) {
      return const UsernameCheck.invalid(UsernameIssue.reserved);
    }
    if (isInappropriate(handle)) {
      return const UsernameCheck.invalid(UsernameIssue.inappropriate);
    }
    return const UsernameCheck.valid();
  }

  static String sanitizeForExport(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    final first = s[0];
    if (first == '=' ||
        first == '+' ||
        first == '-' ||
        first == '@' ||
        first == '\t' ||
        first == '\r') {
      return "'$s";
    }
    return s;
  }

  static Duration cooldownRemaining(DateTime? lastChangedAt, {DateTime? now}) {
    if (lastChangedAt == null) return Duration.zero;
    final reference = now ?? DateTime.now();
    final unlocksAt = lastChangedAt.add(changeCooldown);
    final left = unlocksAt.difference(reference);
    return left.isNegative ? Duration.zero : left;
  }

  static int cooldownDaysLeft(DateTime? lastChangedAt, {DateTime? now}) {
    final left = cooldownRemaining(lastChangedAt, now: now);
    if (left == Duration.zero) return 0;
    return left.inHours ~/ 24 + (left.inHours % 24 == 0 ? 0 : 1);
  }

  static String fallbackFrom(String seed, String uid) {
    final base = seed.contains('@') ? seed.split('@').first : seed;
    var cleaned = normalize(base).replaceAll(RegExp(r'[^a-z0-9._]'), '');
    if (cleaned.length > maxLength) cleaned = cleaned.substring(0, maxLength);
    if (cleaned.length >= minLength &&
        !isReserved(cleaned) &&
        !isInappropriate(cleaned)) {
      return cleaned;
    }
    final short = uid.length < 6 ? uid : uid.substring(0, 6);
    return 'otaku${short.toLowerCase()}';
  }
}

enum DisplayNameIssue { empty, tooShort, tooLong, invalidChars, inappropriate }

class DisplayNameCheck {
  final bool ok;
  final DisplayNameIssue? issue;

  const DisplayNameCheck.valid()
      : ok = true,
        issue = null;

  const DisplayNameCheck.invalid(this.issue) : ok = false;
}

class DisplayNamePolicy {
  DisplayNamePolicy._();

  static const int minLength = 1;
  static const int maxLength = 24;

  static final RegExp _invisible = RegExp(
      '[\\u200B-\\u200F\\u202A-\\u202E\\u2060-\\u206F\\uFEFF\\u00AD\\u180E]');

  static final RegExp _control =
      RegExp('[\\u0000-\\u0008\\u000B\\u000C\\u000E-\\u001F\\u007F-\\u009F]');

  static final RegExp _whitespace = RegExp('[\\s\\u2028\\u2029]+');

  static final RegExp _combiningRun = RegExp('[\\u0300-\\u036F]{4,}');

  static String sanitize(String raw) {
    return raw
        .replaceAll(_invisible, '')
        .replaceAll(_control, '')
        .replaceAll(_whitespace, ' ')
        .trim();
  }

  static DisplayNameCheck validate(String raw) {
    final value = sanitize(raw);
    if (value.isEmpty) {
      return const DisplayNameCheck.invalid(DisplayNameIssue.empty);
    }
    if (value.runes.length < minLength) {
      return const DisplayNameCheck.invalid(DisplayNameIssue.tooShort);
    }
    if (value.runes.length > maxLength) {
      return const DisplayNameCheck.invalid(DisplayNameIssue.tooLong);
    }
    if (_combiningRun.hasMatch(value)) {
      return const DisplayNameCheck.invalid(DisplayNameIssue.invalidChars);
    }
    if (UsernamePolicy.isInappropriate(value)) {
      return const DisplayNameCheck.invalid(DisplayNameIssue.inappropriate);
    }
    return const DisplayNameCheck.valid();
  }
}

class UsernameIndex {
  UsernameIndex._();

  static const String collection = 'usernames';

  static String docId(String raw) => UsernamePolicy.normalize(raw);

  static Map<String, dynamic> reservation(String uid, String raw) => {
        'uid': uid,
        UserFields.username: UsernamePolicy.normalize(raw),
      };
}
