import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/groups/space_editor.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:material_ui/material_ui.dart';

class AndroidCommunitySettingsPage extends StatelessWidget {
  const AndroidCommunitySettingsPage({super.key, required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context) => LiveSpace(
    initial: conversation,
    builder: (_, room) => SpaceEditor.edit(room: room),
  );
}
