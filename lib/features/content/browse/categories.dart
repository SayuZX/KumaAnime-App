import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import 'catalog.dart';
import 'presentation.dart';

class CategoryPicker extends StatelessWidget {
  const CategoryPicker({
    super.key,
    required this.selected,
    required this.onSelect,
  });
  final String selected;
  final ValueChanged<String> onSelect;
  Future<void> _choose(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final next = await AppBottomSheet.show<String>(
      context,
      title: l.cbCategories,
      child: Builder(
        builder: (sheet) {
          Widget choice(String key) => FluentChip(
            label: l.category(key),
            selected: key == selected,
            onTap: () => Navigator.pop(sheet, key),
          );
          final sections = [
            (
              l.cbWatch,
              ContentKind.values.where((k) => !k.readable).map((k) => k.name),
            ),
            (
              l.cbRead,
              ContentKind.values.where((k) => k.readable).map((k) => k.name),
            ),
            (l.cbPeople, peopleFields),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              choice('all'),
              for (final (title, keys) in sections) ...[
                BrowseHeading(title),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [for (final key in keys) choice(key)],
                ),
              ],
            ],
          );
        },
      ),
    );
    if (next != null && context.mounted) onSelect(next);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final entries = [
      'all',
      ...ContentKind.values.map((k) => k.name),
      ...peopleFields,
    ];
    return Row(
      children: [
        Expanded(
          child: BrowseStrip(
            children: [
              for (final key in entries)
                CatalogChoice(
                  key: ValueKey(key),
                  label: l.category(key),
                  selected: key == selected,
                  onTap: () => onSelect(key),
                ),
            ],
          ),
        ),
        AppIconButton(
          icon: AppIcons.grid,
          tooltip: l.cbCategories,
          onPressed: () => _choose(context),
        ),
      ],
    );
  }
}

class CatalogChoice extends StatefulWidget {
  const CatalogChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<CatalogChoice> createState() => _CatalogChoiceState();
}

class _CatalogChoiceState extends State<CatalogChoice> {
  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(CatalogChoice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.selected) _reveal();
  }

  void _reveal() {
    if (!widget.selected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.selected) return;
      final box = context.findRenderObject();
      if (box == null) return;
      Scrollable.of(context, axis: Axis.horizontal).position.ensureVisible(
        box,
        alignment: .5,
        duration: AppAnimations.disabled(context)
            ? Duration.zero
            : AppAnimations.fast,
        curve: AppAnimations.enter,
      );
    });
  }

  @override
  Widget build(BuildContext context) => FluentChip(
    label: widget.label,
    selected: widget.selected,
    onTap: widget.onTap,
  );
}
