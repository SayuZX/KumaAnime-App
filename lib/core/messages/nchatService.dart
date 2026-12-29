import 'package:kumaanime/core/database/nova_store.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userIdentity.dart';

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

  bool _loaded = false;
  String? _loadedUid;
  bool _isOnboarded = false;
  bool _isVerified = false;
  String _nchatId = '';

  NovaStore get _db => NovaStore.instance;
  String? get uid {
    final user = FirebaseAuth.instance.currentUser;
    return user == null || user.isAnonymous ? null : user.uid;
  }

  bool get available =>
      FirebaseBootstrap.supportsMobile &&
      SocialService.instance.isOnline &&
      uid != null;
  bool get isOnboarded => _isOnboarded;
  bool get isVerified => _isVerified;
  String get nchatId => _nchatId;

  Future<void> load({bool force = false}) async {
    final currentUid = uid;
    if (currentUid == null) {
      reset();
      return;
    }
    if (!force && _loaded && _loadedUid == currentUid) return;
    _loaded = true;
    _loadedUid = currentUid;

    final profile = SocialService.instance.profile;
    var handle = profile.username.trim();
    var role = profile.role;
    var status = profile.status;
    if (handle.isEmpty && FirebaseBootstrap.supportsMobile) {
      try {
        final snapshot = await _db.collection('users').doc(currentUid).get();
        final data = snapshot.data() ?? const <String, dynamic>{};
        handle = (data['username'] ?? data['nchatId'] ?? '').toString().trim();
        role = (data['role'] ?? role).toString();
        status = (data['status'] ?? status).toString();
      } catch (error) {
        Logs.messages.log('[NCHAT] remote identity load failed: $error');
      }
    }
    if (uid != currentUid || _loadedUid != currentUid) return;
    _isOnboarded = handle.isNotEmpty;
    _isVerified = UserIdentity.isVerifiedRole(role, status: status);
    _nchatId = handle.isNotEmpty ? handle : currentUid;
  }

  void reset() {
    _loaded = false;
    _loadedUid = null;
    _isOnboarded = false;
    _isVerified = false;
    _nchatId = '';
  }

  Future<bool> isUsernameAvailable(String username) async {
    final handle = UsernamePolicy.normalize(username);
    final check = UsernamePolicy.validateFormat(handle);
    if (!check.ok || uid == null || !available) return false;
    try {
      return !(await UserRepository().isUsernameTaken(handle, exceptUid: uid));
    } catch (err) {
      Logs.messages.log('[NCHAT] username check failed: $err');
      return false;
    }
  }

  Future<bool> completeRegistration({
    required String username,
    required String displayName,
    required String avatar,
  }) async {
    final currentUid = uid;
    if (currentUid == null || !available) return false;
    final handle = UsernamePolicy.normalize(username);
    final check = UsernamePolicy.validateFormat(handle);
    if (!check.ok) return false;

    final users = UserRepository();
    if (!await users.reserveUsername(handle, currentUid)) return false;
    final profile = SocialService.instance.profile.copy()
      ..username = handle
      ..nickname = displayName.trim()
      ..avatar = avatar.trim();
    final saved = await SocialService.instance.saveUserProfile(
      profile,
      usernameChanged: true,
    );
    if (!saved) await users.releaseUsername(handle, currentUid);
    if (saved) {
      _isOnboarded = true;
      _nchatId = handle;
    }
    return saved;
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
