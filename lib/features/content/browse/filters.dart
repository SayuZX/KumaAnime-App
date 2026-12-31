import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import 'catalog.dart';
import 'discovery_labels.dart';
import 'presentation.dart';

class NovaContentFilter extends StatefulWidget {
  const NovaContentFilter({
    super.key,
    required this.filters,
    required this.items,
    this.scoped = false,
    this.reading = false,
  });
  final bool scoped, reading;
  final ContentData filters;
  final List<ContentItem> items;
  @override
  State<NovaContentFilter> createState() => _FilterState();
}

class _FilterState extends State<NovaContentFilter> {
  final _form = GlobalKey<FormState>();
  late final _fields = {
    for (final key in [
      'year',
      if (!widget.scoped) 'country',
      'language',
      'format',
      'season',
      if (!widget.scoped) 'collection',
      ...peopleFields,
    ])
      key: TextEditingController(text: widget.filters[key]?.toString() ?? ''),
  };
  late final _genres = TextEditingController(
    text: (widget.filters['genres'] as List?)?.join(', '),
  );
  late String _status = widget.filters['status'] ?? '';
  late bool _indo = widget.filters['sub'] == 'id';
  late bool _playable = widget.filters['playable'] == true;
  late double _minimum = (widget.filters['minRating'] as num?)?.toDouble() ?? 0;
  late final _facets = {
    for (final key in [
      'country',
      'language',
      'genre',
      'format',
      'collection',
      ...peopleFields,
    ])
      key: widget.items
          .expand((e) => facetValues(e, key))
          .toSet()
          .take(12)
          .toList(),
  };
  List<String> get _selected => _genres.text
      .split(',')
      .map((e) => e.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();
  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    _genres.dispose();
    super.dispose();
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(context, <String, dynamic>{
      for (final field in _fields.entries)
        if (field.value.text.trim().isNotEmpty)
          field.key: field.key == 'year'
              ? int.parse(field.value.text.trim())
              : field.value.text.trim(),
      if (_selected.isNotEmpty) 'genres': _selected,
      if (_status.isNotEmpty) 'status': _status,
      if (_indo && !widget.reading) 'sub': 'id',
      if (_playable) 'playable': true,
      if (_minimum > 0) 'minRating': _minimum,
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final formats = {
      'Full Color': l.cbColor,
      'Webtoon': l.cbWebtoon,
      'One-shot': l.cbOneShot,
      'OVA': l.cbOva,
      'ONA': l.cbOna,
      'Special': l.cbSpecial,
      'Movie': l.cbMovies,
    };
    Widget field(String key) {
      final suggestions = _facets[key] ?? const <String>[];
      final input = _fields[key]!;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: input,
              decoration: InputDecoration(
                labelText: l.category(key),
                hintText: switch (key) {
                  'country' => l.cbCountryHint,
                  'language' => l.cbLanguageHint,
                  _ => null,
                },
              ),
              keyboardType: key == 'year'
                  ? TextInputType.number
                  : TextInputType.text,
              textInputAction: TextInputAction.next,
              validator: (s) {
                final value = s?.trim() ?? '';
                if (value.isEmpty) return null;
                if (key == 'year' &&
                    !RegExp(r'^(?:18|19|20|21)\d{2}$').hasMatch(value))
                  return l.cbInvalidYear;
                if (value.length > 96) return l.cbShorten;
                return null;
              },
            ),
            if (suggestions.isNotEmpty || key == 'format')
              ValueListenableBuilder(
                valueListenable: input,
                builder: (context, value, _) => BrowseStrip(
                  children: [
                    for (final name in {
                      ...(key == 'format' ? formats.keys : const <String>[]),
                      ...suggestions,
                    })
                      FluentChip(
                        label: key == 'format' ? formats[name] ?? name : name,
                        selected: value.text == name,
                        onTap: () =>
                            input.text = value.text == name ? '' : name,
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BrowseStrip(
                    children: [
                      for (final status in ['ongoing', 'completed', 'upcoming'])
                        FluentChip(
                          label: l.publication(status),
                          selected: _status == status,
                          onTap: () => setState(
                            () => _status = _status == status ? '' : status,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text('${l.minimumRating} · ${_minimum == 0 ? l.cbAll : l.score(_minimum)}',
                      style: context.appColors.typography.bodyStrong),
                  Slider(
                    value: _minimum,
                    max: 10,
                    divisions: 20,
                    label: _minimum == 0 ? l.cbAll : l.score(_minimum),
                    semanticFormatterCallback: (v) => v == 0 ? l.cbAll : l.score(v),
                    onChanged: (value) => setState(() => _minimum = value),
                  ),
                  if (widget.scoped)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(widget.reading ? l.readHere : l.watchHere),
                      value: _playable,
                      onChanged: (v) => setState(() => _playable = v),
                    ),
                  if (!widget.reading)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l.cbSub),
                      value: _indo,
                      onChanged: (v) => setState(() => _indo = v),
                    ),
                  TextFormField(
                    controller: _genres,
                    decoration: InputDecoration(
                      labelText: l.cbGenres,
                      helperText: l.cbGenreHint,
                    ),
                    validator: (_) =>
                        _selected.length > 8 ||
                            _selected.any((s) => s.length > 64)
                        ? l.cbInvalidGenres
                        : null,
                  ),
                  ValueListenableBuilder(
                    valueListenable: _genres,
                    builder: (context, _, _) {
                      final chosen = _selected;
                      return Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final genre in {...chosen, ..._facets['genre']!})
                            FluentChip(
                              label: genre == 'Full Color' ? l.cbColor : genre,
                              selected: chosen.contains(genre),
                              onTap: () {
                                if (!chosen.remove(genre)) chosen.add(genre);
                                _genres.text = chosen.join(', ');
                              },
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final key in _fields.keys) field(key),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(context, <String, dynamic>{}),
              child: Text(l.cbReset),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: AppButton.primary(
                label: l.cbApply,
                expand: true,
                onPressed: _apply,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
