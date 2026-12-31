import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../downloads/downloads.dart';
import '../tracking/tracking.dart';
import 'discovery.dart';
import 'discovery_labels.dart';
import 'presentation.dart';

/// Reads the query only at navigation time. Opening search never fans out to
/// providers the viewer hasn't selected.
class CatalogDestinations extends StatelessWidget {
  const CatalogDestinations.search(this.query, {super.key});
  const CatalogDestinations.library({super.key}) : query = null;

  final TextEditingController? query;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    String term() => query?.text.trim() ?? '';
    void open(Widget page) {
      FocusScope.of(context).unfocus();
      openBrowsePage(context, page);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
        vertical: AppSpacing.xs,
      ),
      child: Row(
        spacing: AppSpacing.sm,
        children: [
          FluentChip(
            label: l.dramaTitle,
            icon: AppIcons.playCircle,
            onTap: () => open(NovaContentPage.drama(query: term())),
          ),
          FluentChip(
            label: l.comicTitle,
            icon: AppIcons.bookmark01,
            onTap: () => open(NovaContentPage.comics(query: term())),
          ),
          if (query == null) ...[
            FluentChip(
              label: l.trackingLibrary,
              icon: AppIcons.layers01,
              onTap: () => open(const NovaContentLibraryPage()),
            ),
            FluentChip(
              label: l.cbOffline,
              icon: AppIcons.download01,
              onTap: () => open(const NovaDownloadsPage()),
            ),
          ] else
            for (final kind in const ['manhwa', 'manhua'])
              FluentChip(
                label: l.category(kind),
                onTap: () => open(NovaContentPage.comics(kind: kind, query: term())),
              ),
        ],
      ),
    );
  }
}
