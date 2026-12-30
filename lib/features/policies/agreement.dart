import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'text.dart';

/// Only the existing NChat agreement is recorded. A policy view isn't consent.
class PolicyAgreement extends StatelessWidget {
  const PolicyAgreement({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = context.select<AuthProvider?, String?>(
      (auth) => auth != null && auth.isLoggedIn && !auth.isRestoring
          ? auth.user?.uid
          : null,
    );
    return uid == null || !FirebaseBootstrap.initialized
        ? const SizedBox.shrink()
        : _Record(key: ValueKey(uid), uid: uid);
  }
}

class _Record extends StatefulWidget {
  const _Record({super.key, required this.uid});
  final String uid;

  @override
  State<_Record> createState() => _RecordState();
}

class _RecordState extends State<_Record> {
  Future<NovaSnapshot> _read() =>
      NovaStore.instance.doc('users/${widget.uid}').get();
  late Future<NovaSnapshot> _record = _read();

  @override
  Widget build(BuildContext context) {
    final text = PolicyText.of(context);
    final type = context.appColors.typography;
    final loc = AppLocalizations.of(context);
    return FutureBuilder<NovaSnapshot>(
      future: _record,
      builder: (context, result) {
        if (result.connectionState != ConnectionState.done)
          return const AppLoading();
        final data = result.data?.data();
        final version = data?['chatPolicyVersion'];
        final at = data?['chatPolicyAcceptedAt'];
        if (result.hasError || data == null) {
          return TextButton(
            onPressed: () => setState(() => _record = _read()),
            child: Text('${text.failed} · ${loc.retry}'),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text.consent, style: type.bodyStrong),
              Text(
                version is int
                    ? [
                        loc.chatpVersionLine(version),
                        if (at is Timestamp) text.format(at.toDate().toLocal()),
                        if (result.data!.fromCache) text.offline,
                      ].join(' · ')
                    : text.missing,
                style: type.bodySub,
              ),
            ],
          ),
        );
      },
    );
  }
}
