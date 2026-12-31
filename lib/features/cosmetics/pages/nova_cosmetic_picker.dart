import 'package:flutter/services.dart' show HapticFeedback;
import 'package:kumaanime/core/app/runtimeDatas.dart' show currentUserSettings;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/decoration_controller.dart';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/models/decoration_product.dart';
import '../../avatar_decoration/widgets/decoration_details.dart';
import '../../avatar_decoration/widgets/decoration_grid.dart';
import '../../avatar_decoration/screens/decoration_settings.dart';

class NovaCosmeticPicker extends StatefulWidget {
  const NovaCosmeticPicker({
    super.key,
    this.imageUrl,
    this.name,
    this.profile,
    this.selection,
    this.initialSlot = DecorationSlot.avatar,
    this.initialId,
    this.onSelect,
  });
  final String? imageUrl, name, initialId;
  final UserProfile? profile;
  final String Function(DecorationSlot)? selection;
  final ValueChanged<String>? onSelect;
  final DecorationSlot initialSlot;

  @override
  State<NovaCosmeticPicker> createState() => _NovaCosmeticPickerState();
}

class _NovaCosmeticPickerState extends State<NovaCosmeticPicker> {
  final _controller = DecorationController.instance;
  final _search = TextEditingController();
  bool _searching = false;
  bool _previewing = false;
  String _query = '';
  DecorationFilter _filter = DecorationFilter.all;
  String? _collection;
  late DecorationSlot _slot = widget.initialSlot;

  @override
  void initState() {
    super.initState();
    _controller.openPicker();
  }

  @override
  void dispose() {
    _controller.closePicker();
    _search.dispose();
    super.dispose();
  }

  bool get _id => Localizations.localeOf(context).languageCode == 'id';
  bool get _filtered => _filter != DecorationFilter.all || _collection != null;
  String get _avatar => widget.profile?.avatar ?? widget.imageUrl ?? SocialService.instance.avatar;
  String get _name => widget.profile?.resolvedName ?? widget.name ?? SocialService.instance.nickname;

  void _closeSearch({bool clearFilters = false}) {
    _search.clear();
    setState(() {
      _query = '';
      _searching = false;
      if (clearFilters) {
        _filter = DecorationFilter.all;
        _collection = null;
      }
    });
  }

  Future<void> _filters(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final id = _id;
    final result = await AppBottomSheet.show<(DecorationFilter, String?)>(
      context,
      title: id ? 'Filter koleksi' : 'Filter collection',
      child: _CollectionFilters(
        filter: _filter,
        collection: _collection,
        collections:
            _controller.groupsFor(_slot)
                .map((group) => group.first.collectionTitle)
                .toList(growable: false)
              ..sort(),
      ),
    );
    if (mounted && result != null)
      setState(() {
        _filter = result.$1;
        _collection = result.$2;
      });
  }

  void _select(String id) {
    widget.onSelect!(id);
    Navigator.of(context).pop();
  }

  Future<void> _reset() async {
    final id = _id;
    final uid = SocialService.instance.uid;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(id ? 'Atur ulang dekorasi?' : 'Reset decorations?'),
        content: Text(
          id
              ? 'Lepas dekorasi avatar, efek profil, dan nameplate di semua perangkat.'
              : 'Remove your avatar decoration, profile effect and nameplate on all devices.',
        ),
        actions: [
          AppButton.text(
            label: id ? 'Batal' : 'Cancel',
            onPressed: () => Navigator.pop(context, false),
          ),
          AppButton.danger(
            label: id ? 'Atur ulang' : 'Reset',
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true || uid != SocialService.instance.uid)
      return;
    try {
      await _controller.reset();
      if (mounted)
        AppNotification.success(
          id ? 'Dekorasi diatur ulang.' : 'Decorations reset.',
        );
    } on Exception {
      if (mounted)
        AppNotification.error(
          id
              ? 'Gagal mengatur ulang dekorasi.'
              : 'Could not reset decorations.',
        );
    }
  }

  Future<void> _details(BuildContext context, DecorationProduct item) async {
    FocusScope.of(context).unfocus();
    if (currentUserSettings?.hapticFeedback != false)
      HapticFeedback.selectionClick();
    setState(() => _previewing = true);
    try {
      final draft = widget.onSelect != null;
      final details = DecorationDetails(
        item: item,
        profile: widget.profile,
        imageUrl: widget.imageUrl,
        name: widget.name,
        selection: widget.selection ?? _controller.selected,
        draftId: draft ? widget.initialId ?? _controller.selected(_slot) : null,
      );
      final selected = await Navigator.of(context).push<String>(
        customizationRoute(NChatPerformance.inChat(context)
            ? NChatPerformanceActivity(child: details)
            : details),
      );
      if (mounted && selected != null && draft) _select(selected);
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context),
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final prefs = _controller.preferences;
          final reduce =
              AppAnimations.disabled(context) ||
              NChatPerformance.effectsTier(context) == NChatTier.lite ||
              prefs.reduceMotion ||
              prefs.batterySaver;
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: Builder(
              builder: (context) {
                final colors = context.appColors;
                return Scaffold(
                  backgroundColor: colors.background,
                  body: SafeArea(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: Column(
                          children: [
                            _header(context),
                            if (_filtered)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: ActionChip(
                                    label: Text(
                                      [
                                        if (_filter != DecorationFilter.all)
                                          _filter.label(_id),
                                        if (_collection != null) _collection!,
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    labelStyle: colors.typography.caption,
                                    avatar: const AppIcon(
                                      NovaIcons.close,
                                      size: 14,
                                    ),
                                    onPressed: () => setState(() {
                                      _filter = DecorationFilter.all;
                                      _collection = null;
                                    }),
                                  ),
                                ),
                              ),
                            Expanded(
                              child: TickerMode(
                                enabled: !_previewing,
                                child: AppSwap(
                                  child: _catalog(context, !reduce),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context) {
    final colors = context.appColors;
    final id = _id;
    final local = MaterialLocalizations.of(context);
    final loc = AppLocalizations.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.layer, colors.layerAlt, colors.background],
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                AppIconButton(
                  icon: NovaIcons.chevronLeft,
                  tooltip: local.backButtonTooltip,
                  onPressed: _searching
                      ? _closeSearch
                      : () => Navigator.of(context).maybePop(),
                ),
                if (_searching)
                  Expanded(
                    child: AppSearchField(
                      controller: _search,
                      hint: id ? 'Cari dekorasi' : 'Search decorations',
                      compact: true,
                      autofocus: true,
                      margin: EdgeInsets.zero,
                      debounce: Duration.zero,
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                    ),
                  )
                else ...[
                  const NovaMark(size: 26),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          widget.onSelect == null
                              ? 'Nova'
                              : switch (_slot) {
                                  DecorationSlot.avatar =>
                                    id
                                        ? 'Dekorasi Avatar'
                                        : 'Avatar Decorations',
                                  DecorationSlot.effect =>
                                    id ? 'Efek Profil' : 'Profile Effects',
                                  DecorationSlot.nameplate => 'Nameplates',
                                },
                          style: colors.typography.display.copyWith(
                            fontFamily: 'Poppins',
                            fontSize: 23,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.onSelect != null && (widget.initialId ?? _controller.selected(_slot)) != 'none')
                    AppIconButton(
                      icon: AppIcons.delete02,
                      tooltip: _slot == DecorationSlot.effect
                          ? loc.removeProfileEffect
                          : loc.removeDecoration,
                      onPressed: _controller.canApply('none') ? () => _select('none') : null,
                    ),
                  if (widget.onSelect == null && _controller.canApply('none'))
                    AppIconButton(
                      icon: AppIcons.refresh,
                      tooltip: id ? 'Atur ulang' : 'Reset',
                      onPressed: _controller.saving ? null : _reset,
                    ),
                  AppIconButton(
                    icon: NovaIcons.search,
                    tooltip: local.searchFieldLabel,
                    onPressed: () => setState(() => _searching = true),
                  ),
                ],
                AppIconButton(
                  icon: AppIcons.filterHorizontal,
                  color: _filtered ? colors.accent : colors.text,
                  tooltip: id ? 'Filter koleksi' : 'Filter collection',
                  onPressed: () => _filters(context),
                ),
                if (!_searching && widget.onSelect == null)
                  AppIconButton(
                    icon: NovaIcons.settings,
                    tooltip: loc.decorationPreferences,
                    onPressed: () => Navigator.of(context).push<void>(
                      customizationRoute(DecorationSettings(imageUrl: _avatar, name: _name)),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.onSelect == null)
            DefaultTabController(
              length: DecorationSlot.values.length,
              initialIndex: _slot.index,
              animationDuration: AppAnimations.disabled(context)
                  ? Duration.zero
                  : AppAnimations.normal,
              child: TabBar(
                labelColor: colors.text,
                unselectedLabelColor: colors.textSub,
                dividerColor: colors.hairline,
                indicatorColor: colors.accent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicatorPadding: const EdgeInsets.symmetric(horizontal: 15),
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                labelStyle: colors.typography.bodyStrong.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                onTap: (index) {
                  if (_slot.index == index) return;
                  setState(() {
                    _slot = DecorationSlot.values[index];
                    _collection = null;
                  });
                },
                tabs: [
                  for (final title in [
                    id ? 'Dekorasi Avatar' : 'Avatar Decorations',
                    id ? 'Efek Profil' : 'Profile Effects',
                    'Nameplates',
                  ])
                    Tab(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(title),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _catalog(BuildContext context, bool animate) {
    final id = _id;
    final colors = context.appColors;
    final controller = _controller;
    if (controller.items.isEmpty && controller.loading)
      return const Center(child: AppLoading());
    final owned = _filter == DecorationFilter.owned;
    final draftId = widget.onSelect == null ? null : widget.initialId;
    final categories = controller.groupsFor(
      _slot,
      filter: _filter,
      collection: _collection,
      query: _query,
      draftId: draftId,
    );
    final missing = categories.isEmpty && controller.groupsFor(_slot).isEmpty;
    final guest = controller.error == 'sign_in_required';
    final error = controller.error != null || controller.cdn.failed;
    final avatar = _avatar, name = _name;
    return ListView.builder(
      key: ValueKey((_slot, _filter, _collection, _query)),
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.symmetric(vertical: 16),
      itemCount: (error ? 1 : 0) + (categories.isEmpty ? 1 : categories.length),
      itemBuilder: (context, index) {
        if (error && index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  controller.cdn.failed
                      ? (id
                            ? 'Katalog offline. Menampilkan koleksi tersimpan.'
                            : 'Offline. Showing saved collections.')
                      : guest
                      ? (id
                            ? 'Masuk untuk menerapkan dekorasi.'
                            : 'Sign in to apply decorations.')
                      : (id
                            ? 'Akses dekorasi gagal dimuat.'
                            : 'Could not load decoration access.'),
                  style: colors.typography.bodySub,
                ),
                if (!guest || controller.cdn.failed)
                  AppButton.subtle(
                    label: id ? 'Coba lagi' : 'Retry',
                    icon: AppIcons.refresh,
                    onPressed: controller.refresh,
                  ),
              ],
            ),
          );
        }
        if (categories.isEmpty) {
          if (controller.loading) return const Center(child: AppLoading());
          if (controller.items.isEmpty) return const SizedBox.shrink();
          if (missing)
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                _slot == DecorationSlot.nameplate
                    ? (id
                          ? 'Belum ada nameplate yang tersedia.'
                          : 'No nameplates are available yet.')
                    : (id
                          ? 'Koleksi ini belum tersedia.'
                          : 'This collection is not available yet.'),
                textAlign: TextAlign.center,
                style: colors.typography.bodySub,
              ),
            );
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  id
                      ? 'Tidak ada dekorasi yang cocok.'
                      : 'No matching decorations.',
                  style: colors.typography.body,
                ),
                AppButton.text(
                  label: id ? 'Tampilkan semua' : 'Show all',
                  onPressed: () => _closeSearch(clearFilters: true),
                ),
              ],
            ),
          );
        }
        final items = categories[index - (error ? 1 : 0)];
        final collection = items.first.collectionTitle;
        return DecorationGrid(
          key: ValueKey(collection),
          controller: controller,
          draftId: draftId,
          collection: items.first.collection,
          items: items,
          imageUrl: avatar,
          name: name,
          animated: animate,
          title: owned
              ? '${id ? 'Dimiliki' : 'Owned'} · $collection'
              : collection,
          onSelected: (item) => _details(context, item),
        );
      },
    );
  }
}

class _CollectionFilters extends StatefulWidget {
  const _CollectionFilters({
    required this.filter,
    required this.collection,
    required this.collections,
  });
  final DecorationFilter filter;
  final String? collection;
  final List<String> collections;

  @override
  State<_CollectionFilters> createState() => _CollectionFiltersState();
}

class _CollectionFiltersState extends State<_CollectionFilters> {
  late DecorationFilter _filter = widget.filter;
  late String? _collection = widget.collection;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final id = Localizations.localeOf(context).languageCode == 'id';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final option in DecorationFilter.values)
              ChoiceChip(
                label: Text(option.label(id)),
                selected: _filter == option,
                onSelected: (_) => setState(() => _filter = option),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          id ? 'Kategori' : 'Category',
          style: context.appColors.typography.bodyStrong,
        ),
        const SizedBox(height: 6),
        if (widget.collections.length > 10)
          TextField(
            decoration: InputDecoration(
              labelText: id ? 'Cari koleksi' : 'Search collections',
            ),
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
          ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 232),
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 8,
              children: [
                for (final option in [
                  null,
                  ...widget.collections.where(
                    (c) => c.toLowerCase().contains(_query),
                  ),
                ])
                  ChoiceChip(
                    label: Text(
                      option ?? DecorationFilter.all.label(id),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: _collection == option,
                    onSelected: (_) => setState(() => _collection = option),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        AppButton.primary(
          label: id ? 'Tampilkan hasil' : 'Show results',
          expand: true,
          onPressed: () => Navigator.of(context).pop((_filter, _collection)),
        ),
      ],
    );
  }
}
