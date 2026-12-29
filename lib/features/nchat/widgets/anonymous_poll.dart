import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:material_ui/material_ui.dart';

class AnonymousPollView extends StatefulWidget {
  const AnonymousPollView({
    super.key,
    required this.conversationId,
    required this.message,
    required this.myUid,
    required this.poll,
    required this.builder,
  });

  final String conversationId;
  final ChatMessage message;
  final String myUid;
  final NChatPollData poll;
  final Widget Function(NChatPollData poll) builder;

  @override
  State<AnonymousPollView> createState() => _AnonymousPollViewState();
}

class _AnonymousPollViewState extends State<AnonymousPollView> {
  late Stream<List<String>> _picks = _listen();

  Stream<List<String>> _listen() => NovaStore.instance
      .collection('chats')
      .doc(widget.conversationId)
      .collection('messages')
      .doc(widget.message.id)
      .collection('votes')
      .doc(widget.myUid)
      .snapshots()
      .map((doc) => List<String>.from(doc.data()?['picks'] ?? const []));

  @override
  void didUpdateWidget(AnonymousPollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.myUid != widget.myUid ||
        oldWidget.conversationId != widget.conversationId ||
        oldWidget.message.id != widget.message.id) {
      _picks = _listen();
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<String>>(
    key: ObjectKey(_picks),
    stream: _picks,
    builder: (context, snapshot) => widget.builder(
      widget.poll.withPicks(widget.myUid, snapshot.data ?? const []),
    ),
  );
}
