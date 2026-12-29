import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/providers/providerDetails.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';

class AndroidSourceSheet {
  static Future<void> show(BuildContext context, InfoProvider provider) {
    final loc = AppLocalizations.of(context);
    return AppBottomSheet.show<void>(
      context,
      title: loc.adChangeSource,
      heightFactor: 0.85,
      child: _AndroidSourceSheetBody(provider: provider),
    );
  }
}

class _AndroidSourceSheetBody extends StatefulWidget {
  final InfoProvider provider;

  const _AndroidSourceSheetBody({required this.provider});

  @override
  State<_AndroidSourceSheetBody> createState() =>
      _AndroidSourceSheetBodyState();
}

class _AndroidSourceSheetBodyState extends State<_AndroidSourceSheetBody> {
  final TextEditingController _searchController = TextEditingController();
  bool _searching = false;
  List<Map<String, String?>> _results = [];
  bool _searched = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ProviderDetails> get _allSources {
    final seen = <String>{};
    final list = <ProviderDetails>[];
    for (final s in [
      ...widget.provider.sourceManager.sources,
      ...widget.provider.sourceManager.inbuiltSources
    ]) {
      if (seen.add(s.identifier)) list.add(s);
    }
    return list;
  }

  void _selectSource(ProviderDetails source) {
    widget.provider.selectedSource = source;
    widget.provider.getEpisodes();
    Navigator.of(context).pop();
  }

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) return;
    setState(() {
      _searching = true;
      _searched = true;
    });
    try {
      final res = await widget.provider.sourceManager
          .searchInSource(widget.provider.selectedSource.identifier, query);
      if (!mounted) return;
      setState(() => _results = res);
    } catch (err) {
      if (mounted) setState(() => _results = []);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _pickResult(Map<String, String?> item) async {
    setState(() => _searching = true);
    final applied = await widget.provider.useSourceSearchResult(item);
    if (!mounted) return;
    if (applied) {
      Navigator.of(context).pop();
    } else {
      setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final sources = _allSources;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in sources)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: AppSheetOption(
              label: s.name,
              description: s.version == "0.0.0.0" ? null : s.version,
              selected:
                  s.identifier == widget.provider.selectedSource.identifier,
              icon: AppIcons.serverStack01,
              onTap: () => _selectSource(s),
            ),
          ),
        const SizedBox(height: 12),
        FluentOverline(loc.adManualSearch),
        AppSearchField(
          controller: _searchController,
          hint: loc.adManualSearchHint,
          onSubmitted: _search,
        ),
        const SizedBox(height: 8),
        if (_searching)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: AppLoading(),
              ),
            ),
          )
        else if (_searched && _results.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text(loc.msNoResults, style: context.appColors.typography.body)),
          )
        else
          for (final item in _results)
            FluentTile(
              title: item['name'] ?? '',
              icon: AppIcons.search01,
              onTap: () => _pickResult(item),
            ),
      ],
    );
  }
}
