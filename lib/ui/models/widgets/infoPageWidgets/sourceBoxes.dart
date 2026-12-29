import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/providerDetails.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/bottomSheets/manualSearchSheet.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';

class SourceSideWidget extends StatelessWidget {
  final InfoProvider provider;
  const SourceSideWidget({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(AppLocalizations.of(context).sbSourceSelection, style: context.appColors.typography.subtitle),
        const SizedBox(height: 12),
        SourceBodyWidget(provider: provider),
      ]),
    );
  }
}

class SourceBodyWidget extends StatelessWidget {
  final InfoProvider provider;
  const SourceBodyWidget({super.key, required this.provider});

  Future<void> _search(BuildContext context) async {
    final result = await showDialog<Map<String, String?>>(
      context: context,
      useRootNavigator: false,
      builder: (context) => Dialog(
        backgroundColor: AppTokens.sheet,
        child: Container(
          width: 560,
          height: 520,
          padding: const EdgeInsets.all(24),
          child: ManualSearchSheet(
            searchString: provider.data.title['english'] ?? provider.data.title['romaji'] ?? provider.data.title['native'] ?? '',
            source: provider.selectedSource.identifier,
          ),
        ),
      ),
    );
    if (!context.mounted || result == null) return;
    final applied = await provider.useSourceSearchResult(result);
    if (!applied && context.mounted) {
      AppNotification.info(AppLocalizations.of(context).imNoResults);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final name = provider.foundName;
    final matched = name != null && provider.data.title.values.contains(name);
    final pending = name == null && !provider.epSearcherror;
    final status = pending ? loc.sbSearching : matched ? loc.sbMatchingTitleFound : loc.sbMatchingTitleNotFound;
    final sources = <String, ProviderDetails>{
      for (final source in provider.sourceManager.inbuiltSources) source.identifier: source,
      for (final source in provider.sourceManager.sources) source.identifier: source,
      provider.selectedSource.identifier: provider.selectedSource,
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<ProviderDetails>(
        key: ValueKey(provider.selectedSource.identifier),
        initialValue: provider.selectedSource,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: loc.sbSelectSource,
          labelStyle: palette.typography.caption,
          enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: palette.strokeStrong),
              borderRadius: BorderRadius.circular(AppRadius.md)),
        ),
        dropdownColor: palette.sheet,
        style: palette.typography.bodyStrong,
        items: [
          for (final source in sources.values)
            DropdownMenuItem(value: source, child: Text(source.name, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (value) {
          if (value == null || value == provider.selectedSource) return;
          provider.selectedSource = value;
          provider.getEpisodes();
        },
      ),
      const SizedBox(height: 12),
      Row(children: [
        Icon(pending ? Icons.search : matched ? Icons.check_circle_outline : Icons.info_outline,
            size: 18, color: pending ? palette.textSub : matched ? palette.success : palette.warning),
        const SizedBox(width: 8),
        Expanded(child: Text(name == null ? status : '$status · $name', style: palette.typography.caption)),
      ]),
      const SizedBox(height: 12),
      AppButton.secondary(label: loc.sbManualSearch, icon: Icons.search_rounded,
          onPressed: () => _search(context)),
      if (name == null) ...[
        const SizedBox(height: 8),
        Text(loc.sbManualSearchHint, style: palette.typography.caption),
      ],
    ]);
  }
}
