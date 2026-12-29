import 'dart:async';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'quest_repository.dart';

class QuestCompletionListener extends StatefulWidget {
  const QuestCompletionListener({super.key, required this.child});
  final Widget child;

  @override
  State<QuestCompletionListener> createState() =>
      _QuestCompletionListenerState();
}

class _QuestCompletionListenerState extends State<QuestCompletionListener> {
  final _social = SocialService.instance;
  StreamSubscription<QuestData>? _subscription;
  String? _owner;

  @override
  void initState() {
    super.initState();
    _social.profileNotifier.addListener(_bind);
    _bind();
  }

  void _bind() {
    final owner = _social.memberUid;
    if (_owner == owner) return;
    _owner = owner;
    _subscription?.cancel();
    if (owner == null) return;
    int? previous;
    _subscription = QuestRepository(owner).watch().listen(
      (data) {
        if (!mounted || owner != _social.memberUid || owner != _owner) return;
        final completed = MonetizationRead.nonNeg(data['completedCount']);
        final newCount = completed - (previous ?? completed);
        previous = completed;
        if (newCount < 1 || !allowActivity(const {'kind': 'quest'})) return;
        final loc = AppLocalizations.of(context);
        final latest = MonetizationRead.map(data['latestCompletion']);
        AppNotification.success(
          newCount == 1 && previewAllowed(owner, '')
              ? loc.novaQuestCompleteAlert(
                  localizedQuestText(loc, latest, 'title'),
                )
              : loc.novaQuestCompleteBatch(newCount),
        );
      },
      onError: (Object error) {
        Logs.app.log(
          '[QUESTS] Completion stream unavailable: ${error.runtimeType}',
        );
      },
    );
  }

  @override
  void dispose() {
    _social.profileNotifier.removeListener(_bind);
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
