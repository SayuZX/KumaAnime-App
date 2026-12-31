import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/models/decoration_product.dart';
import 'catalog_query.dart';
import 'catalog_strings.dart';

class CatalogFilterSheet extends StatefulWidget {
  const CatalogFilterSheet({
    super.key,
    required this.filters,
    required this.category,
    required this.collections,
  });

  final CatalogFilters filters;
  final CatalogCategory category;
  final Map<DecorationSlot, Iterable<String>> collections;

  @override
  State<CatalogFilterSheet> createState() => _CatalogFilterSheetState();
}

class _CatalogFilterSheetState extends State<CatalogFilterSheet> {
  late DecorationFilter _access = widget.filters.access;
  late DecorationSlot? _slot = widget.filters.slot;
  late String? _collection = widget.filters.collection;
  late List<String> _collections = _titles();
  String _query = '';

  List<String> _titles() {
    final slot = widget.category.slot ?? _slot;
    final titles = slot == null
        ? widget.collections.values.expand((titles) => titles).toSet()
        : widget.collections[slot]!;
    return titles.toList(growable: false)..sort();
  }

  void _changeSlot(DecorationSlot? slot) {
    if (slot == _slot) return;
    setState(() {
      _slot = slot;
      _collections = _titles();
      if (!_collections.contains(_collection)) _collection = null;
      _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName == 'id';
    final type = context.appColors.typography;
    final category = widget.category;
    final all = DecorationFilter.all.label(id);
    final matches = _query.isEmpty
        ? _collections
        : _collections.where((title) => title.toLowerCase().contains(_query))
            .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (category.slot == null) ...[
          Text(loc.reqCategory, style: type.bodyStrong),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final slot in [null, ...DecorationSlot.values])
                FluentChip(
                  label: slot == null ? all : loc.slotLabel(slot),
                  selected: slot == _slot,
                  onTap: () => _changeSlot(slot),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Text(loc.catalogAccess, style: type.bodyStrong),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final option in DecorationFilter.values)
              if (option == DecorationFilter.all ||
                  (option != category.scope &&
                      !(option == DecorationFilter.locked &&
                          category == CatalogCategory.collection)))
                FluentChip(
                  label: option.label(id),
                  selected: _access == option,
                  onTap: () => setState(() => _access = option),
                ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(loc.spCollection, style: type.bodyStrong),
        if (_collections.length > 10) ...[
          const SizedBox(height: AppSpacing.sm),
          AppSearchField(
            key: ValueKey(_slot),
            margin: EdgeInsets.zero,
            compact: true,
            hint: loc.searchCollections,
            debounce: Duration.zero,
            onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
          ),
          if (matches.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Text(loc.catalogNoMatches, style: type.bodySub),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 5 * AppSpacing.touchTarget),
            child: ListView.builder(
              key: ValueKey((_query, _slot)),
              primary: false,
              shrinkWrap: true,
              itemCount: matches.length + 1,
              itemBuilder: (context, index) => _option(
                index == 0 ? null : matches[index - 1],
                all,
              ),
            ),
          ),
        ] else
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              _option(null, all),
              for (final title in _collections) _option(title, all),
            ],
          ),
        const SizedBox(height: AppSpacing.lg),
        AppButton.primary(
          label: loc.catalogResults,
          expand: true,
          onPressed: () => Navigator.of(context).pop<CatalogFilters>((
            access: _access,
            slot: _slot,
            collection: _collection,
          )),
        ),
      ],
    );
  }

  Widget _option(String? title, String all) => ChoiceChip(
    label: Text(title ?? all, maxLines: 1, overflow: TextOverflow.ellipsis),
    selected: _collection == title,
    onSelected: (selected) => setState(() => _collection = selected ? title : null),
  );
}
