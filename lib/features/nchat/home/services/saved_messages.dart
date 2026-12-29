import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/feedback/nova_error_state.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

/// Store references only. The server rechecks access and deletion on every read.
abstract final class SavedMessages {
  static bool contains(String room, String message) =>
      NChatSettings.instance.list('savedMessages').contains('$room/$message');

  static Future<bool> addAll({
    required NChatSettings settings,
    required String owner,
    required String room,
    required Iterable<String> messages,
  }) async {
    if (settings.owner != owner) return false;
    final current = settings.list('savedMessages');
    final additions = {for (final message in messages) '$room/$message'}
      ..removeAll(current);
    if (additions.isEmpty) return true;
    final ok = await settings.update({
      'savedMessages': [...additions, ...current],
    });
    return ok && settings.owner == owner;
  }

  static Future<void> toggle(
    BuildContext context,
    String room,
    String message,
  ) async {
    final loc = AppLocalizations.of(context);
    final settings = NChatSettings.instance;
    final owner = settings.owner;
    if (owner == null) {
      AppNotification.error(loc.ahSignInAgain);
      return;
    }
    final key = '$room/$message';
    final refs = settings.list('savedMessages').toList();
    final removed = refs.remove(key);
    if (!removed) refs.insert(0, key);
    final ok = await settings.update({'savedMessages': refs});
    if (settings.owner != owner) return;
    if (!ok) {
      final error = settings.syncError;
      AppNotification.error(
        error == null
            ? loc.nchatAccountSaveFailed
            : novaErrorText(loc, error, fallback: loc.nchatAccountSaveFailed),
      );
    } else if (settings.syncing) {
      AppNotification.info(loc.nsOfflinePending);
    } else {
      AppNotification.success(removed ? loc.homeRemoved : loc.homeSaved);
    }
  }
}
