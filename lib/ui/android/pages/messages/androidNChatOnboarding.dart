import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

enum _NChatStep { loading, welcome, register }

class AndroidNChatOnboarding extends StatefulWidget {
  final VoidCallback onComplete;

  const AndroidNChatOnboarding({super.key, required this.onComplete});

  @override
  State<AndroidNChatOnboarding> createState() => _AndroidNChatOnboardingState();
}

class _AndroidNChatOnboardingState extends State<AndroidNChatOnboarding> {
  _NChatStep _step = _NChatStep.loading;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _nameCtrl;
  String _avatar = '';
  bool _saving = false;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    final p = SocialService.instance.profile;
    _usernameCtrl = TextEditingController(text: p.username);
    _nameCtrl = TextEditingController(text: SocialService.instance.nickname);
    _avatar = p.avatarUrl;
    _startLoading();
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final loc = AppLocalizations.of(context);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 100,
      );
      if (picked == null || !mounted) return;
      setState(() => _uploading = true);
      final result = await MediaUploadService.uploadAvatar(picked.path);
      if (!mounted) return;
      setState(() {
        _uploading = false;
        if (result.ok) _avatar = result.url!;
      });
      if (!result.ok) {
        AppNotification.error("${loc.epImageFailed} — ${result.summary}");
      }
    } catch (e) {
      if (mounted) setState(() => _uploading = false);
      AppNotification.error(loc.epImagePickFailed('$e'));
    }
  }

  Future<void> _startLoading() async {
    await NChatService.instance.load(force: true);
    if (!mounted) return;
    if (NChatService.instance.isOnboarded) {
      widget.onComplete();
      return;
    }
    setState(() => _step = _NChatStep.welcome);
  }

  Future<void> _finish() async {
    final loc = AppLocalizations.of(context);
    final username = UsernamePolicy.normalize(_usernameCtrl.text);
    if (username.isEmpty) {
      AppNotification.warning(loc.nchatUsernameRequired);
      return;
    }
    final check = UsernamePolicy.validateFormat(username);
    if (!check.ok) {
      AppNotification.warning(
        check.issue == UsernameIssue.reserved
            ? loc.usernameReserved
            : check.issue == UsernameIssue.inappropriate
            ? loc.usernameInappropriate
            : loc.nchatUsernameInvalid,
      );
      return;
    }
    setState(() => _saving = true);
    final free = await NChatService.instance.isUsernameAvailable(username);
    if (!mounted) return;
    if (!free) {
      setState(() => _saving = false);
      AppNotification.warning(loc.nchatUsernameTaken);
      return;
    }
    final ok = await NChatService.instance.completeRegistration(
      username: username,
      displayName: _nameCtrl.text.trim(),
      avatar: _avatar,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      widget.onComplete();
    } else {
      AppNotification.error(loc.nchatRegisterFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AppSwap(
      child: KeyedSubtree(
        key: ValueKey(_step),
        child: switch (_step) {
          _NChatStep.loading => _loadingView(loc),
          _NChatStep.welcome => _welcomeView(loc),
          _NChatStep.register => _registerView(loc),
        },
      ),
    );
  }

  Widget _loadingView(AppLocalizations loc) {
    return Scaffold(
      backgroundColor: AppTokens.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppLoading(color: NChatTokens.accent, size: 52),
            const SizedBox(height: AppSpacing.xl),
            Text(loc.nchatLoading, style: AppTypography.bodySub),
          ],
        ),
      ),
    );
  }

  Widget _welcomeView(AppLocalizations loc) {
    return Scaffold(
      backgroundColor: AppTokens.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.cardInsets,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      AppSurface(
                        color: AppTokens.accentSoft,
                        border: false,
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: AppIcon(
                          AppIcons.message02,
                          size: AppIconSize.lg,
                          color: AppTokens.accent,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          loc.nchatWelcomeTitle,
                          style: AppTypography.title,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(loc.nchatWelcomeBody, style: AppTypography.bodySub),
                  const SizedBox(height: AppSpacing.lg),
                  AppSurface(
                    shadowLevel: 1,
                    border: false,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      children: [
                        _WelcomeBenefit(
                          icon: AppIcons.bubbleChat,
                          label: loc.accountGuestBenefitChat,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _WelcomeBenefit(
                          icon: AppIcons.cloudSavingDone01,
                          label: loc.accountGuestBenefitSync,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _WelcomeBenefit(
                          icon: AppIcons.fileAdd,
                          label: loc.accountGuestBenefitRequests,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppButton.primary(
                    label: loc.nchatGetStarted,
                    icon: Directionality.of(context) == TextDirection.rtl
                        ? AppIcons.arrowLeft01
                        : AppIcons.arrowRight01,
                    expand: true,
                    onPressed: () =>
                        setState(() => _step = _NChatStep.register),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _registerView(AppLocalizations loc) {
    return Scaffold(
      backgroundColor: AppTokens.background,
      appBar: FluentAppBar(
        title: loc.nchatRegisterTitle,
        showBack: false,
        leading: AppIconButton(
          icon: AppIcons.arrowLeft01,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => setState(() => _step = _NChatStep.welcome),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              NovaResponsive.shellBottomClearance(context),
            ),
            children: [
              Text(loc.nchatRegisterBody, style: AppTypography.bodySub),
              const SizedBox(height: AppSpacing.xl),
              Center(
                child: Column(
                  children: [
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _nameCtrl,
                      builder: (_, value, __) => FluentAvatar(
                        avatar: _avatar,
                        name: value.text.isEmpty ? 'N' : value.text,
                        userId: SocialService.instance.uid,
                        draftPhoto: true,
                        onProfile: true,
                        decorationId:
                            SocialService.instance.profile.avatarDecorationId,
                        frameId: SocialService.instance.profile.avatarFrameId,
                        size: 76,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppButton.secondary(
                      label: loc.nchatUploadPhoto,
                      icon: AppIcons.image02,
                      loading: _uploading,
                      onPressed: _uploading ? null : _pickPhoto,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              AppTextField(
                controller: _usernameCtrl,
                label: loc.nchatUsername,
                hint: loc.nchatUsernameHint,
                prefixIcon: AppIcons.mailAtSign01,
                maxLength: 20,
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _nameCtrl,
                label: loc.nchatDisplayName,
                hint: loc.nchatDisplayName,
                prefixIcon: AppIcons.userCircle,
                maxLength: 24,
              ),
              const SizedBox(height: AppSpacing.md),
              AppSurface(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    AppIcon(
                      AppIcons.idea01,
                      size: AppIconSize.inline,
                      color: NChatTokens.accent,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        loc.nchatIdNote,
                        style: AppTypography.caption,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xxl),
              AppButton.primary(
                label: loc.nchatFinish,
                icon: AppIcons.tick02,
                expand: true,
                loading: _saving,
                onPressed: _saving || _uploading ? null : _finish,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WelcomeBenefit extends StatelessWidget {
  final Object icon;
  final String label;

  const _WelcomeBenefit({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.layer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: AppIcon(icon, size: AppIconSize.md, color: palette.accent),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Text(
            label,
            style: palette.typography.body.copyWith(height: 1.35),
          ),
        ),
      ],
    );
  }
}
