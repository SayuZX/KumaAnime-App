import 'dart:io';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import '../coordinator.dart';
import 'once_workspace.dart';

typedef _Key = (String, String, String);
final _sessions = <_Key, _Session>{};

class _Session {
  Directory? presentation;
}

/// A tap stages only encrypted frames until the server grants this device
/// the account's one decryption. Never share the future with another viewer.
Future<File> consumeViewOnce(
  String room,
  ChatMessage message,
  String uid, {
  bool Function()? active,
  void Function(double)? progress,
}) async {
  final key = (uid, room, message.id);
  final viewed = message.extras['viewedBy'];
  if (_sessions.containsKey(key) || viewed is List && viewed.contains(uid)) {
    throw const NovaMemberException('not-found', 'media_expired');
  }
  final session = _sessions[key] = _Session();
  bool allowed() =>
      identical(_sessions[key], session) && (active?.call() ?? true);
  Directory? directory;
  try {
    directory = await OnceWorkspace.create();
    final file = await MediaCoordinator.instance.stageOnce(
      uid,
      room,
      message,
      directory,
      allowed: allowed,
      progress: (value) => progress?.call(value),
    );
    if (!allowed()) {
      throw const NovaMemberException('cancelled', 'transfer_cancelled');
    }
    session.presentation = directory;
    return file;
  } finally {
    if (session.presentation == null) {
      if (identical(_sessions[key], session)) _sessions.remove(key);
      if (directory != null) await OnceWorkspace.remove(directory);
    }
  }
}

Future<void> disposeViewOnce(
  String room,
  ChatMessage message,
  String uid,
) async {
  final directory = _sessions.remove((uid, room, message.id))?.presentation;
  if (directory != null) await OnceWorkspace.remove(directory);
}

/// Invalidate pending work synchronously before changing accounts. Workers
/// still writing a file remove it in their own finally after cancellation.
Future<void> resetViewOnce() async {
  final pending = _sessions.values.toList(growable: false);
  _sessions.clear();
  try {
    await Future.wait([
      for (final session in pending)
        if (session.presentation case final Directory directory)
          OnceWorkspace.remove(directory),
      OnceWorkspace.initialize().then<void>((_) {}),
    ]);
  } on Exception catch (error) {
    Logs.messages.log('Private viewer cleanup: ${error.runtimeType}');
  }
}
