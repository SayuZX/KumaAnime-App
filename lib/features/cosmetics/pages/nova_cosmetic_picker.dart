import 'package:flutter/services.dart' show HapticFeedback;
import 'package:kumaanime/core/app/runtimeDatas.dart' show currentUserSettings;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/presentation/catalog_filters.dart';
import 'package:kumaanime/features/profile_customization/presentation/catalog_query.dart';
import 'package:kumaanime/features/profile_customization/presentation/catalog_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/models/decoration_product.dart';
import '../../avatar_decoration/screens/decoration_settings.dart';
import '../../avatar_decoration/widgets/decoration_details.dart';
import '../../avatar_decoration/widgets/decoration_grid.dart';
import '../controllers/decoration_controller.dart';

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
    this.onDraft,
  }) : assert(onSelect == null || onDraft == null);

  final String? imageUrl, name, initialId;
  final UserProfile? profile;
  final String Function(DecorationSlot)? selection;
  final DecorationSlot initialSlot;

  /// Single-slot flows such as registration cannot accept a different slot.
  final ValueChanged<String>? onSelect;

  /// The profile editor stages these changes in its existing save transaction.
  final ValueChanged<Map<DecorationSlot, String>>? onDraft;

  @override
  State<NovaCosmeticPicker> createState() => _NovaCosmeticPickerState();
}

class _NovaCosmeticPickerState extends State<NovaCosmeticPicker> {
  final _controller = DecorationController.instance;
  final _search = TextEditingController();
  late CatalogCategory _category = CatalogCategory.forSlot(widget.initialSlot);
  CatalogFilters _filters = noCatalogFilters;
  CatalogSort _sort = CatalogSort.catalog;
  bool _searching = false;
  String _query = '';
  final _offsets = PageStorageBucket();
  PageStorageBucket? _searchOffsets;

  bool get _single => widget.onSelect != null;
  bool get _draft => _single || widget.onDraft != null;
  String get _avatar => widget.profile?.avatar ?? widget.imageUrl ?? SocialService.instance.avatar;
  String get _name => widget.profile?.resolvedName ?? widget.name ?? SocialService.instance.nickname;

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

  String _selected(DecorationSlot slot) {
    if (_single && widget.initialSlot == slot && widget.initialId != null) {
      return widget.initialId!;
    }
    return widget.selection?.call(slot) ?? _controller.selected(slot);
  }

  void _select(DecorationSlot slot, String id) {
    if (_single) {
      widget.onSelect!(id);
    } else {
      widget.onDraft!({slot: id});
    }
    Navigator.of(context).pop();
  }

  Widget _tabs(AppLocalizations loc) => NovaTabBar<CatalogCategory>(
    values: CatalogCategory.values,
    selected: _category,
    labelOf: loc.categoryLabel,
    onChanged: _changeCategory,
  );

  void _changeCategory(CatalogCategory next) {
    if (next == _category) return;
    setState(() {
      final singleSlots = _category.slot != null && next.slot != null;
      _filters = singleSlots
          ? (access: _filters.access, slot: null, collection: null)
          : noCatalogFilters;
      _category = next;
    });
  }

  void _changeQuery(String value) {
    final query = value.trim().toLowerCase();
    if (query == _query) return;
    setState(() {
      _query = query;
      _searchOffsets = query.isEmpty ? null : PageStorageBucket();
    });
  }

  void _closeSearch({bool clearFilters = false}) {
    _search.clear();
    setState(() {
      _searching = false;
      _query = '';
      _searchOffsets = null;
      if (clearFilters) _filters = noCatalogFilters;
    });
  }

  Future<void> _filter(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final result = await AppBottomSheet.show<CatalogFilters>(
      context,
      title: AppLocalizations.of(context).catalogFilter,
      child: CatalogFilterSheet(
        category: _category,
        filters: _filters,
        collections: {
          for (final slot in DecorationSlot.values)
            if (_category.slot == null || slot == _category.slot)
              slot: _controller.groupsFor(
                slot,
                filter: _category.scope,
                draftId: _selected(slot),
              ).map((row) => row.first.collectionTitle),
        },
      ),
    );
    if (mounted && result != null) setState(() => _filters = result);
  }

  Future<void> _sortBy(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final loc = AppLocalizations.of(context);
    final next = await AppBottomSheet.choose<CatalogSort>(
      context,
      title: loc.ncmSort,
      choices: {for (final order in CatalogSort.values) order: loc.sortLabel(order)},
      selected: _sort,
    );
    if (mounted && next != null) setState(() => _sort = next);
  }

  Future<void> _favorite(DecorationProduct item) async {
    try {
      await _controller.toggleFavorite(item.id);
    } on Exception {
      if (mounted) {
        AppNotification.error(AppLocalizations.of(context).catalogFavoriteFailed);
      }
    }
  }

  Future<void> _reset(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    final uid = SocialService.instance.uid;
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.resetDecorationTitle,
      body: _draft ? loc.resetDecorationDraft : loc.resetCatalogBody,
      confirmLabel: loc.epReset,
      cancelLabel: loc.ncCancel,
      danger: true,
    );
    if (!context.mounted || !confirmed || uid != SocialService.instance.uid ||
        !_controller.canApply('none') || _controller.saving) return;
    if (_draft) {
      widget.onDraft!({
        for (final slot in DecorationSlot.values)
          if (_selected(slot) != 'none') slot: 'none',
      });
      Navigator.of(context).pop();
      return;
    }
    try {
      await _controller.reset();
      if (mounted) AppNotification.success(loc.catalogReset);
    } on Exception {
      if (mounted) AppNotification.error(loc.catalogResetFailed);
    }
  }

  Future<void> _remove(BuildContext context, DecorationSlot slot) async {
    if (!_controller.canApply('none') || _controller.saving) return;
    if (_draft) {
      _select(slot, 'none');
      return;
    }
    final loc = AppLocalizations.of(context);
    final uid = SocialService.instance.uid;
    final current = _selected(slot);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.removeSlot(slot),
      body: _controller.productFor(slot, current)?.title,
      confirmLabel: loc.removeDecoration,
      cancelLabel: loc.ncCancel,
      danger: true,
    );
    if (!mounted || !confirmed || uid != SocialService.instance.uid ||
        _selected(slot) != current) return;
    try {
      await _controller.apply('none', slot: slot);
    } on Exception {
      if (mounted) AppNotification.error(loc.catalogRemoveFailed);
    }
  }

  Future<void> _details(BuildContext context, DecorationProduct item) async {
    FocusScope.of(context).unfocus();
    if (currentUserSettings?.hapticFeedback != false) {
      HapticFeedback.selectionClick();
    }
    final details = DecorationDetails(
      item: item,
      profile: widget.profile,
      imageUrl: widget.imageUrl,
      name: widget.name,
      selection: _selected,
      draftId: _draft ? _selected(item.slot) : null,
    );
    final selected = await Navigator.of(context).push<String>(
      customizationRoute(NChatPerformance.inChat(context)
          ? NChatPerformanceActivity(child: details)
          : details),
    );
    if (mounted && selected != null && _draft) _select(item.slot, selected);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ValueListenableBuilder<DecorationPreferences>(
      valueListenable: _controller.settings,
      builder: (context, prefs, _) {
        final reduce = AppAnimations.disabled(context) ||
            NChatPerformance.effectsTier(context) == NChatTier.lite ||
            prefs.reduceMotion || prefs.batterySaver;
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: Scaffold(
            backgroundColor: colors.background,
            body: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: NovaResponsive.expandedWidth),
                  child: LayoutBuilder(builder: (context, bounds) {
                    final loc = AppLocalizations.of(context);
                    final compact = bounds.maxHeight <
                        AppSpacing.touchTarget * 4 + MediaQuery.textScalerOf(context).scale(96);
                    return Column(
                      children: [
                        _header(context, loc),
                        if (!_single && !compact) _tabs(loc),
                        const Divider(height: 1),
                        Expanded(
                          child: ListenableBuilder(
                            listenable: _controller,
                            builder: (context, _) {
                              final catalog = _catalog(context, loc, !reduce, compact);
                              if (compact) return catalog;
                              return Column(
                                children: [
                                  _toolbar(context, loc),
                                  Expanded(child: catalog),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, AppLocalizations loc) {
    final local = MaterialLocalizations.of(context);
    return Row(
      children: [
        AppIconButton(
          icon: NovaIcons.chevronLeft,
          tooltip: local.backButtonTooltip,
          onPressed: _searching ? _closeSearch : () => Navigator.of(context).maybePop(),
        ),
        if (_searching)
          Expanded(
            child: AppSearchField(
              controller: _search,
              hint: loc.catalogSearch,
              compact: true,
              autofocus: true,
              margin: const EdgeInsetsDirectional.only(end: AppSpacing.md),
              debounce: Duration.zero,
              onChanged: _changeQuery,
            ),
          )
        else ...[
          const NovaMark(size: AppIconSize.action),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                _single ? loc.categoryLabel(_category) : _draft ? loc.epAvatarDecoration : loc.decorationStore,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.appColors.typography.subtitle,
              ),
            ),
          ),
          AppIconButton(
            icon: NovaIcons.search,
            tooltip: local.searchFieldLabel,
            onPressed: () => setState(() => _searching = true),
          ),
          if (!_single)
            AppIconButton(
              icon: NovaIcons.settings,
              tooltip: loc.decorationPreferences,
              onPressed: () => Navigator.of(context).push<void>(
                customizationRoute(DecorationSettings(
                  imageUrl: _avatar,
                  name: _name,
                  previewId: _draft ? _selected(DecorationSlot.avatar) : null,
                )),
              ),
            ),
        ],
      ],
    );
  }

  Widget _toolbar(BuildContext context, AppLocalizations loc) {
    final colors = context.appColors;
    final active = _filters != noCatalogFilters;
    final slot = _category.slot ?? _filters.slot;
    final canRemove = _controller.canApply('none') && !_controller.saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Tooltip(
                  message: loc.listsSortTooltip,
                  child: AppButton.text(
                    icon: AppIcons.sortByDown01,
                    label: loc.sortLabel(_sort),
                    onPressed: () => _sortBy(context),
                  ),
                ),
              ),
            ),
            AppIconButton(
              icon: AppIcons.filterHorizontal,
              color: active ? colors.accent : colors.text,
              tooltip: loc.catalogFilter,
              onPressed: () => _filter(context),
            ),
            if (slot != null && _selected(slot) != 'none')
              AppIconButton(
                icon: AppIcons.delete02,
                tooltip: loc.removeSlot(slot),
                onPressed: canRemove ? () => _remove(context, slot) : null,
              ),
            if (!_single && DecorationSlot.values.any((s) => _selected(s) != 'none'))
              AppIconButton(
                icon: AppIcons.refresh,
                tooltip: loc.epReset,
                onPressed: canRemove ? () => _reset(context) : null,
              ),
            const SizedBox(width: AppSpacing.xs),
          ],
        ),
        if (active)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: NovaResponsive.screenPadding(context)),
            child: ActionChip(
              label: Text(
                [
                  if (_filters.slot case final slot?) loc.slotLabel(slot),
                  if (_filters.access != DecorationFilter.all)
                    _filters.access.label(loc.localeName == 'id'),
                  ?_filters.collection,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              avatar: const AppIcon(NovaIcons.close, size: AppIconSize.xs),
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              onPressed: () => setState(() => _filters = noCatalogFilters),
            ),
          ),
      ],
    );
  }

  Widget _catalog(BuildContext context, AppLocalizations loc, bool animate, bool compact) {
    final groups = catalogGroups(
      controller: _controller,
      category: _category,
      filters: _filters,
      sort: _sort,
      query: _query,
      selection: _selected,
    );
    final guest = _controller.error == 'sign_in_required';
    final offline = _controller.cdn.failed;
    final error = _controller.error != null || offline;
    final filtered = _filters != noCatalogFilters || _query.isNotEmpty;
    final hasNotice = compact || error || groups.isEmpty;
    final avatar = _avatar, name = _name;
    return PageStorage(
      bucket: _searchOffsets ?? _offsets,
      child: ListView.builder(
        key: PageStorageKey((_category, _filters, _sort, _query)),
        primary: false,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        itemCount: groups.length + (hasNotice ? 1 : 0),
        itemBuilder: (context, index) {
          if (hasNotice && index == 0) {
            return Column(
              children: [
                if (compact) ...[
                  if (!_single) _tabs(loc),
                  _toolbar(context, loc),
                ],
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: NovaResponsive.screenPadding(context)),
                  child: Column(
                    children: [
                      if (error)
                        NovaFeedback(
                          compact: groups.isNotEmpty,
                          error: true,
                          message: offline
                              ? loc.catalogOffline
                              : guest ? loc.catalogSignIn : loc.catalogAccessFailed,
                          busy: _controller.loading,
                          actionLabel: !guest || offline ? loc.retry : null,
                          actionIcon: AppIcons.refresh,
                          onAction: !guest || offline ? _controller.refresh : null,
                        ),
                      if (groups.isEmpty && !error)
                        if (_controller.loading)
                          const Padding(padding: AppSpacing.cardInsets, child: AppLoading())
                        else
                          NovaFeedback(
                            message: filtered ? loc.catalogNoMatches : loc.emptyCatalog(_category),
                            icon: _category == CatalogCategory.favorites
                                ? NovaIcons.favorite : AppIcons.search01,
                            actionLabel: filtered ? loc.catalogClear : null,
                            onAction: filtered ? () => _closeSearch(clearFilters: true) : null,
                          ),
                    ],
                  ),
                ),
              ],
            );
          }
          final items = groups[hasNotice ? index - 1 : index];
          final first = items.first;
          return DecorationGrid(
            key: PageStorageKey((first.slot, first.collectionTitle)),
            controller: _controller,
            draftId: _draft ? _selected(first.slot) : null,
            items: items,
            subtitle: _category.slot == null ? loc.slotLabel(first.slot) : null,
            imageUrl: avatar,
            name: name,
            animated: animate,
            onSelected: (item) => _details(context, item),
            onFavorite: _favorite,
          );
        },
      ),
    );
  }
}
