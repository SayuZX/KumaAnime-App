import 'dart:async';

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/home/controllers/inbox_presence.dart';
import 'package:material_ui/material_ui.dart';

class NChatActivity extends StatefulWidget {
  const NChatActivity({
    super.key,
    required this.conversation,
    required this.myUid,
    required this.builder,
    this.presence,
  });
  final Conversation conversation;
  final String myUid;
  final InboxPresence? presence;
  final Widget Function(BuildContext context, bool typing, bool online) builder;

  @override
  State<NChatActivity> createState() => _NChatActivityState();
}

class _NChatActivityState extends State<NChatActivity> {
  String? _peer;
  Timer? _expiry;
  DateTime? _until, _scheduled;
  bool _enabled = false;
  bool _online = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(NChatActivity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.presence != widget.presence) {
      _detach(oldWidget.presence);
    } else if (oldWidget.myUid == widget.myUid &&
        identical(oldWidget.conversation, widget.conversation)) {
      return;
    }
    _sync();
  }

  void _detach(InboxPresence? presence) {
    final peer = _peer;
    if (peer != null) presence?.detach(peer, _received);
    _peer = null;
    _until = null;
    _online = false;
  }

  void _sync() {
    final c = widget.conversation;
    final peer = _enabled && c.kind == 'direct' && widget.presence != null
        ? c.otherParticipant(widget.myUid)
        : null;
    if (peer != _peer) {
      _detach(widget.presence);
      if (peer != null && peer.isNotEmpty && peer != widget.myUid) {
        _peer = peer;
        _until = widget.presence!.attach(peer, _received);
      }
    }
    _schedule();
  }

  void _received(DateTime? until) {
    final wasOnline = _online;
    _until = until;
    _schedule();
    if (_online != wasOnline) setState(() {});
  }

  void _schedule() {
    final now = DateTime.now();
    _online = _enabled && (_until?.isAfter(now) ?? false);
    DateTime? next = _online ? _until : null;
    if (_enabled) {
      final room = widget.conversation;
      room.typing.forEach((id, time) {
        if (id == widget.myUid || room.mutedMembers.contains(id) ||
            !room.participants.contains(id)) return;
        final end = time.add(const Duration(seconds: 6));
        if (end.isAfter(now) && (next == null || end.isBefore(next!))) next = end;
      });
    }
    if (_scheduled == next) return;
    _expiry?.cancel();
    _scheduled = next;
    if (next != null) {
      _expiry = Timer(next!.difference(now), () {
        _scheduled = null;
        setState(_schedule);
      });
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _detach(widget.presence);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _enabled && widget.conversation.hasTypingPeer(widget.myUid),
    _online,
  );
}
