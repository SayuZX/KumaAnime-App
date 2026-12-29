import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';

class NChatActivity extends StatefulWidget {
  const NChatActivity({
    super.key,
    required this.conversation,
    required this.myUid,
    required this.builder,
    this.onCard,
  });
  final Conversation conversation;
  final String myUid;
  final ValueChanged<Map<String, String>>? onCard;
  final Widget Function(BuildContext context, bool typing, bool online) builder;

  @override
  State<NChatActivity> createState() => _NChatActivityState();
}

class _NChatActivityState extends State<NChatActivity>
    with WidgetsBindingObserver {
  StreamSubscription<Map<String, dynamic>?>? _subscription;
  String? _peer;
  Timer? _expiry;
  DateTime? _until;
  bool _enabled = false;
  bool _foreground = true;
  bool _tickerEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    setState(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(NChatActivity oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    _enabled = _foreground && _tickerEnabled;
    final c = widget.conversation;
    final peer = _enabled && c.kind == 'direct'
        ? c.otherParticipant(widget.myUid)
        : null;
    if (peer != _peer) {
      _subscription?.cancel();
      _peer = peer;
      _until = null;
      if (peer != null && peer.isNotEmpty && peer != widget.myUid) {
        _subscription = ChatService.instance
            .watchPresence(
              peer,
              onCard: (card) {
                if (mounted && peer == _peer) widget.onCard?.call(card);
              },
            )
            .listen(
              (data) {
                if (!mounted || peer != _peer) return;
                final wasOnline = _online;
                _until = nchatOnlineUntil(data);
                if (wasOnline != _online) setState(() {});
                _schedule();
              },
              onError: (Object error) {
                if (mounted && peer == _peer) setState(() => _until = null);
              },
            );
      }
    }
    _schedule();
  }

  bool get _online => _until?.isAfter(DateTime.now()) ?? false;

  void _schedule() {
    _expiry?.cancel();
    if (!_enabled) return;
    final now = DateTime.now();
    DateTime? next = _online ? _until : null;
    widget.conversation.typing.forEach((id, time) {
      if (id == widget.myUid ||
          widget.conversation.mutedMembers.contains(id) ||
          !widget.conversation.participants.contains(id))
        return;
      final end = time.add(const Duration(seconds: 6));
      if (end.isAfter(now) && (next == null || end.isBefore(next!))) next = end;
    });
    if (next != null) {
      _expiry = Timer(next!.difference(now), () {
        if (mounted) setState(_schedule);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiry?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _enabled && widget.conversation.hasTypingPeer(widget.myUid),
    _online,
  );
}
