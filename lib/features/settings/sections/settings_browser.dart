import 'dart:io';

import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/controllers/settings_navigation.dart';
import 'package:kumaanime/features/settings/controllers/settings_search.dart';
import 'package:kumaanime/features/settings/sections/language.dart';
import 'package:kumaanime/features/settings/sections/settings_identity.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/settingsRegistry.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The Android shell supplies its own toolbar. Desktop keeps the same list
/// alongside the selected detail pane, even when a search hides its row.
class SettingsBrowser extends StatefulWidget {
  const SettingsBrowser({super.key, this.android = false, this.toolbar});
  final bool android;
  final Widget? toolbar;

  @override
  State<SettingsBrowser> createState() => _SettingsBrowserState();
}

class _SettingsBrowserState extends State<SettingsBrowser>
    with AutomaticKeepAliveClientMixin {
  final _query = ValueNotifier('');
  final _search = TextEditingController();
  final _selection = ValueNotifier(SettingsTarget.account);
  final _collapsed = <SettingsTarget>{};
  (AppLocalizations, SettingsAccess, bool, bool)? _catalogKey;
  late SettingsSearch _catalog;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _query.dispose();
    _search.dispose();
    _selection.dispose();
    super.dispose();
  }

  void _open(SettingsTarget target, bool split) {
    FocusScope.of(context).unfocus();
    if (split && !target.opensPage) {
      _selection.value = target;
    } else {
      openSettingsTarget(context, target, android: widget.android);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l = AppLocalizations.of(context);
    final access = context.select<AuthProvider?, SettingsAccess>((auth) {
      if (auth == null)
        return widget.android
            ? SettingsAccess.unavailable
            : SettingsAccess.local;
      if (auth.isRestoring) return SettingsAccess.restoring;
      return auth.isAnonymous ? SettingsAccess.guest : SettingsAccess.member;
    });
    return SafeArea(
      top: false,
      bottom: false,
      child: ValueListenableBuilder<SubscriptionAccessState>(
        valueListenable: SubscriptionAccess.instance.state,
        builder: (context, billing, _) {
          final key = (l, access, widget.android, billing.visible);
          if (_catalogKey != key) {
            _catalogKey = key;
            _catalog = SettingsSearch(
              locale: l,
              access: access,
              android: widget.android,
              subscription: billing.visible,
            );
          }
          return LayoutBuilder(
            builder: (context, box) {
              final desktop =
                  !widget.android &&
                  (Platform.isMacOS || Platform.isLinux || Platform.isWindows);
              final split =
                  desktop &&
                  box.maxWidth >= 840 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 24;
              final list = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.toolbar != null) widget.toolbar!,
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 752),
                        child: Column(
                          children: [
                            AppSearchField(
                              compact: true,
                              controller: _search,
                              hint: l.settingsSearchHint,
                              margin: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.sm,
                              ),
                              debounce: Duration.zero,
                              onChanged: (value) => _query.value = value.trim(),
                            ),
                            Expanded(
                              child: ValueListenableBuilder<String>(
                                valueListenable: _query,
                                builder: (context, query, _) =>
                                    _list(context, l, query, access, split),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
              if (!split) return list;
              return Row(
                children: [
                  SizedBox(
                    width: box.maxWidth >= 1100 ? 352 : 304,
                    child: list,
                  ),
                  VerticalDivider(width: 1, color: context.appColors.hairline),
                  Expanded(
                    child: ValueListenableBuilder<SettingsTarget>(
                      valueListenable: _selection,
                      builder: (context, selected, _) {
                        final target = _selected(selected, access);
                        return AppSwap(
                          child: Column(
                            key: ValueKey(target),
                            children: [
                              FluentAppBar(
                                title: _catalog.entry(target).title,
                                showBack: false,
                              ),
                              Expanded(
                                child: settingsDetailPage(
                                  target,
                                  android: false,
                                  embedded: true,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  SettingsTarget _selected(SettingsTarget selected, SettingsAccess access) {
    if (selected == SettingsTarget.account &&
        access != SettingsAccess.member &&
        access != SettingsAccess.local) {
      return SettingsTarget.notifications;
    }
    return selected;
  }

  Widget _list(
    BuildContext context,
    AppLocalizations l,
    String query,
    SettingsAccess access,
    bool split,
  ) {
    final groups = _catalog.results(query);
    final waiting =
        query.isEmpty &&
        (access == SettingsAccess.restoring ||
            access == SettingsAccess.unavailable);
    if (groups.isEmpty) {
      return Semantics(
        liveRegion: true,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.xxxl),
          children: [
            Text(
              l.settingsSearchEmpty,
              textAlign: TextAlign.center,
              style: context.appColors.typography.bodySub,
            ),
          ],
        ),
      );
    }
    final headerCount = waiting ? 1 : 0;
    return ListView.builder(
      key: query.isEmpty
          ? const PageStorageKey('nova-settings')
          : ValueKey(query),
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        MediaQuery.paddingOf(context).bottom + (split ? AppSpacing.xxxl : 96),
      ),
      itemCount: groups.length + headerCount,
      itemBuilder: (context, index) {
        if (index < headerCount) {
          return SettingsRows(
            margin: EdgeInsets.zero,
            children: [
              SettingsRow(
                icon: AppIcons.userCircle,
                profile: true,
                tone: context.appColors.textSub,
                title: access == SettingsAccess.restoring
                    ? l.ncCheckingEllipsis
                    : l.accountGuest,
                detail: access == SettingsAccess.restoring
                    ? null
                    : l.accountLocal,
              ),
            ],
          );
        }
        final group = groups[index - headerCount];
        final first = group.entries.first.target;
        final guest = first == SettingsTarget.login;
        final rows = [
          for (final entry in group.entries)
            _row(entry, access, split, query.isNotEmpty),
        ];
        final body = SettingsRows(
          margin: EdgeInsets.zero,
          indent: first == SettingsTarget.account ? 68 : 52,
          children: rows,
        );
        if (guest) return body;
        if (query.isNotEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FluentOverline(
                group.title,
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
              ),
              body,
            ],
          );
        }
        return _Section(
          key: ValueKey(first),
          title: group.title,
          collapsed: _collapsed,
          id: first,
          child: body,
        );
      },
    );
  }

  Widget _row(
    SettingsEntry entry,
    SettingsAccess access,
    bool split,
    bool searching,
  ) {
    final target = entry.target;
    void open() => _open(target, split);
    Widget row(bool selected) {
      if (target == SettingsTarget.account && !searching) {
        return SettingsIdentity(onTap: open, selected: selected);
      }
      return _EntryRow(
        entry: entry,
        selected: selected,
        onTap: open,
        compact: split && !searching,
      );
    }

    if (!split) return row(false);
    return ValueListenableBuilder<SettingsTarget>(
      valueListenable: _selection,
      builder: (context, current, _) =>
          row(_selected(current, access) == target),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.selected,
    required this.onTap,
    required this.compact,
  });
  final SettingsEntry entry;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final login = entry.target == SettingsTarget.login;
    String? detail = !compact || login ? entry.description : null;
    if (entry.target == SettingsTarget.language) {
      detail =
          LanguageSettings.languages[Localizations.localeOf(context)
              .languageCode];
    }
    return SettingsRow(
      title: entry.title,
      detail: detail,
      selected: selected,
      icon: entry.icon,
      profile: login,
      tone: entry.tone(colors),
      trailing: compact && entry.target.opensPage
          ? AppIcon(AppIcons.arrowUpRight01, size: 18, color: colors.textSub)
          : null,
      onTap: onTap,
    );
  }
}

class _Section extends StatefulWidget {
  const _Section({
    super.key,
    required this.title,
    required this.id,
    required this.collapsed,
    required this.child,
  });
  final String title;
  final SettingsTarget id;
  final Set<SettingsTarget> collapsed;
  final Widget child;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final open = !widget.collapsed.contains(widget.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          expanded: open,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: () => setState(() {
              if (open) {
                widget.collapsed.add(widget.id);
              } else {
                widget.collapsed.remove(widget.id);
              }
            }),
            child: Container(
              padding: const EdgeInsetsDirectional.only(
                start: AppSpacing.xs,
                end: AppSpacing.md,
              ),
              constraints: const BoxConstraints(
                minHeight: AppSpacing.touchTarget,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: colors.typography.bodyStrong.copyWith(
                        color: colors.textSub,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  AnimatedRotation(
                    turns: open ? .25 : 0,
                    curve: NovaMotion.spring,
                    duration: AppAnimations.disabled(context)
                        ? Duration.zero
                        : NovaMotion.settle,
                    child: AppIcon(
                      AppIcons.arrowRight01,
                      size: 18,
                      color: colors.textSub,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (AppAnimations.disabled(context))
          open ? widget.child : const SizedBox.shrink()
        else
          AnimatedCrossFade(
            alignment: Alignment.topCenter,
            duration: AppAnimations.normal,
            sizeCurve: AppAnimations.curve,
            firstCurve: AppAnimations.curve,
            secondCurve: AppAnimations.curve,
            crossFadeState: open
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            firstChild: widget.child,
            secondChild: const SizedBox(width: double.infinity),
          ),
      ],
    );
  }
}
