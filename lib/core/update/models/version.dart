/// Numeric release order is independent of the selected channel and ABI.
final class VersionComparator {
  static final _format = RegExp(
    r'^(0|[1-9]\d{0,3})\.(0|[1-9]\d{0,3})\.(\d{6})\.(\d{2})$',
  );

  static int order(String value) {
    final parts = _format.firstMatch(value);
    if (parts == null || parts[4] == '00')
      throw FormatException('version', value);
    final day = int.parse(parts[3]!);
    final date = DateTime.utc(2000 + day ~/ 10000, day ~/ 100 % 100, day % 100);
    if (date.day != day % 100 || date.month != day ~/ 100 % 100) {
      throw FormatException('release date', value);
    }
    return ((int.parse(parts[1]!) * 10000 + int.parse(parts[2]!)) * 1000000 +
                day) *
            100 +
        int.parse(parts[4]!);
  }

  static int compare(String a, String b) => order(a).compareTo(order(b));
}

final class VersionManager {
  const VersionManager._(
    this.displayVersion,
    this.semanticVersion,
    this.build,
    this.platformBuild,
  );

  static const channel = String.fromEnvironment(
    'NOVA_RELEASE_CHANNEL',
    defaultValue: 'stable',
  );
  static const _release = String.fromEnvironment('NOVA_DISPLAY_VERSION');
  final String displayVersion;
  final String semanticVersion;
  final String build;
  final String platformBuild;

  factory VersionManager.fromPackage(
    String name,
    String number, {
    String display = _release,
  }) {
    final fields = name.split('.');
    if (display.isEmpty &&
        fields.length == 3 &&
        RegExp(r'^\d{8}$').hasMatch(fields[2])) {
      display =
          '${fields[0]}.${fields[1]}.${fields[2].substring(0, 6)}.${fields[2].substring(6)}';
    }
    if (display.isEmpty && fields.length == 4) display = name;
    // Local benchmarks and unpackaged desktop previews have no signed release identity.
    if (display.isEmpty) return VersionManager._(name, name, number, number);
    VersionComparator.order(display);
    final [major, minor, date, sequence] = display.split('.');
    return VersionManager._(
      display,
      '$major.$minor.${int.parse('$date$sequence')}',
      '20$date$sequence',
      number,
    );
  }
}
