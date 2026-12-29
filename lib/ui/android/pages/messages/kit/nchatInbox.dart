import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/inbox_filters.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSearchPill.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

enum NChatInboxFilter {
  all,
  unread,
  personal,
  groups,
  favorites,
  contacts,
  channels;

  bool matches(
    Conversation conversation,
    int unreadCount, {
    Set<String> favorites = const {},
  }) => switch (this) {
    all => true,
    unread => unreadCount > 0,
    personal => conversation.kind == 'direct',
    groups => nchatKindFrom(conversation.kind) == NChatKind.group,
    NChatInboxFilter.favorites => favorites.contains(conversation.id),
    contacts => conversation.kind == 'direct',
    channels => conversation.kind == 'channel',
  };

  String label(AppLocalizations loc) => switch (this) {
    all => loc.msgFilterAll,
    unread => loc.msgFilterUnread,
    personal => loc.homePersonal,
    groups => loc.novaInboxGroups,
    favorites => loc.novaInboxFavorites,
    contacts => loc.ncTabContacts,
    channels => loc.novaInboxChannels,
  };
}

String nchatSearchQuery(String raw) {
  final text = raw.trim();
  return text.startsWith('@') ? text.substring(1).trim().toLowerCase() : text;
}

bool nchatMatchesQuery(
  Conversation conversation,
  Map<String, String>? peer,
  String foldedQuery, {
  required String uid,
  required bool showPreview,
}) {
  if (foldedQuery.isEmpty) return true;
  return (peer?['uid'] ?? '').toLowerCase().contains(foldedQuery) ||
      conversation.clanId.toLowerCase().contains(foldedQuery) ||
      (peer?['nickname'] ?? conversation.name).toLowerCase().contains(
        foldedQuery,
      ) ||
      (peer?['username'] ?? conversation.publicSlug).toLowerCase().contains(
        foldedQuery,
      ) ||
      (showPreview &&
          !conversation.clearedFor(uid) &&
          conversation.lastMessageType != 'deleted' &&
          !conversation.lastMessageExpired &&
          nchatStripFormatting(conversation.lastMessage)
              .toLowerCase()
              .contains(foldedQuery));
}

class NChatInboxView extends StatelessWidget {
  const NChatInboxView({
    super.key,
    required this.header,
    required this.scroll,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.selected,
    required this.onSelected,
    required this.onArchive,
    required this.unread,
    required this.slivers,
    this.archived = false,
    this.archivedUnread = 0,
    this.folders = const [],
    this.folderId,
    this.onFolder,
    this.onCancelSelection,
    this.storageKey,
    this.navigation,
    this.activeSection,
    this.searchTrailing,
    this.showFilters = true,
    this.showArchive = true,
    this.liveCounts,
    this.currentCounts,
    this.counts,
    this.hidden = const {},
  }) : assert((liveCounts == null) == (currentCounts == null));

  final Widget header;
  final ScrollController scroll;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final NChatInboxFilter selected;
  final ValueChanged<NChatInboxFilter> onSelected;
  final VoidCallback onArchive;
  final int unread;
  final List<Widget> slivers;
  final bool archived;
  final int archivedUnread;
  final List<NChatFolder> folders;
  final String? folderId;
  final ValueChanged<String>? onFolder;
  final VoidCallback? onCancelSelection;
  final PageStorageKey<String>? storageKey;
  final Widget? navigation;
  final Object? activeSection;
  final Widget? searchTrailing;
  final bool showFilters;
  final bool showArchive;
  final Listenable? liveCounts;
  final ({int unread, int archived}) Function()? currentCounts;
  final Map<String, int> Function()? counts;
  final Set<String> hidden;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final selecting = onCancelSelection != null;
    void reset() {
      focusNode.unfocus();
      if (liveCounts == null && scroll.hasClients && scroll.offset != 0)
        scroll.jumpTo(0);
    }

    Widget counts(Widget Function(int unread, int archived) builder) {
      if (liveCounts == null) return builder(unread, archivedUnread);
      return ListenableBuilder(
        listenable: liveCounts!,
        builder: (_, _) {
          final value = currentCounts!();
          return builder(value.unread, value.archived);
        },
      );
    }

    Widget filters() => counts(
      (count, _) => InboxFilters(
        selected: selected,
        unread: count,
        counts: this.counts?.call() ?? const {},
        hidden: hidden,
        onSelected: (filter) {
          reset();
          onSelected(filter);
        },
        folders: folders,
        folderId: folderId,
        onFolder: onFolder == null
            ? null
            : (id) {
                reset();
                onFolder!(id);
              },
      ),
    );
    final controls = [
      if (navigation != null) navigation!,
      if (showFilters && !selecting && !archived) filters(),
    ];
    void find() {
      controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: controller.text.length,
      );
      focusNode.requestFocus();
    }

    void escape() {
      if (selecting) {
        onCancelSelection!();
      } else if (controller.text.isNotEmpty) {
        controller.clear();
        onChanged('');
      } else {
        focusNode.unfocus();
      }
    }

    return CallbackShortcuts(
      bindings: {
        if (!selecting) ...{
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): find,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true): find,
        },
        const SingleActivator(LogicalKeyboardKey.escape): escape,
      },
      child: Focus(
        autofocus: TickerMode.valuesOf(context).enabled,
        skipTraversal: true,
        child: LayoutBuilder(
          builder: (context, bounds) {
            // Keep the field mounted for shortcuts, even in a long inbox. In
            // landscape the keyboard can leave room for only the field and a row.
            final scale = MediaQuery.textScalerOf(context);
            final short =
                bounds.maxHeight <
                    (170 +
                        scale.scale(48) +
                        (navigation != null && showFilters
                            ? scale.scale(48)
                            : 0)) &&
                !selecting;
            return Column(
              children: [
                if (!short)
                  AnimatedSwitcher(
                    duration:
                        NChatTokens.reduceMotion ||
                            MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : NChatTokens.normal,
                    child: KeyedSubtree(
                      key: ValueKey((selecting, archived)),
                      child: header,
                    ),
                  ),
                if (!selecting)
                  Padding(
                    key: const ValueKey('search'),
                    padding: EdgeInsetsDirectional.only(
                      start: AppSpacing.md,
                      end: archived || searchTrailing == null
                          ? AppSpacing.md
                          : AppSpacing.xs,
                    ),
                    child: ListenableBuilder(
                      listenable: focusNode,
                      builder: (context, _) {
                        final duration =
                            NChatTokens.reduceMotion ||
                                MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : NChatTokens.normal;
                        return AnimatedPadding(
                          duration: duration,
                          curve: AppAnimations.curve,
                          padding: EdgeInsetsDirectional.only(
                            start: focusNode.hasFocus ? 0 : AppSpacing.xs,
                            end:
                                !focusNode.hasFocus &&
                                    (archived || searchTrailing == null)
                                ? AppSpacing.xs
                                : 0,
                          ),
                          child: NChatSearchPill(
                            controller: controller,
                            focusNode: focusNode,
                            hint: archived
                                ? loc.ncSearchChats
                                : loc.ncSearchTitle,
                            onChanged: onChanged,
                            trailing: archived ? null : searchTrailing,
                          ),
                        );
                      },
                    ),
                  ),
                if (!selecting && !archived && !short) ...controls,
                Expanded(
                  key: const ValueKey('results'),
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    behavior: HitTestBehavior.translucent,
                    onTap: focusNode.unfocus,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(activeSection),
                      tween: Tween(
                        begin: activeSection == null ? 1.0 : .65,
                        end: 1.0,
                      ),
                      duration:
                          activeSection == null ||
                              MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : NChatTokens.fast,
                      curve: AppAnimations.enter,
                      builder: (_, opacity, child) =>
                          Opacity(opacity: opacity, child: child),
                      child: CustomScrollView(
                        key: storageKey,
                        controller: scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          if (short)
                            SliverToBoxAdapter(
                              child: ListenableBuilder(
                                listenable: focusNode,
                                child: Column(
                                  children: [
                                    header,
                                    if (!archived) ...controls,
                                  ],
                                ),
                                builder: (_, child) => focusNode.hasFocus
                                    ? const SizedBox.shrink()
                                    : child!,
                              ),
                            ),
                          if (showArchive &&
                              !archived &&
                              !selecting &&
                              selected == NChatInboxFilter.all &&
                              folderId == null)
                            SliverToBoxAdapter(
                              child: ValueListenableBuilder<TextEditingValue>(
                                valueListenable: controller,
                                child: counts(
                                  (_, count) => InboxArchiveLink(
                                    onTap: () {
                                      focusNode.unfocus();
                                      onArchive();
                                    },
                                    unread: count,
                                  ),
                                ),
                                builder: (_, value, child) =>
                                    value.text.trim().isEmpty
                                    ? child!
                                    : const SizedBox.shrink(),
                              ),
                            ),
                          ...slivers,
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class NChatInboxSkeleton extends StatelessWidget {
  const NChatInboxSkeleton({super.key, this.rows = 6});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final look = NChatLook.of(context);
    final avatar =
        (AppSpacing.touchTarget * look.avatarSize / NChatTokens.avatarSize)
            .clamp(36.0, 64.0);
    final scale = MediaQuery.textScalerOf(context);
    final type = context.appColors.typography;
    final title = scale.scale(type.subtitle.fontSize!);
    final body = scale.scale(type.body.fontSize!);
    final caption = scale.scale(type.caption.fontSize!);
    final compact = body >= 20 || MediaQuery.sizeOf(context).width < 312;
    return Semantics(
      label: AppLocalizations.of(context).nchatLoading,
      excludeSemantics: true,
      child: KumaShimmer(
        enabled:
            !NChatTokens.reduceMotion &&
            !MediaQuery.disableAnimationsOf(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < rows; i++)
                Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: AppSpacing.md + look.listDensity * AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      ShimmerCircle(size: avatar, alpha: 1),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: FractionallySizedBox(
                                    alignment: AlignmentDirectional.centerStart,
                                    widthFactor: i.isEven ? 0.52 : 0.68,
                                    child: ShimmerBox(height: title, alpha: 1),
                                  ),
                                ),
                                if (!compact)
                                  ShimmerBox(
                                    height: caption,
                                    width: AppSpacing.touchTarget,
                                    alpha: 1,
                                  ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            FractionallySizedBox(
                              alignment: AlignmentDirectional.centerStart,
                              widthFactor: i.isEven ? 0.78 : 0.6,
                              child: ShimmerBox(height: body, alpha: 1),
                            ),
                            if (compact) ...[
                              const SizedBox(height: AppSpacing.sm),
                              ShimmerBox(
                                height: caption,
                                width: AppSpacing.touchTarget,
                                alpha: 1,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
