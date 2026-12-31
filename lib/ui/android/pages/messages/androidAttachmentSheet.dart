import 'dart:async';

import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/stickers/stickers.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/messages/gifService.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/messages/stickerService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/greetings/nova_greeting_sticker.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRemoteSticker.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/pages/messages/telegramStickerCreatePage.dart';

enum _AttachTab { stickers, gifs, packs }

class AndroidAttachmentSheet extends StatefulWidget {
  const AndroidAttachmentSheet({
    super.key,
    required this.onResult,
    required this.onEmojiPicked,
    this.onCatalogSticker,
    this.telegram,
    this.catalog,
  });
  final TelegramStickerService? telegram;
  final StickerCatalogService? catalog;
  final void Function(MessageType type, String url)? onResult;
  final ValueChanged<String> onEmojiPicked;
  final ValueChanged<CatalogSticker>? onCatalogSticker;

  @override
  State<AndroidAttachmentSheet> createState() => _AndroidAttachmentSheetState();
}

class _AndroidAttachmentSheetState extends State<AndroidAttachmentSheet> {
  final _gifSearchCtrl = TextEditingController();
  _AttachTab _tab = _AttachTab.stickers;
  List<String> _gifs = [];
  bool _loadingGifs = false;
  bool _gifsDisabled = false;

  int _gifRequest = 0;
  String? _gifQuery;
  bool _packsRequested = false;
  bool _fetching = false;
  bool _restoreFailed = false;
  TelegramStickerService get _telegram =>
      widget.telegram ?? TelegramStickerService.instance;
  StickerCatalogService get _catalog =>
      widget.catalog ?? StickerCatalogService.instance;

  @override
  void initState() {
    super.initState();
    _gifsDisabled = RuntimeKeys.giphyApiKey.isEmpty;
    StickerService.instance.load();
  }

  void _selectTab(_AttachTab tab) {
    if (_tab == tab) return;
    setState(() => _tab = tab);
    if (tab == _AttachTab.gifs &&
        !_gifsDisabled &&
        _gifs.isEmpty &&
        !_loadingGifs) {
      _loadTrending();
    }
    if (tab != _AttachTab.packs || _packsRequested) return;
    _packsRequested = true;
    _loadCatalog();
  }

  Future<void> _loadCatalog({bool force = false}) async {
    if (_fetching) return;
    setState(() => _fetching = true);
    final service = _telegram;
    final remote = service.restoreFromCloud();
    await _catalog.load(force: force);
    if (mounted) setState(() {});
    final restored = await remote;
    if (!mounted) return;
    setState(() {
      _fetching = false;
      _restoreFailed = !restored && service.owner != null;
    });
  }

  void _importPack(AppLocalizations loc) {
    AppBottomSheet.show<void>(
      context,
      title: loc.msgStickerPackImport,
      child: _ImportStickerPack(service: _telegram, owner: _telegram.owner),
    );
  }

  @override
  void dispose() {
    _gifSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTrending() async {
    final generation = ++_gifRequest;
    setState(() => _loadingGifs = true);
    final gifs = await GifService.instance.trending();
    if (mounted && generation == _gifRequest) {
      setState(() {
        _gifs = gifs;
        _loadingGifs = false;
      });
    }
  }

  Future<void> _searchGifs(String query) async {
    query = query.trim();
    if (_gifQuery == query && (_loadingGifs || _gifs.isNotEmpty)) return;
    _gifQuery = query;
    if (query.isEmpty) return _loadTrending();
    setState(() => _loadingGifs = true);
    final generation = ++_gifRequest;
    final gifs = await GifService.instance.search(query);
    if (mounted && generation == _gifRequest) {
      setState(() {
        _gifs = gifs;
        _loadingGifs = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NChatTokens.maxComposerWidth,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: NChatTokens.floatSolid,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.xl),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: widget.onResult == null
                    ? _stickerTab(loc)
                    : _activeTab(loc),
              ),
              if (widget.onResult != null) _tabStrip(loc),
            ],
          ),
        ),
      ),
    );
  }

  Widget _activeTab(AppLocalizations loc) {
    switch (_tab) {
      case _AttachTab.stickers:
        return _stickerTab(loc);
      case _AttachTab.gifs:
        return _gifTab(loc);
      case _AttachTab.packs:
        return _packTab(loc);
    }
  }

  Widget _tabStrip(AppLocalizations loc) {
    HugeIconData iconOf(_AttachTab t) => switch (t) {
      _AttachTab.stickers => AppIcons.smile,
      _AttachTab.gifs => AppIcons.gif01,
      _AttachTab.packs => AppIcons.stickyNote02,
    };
    String labelOf(_AttachTab t) => switch (t) {
      _AttachTab.stickers => loc.msgTabEmoji,
      _AttachTab.gifs => loc.msgTabGifs,
      _AttachTab.packs => loc.msgTabStickers,
    };

    final labelsFit =
        MediaQuery.sizeOf(context).width >=
        MediaQuery.textScalerOf(context).scale(13) * 25;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        children: [
          for (final tab in _AttachTab.values)
            Expanded(
              child: AppPressable(
                onTap: () => _selectTab(tab),
                selected: tab == _tab,
                semanticsLabel: labelsFit ? null : labelOf(tab),
                color: NChatTokens.floatSolid,
                selectedColor: NChatTokens.chipSelectedSurface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppIcon(
                      iconOf(tab),
                      size: AppIconSize.md,
                      color: tab == _tab ? AppTokens.text : AppTokens.textSub,
                    ),
                    if (labelsFit) ...[
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          labelOf(tab),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: tab == _tab
                                ? AppTokens.text
                                : AppTokens.textSub,
                            fontWeight: tab == _tab
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stickerTab(AppLocalizations loc) {
    return EmojiPicker(
      onBackspacePressed: () => widget.onEmojiPicked(''),
      onEmojiSelected: (category, emoji) {
        StickerService.instance.addRecent(emoji.emoji);
        widget.onEmojiPicked(emoji.emoji);
      },
      config: Config(
        height: double.infinity,
        locale: Localizations.localeOf(context),
        customBackspaceIcon: Icon(
          Icons.backspace_outlined,
          color: context.appColors.accent,
          semanticLabel: MaterialLocalizations.of(context).deleteButtonTooltip,
        ),
        emojiTextStyle: TextStyle(
          fontFamilyFallback: AppTokens.emojiFallback,
          fontSize: 27,
        ),
        checkPlatformCompatibility: true,
        emojiViewConfig: EmojiViewConfig(
          columns: (MediaQuery.sizeOf(context).width / 42).floor().clamp(5, 18),
          emojiSizeMax: 29,
          backgroundColor: Colors.transparent,
          gridPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          verticalSpacing: 4,
          horizontalSpacing: 2,
          recentsLimit: 36,
          buttonMode: ButtonMode.MATERIAL,
          noRecents: Center(
            child: Text(loc.msgStickerRecents, style: AppTypography.caption),
          ),
          loadingIndicator: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: AppLoading(color: NChatTokens.accent),
            ),
          ),
        ),
        categoryViewConfig: CategoryViewConfig(
          tabBarHeight: AppSpacing.touchTarget,
          tabIndicatorAnimDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : NChatTokens.fast,
          extraTab: CategoryExtraTab.BACKSPACE,
          backgroundColor: Colors.transparent,
          indicatorColor: NChatTokens.accent,
          iconColor: AppTokens.textSub,
          iconColorSelected: NChatTokens.accent,
          backspaceColor: NChatTokens.accent,
          dividerColor: AppTokens.stroke,
        ),
        bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
        searchViewConfig: SearchViewConfig(
          backgroundColor: AppTokens.layer,
          buttonIconColor: AppTokens.textSub,
          hintText: loc.msgTabEmoji,
        ),
        skinToneConfig: SkinToneConfig(
          dialogBackgroundColor: AppTokens.sheet,
          indicatorColor: AppTokens.textSub,
        ),
      ),
    );
  }

  Widget _classicGreetings(AppLocalizations loc) => Center(
    child: Wrap(
      alignment: WrapAlignment.center,
      children: [
        for (final bunny in StickerRegistry.greetings)
          AppPressable(
            transparentSurface: true,
            semanticsLabel: loc.msgSendGreeting(bunny.label(loc)),
            onTap: () => widget.onResult?.call(MessageType.sticker, bunny.stickerId),
            child: Image.asset(
              bunny.still,
              width: AppSpacing.touchTarget + AppSpacing.sm,
              height: AppSpacing.touchTarget + AppSpacing.sm,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
          ),
        for (final greeting in NovaGreeting.values)
          AppPressable(
            transparentSurface: true,
            semanticsLabel: '${loc.msgSendGreeting(greeting.label(context))} (Nova)',
            onTap: () => widget.onResult?.call(MessageType.sticker, greeting.reference),
            child: TickerMode(
              enabled: false,
              child: ExcludeSemantics(
                child: NovaGreetingSticker(greeting: greeting, size: AppSpacing.touchTarget + AppSpacing.sm),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _packTab(AppLocalizations loc) => ListenableBuilder(
    listenable: _telegram,
    builder: (context, _) {
      final owner = _telegram.owner;
      final empty =
          _catalog.packs.isEmpty &&
          _catalog.recents.isEmpty &&
          _telegram.packs.isEmpty;
      final failed = _catalog.error != null || _restoreFailed;
      final status = _fetching || _telegram.busy
          ? const SizedBox.square(
              dimension: kMinInteractiveDimension,
              child: Center(child: AppLoading(size: 20)),
            )
          : failed
          ? AppIconButton(
              tooltip: loc.retry,
              icon: AppIcons.refresh,
              onPressed: () => _loadCatalog(force: true),
            )
          : null;
      void create() => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const TelegramStickerCreatePage()),
      );
      if (empty) {
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _classicGreetings(loc),
                const SizedBox(height: AppSpacing.sm),
                if (!_fetching)
                  Text(
                    failed
                        ? loc.msgStickerPackLoadFailed
                        : loc.msgStickerPackEmpty,
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySub,
                  ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppButton.secondary(
                      label: loc.msgStickerPackImport,
                      icon: AppIcons.fileImport,
                      onPressed: _telegram.busy ? null : () => _importPack(loc),
                    ),
                    AppButton.text(
                      label: loc.msgStickerCreatePack,
                      icon: AppIcons.add01,
                      onPressed: create,
                    ),
                    if (status != null) status,
                  ],
                ),
              ],
            ),
          ),
        );
      }
      return _StickerPackGrid(
        key: ValueKey(owner),
        catalog: _catalog,
        telegram: _telegram,
        greetings: _classicGreetings(loc),
        actions: [
          if (status != null) status,
          AppIconButton(
            tooltip: loc.msgStickerCreatePack,
            icon: AppIcons.add01,
            onPressed: create,
          ),
          AppIconButton(
            tooltip: loc.msgStickerPackImport,
            icon: AppIcons.fileImport,
            color: AppTokens.accent,
            onPressed: _telegram.busy ? null : () => _importPack(loc),
          ),
        ],
        onRecentsCleared: () => setState(() {}),
        onPickSticker: (sticker) {
          if (owner != _telegram.owner || widget.onResult == null) return;
          unawaited(_catalog.addRecent(sticker));
          if (widget.onCatalogSticker case final pick?) {
            pick(sticker);
          } else {
            widget.onResult!(MessageType.sticker, sticker.url);
          }
        },
      );
    },
  );

  Widget _gifTab(AppLocalizations loc) {
    if (_gifsDisabled && _gifs.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(
                AppIcons.gif01,
                size: AppIconSize.illustration,
                color: AppTokens.textSub.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 12),
              Text(
                loc.msgGifDisabled,
                textAlign: TextAlign.center,
                style: AppTypography.bodySub,
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          child: AppSearchField(
            controller: _gifSearchCtrl,
            compact: true,
            hint: loc.msgSearchHint,
            margin: EdgeInsets.zero,
            onChanged: _searchGifs,
            onSubmitted: _searchGifs,
          ),
        ),
        Expanded(
          child: _loadingGifs
              ? Center(child: AppLoading(color: NChatTokens.accent))
              : _gifs.isEmpty
              ? Center(
                  child: Text(loc.msgGifEmpty, style: AppTypography.bodySub),
                )
              : GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 144,
                    crossAxisSpacing: AppSpacing.sm,
                    mainAxisSpacing: AppSpacing.sm,
                  ),
                  itemCount: _gifs.length,
                  itemBuilder: (context, index) {
                    final url = _gifs[index];
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () {
                          GifService.instance.addRecent(url);
                          widget.onResult?.call(MessageType.gif, url);
                        },
                        child: Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: AppTokens.layer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(color: AppTokens.stroke),
                          ),
                          child: NChatRemoteSticker(
                            reference: url,
                            formatHint: 'gif',
                            size: 144,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ImportStickerPack extends StatefulWidget {
  const _ImportStickerPack({required this.service, required this.owner});
  final TelegramStickerService service;
  final String? owner;

  @override
  State<_ImportStickerPack> createState() => _ImportStickerPackState();
}

class _ImportStickerPackState extends State<_ImportStickerPack> {
  final _input = TextEditingController();
  bool _busy = false;
  StickerPackError? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = widget.service.owner == widget.owner
        ? await widget.service.importPack(_input.text)
        : StickerPackError.changedAccount;
    if (!mounted) return;
    if (error == null) {
      if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppTextField(
          controller: _input,
          hint: loc.msgStickerPackHint,
          autofocus: true,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          errorText: switch (_error) {
            null => null,
            StickerPackError.invalidName => loc.msgStickerPackInvalid,
            StickerPackError.unavailable => loc.msgStickerPackDisabled,
            StickerPackError.changedAccount => loc.novaAccessDenied,
            StickerPackError.limit => loc.msgStickerPackLimit(
              TelegramStickerService.freePackLimit,
            ),
            StickerPackError.failed => loc.msgStickerPackFailed,
          },
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton.primary(
          label: loc.msgStickerPackImport,
          loading: _busy,
          expand: true,
          onPressed: _busy ? null : _submit,
        ),
      ],
    );
  }
}

class _StickerPackGrid extends StatefulWidget {
  const _StickerPackGrid({
    super.key,
    required this.catalog,
    required this.telegram,
    required this.onPickSticker,
    required this.onRecentsCleared,
    required this.greetings,
    required this.actions,
  });
  final List<Widget> actions;
  final VoidCallback onRecentsCleared;
  final Widget greetings;
  final TelegramStickerService telegram;

  final StickerCatalogService catalog;
  final ValueChanged<CatalogSticker> onPickSticker;

  @override
  State<_StickerPackGrid> createState() => _StickerPackGridState();
}

class _StickerSection {
  const _StickerSection({
    required this.title,
    required this.stickers,
    this.isRecents = false,
    this.packName,
    this.thumb,
  });

  final String title;
  final List<CatalogSticker> stickers;
  final bool isRecents;
  final String? packName;
  final CatalogSticker? thumb;

  int get cellCount => stickers.length;
}

/// Telegram's sticker panel: an evenly divided grid of bare stickers under
/// plain section titles, with a pack strip on top that follows the scroll.
class _StickerPackGridState extends State<_StickerPackGrid> {
  static const double _minCell = 72;
  static const int _minColumns = 5;
  static const double _sidePad = 6;
  static const double _headerH = kMinInteractiveDimension;
  static const double _sectionGap = 4;
  static const double _tabExtent = 48;

  final _scroll = ScrollController();
  final _tabs = ScrollController();

  int _active = 0;
  bool _jumping = false;
  List<double> _starts = const [];
  CatalogSticker? _preloaded;

  void _preload(_StickerSection section) {
    final first = section.stickers.firstOrNull;
    if (first == null || _preloaded == first) return;
    _preloaded = first;
    final tier = NChatPerformance.tier.value;
    final count = switch (tier) {
      NChatTier.lite => 1,
      NChatTier.balanced => 4,
      NChatTier.high => 8,
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _preloaded != first || !NChatPerformance.active(context)) return;
      for (final item in section.stickers.take(count)) {
        if (item.previewUrl == item.url && !item.previewIsStatic) continue;
        final full = item.previewUrl == item.url;
        final identified = full || item.previewUrl.startsWith('tg:');
        unawaited(NChatRemoteSticker.preload(
          item.previewUrl,
          telegram: widget.telegram,
          assetVersion: item.assetVersion,
          packId: identified ? item.packId : null,
          stickerId: identified ? item.stickerId : null,
          preview: !full,
        ));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncActive);
  }

  @override
  void dispose() {
    _scroll.removeListener(_syncActive);
    _scroll.dispose();
    _tabs.dispose();
    super.dispose();
  }

  List<_StickerSection> _sections(AppLocalizations loc) => [
    if (widget.catalog.recents case final recent when recent.isNotEmpty)
      _StickerSection(
        title: loc.msgStickerRecentlyUsed,
        stickers: recent,
        isRecents: true,
      ),
    for (final pack in widget.telegram.packs)
      _StickerSection(
        title: pack.title,
        packName: pack.name,
        stickers: pack.stickers,
        thumb: pack.stickers.first,
      ),
    for (final pack in widget.catalog.packs)
      _StickerSection(
        title: pack.title,
        stickers: pack.stickers,
        thumb: pack.stickers.isEmpty ? null : pack.stickers.first,
      ),
  ];

  List<double> _layoutStarts(
    List<_StickerSection> sections,
    int columns,
    double cell,
  ) {
    final starts = <double>[];
    var y = 0.0;
    for (final section in sections) {
      starts.add(y);
      final rows = (section.cellCount / columns).ceil();
      y += _headerH + rows * cell + _sectionGap;
    }
    return starts;
  }

  void _syncActive() {
    if (_jumping || _starts.isEmpty || !_scroll.hasClients) return;
    final offset = _scroll.offset + 1;
    var index = 0;
    for (var i = 0; i < _starts.length; i++) {
      if (_starts[i] > offset) break;
      index = i;
    }
    if (index != _active) {
      setState(() => _active = index);
      _revealTab(index);
    }
  }

  void _revealTab(int index) {
    if (!_tabs.hasClients) return;
    final viewport = _tabs.position.viewportDimension;
    final target = (index * _tabExtent) - (viewport - _tabExtent) / 2;
    _moveTo(_tabs, target);
  }

  Future<void> _moveTo(ScrollController controller, double target) async {
    final offset = target.clamp(0.0, controller.position.maxScrollExtent);
    if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(offset);
    } else {
      await controller.animateTo(
        offset,
        duration: NChatTokens.normal,
        curve: AppAnimations.curve,
      );
    }
  }

  Future<void> _jumpTo(int index) async {
    if (index >= _starts.length || !_scroll.hasClients) return;
    setState(() {
      _active = index;
      _jumping = true;
    });
    _revealTab(index);
    await _moveTo(_scroll, _starts[index]);
    if (mounted) _jumping = false;
  }

  Future<void> _remove(AppLocalizations loc, _StickerSection section) async {
    final service = widget.telegram;
    final owner = service.owner;
    final ok = await AppDialog.confirm(
      context,
      title: loc.msgStickerPackRemove(section.title),
      confirmLabel: loc.friendsRemove,
      danger: true,
    );
    if (!ok || !mounted || owner != service.owner) return;
    final error = await service.removePack(section.packName!);
    if (!mounted || service.owner != owner) return;
    if (error != null) AppNotification.error(loc.nchatAccountSaveFailed);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _confirmClearRecents(AppLocalizations loc) async {
    final owner = widget.telegram.owner;
    final ok = await AppDialog.confirm(
      context,
      title: loc.msgStickerClearRecentsTitle,
      confirmLabel: loc.msgStickerClear,
      danger: true,
    );
    if (!ok || !mounted || owner != widget.telegram.owner) return;
    final cleared = await widget.catalog.clearRecents();
    if (!mounted || owner != widget.telegram.owner) return;
    if (!cleared) {
      AppNotification.error(loc.nchatAccountSaveFailed);
      return;
    }
    widget.onRecentsCleared();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final sections = _sections(loc);
    if (sections.isNotEmpty) _preload(sections[_active.clamp(0, sections.length - 1)]);

    return LayoutBuilder(
      builder: (context, box) {
        final gridWidth = box.maxWidth - _sidePad * 2;
        final columns = (gridWidth / _minCell).floor().clamp(_minColumns, 12);
        final cell = gridWidth / columns;
        _starts = _layoutStarts(sections, columns, cell);
        final inline = box.maxHeight < _tabExtent + _headerH + cell;
        if (inline) {
          for (var i = 0; i < _starts.length; i++) {
            _starts[i] += _tabExtent;
          }
        }
        final bar = Row(
          children: [
            Expanded(child: _tabStrip(sections)),
            ...widget.actions,
          ],
        );
        return Column(
          children: [
            if (!inline) bar,
            Expanded(
              child: CustomScrollView(
                controller: _scroll,
                physics: const ClampingScrollPhysics(),
                slivers: [
                  if (inline) SliverToBoxAdapter(child: bar),
                  for (final section in sections) ...[
                    SliverToBoxAdapter(child: _header(loc, section)),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        _sidePad,
                        0,
                        _sidePad,
                        _sectionGap,
                      ),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisExtent: cell,
                        ),
                        delegate: SliverChildBuilderDelegate((context, i) {
                          final sticker = section.stickers[i];
                          return _StickerCell(
                            telegram: widget.telegram,
                            sticker: sticker,
                            size: cell,
                            onTap: () => widget.onPickSticker(sticker),
                          );
                        }, childCount: section.cellCount),
                      ),
                    ),
                  ],
                  SliverToBoxAdapter(child: widget.greetings),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom + 8,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _header(AppLocalizations loc, _StickerSection section) {
    final canClear = section.isRecents && section.stickers.isNotEmpty;
    return SizedBox(
      height: _headerH,
      child: Padding(
        padding: const EdgeInsets.only(left: 14, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                section.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodyStrong.copyWith(
                  fontSize: 14,
                  color: AppTokens.textSub,
                ),
              ),
            ),
            if (section.packName != null)
              IconButton(
                tooltip: loc.nfwdRemove(section.title),
                onPressed: widget.telegram.busy
                    ? null
                    : () => _remove(loc, section),
                icon: AppIcon(
                  AppIcons.delete02,
                  size: AppIconSize.inline,
                  color: AppTokens.textSub,
                ),
              ),
            if (canClear)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: loc.msgStickerClear,
                onPressed: () => _confirmClearRecents(loc),
                icon: AppIcon(
                  AppIcons.cancel01,
                  size: AppIconSize.inline,
                  color: AppTokens.textSub,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tabStrip(List<_StickerSection> sections) {
    return Container(
      height: _tabExtent,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTokens.stroke)),
      ),
      child: ListView.builder(
        controller: _tabs,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemExtent: _tabExtent,
        itemCount: sections.length,
        itemBuilder: (context, i) {
          final section = sections[i];
          final thumb = section.thumb;
          final active = i == _active;
          final Widget glyph;
          if (section.isRecents) {
            glyph = AppIcon(
              AppIcons.clock01,
              size: AppIconSize.nav,
              color: active ? AppTokens.accent : AppTokens.textSub,
            );
          } else if (thumb == null) {
            glyph = AppIcon(
              AppIcons.smile,
              size: AppIconSize.nav,
              color: AppTokens.textSub,
            );
          } else {
            glyph = NChatRemoteSticker(
              telegram: widget.telegram,
              reference: thumb.url,
              thumbnail: thumb.thumbUrl,
              stickerId: thumb.stickerId,
              packId: thumb.packId,
              assetVersion: thumb.assetVersion,
              formatHint: thumb.format,
              size: 30,
              animate: false,
            );
          }
          return Center(
            child: AppPressable(
              onTap: () => _jumpTo(i),
              selected: active,
              semanticsLabel: section.title,
              pressedScale: 0.95,
              color: AppTokens.sheet,
              selectedColor: AppTokens.layerAlt,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              constraints: const BoxConstraints.tightFor(
                width: _tabExtent,
                height: _tabExtent,
              ),
              child: Center(
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: Center(child: glyph),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StickerCell extends StatelessWidget {
  const _StickerCell({
    required this.telegram,
    required this.sticker,
    required this.size,
    required this.onTap,
  });

  final TelegramStickerService telegram;
  final CatalogSticker sticker;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inset = size * 0.07;
    return AppPressable(
      onTap: onTap,
      semanticsLabel: sticker.emoji.isEmpty
          ? AppLocalizations.of(context).msgTabStickers
          : sticker.emoji,
      pressedScale: 0.94,
      color: context.appColors.sheet,
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: EdgeInsets.all(inset),
      child: NChatRemoteSticker(
        telegram: telegram,
        reference: sticker.url,
        thumbnail: sticker.thumbUrl,
        stickerId: sticker.stickerId,
        packId: sticker.packId,
        assetVersion: sticker.assetVersion,
        formatHint: sticker.format,
        size: size - inset * 2,
        animate: false,
      ),
    );
  }
}
