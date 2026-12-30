import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/logic/cosmetics.dart';
import 'package:material_ui/material_ui.dart';

import 'progress_text.dart';

class FrameReward extends StatefulWidget {
  const FrameReward({super.key, required this.frame, required this.owner});
  final CosmeticItem frame;
  final String owner;

  @override
  State<FrameReward> createState() => _FrameRewardState();
}

class _FrameRewardState extends State<FrameReward> {
  final _social = SocialService.instance;
  bool _busy = false;
  String? _error;

  Future<void> _equip(bool remove) async {
    if (_busy || _social.memberUid != widget.owner) return;
    final loc = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final base = _social.profile;
    final changed = base.copy()
      ..frame = remove ? UserDefaults.frameDefault : widget.frame.id;
    final saved = await _social.saveUserProfile(changed, original: base);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() {
        _error = loc.epApplyFailed;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder(
      valueListenable: _social.profileNotifier,
      builder: (context, profile, _) {
        if (_social.memberUid != widget.owner) return Text(loc.ahSignInAgain);
        final equipped = profile.frame == widget.frame.id;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: FluentAvatar(
                userId: widget.owner,
                draftPhoto: true,
                frameId: widget.frame.id,
                avatar: profile.avatar,
                name: profile.resolvedName,
                size: AppSpacing.touchTarget * 2,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              widget.frame.name,
              style: context.appColors.typography.title,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.md),
            if (_error != null)
              Text(_error!, style: context.appColors.typography.bodySub),
            AppButton.primary(
              loading: _busy,
              label: equipped
                  ? loc.progressionText('Remove frame', 'Lepas bingkai')
                  : loc.progressionText('Equip frame', 'Pakai bingkai'),
              onPressed: () => _equip(equipped),
            ),
          ],
        );
      },
    );
  }
}
