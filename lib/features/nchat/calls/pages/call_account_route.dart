import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class CallAccountRoute extends StatefulWidget {
  const CallAccountRoute({super.key, required this.owner, required this.child});
  final String owner;
  final Widget child;

  @override
  State<CallAccountRoute> createState() => _CallAccountRouteState();
}

class _CallAccountRouteState extends State<CallAccountRoute> {
  late final StreamSubscription<User?> _auth;
  bool _expired = false;

  @override
  void initState() {
    super.initState();
    _auth = FirebaseAuth.instance.userChanges().listen((user) {
      if (user?.uid != widget.owner || user!.isAnonymous) _expire();
    });
    SocialService.instance.profileNotifier.addListener(_identity);
    _expired = ChatService.instance.uid != widget.owner;
  }

  void _identity() {
    if (ChatService.instance.uid != widget.owner) _expire();
  }

  void _expire() {
    if (mounted && !_expired) setState(() => _expired = true);
  }

  @override
  void dispose() {
    unawaited(_auth.cancel());
    SocialService.instance.profileNotifier.removeListener(_identity);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_expired) return widget.child;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: AppLocalizations.of(context).chHistoryTitle),
      body: Center(
        child: AppButton.secondary(
          label: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}
