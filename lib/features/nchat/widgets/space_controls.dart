import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:collection/collection.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/services/space_service.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

extension SpaceLabels on BuildContext {
  String spaceText(String en, String id) =>
      Localizations.localeOf(this).languageCode == 'id' ? id : en;

  String visibilityLabel(String visibility) => switch (visibility) {
    'public' => AppLocalizations.of(this).ncVisibilityPublic,
    'invite' => spaceText('Invite only', 'Khusus undangan'),
    _ => AppLocalizations.of(this).ncVisibilityPrivate,
  };

  String kindLabel(Conversation room) {
    final loc = AppLocalizations.of(this);
    return switch (room.kind) {
      'channel' => loc.ncKindChannel,
      'community' => loc.ncKindCommunity,
      _ => loc.ncKindGroup,
    };
  }
}

String spaceFailure(BuildContext context, Object error) {
  final loc = AppLocalizations.of(context);
  if (error is! NovaMemberException || error.message == 'unknown_endpoint') {
    return novaErrorText(loc, error, fallback: loc.ncActionFailed);
  }
  switch (error.message) {
    case 'policy_changed':
      return loc.nciChanged;
    case 'slow_mode':
      return loc.nciSlowWait;
    case 'already_joined':
      return context.spaceText('Already a member', 'Sudah menjadi anggota');
    case 'slug_taken':
      return loc.ncLinkTaken;
    case 'invalid_slug':
      return loc.ncLinkInvalid;
    case 'role_limit':
      return context.spaceText(
        'You can have up to 32 custom roles.',
        'Maksimal 32 peran khusus.',
      );
    case 'space_full':
      return context.spaceText('This room is full.', 'Ruang ini sudah penuh.');
    case 'request_outdated':
      return context.spaceText(
        'Rules or access changed. A new request is required.',
        'Aturan atau akses berubah. Perlu permintaan baru.',
      );
  }
  return switch (error.code) {
    'already-exists' => context.spaceText(
      'Already in use or already a member.',
      'Sudah digunakan atau sudah menjadi anggota.',
    ),
    'not-found' => context.spaceText(
      'This room or account was not found.',
      'Ruang atau akun tidak ditemukan.',
    ),
    'resource-exhausted' => context.spaceText(
      'Please wait before trying again.',
      'Tunggu sebentar sebelum mencoba lagi.',
    ),
    'permission-denied' => context.spaceText(
      'You don’t have permission to do that.',
      'Kamu tidak punya izin untuk tindakan ini.',
    ),
    'invalid-argument' => context.spaceText(
      'Check the details and try again.',
      'Periksa data dan coba lagi.',
    ),
    _ => novaErrorText(loc, error, fallback: loc.ncActionFailed),
  };
}

Future<bool> applySpaceAction(
  BuildContext context,
  Conversation room,
  String action, {
  required Map<String, dynamic> data,
  String? success,
}) async {
  final me = ChatService.instance.uid;
  final dismiss = AppNotification.loading(
    AppLocalizations.of(context).ncSending,
  );
  try {
    await SpaceService.call(action, id: room.id, data: data);
  } on Exception catch (error) {
    if (context.mounted && me == ChatService.instance.uid)
      AppNotification.error(spaceFailure(context, error));
    return false;
  } finally {
    dismiss();
  }
  if (!context.mounted || me != ChatService.instance.uid) return false;
  AppNotification.success(
    success ?? context.spaceText('Changes saved', 'Perubahan tersimpan'),
  );
  return true;
}

bool sameSpaceDetails(Conversation a, Conversation b, String uid) {
  const deep = DeepCollectionEquality();
  return a.id == b.id &&
      a.name == b.name &&
      a.kind == b.kind &&
      a.ownerId == b.ownerId &&
      a.clanId == b.clanId &&
      a.avatar == b.avatar &&
      a.description == b.description &&
      a.visibility == b.visibility &&
      a.publicSlug == b.publicSlug &&
      a.privateToken == b.privateToken &&
      a.verified == b.verified &&
      a.subscriberCount == b.subscriberCount &&
      a.lastBoardAt == b.lastBoardAt &&
      a.createdAt == b.createdAt &&
      a.slowModeSeconds == b.slowModeSeconds &&
      a.postingPolicy == b.postingPolicy &&
      a.disappearSeconds == b.disappearSeconds &&
      deep.equals(a.restrictedUntil, b.restrictedUntil) &&
      deep.equals(a.pinnedMessageIds, b.pinnedMessageIds) &&
      a.banner == b.banner &&
      a.theme == b.theme &&
      a.verification == b.verification &&
      a.welcome == b.welcome &&
      a.rules == b.rules &&
      a.clearedAt[uid] == b.clearedAt[uid] &&
      deep.equals(a.interests, b.interests) &&
      deep.equals(a.admins, b.admins) &&
      deep.equals(a.moderators, b.moderators) &&
      deep.equals(a.memberRoles, b.memberRoles) &&
      deep.equals(a.roleNames, b.roleNames) &&
      deep.equals(a.customRoles, b.customRoles) &&
      deep.equals(a.mutedMembers, b.mutedMembers) &&
      deep.equals(a.participants, b.participants);
}

/// Keep presence, read receipts, typing and new messages out of room settings.
class LiveSpace extends StatefulWidget {
  const LiveSpace({super.key, required this.initial, required this.builder});
  final Conversation initial;
  final Widget Function(BuildContext, Conversation) builder;

  @override
  State<LiveSpace> createState() => _LiveSpaceState();
}

class _LiveSpaceState extends State<LiveSpace> {
  final _me = ChatService.instance.uid;
  late Stream<Conversation?> _stream = _watch();
  Timer? _restrictionTimer;
  StreamSubscription<User?>? _auth;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    if (_me == null) return;
    _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || _ended || user?.uid == _me && user?.isAnonymous == false)
        return;
      _restrictionTimer?.cancel();
      setState(() => _ended = true);
    });
  }

  void _scheduleExpiry(Conversation room) {
    _restrictionTimer?.cancel();
    final until = room.restrictedUntil[_me];
    if (until == null) return;
    final now = DateTime.now();
    if (until.isAfter(now)) {
      _restrictionTimer = Timer(until.difference(now), () => setState(() {}));
    }
  }

  @override
  void dispose() {
    _restrictionTimer?.cancel();
    unawaited(_auth?.cancel());
    super.dispose();
  }

  Stream<Conversation?> _watch() {
    final me = _me;
    if (me == null) return const Stream.empty();
    // Forward cancellation immediately, even when the server has sent no
    // further room event since the route was popped.
    return ChatService.instance
        .watchConversation(widget.initial.id)
        .map(
          (room) =>
              room != null &&
                  room.participants.contains(me) &&
                  !room.isHiddenFor(me)
              ? room
              : null,
        )
        .distinct(
          (before, after) =>
              before != null &&
              after != null &&
              sameSpaceDetails(before, after, me),
        );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Conversation?>(
    stream: _ended ? null : _stream,
    initialData: widget.initial,
    builder: (context, snapshot) {
      final room = snapshot.data;
      if (!_ended &&
          room != null &&
          _me != null &&
          room.participants.contains(_me) &&
          !room.isHiddenFor(_me) &&
          _me == ChatService.instance.uid) {
        _scheduleExpiry(room);
        return widget.builder(context, room);
      }
      _restrictionTimer?.cancel();
      final loc = AppLocalizations.of(context);
      final error = snapshot.error;
      final denied =
          error is FirebaseException &&
          const {'permission-denied', 'unauthenticated'}.contains(error.code);
      final retryable = snapshot.hasError && !denied && !_ended;
      return Scaffold(
        backgroundColor: context.appColors.background,
        appBar: NChatSettingsBar(title: loc.homeTitle, showSave: false),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  retryable ? novaErrorText(loc, error!, fallback: loc.ncChatSyncFailed) : loc.roomUnavailable,
                  textAlign: TextAlign.center,
                ),
                if (retryable)
                  AppButton.text(
                    label: loc.retry,
                    onPressed: () => setState(() => _stream = _watch()),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class SpaceBody extends StatelessWidget {
  const SpaceBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: child,
      ),
    ),
  );
}

class SpaceExit extends StatefulWidget {
  const SpaceExit({super.key, required this.room});
  final Conversation room;

  @override
  State<SpaceExit> createState() => _SpaceExitState();
}

class _SpaceExitState extends State<SpaceExit> {
  bool _busy = false;

  Future<void> _exit(bool delete) async {
    final room = widget.room;
    final loc = AppLocalizations.of(context);
    final label = context.kindLabel(room);
    final chat = ChatService.instance;
    final me = chat.uid;
    final confirmed = await AppDialog.confirm(
      context,
      title: delete ? loc.ncDeleteKind(label) : loc.ncLeaveKind(label),
      body: delete ? loc.ncDeleteKindBody(label) : loc.ncLeaveKindBody(label),
      confirmLabel: delete ? loc.ncDeleteConfirm : loc.ncLeaveConfirm,
      danger: true,
    );
    if (!mounted || !confirmed || me != chat.uid) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    try {
      if (delete) {
        await chat.deleteCommunity(room.id);
      } else {
        await chat.leaveCommunity(room.id);
      }
      if (navigator.mounted && route?.isCurrent == true) navigator.pop(true);
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        AppNotification.error(spaceFailure(context, error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final label = context.kindLabel(widget.room);
    final owner = widget.room.ownerId == ChatService.instance.uid;
    return NChatSettingsSection(
      footer: owner
          ? context.spaceText(
              'To leave without deleting, transfer ownership from the member list first.',
              'Untuk keluar tanpa menghapus, alihkan kepemilikan dari daftar anggota terlebih dahulu.',
            )
          : null,
      children: [
        NChatSettingsAction(
          icon: owner ? AppIcons.delete02 : AppIcons.logout02,
          label: owner ? loc.ncDeleteKind(label) : loc.ncLeaveKind(label),
          destructive: true,
          busy: _busy,
          onTap: () => _exit(owner),
        ),
      ],
    );
  }
}
