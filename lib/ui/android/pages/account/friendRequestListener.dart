import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';

/// Keep one inbox subscription above the navigator, not one per home route.
class FriendRequestListener extends StatefulWidget {
  const FriendRequestListener({
    required this.navigatorKey,
    required this.child,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  static final latest = ValueNotifier<FriendEntry?>(null);

  @override
  State<FriendRequestListener> createState() => _FriendRequestListenerState();
}

class _FriendRequestListenerState extends State<FriendRequestListener> {
  final _social = SocialService.instance;
  StreamSubscription<FriendWindow>? _subscription;
  String? _owner;

  @override
  void initState() {
    super.initState();
    _social.profileNotifier.addListener(_bind);
    _bind();
  }

  void _bind() {
    final owner = _social.memberUid;
    if (owner == _owner) return;
    _owner = owner;
    _subscription?.cancel();
    FriendRequestListener.latest.value = null;
    if (owner == null) return;
    // Prime from the first server result. A device clock may be skewed, and
    // dismissing the newest entry must never announce an older one again.
    var primed = false;
    DateTime? watermark;
    _subscription = _social
        .watchFriends(status: 'incoming', limit: 1)
        .listen(
          (window) {
            if (!mounted || _owner != owner || _social.memberUid != owner)
              return;
            final entry = window.items.firstOrNull;
            FriendRequestListener.latest.value = entry;
            if (window.cached) return;
            final since = entry?.since;
            if (!primed) {
              primed = true;
              watermark = since;
              return;
            }
            if (entry == null ||
                since == null ||
                (watermark != null && !since.isAfter(watermark!)))
              return;
            watermark = since;
            final loc = AppLocalizations.of(context);
            AppNotification.info(
              loc.friendsReceived(entry.nickname),
              actionLabel: loc.friendsRequestsTab,
              onAction: () {
                if (!mounted || _social.memberUid != owner) return;
                widget.navigatorKey.currentState?.push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const AndroidFriendsPage(showRequests: true),
                  ),
                );
              },
            );
          },
          onError: (Object error) {
            Logs.app.log('[FRIENDS] Inbox unavailable: ${error.runtimeType}');
          },
        );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _social.profileNotifier.removeListener(_bind);
    FriendRequestListener.latest.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
