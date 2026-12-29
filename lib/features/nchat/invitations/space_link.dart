final class SpaceLink {
  const SpaceLink(this.key, {required this.isPrivate});

  final String key;
  final bool isPrivate;

  static SpaceLink? parse(String input) {
    final raw = input.trim();
    if (raw.isEmpty || raw.length > 512) return null;
    final value = raw.toLowerCase().startsWith('n.chat/')
        ? 'https://$raw'
        : raw;
    final url = Uri.tryParse(value);
    if (url == null || url.userInfo.isNotEmpty || url.hasPort) return null;
    if (url.hasScheme) {
      if (url.scheme == 'kumaanime') {
        if (!const {'join', 'chat'}.contains(url.host)) return null;
        final code =
            url.queryParameters['token'] ?? url.queryParameters['invite'];
        if (code != null) return _path('private/$code', bare: false);
        final parameter =
            url.queryParameters['slug'] ?? url.queryParameters['id'];
        if (parameter != null)
          return _path(
            parameter,
            bare: !url.queryParameters.containsKey('slug'),
          );
      } else if (!const {'http', 'https'}.contains(url.scheme) ||
          url.host != 'n.chat') {
        return null;
      }
    } else if (url.hasAuthority) {
      return null;
    }
    return _path(url.path, bare: !url.hasScheme);
  }

  static SpaceLink? _path(String path, {required bool bare}) {
    final match = RegExp(r'^/?(private/)?([A-Za-z0-9_-]{2,128})/?$')
        .firstMatch(path);
    if (match == null) return null;
    final key = match[2]!;
    final private =
        match[1] != null ||
        (bare &&
            (key.length == 32 || key.length == 34 && key.startsWith('t_')));
    return SpaceLink(private ? key : key.toLowerCase(), isPrivate: private);
  }
}
