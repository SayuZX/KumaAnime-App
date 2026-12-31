import 'dart:async';

import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaProfileCard;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/nchat/settings/navigation/history.dart';
import 'package:kumaanime/features/nchat/settings/navigation/router.dart';
import 'package:kumaanime/features/nchat/settings/widgets/preference.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

class AndroidNChatSettingsPage extends StatefulWidget {
  const AndroidNChatSettingsPage({
    super.key,
    this.embedded = false,
    this.initialLink,
  });
  final bool embedded;
  final Uri? initialLink;
  @override
  State<AndroidNChatSettingsPage> createState() =>
      _AndroidNChatSettingsPageState();
}

class _AndroidNChatSettingsPageState extends State<AndroidNChatSettingsPage> {
  final _focus = FocusNode();
  final _input = TextEditingController();
  final _updates = hubChanges();
  PackageInfo? _package;
  String? _owner;
  HubCatalog? _index;
  AppLocalizations? _locale;
  bool _search = false;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _owner = SocialService.instance.memberUid;
    _updates.addListener(_invalidate);
    _focus.addListener(_expand);
    unawaited(_metadata());
    if (widget.initialLink != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final destination = _index?.resolve(widget.initialLink!);
        if (destination != null) {
          _open(destination);
        } else {
          AppNotification.warning(AppLocalizations.of(context).ncLinkInvalid);
        }
      });
  }

  Future<void> _metadata() async {
    try {
      _package = await PackageInfo.fromPlatform();
      if (mounted) _invalidate();
    } on Exception {
      // About retries metadata separately. Settings remain usable offline.
    }
  }

  void _invalidate() {
    final owner = SocialService.instance.memberUid;
    if (_owner != owner) {
      _owner = owner;
      _input.clear();
      _focus.unfocus();
      _search = false;
    }
    setState(() => _index = null);
  }

  void _expand() {
    if (_focus.hasFocus && !_search) setState(() => _search = true);
  }

  void _cancel() {
    _input.clear();
    _focus.unfocus();
    setState(() => _search = false);
  }

  Future<void> _open(HubEntry entry) async {
    if (_opening) return;
    _opening = true;
    try {
      await openHubEntry(
        context,
        entry,
        query: _search ? _input.text : '',
        package: _package,
      );
    } finally {
      _opening = false;
      if (mounted) _invalidate();
    }
  }

  Future<void> _clear() async {
    final ok = await SettingsHistory(_owner).store();
    if (!mounted) return;
    if (!ok) AppNotification.warning(AppLocalizations.of(context).nsRecentFailed);
    setState(() {});
  }

  @override
  void dispose() {
    _updates.removeListener(_invalidate);
    _focus.dispose();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (!identical(_locale, l)) {
      _index = null;
      _locale = l;
    }
    final catalog = _index ??= hubCatalog(l, _package);
    final entries = catalog.entries;
    final history = SettingsHistory(_owner);
    final query = _input.text.trim();
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NChatTokens.normal;
    final recent = _search
        ? query.isEmpty
              ? history.read(searches: true)
              : const <String>[]
        : history.read().where(entries.containsKey).take(3).toList();
    final margin = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    const bottom = AppSpacing.xxxl;
    final unread = ChatService.instance.unreadMarks.length;
    final results = _search ? catalog.search(query) : const <HubEntry>[];
    Widget row(HubEntry e) => HubRow(
      title: e.title,
      icon: e.icon,
      detail: e.description(_search ? query : ''),
      query: _search ? query : '',
      attention: e.attention,
      onTap: () => _open(e),
    );
    Widget clearHistory() => AppIconButton(
      icon: AppIcons.eraser,
      tooltip: l.ncClearHistory,
      onPressed: _clear,
    );
    Widget group(String title, List<String> ids, {bool clear = false}) {
      final children = [
        for (final id in ids)
          if (entries[id] case final entry?) row(entry),
      ];
      if (children.isEmpty) return const SizedBox.shrink();
      return HubSection(
        title: title,
        children: children,
        action: clear ? clearHistory() : null,
      );
    }

    return PopScope(
      canPop: !_search,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _search) _cancel();
      },
      child: Scaffold(
        backgroundColor: context.appColors.background,
        appBar: FluentAppBar(
          title: l.ncSettings,
          showBack: !widget.embedded,
          onBack: _search ? _cancel : null,
          actions: [
            if (entries['center'] case final center?)
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AppIconButton(
                    icon: AppIcons.inbox,
                    tooltip: l.ahCenter,
                    onPressed: () => _open(center),
                  ),
                  if (unread > 0)
                    PositionedDirectional(
                      top: -AppSpacing.xs,
                      end: -AppSpacing.xs,
                      child: IgnorePointer(
                        child: Semantics(
                          label: l.ncUnreadCount(unread),
                          excludeSemantics: true,
                          child: FluentBadge(
                            label: unread > 99 ? '99+' : '$unread',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: NChatTokens.maxComposerWidth,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                child: Column(
                  children: [
                    const NChatSettingsSync(),
                    Row(
                      children: [
                        Expanded(
                          child: AppSearchField(
                            controller: _input,
                            compact: true,
                            focusNode: _focus,
                            margin: EdgeInsets.zero,
                            hint: l.settingsSearchHint,
                            debounce: Duration.zero,
                            onChanged: (_) => setState(() => _search = true),
                            onSubmitted: (_) {
                              if (results.isNotEmpty) _open(results.first);
                            },
                          ),
                        ),
                        AppAnimatedSize(
                          duration: duration,
                          alignment: AlignmentDirectional.centerEnd,
                          child: _search
                              ? AppIconButton(
                                  icon: AppIcons.cancel01,
                                  tooltip: l.ncCancel,
                                  onPressed: _cancel,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: duration,
                        child: ListView(
                          key: PageStorageKey((_owner, _search, query.isEmpty)),
                          primary: false,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.only(
                            top: _search && query.isEmpty ? 0 : AppSpacing.sm,
                            bottom: bottom,
                          ),
                          children: [
                            if (!_search) ...[
                              if (entries.containsKey('account'))
                                NovaProfileCard(
                                  child: IdentityHeader(
                                    onProfile: () => _open(entries['account']!),
                                    onEdit: () => _open(entries['edit']!),
                                    onAvatar: () => _open(entries['profile']!),
                                  ),
                                ),
                              if (recent.isNotEmpty)
                                group(l.ahRecent, recent, clear: true),
                              group(l.novaSettingsAccount, [
                                'login',
                                'account',
                                'standing',
                                'moderation',
                                'premium',
                              ]),
                              group(l.novaSettingsPrivacy, [
                                'privacy',
                                'security',
                                'blocked',
                                'devices',
                                'policies',
                              ]),
                              group(l.novaSettingsPreferences, [
                                'appearance',
                                'notifications',
                                'voice',
                                'accessibility',
                                'language',
                              ]),
                              group(l.ncTabChats, [
                                'behavior',
                                'folders',
                                'archive',
                                'clan',
                                'emoji',
                              ]),
                              group(l.ahStorageData, [
                                'storage',
                                'data',
                                'backup',
                              ]),
                              group(l.novaSettingsDevice, [
                                'icon',
                                'advanced',
                                'support',
                                'issues',
                                'logs',
                                'about',
                              ]),
                            ] else if (query.isEmpty) ...[
                              if (recent.isNotEmpty)
                                HubSection(
                                  title: l.friendsRecent,
                                  action: clearHistory(),
                                  children: [
                                    for (final term in recent)
                                      HubRow(
                                        title: term,
                                        icon: AppIcons.clock01,
                                        onTap: () {
                                          setState(
                                            () =>
                                                _input.value = TextEditingValue(
                                                  text: term,
                                                  selection:
                                                      TextSelection.collapsed(
                                                        offset: term.length,
                                                      ),
                                                ),
                                          );
                                          _focus.requestFocus();
                                        },
                                      ),
                                  ],
                                ),
                              group(l.ahSuggested, [
                                'appearance/wallpaper',
                                'privacy',
                                if (entries.containsKey('security/password'))
                                  'security/password'
                                else
                                  'security',
                                'notifications/quietHours',
                                'storage',
                              ]),
                            ] else if (results.isEmpty)
                              Padding(
                                padding: AppSpacing.cardInsetsRoomy,
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    l.settingsSearchEmpty,
                                    style: AppTypography.bodySub,
                                  ),
                                ),
                              )
                            else
                              ...results.map(row),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
