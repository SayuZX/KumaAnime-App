import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatEmojiPickerSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import '../controllers/settings.dart';
import '../widgets/preference.dart';
import 'appearance_config.dart';
import 'appearance_draft.dart';
import 'appearance_look.dart';
import 'appearance_preview.dart';
import 'bubble_editor.dart';
import 'editor_controls.dart';
import 'selection_sheets.dart';
import 'theme_library.dart';
import 'wallpaper_editor.dart';

class NChatAppearancePage extends StatefulWidget {
  const NChatAppearancePage({
    super.key,
    this.room,
    this.initialTab = 'appearance',
  });
  final String? room;
  final String initialTab;

  @override
  State<NChatAppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<NChatAppearancePage>
    with SingleTickerProviderStateMixin {
  static const _sections = ['appearance', 'wallpaper', 'bubbles', 'library'];
  final _hero = Object();
  late final _draft = AppearanceDraft(widget.room);
  late final _tabs = TabController(
    length: _sections.length,
    vsync: this,
    initialIndex: math.max(0, _sections.indexOf(widget.initialTab)),
    animationDuration: NChatTokens.normal,
  );
  bool _dark = false;
  bool _inbox = false;
  bool _busy = false;
  bool _exiting = false;
  String get _tab => _sections[_tabs.index];
  bool? get _forcedDark =>
      _tab == 'wallpaper' && _draft.separate ? _dark : null;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_changeTab);
  }

  void _changeTab() => setState(() {});

  @override
  void dispose() {
    _tabs.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _close() {
    setState(() => _exiting = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _discard() async {
    if (_busy || _exiting) return;
    final loc = AppLocalizations.of(context);
    if (await AppDialog.confirm(
          context,
          title: loc.naDiscardTitle,
          confirmLabel: loc.naDiscard,
          danger: true,
        ) &&
        mounted) {
      _close();
    }
  }

  Future<void> _reset(String title, Iterable<String> keys) async {
    if (!await AppDialog.confirm(
          context,
          title: title,
          body: AppLocalizations.of(context).naResetHint,
          confirmLabel: AppLocalizations.of(context).naReset,
          danger: true,
        ) ||
        !mounted)
      return;
    _draft.reset(keys);
    if (keys.contains('separate')) _dark = false;
  }

  Future<void> _write(
    Future<bool> Function() operation, {
    bool close = false,
  }) async {
    if (_busy) return;
    final loc = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final saved = await operation();
      if (!mounted || !_draft.ownerMatches) return;
      if (saved) {
        if (NChatSettings.instance.syncing) {
          AppNotification.info(loc.nsOfflinePending);
        } else {
          AppNotification.success(loc.naSaved);
        }
        if (close) _close();
      } else {
        final error = NChatSettings.instance.syncError;
        final fallback = close ? loc.naSaveFailed : loc.naPartial;
        AppNotification.error(error == null ? fallback : novaErrorText(loc, error, fallback: fallback));
      }
    } on FileSystemException {
      AppNotification.error(loc.naPhotoError);
    } on PlatformException {
      AppNotification.error(loc.naSaveFailed);
    } on FormatException {
      AppNotification.error(loc.naInvalidTheme);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply(bool all) async {
    final loc = AppLocalizations.of(context);
    final Set<String>? ids;
    if (all) {
      if (!await AppDialog.confirm(
        context,
        title: loc.naAll,
        body: loc.naAllHint,
        confirmLabel: loc.naApply,
      ))
        return;
      ids = NChatSettings.instance.rooms.toSet();
    } else {
      ids = await AppBottomSheet.show<Set<String>>(
        context,
        title: loc.naSelected,
        scrollable: false,
        child: const WallpaperRecipients(),
      );
    }
    if (!mounted || ids == null) return;
    final recipients = ids;
    await _write(() => _draft.applyWallpaper(recipients, all: all));
  }

  Widget _preview(NChatLook look, {bool expanded = false}) {
    final preview = NChatAppearancePreview(
      values: _draft.values,
      dark: _forcedDark,
      expanded: expanded,
      gallery: _draft.image(look.darkPaper),
      inbox: !expanded && _inbox && _tab == 'appearance',
      onOpenConversation: () => setState(() => _inbox = false),
    );
    return look.animationIntensity == 0
        ? preview
        : Hero(
            tag: _hero,
            child: Material(child: preview),
          );
  }

  void _enlarge(NChatLook look) {
    final loc = AppLocalizations.of(context);
    final preview = _preview(look, expanded: true);
    NChatRoutes.push<void>(
      context,
      Scaffold(
        appBar: NChatSettingsBar(title: loc.naPreview, showSave: false),
        body: SafeArea(child: SizedBox.expand(child: preview)),
      ),
    );
  }

  Widget _appearance(BuildContext context, NChatLook look) {
    final controls = EditorControls(context, _draft);
    final loc = controls.loc;
    final density = {-1: loc.naCompact, 0: loc.naNormal, 1: loc.naRoomy};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        controls.group(loc.naTheme, [
          controls.choice('mode', loc.naMode, {
            'app': loc.naApp,
            'system': loc.naSystem,
            'light': loc.naLight,
            'dark': loc.naDark,
            'amoled': loc.naAmoled,
            'custom': loc.naCustom,
          }),
          controls.toggle('dynamicAccent', loc.naDynamicAccent),
          controls.color('accent', loc.naAccent, look.accent),
          controls.color('background', loc.naBackground, look.background),
        ]),
        controls.group(loc.naLayout, [
          if (widget.room == null)
            NChatSettingsRow(
              icon: _inbox ? AppIcons.bubbleChat : AppIcons.listView,
              label: _inbox ? loc.naPreview : loc.naInboxPreview,
              onTap: () => setState(() => _inbox = !_inbox),
            ),
          if (widget.room == null)
            controls.choice('density', loc.naListDensity, density),
          controls.choice('messageDensity', loc.naMessageDensity, density),
          controls.slider(
            'fontSize',
            loc.naFontSize,
            inherited: NChatTokens.messageFontSize,
          ),
          controls.choice('font', loc.naFont, {
            for (final font in AppearanceConfig.options['font']!)
              font: font.isEmpty ? loc.naApp : font,
          }),
          controls.slider('avatar', loc.naAvatar),
          if (widget.room == null) ...[
            controls.choice('navigation', loc.naNavigation, {
              'standard': loc.naNormal,
              'compact': loc.naCompact,
              'labeled': loc.naLabeled,
            }),
            controls.choice('icons', loc.naIcons, {
              'outlined': loc.naOutline,
              'filled': loc.naFilled,
              'active': loc.naActive,
            }),
          ],
          controls.slider('intensity', loc.naIntensity, percent: true),
          if (widget.room != null)
            Row(
              children: [
                Expanded(
                  child: NChatSettingsRow(
                    label: loc.naShortcut,
                    value: _draft.get('quickReaction'),
                    onTap: () async {
                      final emoji = await NChatEmojiPickerSheet.show(context);
                      if (mounted && emoji != null)
                        _draft.change('quickReaction', emoji);
                    },
                  ),
                ),
                controls.reset('quickReaction', loc.naShortcut),
              ],
            ),
        ]),
        if (widget.room == null)
          controls.group(loc.naSeasonal, [
            NovaDecorationSettings(draft: _draft),
          ]),
        controls.group(loc.naReset, [
          NChatSettingsRow(
            icon: AppIcons.refresh,
            label: loc.naResetAll,
            destructive: true,
            onTap: () => _reset(loc.naResetAll, {
              ...AppearanceConfig.keys,
              ...AppearanceConfig.localKeys,
              if (widget.room == null) ...AppearanceConfig.seasonalKeys,
              if (widget.room != null) 'quickReaction',
            }),
          ),
        ]),
      ],
    );
  }

  Widget _body(BuildContext context) {
    final look = NChatLook.of(context);
    final loc = AppLocalizations.of(context);
    final editor = switch (_tab) {
      'wallpaper' => WallpaperEditor(
        draft: _draft,
        dark: _dark && _draft.separate,
        onDark: (v) => setState(() => _dark = v),
        onApply: _apply,
        onReset: () => _reset(loc.naResetWallpaper, AppearanceConfig.wallKeys),
      ),
      'bubbles' => BubbleEditor(
        draft: _draft,
        onReset: () => _reset(loc.naResetBubbles, AppearanceConfig.bubbleKeys),
      ),
      'library' => ThemeLibraryEditor(
        draft: _draft,
        onLoad: () => _tabs.animateTo(0, duration: look.duration),
      ),
      _ => _appearance(context, look),
    };
    final controls = ListView(
      primary: false,
      key: PageStorageKey(_tab),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      children: [
        const NChatSettingsSync(),
        if (look.simple ||
            look.highContrast ||
            look.opaque ||
            look.noBlur ||
            look.reduceMotion)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              loc.naAccessibility,
              style: context.appColors.typography.bodySub,
            ),
          ),
        editor,
      ],
    );
    final tabs = TabBar(
      controller: _tabs,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      tabs: [
        for (final title in [
          loc.naTheme,
          loc.naWallpaper,
          loc.naBubbles,
          loc.naLibrary,
        ])
          Tab(text: title),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 660;
        final previewHeight = math.min(
          NChatTokens.previewHeight,
          bounds.maxHeight * .36,
        );
        final preview = SizedBox(
          height: wide ? null : previewHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _preview(look),
              if (!_inbox || _tab != 'appearance')
                Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: IconButton.filledTonal(
                    tooltip: loc.naPreview,
                    icon: const AppIcon(AppIcons.arrowUpRight01),
                    onPressed: () => _enlarge(look),
                  ),
                ),
            ],
          ),
        );
        if (wide)
          return Row(
            children: [
              Expanded(child: preview),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  children: [
                    tabs,
                    Expanded(child: controls),
                  ],
                ),
              ),
            ],
          );
        return Column(
          children: [
            preview,
            tabs,
            Expanded(child: controls),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _draft,
      builder: (context, _) => PopScope(
        canPop: _exiting || (!_busy && !_draft.dirty),
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _discard();
        },
        child: Scaffold(
          appBar: NChatSettingsBar(
            title: widget.room == null
                ? loc.naAppearance
                : loc.naChatAppearance,
            busy: _busy,
            onSave: _draft.dirty
                ? () => _write(_draft.save, close: true)
                : null,
          ),
          body: SafeArea(
            child: AbsorbPointer(
              absorbing: _busy,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: NChatTokens.maxBubbleWidth * 2,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.gutter(
                        MediaQuery.sizeOf(context).width,
                      ),
                    ),
                    child: NChatAppearanceScope(
                      preview: _draft.values,
                      previewDark: _forcedDark,
                      themeContent: false,
                      child: Builder(builder: _body),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
