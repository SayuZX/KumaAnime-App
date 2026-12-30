import 'package:flutter/services.dart';
import 'package:hive/hive.dart' show HiveError;
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/features/registration/privacy_setup.dart';
import 'package:kumaanime/features/registration/profile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class AndroidNChatOnboarding extends StatefulWidget {
  const AndroidNChatOnboarding({
    super.key,
    required this.uid,
    required this.initial,
    required this.onBack,
    required this.onComplete,
    this.advance,
    this.restore = offerRegistrationRestore,
    this.summary,
  });
  final String uid;
  final RegistrationStage initial;
  final VoidCallback onBack, onComplete;
  final Future<void> Function(String, RegistrationStage)? advance;
  final Future<void> Function(BuildContext, String) restore;
  final UserProfile Function()? summary;

  @override
  State<AndroidNChatOnboarding> createState() => _AndroidNChatOnboardingState();
}

class _AndroidNChatOnboardingState extends State<AndroidNChatOnboarding> {
  late RegistrationStage _step = widget.initial;
  RegistrationStage? _failed;
  bool _saving = false;

  Future<void> _advance(RegistrationStage next) async {
    if (_saving || !mounted) return;
    setState(() {
      _saving = true;
      _failed = null;
    });
    Future<void> persist(RegistrationStage stage) async {
      await (widget.advance ?? NChatService.instance.advance)(
        widget.uid,
        stage,
      );
      if (!mounted) return;
      setState(() => _step = stage);
    }

    var target = next;
    try {
      await persist(next);
      if (!mounted) return;
      if (next == RegistrationStage.restore) {
        if (!_visible) return;
        await widget.restore(context, widget.uid);
        if (!mounted || !_visible) return;
        target = RegistrationStage.permissions;
        await persist(target);
      }
      if (!mounted) return;
      if (_step == RegistrationStage.welcome) HapticFeedback.lightImpact();
      if (_step == RegistrationStage.complete) widget.onComplete();
    } on Exception {
      _failed = target;
    } on HiveError {
      _failed = target;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool get _visible =>
      TickerMode.valuesOf(context).enabled &&
      ModalRoute.isCurrentOf(context) != false;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final failed = _failed;
    final stage = switch (_step) {
      RegistrationStage.profile => 4,
      RegistrationStage.privacy => 5,
      RegistrationStage.restore => 6,
      RegistrationStage.permissions => 7,
      RegistrationStage.welcome || RegistrationStage.complete => 8,
      RegistrationStage.linking => throw StateError('email_not_confirmed'),
    };
    final content = switch (_step) {
      RegistrationStage.profile => NChatProfileSetup(
        uid: widget.uid,
        onContinue: () => _advance(RegistrationStage.privacy),
      ),
      RegistrationStage.privacy => NChatPrivacySelector(
        uid: widget.uid,
        onContinue: () => _advance(RegistrationStage.restore),
      ),
      RegistrationStage.restore => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NChatRegistrationHeader(
            title: loc.nbRestoreTitle,
            description: loc.nbIntro,
          ),
          const SizedBox(height: AppSpacing.xxxl),
          NChatRegistrationButton(
            label: _saving ? loc.nbChecking : loc.nrResume,
            loading: _saving,
            onPressed: () => _advance(RegistrationStage.restore),
          ),
          if (!_saving)
            TextButton(
              onPressed: () => _advance(RegistrationStage.permissions),
              child: Text(loc.nbLater),
            ),
        ],
      ),
      RegistrationStage.permissions => NChatPermissionStep(
        onContinue: () => _advance(RegistrationStage.welcome),
      ),
      RegistrationStage.welcome || RegistrationStage.complete => _Success(
        profile: widget.summary?.call() ?? SocialService.instance.profile,
        uid: widget.uid,
        onFinish: () => _advance(RegistrationStage.complete),
        saving: _saving || _step == RegistrationStage.complete,
      ),
      RegistrationStage.linking => throw StateError('email_not_confirmed'),
    };
    return NChatOnboardingScaffold(
      step: stage,
      onBack: widget.onBack,
      child: NChatRegistrationStep(
        key: ValueKey(stage),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (failed == null) ...[
              IgnorePointer(ignoring: _saving, child: content),
              if (_saving && stage != 6 && stage != 8)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.md),
                  child: Center(child: AppLoading()),
                ),
            ] else ...[
              NChatRegistrationError(
                failed == RegistrationStage.welcome
                    ? loc.nrSyncFailed
                    : loc.nrSaveFailed,
              ),
              const SizedBox(height: AppSpacing.lg),
              NChatRegistrationButton(
                label: loc.retry,
                onPressed: () => _advance(failed),
              ),
              if (_step == RegistrationStage.restore)
                TextButton(
                  onPressed: () => _advance(RegistrationStage.permissions),
                  child: Text(loc.nbLater),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Success extends StatelessWidget {
  const _Success({
    required this.uid,
    required this.profile,
    required this.onFinish,
    required this.saving,
  });
  final String uid;
  final UserProfile profile;
  final VoidCallback onFinish;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final name = profile.resolvedName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Stack(
            alignment: AlignmentDirectional.bottomEnd,
            children: [
              FluentAvatar(
                avatar: profile.avatar,
                name: name,
                userId: uid,
                onProfile: true,
                frameId: profile.avatarFrameId,
                decorationId: profile.avatarDecorationId,
                size: 108,
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: AppAnimations.disabled(context)
                    ? Duration.zero
                    : AppAnimations.normal,
                curve: AppAnimations.enter,
                builder: (_, value, child) =>
                    Transform.scale(scale: value, child: child),
                child: CircleAvatar(
                  radius: 19,
                  backgroundColor: colors.accent,
                  child: AppIcon(
                    AppIcons.tick02,
                    size: AppIconSize.action,
                    color: colors.onAccent,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xxxl),
        Semantics(
          liveRegion: true,
          header: true,
          child: Text(
            loc.nrReady(name),
            textAlign: TextAlign.center,
            style: colors.typography.display,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '@${profile.username}',
          textAlign: TextAlign.center,
          style: colors.typography.subtitle.copyWith(color: colors.accent),
        ),
        if (profile.bio.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            profile.bio,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: colors.typography.body,
          ),
        ],
        const SizedBox(height: AppSpacing.xxxl),
        Text(
          loc.nrReadyHint,
          textAlign: TextAlign.center,
          style: colors.typography.bodySub,
        ),
        const SizedBox(height: AppSpacing.largeGap),
        NChatRegistrationButton(
          label: loc.nrGoToChats,
          loading: saving,
          onPressed: saving ? null : onFinish,
        ),
      ],
    );
  }
}
