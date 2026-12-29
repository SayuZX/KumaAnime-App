import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/controllers/room_composer.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The footer rebuilds for mode changes, not on each keystroke. Only the
/// editable child observes insets; SafeArea stays outside the message list.
class NChatComposer extends StatelessWidget {
  const NChatComposer({
    super.key,
    required this.controller,
    required this.retry,
    required this.offline,
    required this.builder,
  });
  final RoomComposer controller;
  final VoidCallback retry;
  final bool offline;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (offline)
            Material(
              color: colors.sheet,
              child: ListTile(
                dense: true,
                title: Text(
                  loc.ncChatSyncFailed,
                  style: colors.typography.bodySub,
                ),
                trailing: AppButton.subtle(label: loc.retry, onPressed: retry),
              ),
            ),
          if (controller.sending)
            LinearProgressIndicator(
              minHeight: 2,
              value: roomMotion(context) == Duration.zero ? 1 : null,
            ),
          builder(context),
        ],
      ),
    );
  }
}
