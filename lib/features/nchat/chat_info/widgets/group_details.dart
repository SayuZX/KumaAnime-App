import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/repositories/board_reads.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatViewers.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

import 'info_scaffold.dart';

bool hasSpaceDetails(Conversation room) =>
    room.description.isNotEmpty ||
    room.interests.isNotEmpty ||
    room.ownerId.isNotEmpty ||
    room.createdAt != null ||
    room.verification ||
    room.rules.isNotEmpty ||
    room.welcome.isNotEmpty;

class NovaGroupHeader extends StatelessWidget {
  const NovaGroupHeader({
    super.key,
    required this.room,
    required this.online,
    this.onCall,
    this.onMessage,
  });

  final Conversation room;
  final ValueNotifier<int?> online;
  final VoidCallback? onCall, onMessage;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final accent = spaceColor(room.theme, colors.accent);
    final motion = !NovaProfileMetrics.reduced(context);
    final count = room.participants.length;
    final subscribers = room.subscriberCount < count
        ? count
        : room.subscriberCount;
    final formatter = NumberFormat.decimalPattern(loc.localeName);
    final line = [
      if (!room.isClanChat && !room.isDiscussion)
        context.visibilityLabel(room.visibility),
      room.kind == 'channel'
          ? loc.ncSubscribers(
              NumberFormat.compact(locale: loc.localeName).format(subscribers),
            )
          : loc.ncMemberCount(formatter.format(count)),
    ].join(' · ');
    return NChatInfoHeader(
      room: room,
      onMessage: onMessage,
      actions: [
        if (onCall != null)
          NChatQuickAction(
            icon: AppIcons.headphones,
            label: loc.ntEntryTitle,
            onTap: onCall!,
          ),
      ],
      identity: LayoutBuilder(
        builder: (context, box) {
          final photo = FluentAvatar(
            name: room.name,
            avatar: room.avatar,
            ring: accent,
            size: NovaProfileMetrics.diameter(box.maxWidth),
          );
          return NovaProfileHeader(
            centered: true,
            banner: NovaProfileBanner(
              image: fluentImageProvider(room.banner),
              label: loc.clanBanner,
              accent: accent,
              tint: colors.tint(accent),
              onTap: room.banner.isEmpty
                  ? null
                  : () => NChatImageViewer.open(context, room.banner),
            ),
            avatar: NovaProfileAvatar(
              label: room.name,
              onTap: room.avatar.isEmpty
                  ? null
                  : () => NChatImageViewer.open(context, room.avatar),
              child: motion
                  ? Hero(tag: 'nchat-room:${room.id}', child: photo)
                  : photo,
            ),
            child: Column(
              children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  room.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: colors.typography.title,
                ),
              ),
              if (room.verified) ...[
                const SizedBox(width: AppSpacing.xs),
                const NChatVerifiedBadge(size: 22),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          ValueListenableBuilder<int?>(
            valueListenable: online,
            builder: (_, value, _) => Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              children: [
                Text(
                  line,
                  textAlign: TextAlign.center,
                  style: colors.typography.bodySub,
                ),
                if (value != null &&
                    value > 0 &&
                    value <= count &&
                    room.kind != 'channel')
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: AppSpacing.itemTight / 2,
                        backgroundColor: colors.success,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          loc.ncOnlineCount(formatter.format(value)),
                          style: colors.typography.bodySub,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class GroupDetails extends StatefulWidget {
  const GroupDetails({super.key, required this.room, required this.board});
  final Conversation room;
  final Future<void> Function({bool pinned}) board;

  @override
  State<GroupDetails> createState() => _GroupDetailsState();
}

class _GroupDetailsState extends State<GroupDetails> {
  Conversation get _room => widget.room;
  final _chat = ChatService.instance;
  Stream<NovaPage>? _pins;
  Stream<Map<String, Map<String, String>>>? _owner;
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(GroupDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room.ownerId != _room.ownerId) _owner = null;
    _sync();
  }

  void _sync() {
    if (!NChatPerformance.active(context)) {
      _pins = null;
      _owner = null;
      return;
    }
    if (_room.isDiscussion || _room.lastBoardAt == null) {
      _pins = null;
    } else {
      _pins ??= NovaStore.instance
          .collection('chats')
          .doc(_room.id)
          .collection('board')
          .orderBy('pinnedAt', descending: true)
          .limit(1)
          .snapshots();
    }
    if (_room.ownerId.isNotEmpty && _open)
      _owner ??= _chat.watchMemberCards([_room.ownerId]);
  }

  Widget _preview(Widget title, String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      title,
      const SizedBox(height: AppSpacing.xs),
      Text(
        text.characters.take(96).toString(),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.appColors.typography.bodySub,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final room = _room;
    final owner = room.ownerId;
    final text = [
      if (room.description.isNotEmpty) room.description,
      if (room.interests.isNotEmpty)
        room.interests.map((tag) => '#$tag').join('  '),
    ].join('\n');
    final hasDetails = hasSpaceDetails(room);
    final unseen =
        !_chat.muted.contains(room.id) &&
        BoardReads.unseen(_chat.uid ?? '', room.id, room.lastBoardAt);
    if (!hasDetails && room.isDiscussion) return const SizedBox.shrink();
    return NChatInfoSection(
      children: [
        if (!room.isDiscussion)
          StreamBuilder<NovaPage>(
            stream: _pins,
            builder: (context, snapshot) {
              final first = snapshot.data?.docs.firstOrNull?.data();
              final pin = first?['pinnedAt'] != null;
              final headline = pin
                  ? (first?['title'] ?? '').toString().trim()
                  : '';
              final preview = headline.isNotEmpty
                  ? headline
                  : (first?['body'] ?? '').toString().trim();
              return FluentTile(
                icon: pin ? AppIcons.pin : AppIcons.megaphone01,
                title: pin ? loc.nciPinnedBoard : loc.ncBoard,
                titleBuilder: pin && preview.isNotEmpty
                    ? (title) => _preview(title, preview)
                    : null,
                trailing: unseen
                    ? Text(
                        loc.nciNew,
                        style: colors.typography.caption.copyWith(
                          color: colors.accent,
                        ),
                      )
                    : AppIcon(
                        Directionality.of(context) == TextDirection.rtl
                            ? NovaIcons.chevronLeft
                            : NovaIcons.chevronRight,
                        size: AppIconSize.sm,
                        color: colors.textSub,
                      ),
                onTap: () => widget.board(pinned: pin),
              );
            },
          ),
        if (hasDetails) ...[
          Semantics(
            expanded: _open,
            child: FluentTile(
              icon: AppIcons.informationCircle,
              title: loc.msgProfileAbout,
              titleBuilder: _open || text.isEmpty
                  ? null
                  : (title) => _preview(title, text),
              trailing: AppIcon(
                _open ? AppIcons.arrowUp01 : AppIcons.arrowDown01,
                size: AppIconSize.sm,
                color: colors.textSub,
              ),
              onTap: () => setState(() {
                _open = !_open;
                if (!_open) _owner = null;
                _sync();
              }),
            ),
          ),
          AppAnimatedSize(
            alignment: Alignment.topCenter,
            duration: NChatTokens.reduceMotion || AppAnimations.disabled(context) ||
                    NChatPerformance.watch(context) == NChatTier.lite
                ? Duration.zero
                : NChatTokens.normal,
            child: !_open
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (text.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.screenCompact,
                            0,
                            AppSpacing.screenCompact,
                            AppSpacing.sm,
                          ),
                          child: SelectableText(
                            text,
                            style: colors.typography.body,
                          ),
                        ),
                      if (owner.isNotEmpty)
                        StreamBuilder<Map<String, Map<String, String>>>(
                          key: ValueKey(owner),
                          stream: _owner,
                          builder: (context, snapshot) {
                            final card =
                                snapshot.data?[owner] ?? {'uid': owner};
                            return FluentTile(
                              icon: AppIcons.crown,
                              title: loc.ncOwnerRowLabel,
                              supporting: NovaIdentityName(
                                uid: owner,
                                verified: card['verified'] == 'true',
                                child: Text(
                                  card['nickname'] ?? owner,
                                  style: colors.typography.bodySub,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              trailing: const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
                              onTap: () => AndroidUserProfileSheet.show(
                                context,
                                peerUid: owner,
                                peerInfo: card,
                              ),
                            );
                          },
                        ),
                      if (room.createdAt case final date?)
                        FluentTile(
                          icon: AppIcons.calendar03,
                          title: loc.nciCreated,
                          description: DateFormat.yMMMd(loc.localeName)
                              .format(date.toLocal()),
                        ),
                      for (final (label, value, icon) in [
                        (loc.nciWelcome, room.welcome, AppIcons.bubbleChat),
                        (loc.nciRules, room.rules, AppIcons.file01),
                      ])
                        if (value.isNotEmpty)
                          FluentNavTile(
                            icon: icon,
                            title: label,
                            onTap: () => AppBottomSheet.show<void>(
                              context,
                              title: label,
                              child: SelectableText(
                                value,
                                style: colors.typography.body,
                              ),
                            ),
                          ),
                      if (room.verification)
                        FluentTile(
                          icon: AppIcons.securityCheck,
                          title: loc.nciApproval,
                        ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}
