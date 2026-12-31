import 'dart:async';

import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:material_ui/material_ui.dart';

/// Never use the poster in a forwarded message as somebody's profile photo.
/// The social service coalesces pending reads and reuses fresh projections.
class SharedProfileAvatar extends StatefulWidget {
  const SharedProfileAvatar({
    super.key,
    required this.uid,
    required this.name,
    required this.size,
    required this.fallback,
  });

  final String uid, name;
  final double size;
  final Widget fallback;

  @override
  State<SharedProfileAvatar> createState() => _SharedProfileAvatarState();
}

class _SharedProfileAvatarState extends State<SharedProfileAvatar> {
  String? _bound;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SharedProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final id = widget.uid;
    final chat = ChatService.instance;
    if (!NChatPerformance.active(context) || chat.uid == null ||
        chat.blocked.contains(id) || !SocialService.validProfileUid(id)) {
      _bound = null;
      return;
    }
    if (id == _bound) return;
    _bound = id;
    if (id != chat.uid) {
      unawaited(SocialService.instance.hydrateUserProfiles([id]));
    }
  }

  @override
  Widget build(BuildContext context) => _bound == null
      ? widget.fallback
      : FluentAvatar(
          userId: _bound,
          avatar: '',
          name: widget.name,
          size: widget.size,
          inChat: true,
        );
}
