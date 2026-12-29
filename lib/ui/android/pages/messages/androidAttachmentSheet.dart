import 'package:cached_network_image/cached_network_image.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/messages/gifService.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/messages/stickerService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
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
  });
  final void Function(MessageType type, String url)? onResult;
  final ValueChanged<String> onEmojiPicked;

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
  bool _packsRequested = false;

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
    TelegramStickerService.instance.load().then((_) {
      if (mounted) setState(() {});
    });
    TelegramStickerService.instance.refreshPlan().then((_) {
      if (mounted) setState(() {});
    });
    _loadCatalog();
  }

  Future<void> _loadCatalog({bool force = false}) async {
    if (mounted) setState(() {});
    await StickerCatalogService.instance.load(force: force);
    if (mounted) setState(() {});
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
              Expanded(child: widget.onResult == null ? _stickerTab(loc) : _activeTab(loc)),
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

  Widget _packTab(AppLocalizations loc) {
    final catalog = StickerCatalogService.instance;

    if (catalog.loading && !catalog.loaded) {
      return Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: AppLoading(color: AppTokens.textSub),
        ),
      );
    }

    final packs = catalog.packs;
    if (packs.isEmpty && catalog.recents.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                catalog.error == null
                    ? loc.msgStickerPackEmpty
                    : loc.msgStickerPackFailed,
                textAlign: TextAlign.center,
                style: AppTypography.bodySub,
              ),
              const SizedBox(height: AppSpacing.md),
              AppButton.secondary(
                label: loc.retry,
                icon: AppIcons.refresh,
                onPressed: () => _loadCatalog(force: true),
              ),
            ],
          ),
        ),
      );
    }

    return _StickerPackGrid(
      catalog: catalog,
      onPickSticker: (sticker) {
        StickerCatalogService.instance.addRecent(sticker);
        widget.onResult?.call(MessageType.sticker, sticker.url);
      },
    );
  }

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
                          child: CachedNetworkImage(
                            imageUrl: url,
                            fit: BoxFit.cover,
                            placeholder: (context, url) => const Center(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: AppLoading(),
                              ),
                            ),
                            errorWidget: (context, url, error) => AppIcon(
                              AppIcons.gif01,
                              color: AppTokens.textSub,
                            ),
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

class _StickerPackGrid extends StatefulWidget {
  const _StickerPackGrid({required this.catalog, required this.onPickSticker});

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
    this.thumb,
  });

  final String title;
  final List<CatalogSticker> stickers;
  final bool isRecents;
  final CatalogSticker? thumb;

  int get cellCount => stickers.length + (isRecents ? 1 : 0);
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
    _StickerSection(
      title: loc.msgStickerRecentlyUsed,
      stickers: widget.catalog.recents,
      isRecents: true,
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
      if (_starts[i] <= offset) index = i;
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

  void _openCreate() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TelegramStickerCreatePage()),
    );
  }

  Future<void> _confirmClearRecents(AppLocalizations loc) async {
    final ok = await AppDialog.confirm(
      context,
      title: loc.msgStickerClearRecentsTitle,
      confirmLabel: loc.msgStickerClear,
      danger: true,
    );
    if (!ok) return;
    await widget.catalog.clearRecents();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final sections = _sections(loc);

    return LayoutBuilder(
      builder: (context, box) {
        final gridWidth = box.maxWidth - _sidePad * 2;
        final columns = (gridWidth / _minCell).floor().clamp(_minColumns, 12);
        final cell = gridWidth / columns;
        _starts = _layoutStarts(sections, columns, cell);

        return Column(
          children: [
            _tabStrip(sections),
            Expanded(
              child: CustomScrollView(
                controller: _scroll,
                physics: const ClampingScrollPhysics(),
                slivers: [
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
                          if (section.isRecents && i == 0) {
                            return _CreateStickerCell(
                              label: loc.msgStickerCreatePack,
                              onTap: _openCreate,
                            );
                          }
                          final sticker =
                              section.stickers[section.isRecents ? i - 1 : i];
                          return _StickerCell(
                            sticker: sticker,
                            size: cell,
                            onTap: () => widget.onPickSticker(sticker),
                          );
                        }, childCount: section.cellCount),
                      ),
                    ),
                  ],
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
              reference: thumb.previewUrl,
              formatHint: thumb.previewIsStatic ? 'static' : thumb.format,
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
    required this.sticker,
    required this.size,
    required this.onTap,
  });

  final CatalogSticker sticker;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inset = size * 0.07;
    return AppPressable(
      onTap: onTap,
      pressedScale: 0.94,
      color: context.appColors.sheet,
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: EdgeInsets.all(inset),
      child: NChatRemoteSticker(
        reference: sticker.previewUrl,
        formatHint: sticker.previewIsStatic ? 'static' : sticker.format,
        size: size - inset * 2,
        animate: false,
      ),
    );
  }
}

class _CreateStickerCell extends StatelessWidget {
  const _CreateStickerCell({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Material(
        color: palette.layer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AppIcon(
                      AppIcons.smile,
                      size: AppIconSize.lg,
                      color: palette.textSub,
                    ),
                    Positioned(
                      right: -5,
                      top: -5,
                      child: Container(
                        width: 14,
                        height: 14,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.layer,
                          shape: BoxShape.circle,
                        ),
                        child: AppIcon(
                          AppIcons.add01,
                          size: AppIconSize.tiny,
                          color: palette.textSub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: palette.typography.caption.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
