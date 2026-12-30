import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userIdentity.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/verification.dart';

class NChatChannel {
  final String id;
  final String name;
  final String description;
  final String avatar;
  final bool verified;
  final int subscribers;
  final Map<String, dynamic> data;

  const NChatChannel({
    required this.id,
    this.name = '',
    this.description = '',
    this.avatar = '',
    this.verified = false,
    this.subscribers = 0,
    this.data = const {},
  });

  int get subscriberCount => subscribers;

  factory NChatChannel.fromSnapshot(NovaSnapshot snapshot) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return NChatChannel(
      id: snapshot.id,
      name: (data['name'] ?? data['title'] ?? '').toString(),
      description: (data['description'] ?? '').toString(),
      avatar: (data['avatar'] ?? data['avatarUrl'] ?? '').toString(),
      verified: data['verified'] == true,
      subscribers: _asInt(data['subscribers'] ?? data['subscriberCount']),
      data: data,
    );
  }
}

class NChatPost {
  final String id;
  final String text;
  final DateTime? createdAt;
  final Map<String, dynamic> data;
  final Map<String, dynamic> raw;
  final Map<String, dynamic> extras;

  const NChatPost({
    required this.id,
    this.text = '',
    this.createdAt,
    this.data = const {},
    this.raw = const {},
    this.extras = const {},
  });

  factory NChatPost.fromSnapshot(NovaSnapshot snapshot) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return NChatPost(
      id: snapshot.id,
      text: (data['text'] ?? data['body'] ?? '').toString(),
      createdAt: _asDate(data['createdAt'] ?? data['publishedAt']),
      data: data,
      raw: data,
      extras: data,
    );
  }
}

class NChatService {
  NChatService._();

  static final NChatService instance = NChatService._();
  static const Set<String> announcerRoles = {
    'founder',
    'owner',
    'administrator',
    'admin',
    'moderator',
  };
  static const String _officialChannelId = 'official';

  static const _checkpoints = RegistrationCheckpoints();
  final _completed = StreamController<String>.broadcast();
  Stream<String> get completed => _completed.stream;
  int _revision = 0;
  String? _loadedUid;
  bool _ready = false;
  bool _isVerified = false;
  String _nchatId = '';

  NovaStore get _db => NovaStore.instance;
  String? get uid {
    if (!FirebaseBootstrap.initialized) return null;
    final user = FirebaseAuth.instance.currentUser;
    return user == null || user.isAnonymous ? null : user.uid;
  }

  bool get available =>
      FirebaseBootstrap.supportsMobile &&
      SocialService.instance.isOnline &&
      uid != null;
  bool get isOnboarded => _loadedUid == uid && _ready;
  bool get isVerified => _loadedUid == uid && _isVerified;
  String get nchatId => _loadedUid == uid ? _nchatId : '';

  Future<bool> requiresSetup(String owner) async {
    if (owner != uid) return true;
    final data = await _checkpoints.read(owner);
    return owner != uid || !RegistrationStatus.fromProfile(data).done;
  }

  Future<RegistrationStatus> load(String owner) async {
    final revision = _revision;
    final data = await _checkpoints.read(owner);
    if (uid != owner) throw const RegistrationFailure('account-changed');
    final state = RegistrationStatus.fromProfile(data);
    if (revision == _revision) {
      if (!state.done || _loadedUid != owner) _ready = false;
      _loadedUid = owner;
      _isVerified = UserIdentity.isVerifiedRole(
        (data['role'] ?? '').toString(),
        status: (data['status'] ?? '').toString(),
      );
      _nchatId = state.handle.isEmpty ? owner : state.handle;
    }
    return state;
  }

  void reset() {
    _revision++;
    _loadedUid = null;
    _ready = false;
    _isVerified = false;
    _nchatId = '';
  }

  void _checkOwner(String owner) {
    if (owner != uid || SocialService.instance.memberUid != owner) {
      throw const RegistrationFailure('account-changed');
    }
  }

  void inboxReady(String owner, RegistrationStatus status) {
    _checkOwner(owner);
    if (_loadedUid == owner && status.done) _ready = true;
  }

  Future<void> initializeInbox(String owner) async {
    _checkOwner(owner);
    final account = NChatAccountService.instance;
    await Future.wait([
      ChatService.instance.loadPrefs(),
      if (!account.isLoadedFor(owner)) account.load(),
    ]);
    _checkOwner(owner);
  }

  Future<void> _prepareSession(String owner) async {
    await initializeInbox(owner);
    await NChatSessionClient.instance.register(owner);
    _checkOwner(owner);
    await ChatService.instance.fetchConversations();
    _checkOwner(owner);
  }

  Future<void> activate(String owner) async {
    await _prepareSession(owner);
    await _db.doc('users/$owner').update({
      'activateChat': true,
      'nchatSetup': RegistrationStage.complete.name,
    });
    _checkOwner(owner);
    _revision++;
    _completed.add(owner);
  }

  Future<void> advance(String owner, RegistrationStage stage) async {
    _checkOwner(owner);
    if (stage == RegistrationStage.welcome) await _prepareSession(owner);
    await _checkpoints.advance(owner, stage);
    _checkOwner(owner);
    if (stage == RegistrationStage.complete) {
      _revision++;
      _completed.add(owner);
    }
  }

  Stream<NChatChannel?> watchOfficialChannel() {
    if (!available) return Stream.value(null);
    return _db
        .collection('nchat_channels')
        .doc(_officialChannelId)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.exists ? NChatChannel.fromSnapshot(snapshot) : null,
        );
  }

  Stream<List<NChatPost>> watchOfficialPosts() {
    if (!available) return Stream.value(const []);
    return _db
        .collection('nchat_channels')
        .doc(_officialChannelId)
        .collection('posts')
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map(NChatPost.fromSnapshot).toList(growable: false),
        );
  }

  Future<bool> postAnnouncement(String text) async {
    if (!available || text.trim().isEmpty) return false;
    try {
      await _db
          .collection('nchat_channels')
          .doc(_officialChannelId)
          .collection('posts')
          .add({
            'text': text.trim(),
            'authorId': uid,
            'createdAt': NovaField.serverTimestamp(),
          });
      return true;
    } catch (err) {
      Logs.messages.log('[NCHAT] announcement failed: $err');
      return false;
    }
  }

  Future<bool> deleteAnnouncement(String postId) async {
    if (!available || postId.isEmpty) return false;
    try {
      await _db
          .collection('nchat_channels')
          .doc(_officialChannelId)
          .collection('posts')
          .doc(postId)
          .delete();
      return true;
    } catch (err) {
      Logs.messages.log('[NCHAT] announcement delete failed: $err');
      return false;
    }
  }
}

DateTime? _asDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

int _asInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
