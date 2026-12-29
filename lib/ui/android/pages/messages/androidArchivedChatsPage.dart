import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/inbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';

class AndroidArchivedChatsPage extends StatefulWidget {
  const AndroidArchivedChatsPage({super.key});

  @override
  State<AndroidArchivedChatsPage> createState() =>
      _AndroidArchivedChatsPageState();
}

class _AndroidArchivedChatsPageState extends State<AndroidArchivedChatsPage> {
  final _chat = ChatService.instance;
  String? _uid;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final uid = _chat.uid;
    if (uid == null) {
      setState(() => _failed = true);
      return;
    }
    if (_failed) setState(() => _failed = false);
    try {
      await _chat.loadPrefs();
      if (!mounted) return;
      setState(() {
        _failed = _chat.uid != uid;
        _uid = _failed ? null : uid;
      });
    } catch (error) {
      Logs.messages.log('archive preferences unavailable: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = _uid;
    final palette = context.appColors;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: uid == null
          ? FluentAppBar(title: AppLocalizations.of(context).ncArchived)
          : null,
      body: uid != null
          ? InboxScreen.archived(key: ValueKey(uid), uid: uid)
          : _failed
          ? AndroidStateView.offline(onAction: _bootstrap, scrollable: true)
          : const SingleChildScrollView(child: NChatInboxSkeleton(rows: 5)),
    );
  }
}
