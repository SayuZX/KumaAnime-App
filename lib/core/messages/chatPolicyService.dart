import 'package:kumaanime/core/database/nova_store.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/chatService.dart';

class ChatPolicyService {
  ChatPolicyService._();

  static final ChatPolicyService instance = ChatPolicyService._();

  static const int currentVersion = 2;
  static const _versionKey = 'chatPolicyVersion';

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<bool> isAccepted() async {
    try {
      final chat = ChatService.instance;
      if (!chat.available) return false;
      final uid = chat.uid!;
      final box = await _box();
      if (chat.uid != uid) return false;
      final cached = box.get('$_versionKey:$uid');
      if (cached is int && cached >= currentVersion) return true;
      final snap = await NovaStore.instance
          .collection('users')
          .doc(chat.uid)
          .get();
      final remote = snap.data()?[_versionKey];
      if (remote is int && remote >= currentVersion) {
        await box.put('$_versionKey:$uid', remote);
        return chat.uid == uid;
      }
      return false;
    } catch (err) {
      Logs.messages.log("chat policy check failed: $err");
      return false;
    }
  }

  Future<bool> accept() async {
    final chat = ChatService.instance;
    if (!chat.available) return false;
    final uid = chat.uid!;
    try {
      await NovaStore.instance.collection('users').doc(chat.uid).set({
        _versionKey: currentVersion,
        'chatPolicyAcceptedAt': NovaField.serverTimestamp(),
      }, merge: true);
    } catch (err) {
      Logs.messages.log("chat policy accept failed: $err");
      return false;
    }
    if (chat.uid != uid) return false;
    try {
      final box = await _box();
      await box.put('$_versionKey:$uid', currentVersion);
    } catch (err) {
      Logs.messages.log("chat policy cache write failed: $err");
    }
    Logs.messages.log("chat policy v$currentVersion accepted");
    return true;
  }

  Future<void> invalidateCache() async {
    try {
      final box = await _box();
      await box.delete('$_versionKey:${ChatService.instance.uid}');
    } catch (err) {
      Logs.messages.log("chat policy cache clear failed: $err");
    }
  }
}
