part of 'together_stage.dart';

class _WatchParticipants extends StatefulWidget {
  const _WatchParticipants({
    required this.call,
    required this.avatars,
    required this.large,
    required this.top,
    required this.toggleSize,
    required this.hide,
    required this.participants,
  });
  final RoomCall call;
  final Map<String, String> avatars;
  final bool large;
  final double top;
  final VoidCallback toggleSize, hide, participants;

  @override
  State<_WatchParticipants> createState() => _WatchParticipantsState();
}

class _WatchParticipantsState extends State<_WatchParticipants> {
  Offset? _offset;
  int _first = 0;
  int? _pinned;

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final l = AppLocalizations.of(context);
    final members = [
      ...call.members,
      (
        uid: call.signal.repository.owner,
        feed: call.signal.feed ?? 0,
        name: l.grMe,
        mic: call.mic,
        camera: call.camera,
        speaking: call.speaking,
        presence: call.presence,
        sharing: call.sharing,
        sharePaused: call.sharePaused,
        shareQuality: call.shareQuality,
        deafened: call.deafened,
      ),
    ];
    final pinned = members.where((m) => m.feed == _pinned).firstOrNull;
    if (pinned != null) {
      members.remove(pinned);
      members.insert(0, pinned);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth, height = box.maxHeight;
        final available = height * .43 - widget.top;
        if (available < 48 || width < 164) {
          call.visibleFeeds = const [];
          return const SizedBox.shrink();
        }
        final tileHeight = math.min(widget.large ? 124.0 : 74.0, available);
        final tileWidth = math.min(width - 112, widget.large ? 158.0 : 88.0);
        final count = math.min(
          members.length,
          ((width * .78 - 96) / (tileWidth + 4)).floor().clamp(1, 3),
        );
        final start = math.min(_first, members.length - count);
        final shown = members.skip(start).take(count).toList(growable: false);
        call.visibleFeeds = [
          for (final m in shown)
            if (m.uid != call.signal.repository.owner) m.feed,
        ];
        final totalWidth = count * (tileWidth + 4) + 96;
        final right = math.max(0.0, width - totalWidth - 8);
        final pos = Offset(
          (_offset?.dx ?? right).clamp(0.0, right),
          (_offset?.dy ?? widget.top).clamp(
            widget.top,
            math.max(widget.top, height * .43 - tileHeight),
          ),
        );
        return Stack(
          children: [
            Positioned(
              left: pos.dx,
              top: pos.dy,
              width: totalWidth,
              height: tileHeight,
              child: GestureDetector(
                onPanUpdate: (details) =>
                    setState(() => _offset = pos + details.delta),
                child: Material(
                  color: NChatTokens.mediaScrim,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: Row(
                    children: [
                      for (final member in shown)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: SizedBox(
                            width: tileWidth,
                            height: tileHeight,
                            child: TogetherTile(
                              key: ValueKey(member.uid),
                              member: member,
                              avatar: widget.avatars[member.uid] ?? '',
                              renderer:
                                  member.uid == call.signal.repository.owner
                                  ? call.local
                                  : call.remote(member.feed),
                              mirror:
                                  member.uid == call.signal.repository.owner &&
                                  call.mirror,
                              pinned: _pinned == member.feed,
                              onTap: () => setState(() {
                                _pinned = member.feed == _pinned
                                    ? null
                                    : member.feed;
                                _first = 0;
                              }),
                              onDoubleTap: widget.toggleSize,
                            ),
                          ),
                        ),
                      AppIconButton(
                        icon: widget.large
                            ? Icons.zoom_out_rounded
                            : Icons.zoom_in_rounded,
                        color: AppTokens.overlayIcon,
                        tooltip: widget.large
                            ? l.ntWatchShrink
                            : l.ntWatchEnlarge,
                        onPressed: widget.toggleSize,
                      ),
                      PopupMenuButton<String>(
                        tooltip: l.navMore,
                        icon: const AppIcon(
                          AppIcons.moreHorizontal,
                          color: AppTokens.overlayIcon,
                        ),
                        onSelected: (value) {
                          switch (value) {
                            case 'hide':
                              widget.hide();
                            case 'members':
                              widget.participants();
                            case 'side':
                              setState(
                                () => _offset = Offset(
                                  pos.dx < right / 2 ? right : 0,
                                  pos.dy,
                                ),
                              );
                            case 'next':
                              setState(
                                () => _first = start + count >= members.length
                                    ? 0
                                    : start + count,
                              );
                          }
                        },
                        itemBuilder: (_) => [
                          if (count < members.length)
                            PopupMenuItem(
                              value: 'next',
                              child: Text(l.ntRoomNext),
                            ),
                          PopupMenuItem(
                            value: 'members',
                            child: Text(l.grParticipants),
                          ),
                          PopupMenuItem(
                            value: 'side',
                            child: Text(l.directMove),
                          ),
                          PopupMenuItem(
                            value: 'hide',
                            child: Text(l.ntWatchHide),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Reactions extends StatelessWidget {
  const _Reactions({
    required this.call,
    required this.members,
    required this.top,
  });
  final RoomCall call;
  final List<RoomMember> members;
  final double top;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final reactions = [
      if (call.presence.reaction case final reaction?) (l.grMe, reaction),
      for (final member in members)
        if (member.presence.reaction case final reaction?)
          (member.name, reaction),
    ];
    if (reactions.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: EdgeInsets.only(top: top, left: 8),
          child: Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (name, reaction) in reactions.take(3))
                  TweenAnimationBuilder<double>(
                    key: ValueKey((name, reaction)),
                    tween: Tween(begin: 0, end: 1),
                    duration: NChatTokens.fast,
                    builder: (context, progress, child) => Transform.translate(
                      offset: Offset(0, 12 * (1 - progress)),
                      child: child,
                    ),
                    child: Semantics(
                      label: '$name · ${roomReaction(reaction, l).$2}',
                      child: CircleAvatar(
                        backgroundColor: NChatTokens.mediaScrim,
                        child: AppIcon(
                          roomReaction(reaction, l).$1,
                          color: AppTokens.overlayIcon,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
