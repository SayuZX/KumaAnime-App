import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'components.dart';
import 'profile.dart';

/// Google already supplied an authenticated member. Completing a Nova profile
/// must not also enroll it in NChat or request a local password.
class NovaMemberSetup extends StatefulWidget {
  const NovaMemberSetup({
    super.key,
    required this.owner,
    required this.onClose,
  });
  final String owner;
  final VoidCallback onClose;

  @override
  State<NovaMemberSetup> createState() => _NovaMemberSetupState();
}

class _NovaMemberSetupState extends State<NovaMemberSetup> {
  late Future<bool> _ready = _load();

  Future<bool> _load() async {
    final social = SocialService.instance;
    if (!social.isReady ||
        social.memberUid != widget.owner ||
        social.profile.anonymous) {
      await social.init().timeout(const Duration(seconds: 20));
    }
    return social.isReady &&
        social.memberUid == widget.owner &&
        !social.profile.anonymous;
  }

  Future<void> _finish() async {
    final auth = context.read<AuthProvider>();
    await auth.reloadProfile();
    if (mounted && auth.isLoggedIn && auth.user?.uid == widget.owner)
      widget.onClose();
  }

  @override
  Widget build(BuildContext context) => NChatOnboardingScaffold(
    step: 5,
    onBack: widget.onClose,
    child: FutureBuilder<bool>(
      future: _ready,
      builder: (context, result) {
        if (result.connectionState != ConnectionState.done)
          return const Center(child: AppLoading());
        if (result.data != true) {
          final loc = AppLocalizations.of(context);
          return NChatRegistrationStep(
            child: NChatRegistrationError(loc.nrSyncFailed),
            actions: NChatRegistrationButton(
              label: loc.retry,
              onPressed: () => setState(() => _ready = _load()),
            ),
          );
        }
        return NChatRegistrationStep(
          child: NChatProfileSetup(uid: widget.owner, onContinue: _finish),
        );
      },
    ),
  );
}
