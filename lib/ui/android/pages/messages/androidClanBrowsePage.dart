import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

class AndroidClanBrowsePage extends StatefulWidget {
  const AndroidClanBrowsePage({super.key});

  static Future<void> open(BuildContext context) =>
      NChatRoutes.push(context, const AndroidClanBrowsePage());

  @override
  State<AndroidClanBrowsePage> createState() => _AndroidClanBrowsePageState();
}

class _AndroidClanBrowsePageState extends State<AndroidClanBrowsePage> {
  static const _page = 30;
  final _clans = <Clan>[];
  Clan? _cursor;
  bool _failed = false;
  ClanConfig _config = ClanService.instance.cachedConfig;
  bool _loading = true;
  String _query = '';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    ClanService.instance.config().then((cfg) {
      if (mounted) setState(() => _config = cfg);
    });
    _search('');
  }

  Future<void> _search(String query, {bool more = false}) async {
    final generation = ++_generation;
    setState(() {
      if (_query != query) {
        _clans.clear();
        _cursor = null;
      }
      _query = query;
      _loading = true;
      _failed = false;
    });
    try {
      final clans = await ClanService.instance.browsePublic(
        query: query,
        limit: _page + 1,
        after: more ? _cursor : null,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        if (!more) _clans.clear();
        final existing = _clans.map((clan) => clan.id).toSet();
        _clans.addAll(
          clans.take(_page).where((clan) => !existing.contains(clan.id)),
        );
        _cursor = clans.length > _page ? clans[_page - 1] : null;
        _loading = false;
      });
    } on Exception {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName.startsWith('id');
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.clanBrowse),
      body: Column(
        children: [
          AppSearchField(
            hint: loc.clanSearchHint,
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            onChanged: _search,
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _search(_query),
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                itemCount: _clans.length + 1,
                itemBuilder: (context, index) {
                  if (index < _clans.length) {
                    final clan = _clans[index];
                    return ClanListTile(
                      clan: clan,
                      config: _config,
                      onTap: () => AndroidClanDetailPage.open(context, clan.id),
                    );
                  }
                  if (_loading) return const SizedBox.shrink();
                  if (_failed || _cursor != null) {
                    return AppButton.secondary(
                      label: _failed
                          ? (id ? 'Coba lagi' : 'Try again')
                          : (id ? 'Lihat selengkapnya' : 'Show more'),
                      onPressed: () => _search(_query, more: _cursor != null),
                    );
                  }
                  return _clans.isEmpty
                      ? AndroidEmptyClan(message: loc.clanNoResults)
                      : const SizedBox.shrink();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
