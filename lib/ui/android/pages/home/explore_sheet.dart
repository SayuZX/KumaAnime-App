import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/admin/admin.dart'
    show NovaContentAdminPage;
import 'package:kumaanime/features/content/browse/browse.dart'
    show NovaContentPage;
import 'package:kumaanime/features/content/browse/discovery_labels.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class NovaExploreSheet extends StatefulWidget {
  const NovaExploreSheet._();

  static Future<Widget?> show(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AppBottomSheet.show<Widget>(
      context,
      title: loc.cbDiscover,
      description: loc.nvSearch,
      child: const NovaExploreSheet._(),
    );
  }

  @override
  State<NovaExploreSheet> createState() => _ExploreState();
}

class _ExploreState extends State<NovaExploreSheet> {
  final _query = TextEditingController();
  final _social = SocialService.instance;
  late final _owner = _social.memberUid;
  late final _permission = _checkPermission();

  Future<bool> _checkPermission() async {
    try {
      final result = await ContentRepository.instance.command('admin.access', {
        'account': _owner,
      });
      return result['canManage'] == true && _owner == _social.memberUid;
    } on ContentFailure {
      // The consumer catalog remains available even when role lookup is offline.
      return false;
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _browse({String kind = 'all', String sort = 'popular'}) {
    final query = _query.text.trim();
    Navigator.pop(
      context,
      switch (kind) {
        'drama' => NovaContentPage.drama(query: query),
        'manga' || 'comic' || 'manhwa' || 'manhua' =>
          NovaContentPage.comics(query: query, kind: kind),
        _ => NovaContentPage(
          query: query,
          kind: kind,
          sort: sort,
          autofocus: query.isEmpty && kind == 'all',
        ),
      },
    );
  }

  Widget _admin(AppLocalizations loc) => ValueListenableBuilder<UserProfile>(
    valueListenable: _social.profileNotifier,
    builder: (context, profile, _) {
      const roles = {'founder', 'owner', 'administrator', 'developer', 'admin'};
      bool eligible(String role) => roles.contains(role.trim().toLowerCase());
      if (_owner == null ||
          _owner != _social.memberUid ||
          !(eligible(profile.role) || profile.permissions.any(eligible))) {
        return const SizedBox.shrink();
      }
      return FutureBuilder<bool>(
        future: _permission,
        builder: (context, snapshot) {
          if (snapshot.data != true || _social.memberUid != _owner) {
            return const SizedBox.shrink();
          }
          return NovaSection(
            title: loc.libManage,
            child: FluentNavTile(
              icon: AppIcons.dashboardSquare01,
              title: loc.nvAdmin,
              onTap: () {
                if (_social.memberUid == _owner) {
                  Navigator.pop(context, const NovaContentAdminPage());
                }
              },
            ),
          );
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    Widget section(String title, List<(Object, String, String)> items) =>
        NovaSection(
          title: title,
          child: FluentTileGroup(
            margin: EdgeInsets.zero,
            children: [
              for (final (icon, label, kind) in items)
                FluentNavTile(
                  icon: icon,
                  title: label,
                  onTap: () => _browse(
                    kind: kind,
                    sort: kind == 'anime' ? 'schedule' : 'popular',
                  ),
                ),
            ],
          ),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          margin: EdgeInsets.zero,
          controller: _query,
          fillColor: context.appColors.interactive,
          hint: MediaQuery.textScalerOf(context).scale(15) > 20
              ? loc.searchTitle
              : loc.cbSearch,
          onSubmitted: (_) => _browse(),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _query,
          builder: (context, value, _) {
            final text = value.text.trim();
            return AppAnimatedSize(
              duration: AppAnimations.fast,
              child: text.isEmpty
                  ? const SizedBox.shrink()
                  : FluentNavTile(
                      icon: AppIcons.search01,
                      title: '${loc.searchTitle} “$text”',
                      onTap: _browse,
                    ),
            );
          },
        ),
        section(loc.cbWatch, [
          (AppIcons.film01, loc.cbMovies, 'movie'),
          (AppIcons.tv01, loc.nvSeries, 'series'),
          (AppIcons.playCircle, loc.dramaTitle, 'drama'),
          (AppIcons.calendar03, loc.nvAiring, 'anime'),
        ]),
        section(loc.cbRead, [
          (AppIcons.bookmark01, loc.nvComics, 'manga'),
          (AppIcons.layers01, loc.cbManhwa, 'manhwa'),
          (AppIcons.layers01, loc.cbManhua, 'manhua'),
          (AppIcons.layers01, loc.nvWebcomics, 'comic'),
        ]),
        _admin(loc),
      ],
    );
  }
}
