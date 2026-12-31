import 'dart:async';

import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/controllers/peer_profile.dart';
import 'package:kumaanime/features/nchat/calls/pages/call_actions.dart';
import 'package:kumaanime/features/nchat/groups/space_media.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileEffects.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/info_scaffold.dart';

class NChatInfoPage extends StatelessWidget {
  const NChatInfoPage({super.key, required this.conversation, this.onMessage});
  final Conversation conversation;
  final VoidCallback? onMessage;

  @override
  Widget build(BuildContext context) => LiveSpace(
    key: ValueKey(conversation.id),
    initial: conversation,
    builder: (_, room) => _ContactInfo(
      key: ValueKey(room.otherParticipant(ChatService.instance.uid ?? '')),
      room: room,
      onMessage: onMessage,
    ),
  );
}

class _ContactInfo extends StatefulWidget {
  const _ContactInfo({super.key, required this.room, this.onMessage});
  final Conversation room;
  final VoidCallback? onMessage;
  @override
  State<_ContactInfo> createState() => _ContactInfoState();
}

class _ContactInfoState extends State<_ContactInfo>
    with PeerProfile<_ContactInfo> {
  final _chat = ChatService.instance;
  final _settings = NChatSettings.instance;
  late final _owner = _chat.uid;
  late final _calls = CallActions(_owner ?? '');
  late final _profileRepo = ProfileRepository(profileUid);
  StreamSubscription<String>? _relationship;
  Map<String, dynamic> _access = const {};
  int _revision = 0;
  bool _contactable = false;
  String? _status;
  Map<String, dynamic>? _parsedDocument;
  UserProfile? _profileData;
  String get _hero => 'nchat-room:${_room.id}';
  Conversation get _room => widget.room;
  @override
  String get profileUid => _room.otherParticipant(_owner ?? '');
  bool get _person =>
      profileUid != VerifiedClaimService.botUid && profileUid != _owner;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_person || _owner == null) return;
    if (!NChatPerformance.active(context)) {
      _cancelAccess();
    } else {
      _relationship ??= SocialService.instance
          .watchFriendStatus(profileUid)
          .listen(
            (status) {
              if (!mounted || !_profileRepo.current || status == _status) return;
              _status = status;
              _contactable = status != 'blocked' && status != 'unavailable';
              _refreshAccess();
            },
            onError: (Object _) {
              _status = null;
              _contactable = false;
              _revision++;
              if (mounted) setState(() => _access = const {});
            },
          );
    }
  }

  @override
  VoidCallback? get onPeerPrivacyChanged => _person ? _refreshAccess : null;

  void _refreshAccess() {
    final revision = ++_revision;
    setState(() => _access = const {});
    if (!_contactable || peerDocument == null || !_profileRepo.current) return;
    final projected = peerDocument?['profileAccess'];
    if (projected is Map<String, dynamic>) {
      _access = projected;
    } else {
      unawaited(_loadAccess(revision));
    }
  }

  Future<void> _loadAccess(int revision) async {
    try {
      final next = await _profileRepo.call('access');
      if (mounted && revision == _revision && _profileRepo.current)
        setState(() => _access = next);
    } on Exception {
      if (mounted && revision == _revision) setState(() => _access = const {});
    }
  }

  void _cancelAccess() {
    _revision++;
    _relationship?.cancel();
    _relationship = null;
    _status = null;
    _contactable = false;
    _access = const {};
  }

  Future<void> _profile(ProfileTab tab) async {
    var message = false;
    await NChatRoutes.push<void>(
      context,
      AndroidUserProfilePage(
        peerUid: profileUid,
        peerInfo: const {},
        initialTab: tab,
        heroTag: _hero,
        onMessage: () {
          if (!mounted || message || _owner != _chat.uid) return;
          message = true;
          Navigator.pop(context);
        },
      ),
    );
    if (!mounted || _owner != _chat.uid) return;
    if (!message) return;
    if (widget.onMessage case final open?) {
      open();
    } else {
      await Navigator.maybePop(context);
    }
  }

  @override
  void dispose() {
    _cancelAccess();
    _calls.dispose();
    super.dispose();
  }

  Future<void> _call(CallType type) {
    final doc = peerDocument ?? const <String, dynamic>{};
    final alias = _settings.text('nickname', room: _room.id);
    return _calls.start(
      context,
      {
        'uid': profileUid,
        'nickname': alias.isNotEmpty ? alias : UserRead.nameOf(doc, profileUid),
        'avatar': UserRead.avatarOf(doc),
      },
      type,
      conversationId: _room.id,
    );
  }

  Future<void> _more() async {
    final loc = AppLocalizations.of(context);
    final nickname = _settings.text('nickname', room: _room.id);
    final favorite = _settings.list('favorites').contains(_room.id);
    final selected = await AppBottomSheet.show<String>(
      context,
      title: loc.navMore,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (key, icon, label) in [
              ('name', AppIcons.userEdit01, loc.nciNickname),
              (
                'favorite',
                AppIcons.favourite,
                favorite ? loc.novaInboxUnfavorite : loc.novaInboxFavorite,
              ),
              if (_person && _access.isNotEmpty)
                ('share', AppIcons.share01, loc.nciShare),
              ('profile', AppIcons.userCircle02, loc.ncViewProfile),
            ])
              NChatSettingsRow(
                icon: icon,
                label: label,
                value: key == 'name' ? nickname : null,
                onTap: () => Navigator.pop(sheet, key),
              ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || _chat.uid != _owner) return;
    final bool saved;
    switch (selected) {
      case 'profile':
        await _profile(ProfileTab.overview);
        return;
      case 'share':
        await shareNovaProfile(profileUid, context: context);
        return;
      case 'favorite':
        final ids = _settings.list('favorites').toSet();
        if (favorite) {
          ids.remove(_room.id);
        } else {
          ids.add(_room.id);
        }
        saved = await _settings.update({'favorites': ids.toList()});
      case 'name':
        final name = await AppDialog.input(
          context,
          title: loc.nciNickname,
          initial: nickname,
          hint: loc.nciNicknameHint,
          confirmLabel: loc.ncSave,
        );
        if (!mounted || name == null || name == nickname || _owner != _chat.uid)
          return;
        if (name.runes.length > 32) {
          AppNotification.warning(loc.spNicknameLimit);
          return;
        }
        saved = await _settings.update({
          'nickname': name.isEmpty ? null : name,
        }, room: _room.id);
      default:
        return;
    }
    if (!mounted || _owner != _chat.uid) return;
    if (!saved) {
      final error = _settings.syncError;
      AppNotification.error(error == null ? loc.nchatAccountSaveFailed : novaErrorText(loc, error, fallback: loc.nchatAccountSaveFailed));
    } else if (_settings.syncing) {
      AppNotification.info(loc.nsOfflinePending);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final document = !_person || _contactable ? peerDocument : null;
    if (!identical(document, _parsedDocument)) {
      _parsedDocument = document;
      _profileData = document == null ? null : UserProfile.fromMap(document);
    }
    final profile = _profileData;
    final name = document == null
        ? profileUid
        : UserRead.nameOf(document, profileUid);
    final canCall =
        callablePeer(_owner ?? '', profileUid) &&
        CallService.instance.available;
    return ProfileEffectOverlay.peer(
      uid: _person && _contactable && document != null ? profileUid : null,
      document: document,
      child: _info(loc, document, profile, name, canCall),
    );
  }

  Widget _info(
    AppLocalizations loc,
    Map<String, dynamic>? document,
    UserProfile? profile,
    String name,
    bool canCall,
  ) {
    return ListenableBuilder(
      listenable: _settings.changes('nickname'),
      child: document == null || profile == null
          ? NChatProfileHeader(
              uid: profileUid,
              document: const {},
              fallbackName: name,
              heroTag: _hero,
              onPhoto: () => _profile(ProfileTab.overview),
            )
          : NChatProfileHeader(
              uid: profileUid,
              document: document,
              profile: profile,
              heroTag: _hero,
              actions: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (profile.bio.isNotEmpty) ProfileBio(text: profile.bio),
                  ProfileActivity(document: document),
                ],
              ),
            ),
      builder: (context, identity) {
        final alias = _settings.text('nickname', room: _room.id);
        return NChatInfoScaffold(
          room: _room,
          title: loc.nciContact,
          compactTitle: alias.isNotEmpty ? alias : name,
          primaryTab: loc.ncProfile,
          media: SpaceMedia(
            room: _room,
            onJump: (id) => Navigator.pop<String>(context, id),
          ),
          actions: [
            AppIconButton(
              icon: AppIcons.moreHorizontal,
              tooltip: loc.navMore,
              color: context.appColors.accent,
              onPressed: _more,
            ),
          ],
          header: NChatInfoHeader(
            room: _room,
            identity: identity!,
            onMessage: widget.onMessage,
            showMessage: !_person || _access['messagePrivacy'] == true,
            actions: [
              if (canCall && _access['callPrivacy'] == true)
                NChatQuickAction(
                  icon: AppIcons.call,
                  label: loc.ncCallVoice,
                  onTap: () => _call(CallType.voice),
                ),
              if (canCall && _access['videoCallPrivacy'] == true)
                NChatQuickAction(
                  icon: AppIcons.video01,
                  label: loc.ncCallVideo,
                  onTap: () => _call(CallType.video),
                ),
              if (_person && _access.isNotEmpty)
                NChatQuickAction(
                  icon: AppIcons.share01,
                  label: loc.nciShare,
                  onTap: () => shareNovaProfile(profileUid, context: context),
                ),
            ],
          ),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              sliver: SliverToBoxAdapter(
                child: NChatSettingsSection(
                  children: [
                    NChatSettingsRow(
                      icon: AppIcons.userCircle02,
                      label: loc.ncViewMainProfile,
                      value: alias,
                      onTap: () => _profile(ProfileTab.overview),
                    ),
                    if (_person)
                      for (final (tab, icon, label) in [
                        if (_access['boardPrivacy'] == true)
                          (ProfileTab.board, AppIcons.news, loc.profileBoard),
                        if (_access['wishlistPrivacy'] == true)
                          (
                            ProfileTab.wishlist,
                            AppIcons.bookmark01,
                            loc.profileWishlist,
                          ),
                        if (_access['friendsPrivacy'] == true) ...[
                          (
                            ProfileTab.friends,
                            AppIcons.userMultiple,
                            loc.friendsMutual,
                          ),
                          (
                            ProfileTab.groups,
                            AppIcons.userGroup,
                            loc.nciMutualGroups,
                          ),
                        ],
                      ])
                        NChatSettingsRow(
                          icon: icon,
                          label: label,
                          onTap: () => _profile(tab),
                        ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
