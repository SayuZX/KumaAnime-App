import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/auth/widgets/usernameField.dart';
import 'package:kumaanime/ui/pages/settingPages/profileImage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'components.dart';
import 'profile_content.dart';
import 'verification.dart';

/// Shared by Nova signup and existing members who want to change their handle.
class RegistrationIdentity extends StatefulWidget {
  const RegistrationIdentity({
    super.key,
    required this.uid,
    required this.name,
    required this.username,
    required this.onSubmit,
    required this.label,
    this.original = '',
    this.rejected = '',
    this.busy = false,
    this.cooldownDays = 0,
    this.error,
    this.isTaken,
    this.details,
  });
  final String uid, label, original, rejected;
  final TextEditingController name, username;
  final VoidCallback onSubmit;
  final String? error;
  final int cooldownDays;
  final bool busy;
  final Future<bool> Function(String handle, String owner)? isTaken;
  final Widget? details;

  @override
  State<RegistrationIdentity> createState() => _RegistrationIdentityState();
}

class _RegistrationIdentityState extends State<RegistrationIdentity> {
  bool _available = false;
  late final _changes = Listenable.merge([widget.name, widget.username]);

  @override
  void didUpdateWidget(RegistrationIdentity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.rejected.isEmpty || widget.rejected == oldWidget.rejected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0,
        duration: AppAnimations.disabled(context)
            ? Duration.zero
            : AppAnimations.fast,
      );
    });
  }

  String? _suggestion(String handle) {
    final name = widget.name.text.trim();
    final source = name.isEmpty ? handle : name;
    if (source.isEmpty || source.contains('@')) return null;
    final seed = UsernamePolicy.fallbackFrom(source, 'reader');
    bool usable(String value) =>
        value != handle &&
        value != widget.rejected &&
        UsernamePolicy.validateFormat(value).ok;
    if (usable(seed)) return seed;
    if (_available) return null;
    final suffix = source.codeUnits.fold<int>(
      0,
      (value, unit) => (value * 31 + unit) % 997,
    );
    final candidate =
        '${seed.substring(0, seed.length.clamp(0, UsernamePolicy.maxLength - 4))}_$suffix';
    return usable(candidate) ? candidate : null;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final fixed = widget.original.isNotEmpty && widget.cooldownDays > 0;
    final name = widget.name;
    final username = widget.username;
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final handle = UsernamePolicy.normalize(username.text);
        final suggestion = fixed ? null : _suggestion(handle);
        final validName = DisplayNamePolicy.validate(name.text).ok;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: name,
              enabled: !widget.busy,
              autofocus: name.text.isEmpty,
              label: loc.loginDisplayNameLabel,
              hint: loc.loginDisplayNameHint,
              maxLength: DisplayNamePolicy.maxLength,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.nickname],
              errorText: name.text.isNotEmpty && !validName
                  ? loc.epDisplayNameInvalid
                  : null,
            ),
            const SizedBox(height: AppSpacing.lg),
            NChatUsernameField(
              controller: username,
              exceptUid: widget.uid,
              enabled: !fixed && !widget.busy,
              original: widget.original,
              rejected: widget.rejected,
              isTaken: widget.isTaken,
              onValidityChanged: (ok) {
                if (mounted && ok != _available)
                  setState(() => _available = ok);
              },
            ),
            if (fixed)
              Text(
                loc.ncUsernameCooldown(widget.cooldownDays),
                style: context.appColors.typography.caption,
              )
            else if (widget.original.isNotEmpty &&
                handle != UsernamePolicy.normalize(widget.original))
              Text(
                loc.ncUsernameCooldownHint,
                style: context.appColors.typography.caption,
              ),
            if (suggestion != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: widget.busy
                      ? null
                      : () {
                          username.value = TextEditingValue(
                            text: suggestion,
                            selection: TextSelection.collapsed(
                              offset: suggestion.length,
                            ),
                          );
                        },
                  child: Text(loc.nrSuggestion(suggestion)),
                ),
              ),
            if (widget.details case final details?)
              details
            else if (validName &&
                _available &&
                handle.isNotEmpty &&
                handle != widget.rejected)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Row(
                  children: [
                    FluentAvatar(avatar: '', name: name.text.trim(), size: 44),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            DisplayNamePolicy.sanitize(name.text),
                            style: context.appColors.typography.bodyStrong,
                          ),
                          Text(
                            '@$handle',
                            style: context.appColors.typography.bodySub,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            NChatRegistrationError(widget.error),
            const SizedBox(height: AppSpacing.xxxl),
            NChatRegistrationButton(
              label: widget.label,
              loading: widget.busy,
              onPressed:
                  !widget.busy &&
                      validName &&
                      _available &&
                      handle.isNotEmpty &&
                      handle != widget.rejected
                  ? widget.onSubmit
                  : null,
            ),
          ],
        );
      },
    );
  }
}

class NChatAvatarPicker extends StatelessWidget {
  const NChatAvatarPicker({
    super.key,
    required this.name,
    required this.avatar,
    required this.decoration,
    required this.onPick,
    this.onRemove,
  });
  final String name, avatar, decoration;
  final VoidCallback? onPick, onRemove;

  static Future<ProfileImage?> pick(BuildContext context) async {
    if (!await NChatPermissionSheet.choosePhotos(context) || !context.mounted)
      return null;
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (file == null || !context.mounted) return null;
    return Navigator.of(context).push<ProfileImage>(
      MaterialPageRoute(
        builder: (_) => ProfileCropPage(file: file, banner: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          enabled: onPick != null,
          label: loc.nchatChooseAvatar,
          child: InkResponse(
            onTap: onPick,
            radius: 56,
            child: ExcludeSemantics(
              child: Stack(
                children: [
                  NovaAvatarDecoration(
                    imageUrl: avatar,
                    name: name,
                    decorationId: decoration,
                    preview: true,
                    onProfile: true,
                    size: 112,
                  ),
                  PositionedDirectional(
                    bottom: 4,
                    end: 4,
                    child: CircleAvatar(
                      radius: 17,
                      backgroundColor: colors.accent,
                      child: AppIcon(AppIcons.image02, color: colors.onAccent),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (onRemove != null)
          TextButton(onPressed: onRemove, child: Text(loc.friendsRemove)),
      ],
    );
  }
}

class ProfileRegistration {
  const ProfileRegistration();
  bool current(String uid) => SocialService.instance.memberUid == uid;
  UserProfile profile() => SocialService.instance.profile.copy();
  bool googleMember(String uid) {
    if (!FirebaseBootstrap.initialized) return false;
    final user = FirebaseAuth.instance.currentUser;
    return user != null &&
        user.uid == uid &&
        user.providerData.any((info) => info.providerId == 'google.com');
  }

  ContentTracking get tracking => ContentTracking.instance;
  Future<bool> isTaken(String handle, String uid) =>
      UserRepository().isUsernameTaken(handle, exceptUid: uid);
  int get cooldownDays => SocialService.instance.usernameCooldownDaysLeft;
  String get decoration => DecorationController.instance.selectedId;
  Future<ProfileImage?> pick(BuildContext context) =>
      NChatAvatarPicker.pick(context);

  Future<void> commit(
    UserProfile original,
    UserProfile draft,
    String? decoration,
    String? previous,
  ) async {
    Exception? reason;
    final saved = await SocialService.instance.saveUserProfile(
      draft,
      original: original,
      usernameChanged: draft.username != original.username,
      selections: {
        if (decoration != null && previous != null && previous != decoration)
          DecorationSlot.avatar: (before: previous, after: decoration),
      },
      onFailure: (failure) => reason = failure,
    );
    if (!saved)
      throw RegistrationFailure(switch (reason) {
        ProfileSaveFailure.usernameTaken => 'username-already-in-use',
        ProfileSaveFailure.conflict => 'conflict',
        ProfileSaveFailure.locked => 'decoration',
        _ => 'network',
      });
  }

  Future<void> save({
    required String uid,
    required UserProfile original,
    required UserProfile draft,
    required String? decoration,
    required String? previous,
    required ProfileImage? photo,
    required ValueChanged<double> progress,
    ProfileContent? content,
  }) async {
    void checkOwner() {
      if (!current(uid)) throw const RegistrationFailure('account-changed');
    }

    checkOwner();
    if (!DisplayNamePolicy.validate(draft.resolvedName).ok)
      throw const RegistrationFailure('invalid-display-name');
    final rename = draft.username != original.username;
    if (rename &&
        (!UsernamePolicy.validateFormat(draft.username).ok ||
            await isTaken(draft.username, uid))) {
      throw const RegistrationFailure('username-already-in-use');
    }
    checkOwner();
    if (content != null) {
      await content.save(uid);
      checkOwner();
    }
    if (photo != null) {
      try {
        draft.avatar = await photo.upload(uid, progress);
      } on Exception {
        throw const RegistrationFailure('avatar');
      }
      checkOwner();
    }
    await commit(original, draft, decoration, previous);
    checkOwner();
  }
}

class NChatProfileSetup extends StatefulWidget {
  const NChatProfileSetup({
    super.key,
    required this.uid,
    required this.onContinue,
    this.service = const ProfileRegistration(),
  });
  final String uid;
  final VoidCallback onContinue;
  final ProfileRegistration service;

  @override
  State<NChatProfileSetup> createState() => _NChatProfileSetupState();
}

class _NChatProfileSetupState extends State<NChatProfileSetup> {
  late final _base = widget.service.profile();
  late final bool _google;
  late final _content = _google
      ? ProfileContent(widget.uid, widget.service.tracking)
      : null;
  late final _name = TextEditingController(
    text: _google && _base.resolvedName.contains('@') ? '' : _base.resolvedName,
  );
  late final _username = TextEditingController(text: _base.username);
  late final _bio = TextEditingController(text: _base.bio);
  late bool _editing =
      _base.username.isEmpty ||
      !DisplayNamePolicy.validate(_base.resolvedName).ok;
  ProfileImage? _photo;
  String? _decoration, _previous, _error;
  String _rejected = '';
  bool _busy = false, _removeAvatar = false;
  final _progress = ValueNotifier<double?>(null);
  bool get _current => mounted && widget.service.current(widget.uid);
  String get _avatar => _photo?.preview ?? (_removeAvatar ? '' : _base.avatar);

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider?>()?.user;
    final provider = user?.uid == widget.uid ? user?.provider : null;
    _google = provider == 'google.com' || widget.service.googleMember(widget.uid);
  }

  @override
  void dispose() {
    _photo?.cancelUpload();
    _name.dispose();
    _username.dispose();
    _bio.dispose();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy || !_current) return;
    setState(() => _busy = true);
    try {
      final result = await widget.service.pick(context);
      if (!_current || result == null) return;
      _photo = result;
      _error = null;
    } on Exception {
      if (mounted) _error = AppLocalizations.of(context).epImageFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _customize() {
    if (!_current) return;
    final initial = widget.service.decoration;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NovaCosmeticPicker(
          imageUrl: _avatar,
          name: _name.text,
          initialId: _decoration ?? initial,
          onSelect: (id) {
            if (!_current) return;
            setState(() {
              _previous ??= initial;
              _decoration = id;
              _error = null;
            });
          },
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!_current) {
      setState(() => _error = AppLocalizations.of(context).nrAccountChanged);
      return;
    }
    FocusScope.of(context).unfocus();
    final loc = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final draft = _base.copy();
    if (_name.text != _base.resolvedName)
      draft.displayName = DisplayNamePolicy.sanitize(_name.text);
    if (_username.text != _base.username)
      draft.username = UsernamePolicy.normalize(_username.text);
    if (_bio.text != _base.bio) draft.bio = _bio.text.trim();
    if (_removeAvatar) draft.avatar = '';
    try {
      await widget.service.save(
        uid: widget.uid,
        original: _base,
        draft: draft,
        decoration: _decoration,
        previous: _previous,
        photo: _photo,
        content: _content,
        progress: (fraction) {
          if (_current) _progress.value = fraction;
        },
      );
      if (_current) widget.onContinue();
    } on RegistrationFailure catch (failure) {
      if (!mounted) return;
      _error = switch (failure.code) {
        'avatar' => loc.nrPhotoFailed,
        'content' => loc.nrSaveFailed,
        'storage' => loc.trackingDiskError,
        'decoration' => loc.epApplyFailed,
        'conflict' || 'account-changed' => loc.epChangesConflict,
        'invalid-display-name' => loc.epDisplayNameInvalid,
        'username-already-in-use' => null,
        _ => loc.epSaveFailed,
      };
      if (failure.code == 'username-already-in-use') {
        _rejected = draft.username;
        _editing = true;
      }
    } on Exception {
      _error = loc.epSaveFailed;
    } finally {
      if (mounted) {
        _progress.value = null;
        setState(() => _busy = false);
      }
    }
  }

  Widget _avatarPicker() => Center(
    child: NChatAvatarPicker(
      name: _name.text,
      avatar: _avatar,
      decoration: _decoration ?? widget.service.decoration,
      onPick: _busy ? null : _pick,
      onRemove: _busy || (_photo == null && (!_google || _avatar.isEmpty))
          ? null
          : () => setState(() {
              if (_photo == null) _removeAvatar = true;
              _photo = null;
              _error = null;
            }),
    ),
  );

  Widget _bioField(AppLocalizations loc) => AppTextField(
    controller: _bio,
    enabled: !_busy,
    label: loc.epBio,
    hint: loc.nrBioHint,
    maxLength: 500,
    maxLines: 2,
  );

  Widget _uploadProgress() => ValueListenableBuilder(
    valueListenable: _progress,
    builder: (_, value, _) => value == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: FluentProgressBar(value: value),
          ),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    final content = _content;
    if (content != null || _editing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NChatRegistrationHeader(
            title: _google ? loc.nrCompleteProfile : loc.nrIdentity,
            description: loc.nrIdentityHint,
          ),
          if (_google) ...[
            const SizedBox(height: AppSpacing.md),
            ValueListenableBuilder(
              valueListenable: _name,
              builder: (_, _, _) => _avatarPicker(),
            ),
            TextButton(
              onPressed: _busy ? null : _customize,
              child: Text(loc.epAvatarStyle),
            ),
            const SizedBox(height: AppSpacing.md),
          ] else
            const SizedBox(height: AppSpacing.xxxl),
          RegistrationIdentity(
            uid: widget.uid,
            name: _name,
            username: _username,
            original: _base.username,
            rejected: _rejected,
            error: _error,
            busy: _busy,
            isTaken: widget.service.isTaken,
            cooldownDays: widget.service.cooldownDays,
            label: loc.cbContinue,
            details: content == null
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.lg),
                      _bioField(loc),
                      const SizedBox(height: AppSpacing.md),
                      ProfileContentSelector(content: content, busy: _busy),
                      _uploadProgress(),
                    ],
                  ),
            onSubmit: _google
                ? _save
                : () {
                    FocusScope.of(context).unfocus();
                    setState(() {
                      _editing = false;
                      _error = null;
                    });
                  },
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NChatRegistrationHeader(
          title: loc.nrPersonalize,
          description: loc.nrProfileHint,
        ),
        const SizedBox(height: AppSpacing.xxl),
        _avatarPicker(),
        const SizedBox(height: AppSpacing.sm),
        Text(
          DisplayNamePolicy.sanitize(_name.text),
          textAlign: TextAlign.center,
          style: type.title,
        ),
        Text(
          '@${_username.text.trim()}',
          textAlign: TextAlign.center,
          style: type.bodySub,
        ),
        ValueListenableBuilder(
          valueListenable: _bio,
          builder: (_, value, _) => value.text.trim().isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(
                    value.text.trim(),
                    textAlign: TextAlign.center,
                    style: type.body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: _busy ? null : () => setState(() => _editing = true),
              child: Text(loc.epIdentity),
            ),
            TextButton(
              onPressed: _busy ? null : _customize,
              child: Text(loc.epAvatarStyle),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _bioField(loc),
        NChatRegistrationError(_error),
        const SizedBox(height: AppSpacing.xxxl),
        _uploadProgress(),
        NChatRegistrationButton(
          loading: _busy,
          label: loc.cbContinue,
          onPressed: _busy ? null : _save,
        ),
      ],
    );
  }
}
