import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/pages/calls_home.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

class AndroidCallLogPage extends StatefulWidget {
  const AndroidCallLogPage({super.key});

  @override
  State<AndroidCallLogPage> createState() => _AndroidCallLogPageState();
}

class _AndroidCallLogPageState extends State<AndroidCallLogPage> {
  StreamSubscription<User?>? _auth;
  String? _owner = ChatService.instance.uid;

  @override
  void initState() {
    super.initState();
    if (FirebaseBootstrap.initialized && FirebaseBootstrap.supportsMobile) {
      _auth = FirebaseAuth.instance.userChanges().listen((_) => _sync());
    }
    SocialService.instance.profileNotifier.addListener(_sync);
  }

  void _sync() {
    final owner = ChatService.instance.uid;
    if (mounted && _owner != owner) setState(() => _owner = owner);
  }

  @override
  void dispose() {
    unawaited(_auth?.cancel());
    SocialService.instance.profileNotifier.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final owner = _owner;
    if (owner != null) return CallsHome(key: ValueKey(owner), owner: owner);
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.chHistoryTitle),
      body: SafeArea(
        top: false,
        child: AndroidStateView.empty(
          title: loc.chHistorySignIn,
          actionLabel: loc.retry,
          onAction: () async => _sync(),
          scrollable: true,
        ),
      ),
    );
  }
}
