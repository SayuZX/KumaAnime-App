class SubtitleFontResolver {
  SubtitleFontResolver._();

  /// Families actually bundled with the app (see pubspec.yaml `fonts:`).
  static const bundled = <String>{
    'Rubik',
    'Poppins',
    'NotoSans',
    'NunitoSans',
    'Inter',
    'OpenSans',
    'PlayfairDisplay',
  };

  /// ASS files name fonts installed on the author's desktop. Map the common
  /// ones onto a bundled family with a similar shape so the look survives.
  static const _aliases = <String, String>{
    'arial': 'Inter',
    'helvetica': 'Inter',
    'helveticaneue': 'Inter',
    'liberationsans': 'Inter',
    'roboto': 'Inter',
    'segoeui': 'Inter',
    'calibri': 'Inter',
    'tahoma': 'Inter',
    'verdana': 'OpenSans',
    'trebuchetms': 'OpenSans',
    'opensans': 'OpenSans',
    'notosans': 'NotoSans',
    'arialunicodems': 'NotoSans',
    'futura': 'Poppins',
    'century gothic': 'Poppins',
    'centurygothic': 'Poppins',
    'poppins': 'Poppins',
    'montserrat': 'Poppins',
    'rubik': 'Rubik',
    'nunito': 'NunitoSans',
    'nunitosans': 'NunitoSans',
    'times': 'PlayfairDisplay',
    'timesnewroman': 'PlayfairDisplay',
    'georgia': 'PlayfairDisplay',
    'garamond': 'PlayfairDisplay',
    'bookantiqua': 'PlayfairDisplay',
    'playfairdisplay': 'PlayfairDisplay',
  };

  static String _key(String family) =>
      family.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');

  /// Returns a family that will actually render. An unknown family is kept as
  /// given so a system font can still match it, with fallbacks doing the rest.
  static String resolve(String? family) {
    final name = family?.trim() ?? '';
    if (name.isEmpty) return 'Rubik';
    if (bundled.contains(name)) return name;
    final alias = _aliases[_key(name)];
    if (alias != null) return alias;
    return name;
  }

  static List<String> fallbacks(String? family) {
    final resolved = resolve(family);
    return [
      for (final f in const ['Inter', 'NotoSans', 'Rubik', 'Poppins'])
        if (f != resolved) f,
    ];
  }
}
