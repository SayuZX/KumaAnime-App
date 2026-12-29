import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

/// Background delivery is handled by FCM. Foreground alerts follow the durable
/// event log rather than diffing request documents, which drops fast transitions.
class RequestNotifier with WidgetsBindingObserver {
  RequestNotifier._();
  static final instance = RequestNotifier._();
  final _service = AnimeRequestService.instance;
  StreamSubscription<NovaPage>? _sub;
  GlobalKey<NavigatorState>? _navigator;
  void Function(String id)? _onOpen;
  String? _owner;
  int _generation = 0;

  void start(
    GlobalKey<NavigatorState> navigator,
    void Function(String id) onOpen,
  ) {
    stop();
    _owner = _service.uid;
    if (_owner == null) return;
    _navigator = navigator;
    _onOpen = onOpen;
    WidgetsBinding.instance.addObserver(this);
    _listen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _listen();
    } else {
      _unsubscribe();
    }
  }

  void _listen() {
    final owner = _owner;
    if (owner == null ||
        owner != _service.uid ||
        _sub != null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return;
    final generation = ++_generation;
    final seen = <String>{};
    _sub = NovaStore.instance
        .collection('users')
        .doc(owner)
        .collection('request_updates')
        .where('read', isEqualTo: false)
        .orderBy('at')
        .limit(10)
        .snapshots(serverOnly: true)
        .listen(
          (snapshot) {
            if (generation != _generation || owner != _service.uid) return;
            final context = _navigator?.currentContext;
            if (context == null || !context.mounted) return;
            final loc = AppLocalizations.of(context);
            for (final doc in snapshot.docs) {
              if (!seen.add(doc.id)) continue;
              if (seen.length > 64) seen.remove(seen.first);
              final data = doc.data();
              final id = data['requestId'] as String;
              final status = RequestStatus.fromName(data['status'] as String);
              final message = loc.reqStatusUpdate(
                data['title'] as String,
                requestStatusLabel(status, loc),
              );
              if (allowActivity(const {'kind': 'request'})) {
                AppNotification.info(
                  previewAllowed(owner, '') ? message : loc.ncNoticeRequest,
                  actionLabel: loc.reqDetails,
                  onAction: () {
                    if (_owner == owner && owner == _service.uid)
                      _onOpen?.call(id);
                  },
                );
              }
              unawaited(
                doc.reference.update({'read': true}).onError<FirebaseException>(
                  (error, _) {
                    Logs.app.log(
                      '[REQUESTS] Acknowledgement failed: ${error.code}',
                    );
                  },
                ),
              );
            }
          },
          onError: (Object error) {
            Logs.app.log(
              '[REQUESTS] Status updates unavailable: ${error.runtimeType}',
            );
          },
        );
  }

  void _unsubscribe() {
    _generation++;
    _sub?.cancel();
    _sub = null;
  }

  void stop() {
    if (_owner != null) WidgetsBinding.instance.removeObserver(this);
    _unsubscribe();
    _owner = null;
    _navigator = null;
    _onOpen = null;
  }
}
