import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:material_ui/material_ui.dart';

import 'reader.dart';
import 'source.dart';
import 'text.dart';

class NovaPolicyCenter extends StatefulWidget {
  const NovaPolicyCenter({super.key, this.embedded = false, this.account});
  final bool embedded;
  final Widget? account;

  @override
  State<NovaPolicyCenter> createState() => _NovaPolicyCenterState();
}

class _NovaPolicyCenterState extends State<NovaPolicyCenter> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final text = PolicyText.of(context);
    final colors = context.appColors;
    return SettingsDetail(
      title: text.center,
      embedded: widget.embedded,
      children: [
        const SizedBox(height: AppSpacing.md),
        AppSearchField(
          hint: text.searchTopics,
          onChanged: (value) =>
              setState(() => _query = value.trim().toLowerCase()),
        ),
        if (widget.account != null)
          _query.isEmpty ? widget.account! : const SizedBox.shrink(),
        PolicySource(
          builder: (catalog, refresh) {
            final matches = catalog.documents.values.where(
              (doc) =>
                  _query.isEmpty ||
                  doc.title.toLowerCase().contains(_query) ||
                  doc.summary.toLowerCase().contains(_query) ||
                  doc.sections.any(
                    (section) => section.title.toLowerCase().contains(_query),
                  ),
            );
            final groups = <String, List<Widget>>{};
            for (final doc in matches) {
              (groups[doc.group] ??= []).add(
                SettingsRow(
                  title: doc.title,
                  tone: switch (doc.group) {
                    'data' => colors.success,
                    'billing' => colors.iris,
                    'help' => colors.peach,
                    _ => colors.sky,
                  },
                  icon: _icons[doc.slug] ?? AppIcons.file01,
                  onTap: () => openNovaPolicy(context, doc.slug),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (groups.isEmpty)
                  Padding(
                    padding: AppSpacing.cardInsetsRoomy,
                    child: Text(
                      AppLocalizations.of(context).stateNoResultsTitle,
                      style: colors.typography.bodySub,
                    ),
                  ),
                for (final group in groups.entries) ...[
                  FluentOverline(catalog.groups[group.key]!),
                  SettingsRows(children: group.value),
                ],
                const SizedBox(height: AppSpacing.md),
                Center(child: refresh),
              ],
            );
          },
        ),
      ],
    );
  }
}

const _icons = {
  'privacy': AppIcons.shieldUser,
  'terms': AppIcons.file01,
  'guidelines': AppIcons.userGroup,
  'safety': AppIcons.securityCheck,
  'messages': AppIcons.message01,
  'content': AppIcons.playCircle,
  'copyright': AppIcons.sourceCode,
  'collection': AppIcons.database02,
  'retention': AppIcons.clock01,
  'security': AppIcons.shieldKey,
  'location': AppIcons.location01,
  'calls': AppIcons.call02,
  'backup': AppIcons.cloudSavingDone01,
  'premium': AppIcons.crown,
  'refunds': AppIcons.moneyExchange03,
  'deletion': AppIcons.userRemove01,
  'report': AppIcons.flag02,
  'appeals': AppIcons.userQuestion01,
  'support': AppIcons.customerSupport,
};
