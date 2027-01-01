import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:kumaanime/core/app/featureFlags.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/screens/decoration_settings.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/profile/badge_collection_tile.dart';
import 'package:kumaanime/features/profile/profile.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/features/profile_effects/profile_effect_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/logic/cosmetics.dart' as legacy;
import 'package:kumaanime/ui/android/pages/account/androidCosmeticPicker.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';
import 'package:material_ui/material_ui.dart';

import 'profileBannerEditor.dart';
import 'profileEditorPreview.dart';
import 'profileImage.dart';

part 'profileEditorFields.dart';

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key, this.avatarTag})
    : _initial = _Section.identity;
  const EditProfilePage.appearance({super.key})
    : _initial = _Section.appearance,
      avatarTag = null;
  const EditProfilePage.connections({super.key})
    : _initial = _Section.privacy,
      avatarTag = null;

  final _Section _initial;

  final Object? avatarTag;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

enum _Section { identity, appearance, privacy }

class _EditProfilePageState extends State<EditProfilePage> {
  final _social = SocialService.instance;
  final _cosmetics = DecorationController.instance;
  final _selections = <DecorationSlot, String>{};
  final _selectionBase = <DecorationSlot, String>{};
  final _removedConnections = <ProfileConnection>{};
  List<ProfileConnection> _connections = const [];
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _bio = TextEditingController();
  final _status = TextEditingController();
  final _pronouns = TextEditingController();
  final _links = List.generate(
    ProfileLinks.limit,
    (_) => TextEditingController(),
  );
  final _errors = <TextEditingController, String>{};
  final _progress = ValueNotifier<double?>(null);
  final _preview = ValueNotifier(0);
  final _scroll = ScrollController();
  final _focus = <TextEditingController, FocusNode>{};
  late UserProfile _original, _draft;
  String? _uid;
  ProfileImage? _photo;
  late _Section _section = widget._initial;
  bool _loading = true, _failed = false, _dirty = false, _busy = false;
  bool _picking = false, _rename = false, _uploadCancelled = false;
  String? _takenHandle;
  Object? _loadError;
  int _linkCount = 1;
  int _replay = 0;

  bool get _current => mounted && _uid == _social.uid && _social.isReady;
  String _selected(DecorationSlot slot) =>
      _selections[slot] ?? _cosmetics.selected(slot);

  @override
  void initState() {
    super.initState();
    _cosmetics.openPicker();
    _cosmetics.addListener(_selectionChanged);
    _social.profileNotifier.addListener(_accountChanged);
    if (_social.isReady) _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_dirty) _validate(AppLocalizations.of(context));
  }

  void _accountChanged() {
    if (_uid != null && _uid != _social.uid) {
      _cancelUpload();
      setState(() {
        _failed = true;
        _loading = false;
        _dirty = false;
      });
      return;
    }
    if (!_social.isReady) return;
    if (_uid == null && _loading) {
      _load();
    }
  }

  Future<void> _load() async {
    _uid = _social.uid;
    if (_uid == null) {
      _loadFailed(const FormatException('profile_missing'));
      return;
    }
    try {
      final profile = await _social.profileForEditing();
      if (!_current) return;
      _original = profile;
      _connections = _social.connections;
      _restore();
    } on Exception catch (error) {
      _loadFailed(error);
    } on StateError catch (error) {
      _loadFailed(error);
    }
  }

  void _loadFailed(Object error) {
    if (!mounted) return;
    setState(() {
      _loadError = error;
      _loading = false;
      _failed = true;
    });
  }

  @override
  void dispose() {
    _cancelUpload();
    _social.profileNotifier.removeListener(_accountChanged);
    _cosmetics.removeListener(_selectionChanged);
    _cosmetics.closePicker();
    for (final controller in [
      _name,
      _username,
      _bio,
      _status,
      _pronouns,
      ..._links,
    ]) {
      controller.dispose();
    }
    for (final node in _focus.values) {
      node.dispose();
    }
    _progress.dispose();
    _preview.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _restore() {
    final profile = _original.copy()..profileEffect = _original.profileEffect;
    if (profile.displayName.isEmpty) profile.displayName = _social.nickname;
    _name.text = profile.displayName;
    _username.text = profile.username;
    _rename = false;
    _takenHandle = null;
    _bio.text = profile.bio;
    _status.text = profile.customStatus;
    _pronouns.text = profile.pronouns;
    _linkCount = profile.socialLinks.length.clamp(1, ProfileLinks.limit);
    for (var i = 0; i < _links.length; i++) {
      _links[i].text = profile.socialLinks.elementAtOrNull(i) ?? '';
    }
    setState(() {
      _draft = profile;
      _photo = null;
      _selections.clear();
      _selectionBase.clear();
      _removedConnections.clear();
      _errors.clear();
      _loadError = null;
      _loading = _failed = false;
      _dirty = false;
    });
  }

  void _selectionChanged() {
    if (!_current || _loading || _failed || _busy) return;
    _selections.removeWhere((slot, id) => _cosmetics.selected(slot) == id);
    _selectionBase.removeWhere((slot, _) => !_selections.containsKey(slot));
    _refresh();
  }

  bool get _changed {
    final a = _original, b = _draft;
    return _selections.isNotEmpty ||
        _removedConnections.isNotEmpty ||
        (a.displayName.isEmpty ? _social.nickname : a.displayName) !=
            b.displayName ||
        _rename ||
        a.bio != b.bio ||
        a.customStatus != b.customStatus ||
        a.pronouns != b.pronouns ||
        a.avatar != b.avatar ||
        a.country != b.country ||
        a.showStatus != b.showStatus ||
        a.shareActivity != b.shareActivity ||
        a.showSocialLinks != b.showSocialLinks ||
        !listEquals(a.socialLinks, b.socialLinks) ||
        a.themeId != b.themeId ||
        a.usernameEffect != b.usernameEffect ||
        a.legacyUsername != b.legacyUsername ||
        a.frame != b.frame ||
        a.serverTag != b.serverTag ||
        (!identical(a.profileEffect, b.profileEffect) &&
            !mapEquals(a.profileEffect.toMap(), b.profileEffect.toMap()));
  }

  void _refresh({bool controls = true}) {
    final dirty = _changed;
    final hadErrors = _errors.isNotEmpty;
    if (dirty) {
      _validate(AppLocalizations.of(context));
    } else {
      _errors.clear();
    }
    if (controls || dirty != _dirty || hadErrors || _errors.isNotEmpty) {
      setState(() => _dirty = dirty);
    } else {
      _preview.value++;
    }
  }

  Future<void> _discard({required bool leave}) async {
    if (_busy) return;
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: leave ? loc.epDiscardQuestion : loc.epResetQuestion,
      body: loc.epDiscardDetail,
      confirmLabel: leave ? loc.epDiscard : loc.epReset,
      danger: true,
    );
    if (!mounted || !confirmed) return;
    if (leave) {
      Navigator.pop(context);
    } else {
      _restore();
    }
  }

  Future<void> _editBanner() async {
    FocusScope.of(context).unfocus();
    final loc = AppLocalizations.of(context);
    final saved = await AppBottomSheet.show<UserProfile>(
      context,
      title: loc.epChangeBanner,
      isDismissible: false,
      child: ProfileBannerEditor(
        uid: _uid!,
        original: _original,
        draft: _draft,
      ),
    );
    if (!_current || saved == null) return;
    for (final profile in [_original, _draft]) {
      profile.banner = saved.banner;
      profile.bannerSeed = saved.bannerSeed;
    }
    _refresh();
    _scrollToPreview(context);
    AppNotification.success(loc.epSaved);
  }

  Future<void> _editPhoto() async {
    FocusScope.of(context).unfocus();
    final loc = AppLocalizations.of(context);
    final current = _draft.avatar;
    final google = _social.googlePhotoUrl;
    final selection = await AppBottomSheet.show<String>(
      context,
      title: loc.epAvatar,
      child: Builder(
        builder: (sheet) {
          void choose(String value) => Navigator.pop(sheet, value);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetOption(
                label: loc.epUploadAvatar,
                icon: AppIcons.image01,
                selected: false,
                onTap: () => choose('upload'),
              ),
              if (google.isNotEmpty)
                AppSheetOption(
                  label: loc.useGooglePhoto,
                  icon: AppIcons.userCircle,
                  selected: current == google,
                  onTap: () => choose(google),
                ),
              AppSheetOption(
                label: loc.restoreDefaultAvatar,
                trailing: const NovaDefaultAvatar(size: AppSpacing.largeGap),
                selected: current.isEmpty,
                onTap: () => choose(''),
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final emoji in const [
                    '😺',
                    '🦊',
                    '🐼',
                    '🐯',
                    '🐧',
                    '🐨',
                    '🦁',
                    '🐸',
                    '🐙',
                    '👾',
                    '🍥',
                    '⭐',
                  ])
                    AppPressable(
                      selected: current == emoji,
                      shape: const CircleBorder(),
                      selectedBorderColor: context.appColors.accent,
                      onTap: () => choose(emoji),
                      child: SizedBox.square(
                        dimension: AppSpacing.touchTarget,
                        child: Center(
                          child: Text(
                            emoji,
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
    if (!_current || selection == null) return;
    ProfileImage? image;
    if (selection == 'upload') {
      setState(() => _picking = _busy = true);
      try {
        image = await ProfileImage.pick(context, banner: false);
        if (!_current || image == null) return;
      } on Exception {
        if (mounted) AppNotification.error(loc.epImageFailed);
        return;
      } finally {
        if (mounted) setState(() => _picking = _busy = false);
      }
    }
    _photo = image;
    _draft.avatar = image?.preview ?? selection;
    _refresh();
  }

  void _stage(DecorationSlot slot, String id, String previous) {
    if (id == _cosmetics.selected(slot)) {
      _selections.remove(slot);
      _selectionBase.remove(slot);
    } else {
      _selectionBase.putIfAbsent(slot, () => previous);
      _selections[slot] = id;
    }
  }

  Future<void> _choose(DecorationSlot slot) async {
    if (!_current || _busy) return;
    FocusScope.of(context).unfocus();
    final previous = {
      for (final key in DecorationSlot.values) key: _cosmetics.selected(key),
    };
    Map<DecorationSlot, String>? changes;
    await Navigator.of(context).push<void>(
      customizationRoute(NovaCosmeticPicker(
        profile: _draft,
        selection: _selected,
        initialSlot: slot,
        onDraft: (selection) => changes = selection,
      )),
    );
    final selected = changes;
    if (!_current || selected == null || selected.isEmpty || _busy) return;
    for (final entry in selected.entries) {
      _stage(entry.key, entry.value, previous[entry.key]!);
    }
    _refresh();
    _replayPreview();
  }

  Future<void> _resetDecorations() async {
    if (!_cosmetics.canApply('none') || _cosmetics.saving) return;
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.resetDecorationTitle,
      body: loc.resetDecorationDraft,
      confirmLabel: loc.ncResetDefault,
      danger: true,
    );
    if (!_current || !confirmed || _busy || !_cosmetics.canApply('none') || _cosmetics.saving) return;
    for (final slot in DecorationSlot.values) {
      final current = _cosmetics.selected(slot);
      if (_selected(slot) != 'none') _stage(slot, 'none', current);
    }
    _refresh();
    _scrollToPreview(context);
  }

  void _fullscreen() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push<void>(
      customizationRoute(ProfileEditorPreview(
        original: _original,
        profile: _draft,
        selection: _selected,
      )),
    );
  }

  void _replayPreview() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _replay++);
  }

  void _cancelUpload() {
    if (_uploadCancelled) return;
    _uploadCancelled = true;
    _photo?.cancelUpload();
  }

  Future<void> _upload(UserProfile profile) async {
    final photo = _photo;
    if (!_social.isOnline || photo == null) return;
    _progress.value = 0;
    profile.avatar = await photo.upload(_uid!, (fraction) {
      if (_current) _progress.value = fraction;
    });
    if (mounted) _progress.value = null;
  }

  Future<void> _save() async {
    if (!_current || !_dirty || _busy || _errors.isNotEmpty) return;
    final loc = AppLocalizations.of(context);
    FocusScope.of(context).unfocus();
    _validate(loc);
    if (_errors.isNotEmpty) {
      _showError(_errors.keys.first);
      return;
    }
    if (_selections.entries.any((entry) =>
        !_cosmetics.canApply(entry.value) ||
        (entry.value != 'none' && _cosmetics.productFor(entry.key, entry.value) == null))) {
      _switch(_Section.appearance);
      AppNotification.warning(
        _cosmetics.loading ? loc.ncCheckingEllipsis : loc.epApplyFailed,
      );
      return;
    }
    _uploadCancelled = false;
    final changedHandle = _rename;
    final profile = _draft.copy();
    if (profile.displayName != _original.displayName)
      profile.nickname = profile.displayName;
    if (!changedHandle) profile.username = _original.username;
    setState(() => _busy = true);
    var failure = loc.epSaveFailed;
    try {
      if (_social.isOnline && changedHandle) {
        failure = loc.usernameCheckFailed;
        final taken = await UserRepository().isUsernameTaken(
          profile.username,
          exceptUid: _uid,
        );
        if (!_current) return;
        if (taken) {
          _takenHandle = profile.username;
          _errors[_username] = loc.usernameTaken;
          _showError(_username);
          return;
        }
      }
      failure = loc.msgUploadFailed;
      await _upload(profile);
      if (!_current || _uploadCancelled) return;
      failure = loc.epSaveFailed;
      Exception? saveFailure;
      final ok = await _social.saveUserProfile(
        profile,
        usernameChanged: changedHandle,
        original: _original,
        removedConnections: _removedConnections,
        onFailure: (error) => saveFailure = error,
        selections: {
          for (final entry in _selections.entries)
            entry.key: (before: _selectionBase[entry.key]!, after: entry.value),
        },
      );
      if (!_current) return;
      if (!ok) {
        if (saveFailure == ProfileSaveFailure.usernameTaken) {
          _takenHandle = profile.username;
          _errors[_username] = loc.usernameTaken;
          _showError(_username);
        } else {
          AppNotification.error(switch (saveFailure) {
            ProfileSaveFailure.conflict => loc.spStale,
            ProfileSaveFailure.locked => loc.epApplyFailed,
            FormatException(message: 'account_changed') => loc.ahSignInAgain,
            final error? => novaErrorText(
              loc,
              error,
              fallback: loc.epSaveFailed,
            ),
            null => loc.epSaveFailed,
          });
        }
        return;
      }
      try {
        if (_original.avatar.isNotEmpty &&
            _original.avatar != profile.avatar &&
            _original.avatar != _social.profile.banner) {
          await ProfileImage.removeOwned(
            _uid!,
            _original.avatar,
            banner: false,
          );
        }
        if (_current) AppNotification.success(loc.epSaved);
      } on Exception {
        if (_current) AppNotification.warning(loc.nsMediaChangeFailed);
      }
      if (_current) Navigator.pop(context, true);
    } on Exception catch (error) {
      if (_current && !_uploadCancelled) {
        AppNotification.error(novaErrorText(loc, error, fallback: failure));
      }
    } finally {
      if (mounted) {
        _progress.value = null;
        setState(() => _busy = false);
      }
    }
  }

  void _switch(_Section section) {
    FocusScope.of(context).unfocus();
    setState(() => _section = section);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final conflict = _uid != null && _uid != _social.uid;
    final unavailable = _loading || _failed || conflict;
    return PopScope<Object?>(
      canPop: !_busy && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && _dirty) _discard(leave: true);
      },
      child: Scaffold(
        backgroundColor: context.appColors.background,
        appBar: unavailable ? FluentAppBar(title: loc.epTitle) : null,
        body: SafeArea(
          top: false,
          left: unavailable,
          right: unavailable,
          child: _loading
              ? const Center(child: AppLoading())
              : _failed || conflict
              ? Center(
                  child: Padding(
                    padding: AppSpacing.cardInsetsRoomy,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          conflict
                              ? loc.epChangesConflict
                              : switch (_loadError) {
                                  FormatException(message: 'profile_missing') =>
                                    loc.spUnavailable,
                                  StateError() => loc.epChangesConflict,
                                  final error? => novaErrorText(
                                    loc,
                                    error,
                                    fallback: loc.epLoadFailed,
                                  ),
                                  null => loc.epLoadFailed,
                                },
                          textAlign: TextAlign.center,
                        ),
                        if (!conflict)
                          AppButton.subtle(
                            label: loc.retry,
                            onPressed: () {
                              setState(() => _loading = true);
                              _load();
                            },
                          ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: ExcludeFocus(
                        excluding: _busy,
                        child: AbsorbPointer(
                          absorbing: _busy,
                          child: _body(context, loc),
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      bottom: false,
                      child: _saveBar(context, loc),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  void _scrollToPreview(BuildContext context) {
    FocusScope.of(context).unfocus();
    if (!_scroll.hasClients) return;
    if (AppAnimations.disabled(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: AppAnimations.normal,
        curve: AppAnimations.curve,
      );
    }
  }

  Widget _body(BuildContext context, AppLocalizations loc) {
    final effect = _selected(DecorationSlot.effect);
    final preview = ValueListenableBuilder<int>(
      valueListenable: _preview,
      builder: (context, _, _) => DraftProfileHeader(
        profile: _draft,
        replay: _replay,
        onReplay: _replayPreview,
        selection: _selected,
        avatarTag: widget.avatarTag,
        onPhoto: _editPhoto,
        onBanner: _editBanner,
      ),
    );
    final editor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentSegmented<_Section>(
          values: _Section.values,
          selected: _section,
          labelOf: (tab) => switch (tab) {
            _Section.identity => loc.epIdentity,
            _Section.appearance => loc.epAppearanceSection,
            _Section.privacy => loc.nchatAccountPrivacy,
          },
          onChanged: _switch,
          margin: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.md),
        AppEntrance(
          child: KeyedSubtree(
            key: ValueKey(_section),
            child: switch (_section) {
              _Section.identity => _identity(context, loc),
              _Section.appearance => _appearance(context, loc),
              _Section.privacy => _privacy(context, loc),
            },
          ),
        ),
      ],
    );
    return CustomScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        ValueListenableBuilder<int>(
          valueListenable: _preview,
          builder: (context, _, _) => NovaCollapsibleAppBar(
            title: _draft.resolvedName.isEmpty
                ? loc.epTitle
                : _draft.resolvedName,
            expandedTitle: widget._initial == _Section.appearance
                ? loc.epAvatarDecoration
                : loc.epTitle,
            actions: [
              if (_dirty)
                AppIconButton(
                  icon: AppIcons.refresh,
                  tooltip: loc.epReset,
                  onPressed: _busy ? null : () => _discard(leave: false),
                ),
              AppIconButton(
                icon: Icons.fullscreen_rounded,
                tooltip: loc.previewFullscreen,
                onPressed: _busy ? null : _fullscreen,
              ),
              AppIconButton(
                icon: AppIcons.view,
                tooltip: loc.epPreview,
                onPressed: _busy ? null : () => _scrollToPreview(context),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: DraftEffectViewport(
            effectId: effect,
            complete: _cosmetics.cdn.catalog.value[effect]?.original == true,
            settings: _draft.profileEffect,
            replay: _replay,
            child: preview,
          ),
        ),
        SliverToBoxAdapter(
          child: SafeArea(
            top: false,
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NovaResponsive.mediumWidth,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: AppSpacing.sm,
                    horizontal: NovaResponsive.screenPadding(context),
                  ),
                  child: editor,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _saveBar(BuildContext context, AppLocalizations loc) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: ValueListenableBuilder<double?>(
          valueListenable: _progress,
          builder: (context, progress, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (progress != null) FluentProgressBar(value: progress),
              if (progress != null)
                TextButton(onPressed: _cancelUpload, child: Text(loc.ncCancel)),
              if (_errors.isNotEmpty &&
                  !_busy &&
                  (_links.contains(_errors.keys.first)
                          ? _Section.privacy
                          : _Section.identity) !=
                      _section)
                TextButton(
                  onPressed: () => _showError(_errors.keys.first),
                  child: Text(_errors.values.first),
                ),
              AppButton.primary(
                expand: true,
                label: progress != null
                    ? '${loc.accountUploading} ${(progress * 100).round()}%'
                    : _busy && !_picking
                    ? loc.epSaving
                    : loc.epSaveChanges,
                loading: _busy && !_picking,
                onPressed: _busy || !_dirty || _errors.isNotEmpty
                    ? null
                    : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
