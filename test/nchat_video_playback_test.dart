import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart';
import 'package:kumaanime/features/nchat/media/controllers/video_controller.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/repositories/video_positions.dart';

void main() {
  test('double tap clamps short clips and either end of a movie', () {
    const skip = NChatVideoController.skip;
    const seek = NChatVideoController.seekTarget;
    const short = Duration(seconds: 4);
    const long = Duration(seconds: 90);
    expect(seek(Duration.zero, skip, short), short);
    expect(seek(short, -skip, long), Duration.zero);
    expect(seek(short, skip, long), const Duration(seconds: 14));
    expect(seek(long, -skip, long), const Duration(seconds: 80));
  });

  test(
    'bookmarks reopen only for the same account and unfinished clip',
    () async {
      final root = await Directory.systemTemp.createTemp('video-positions-');
      Hive.init(root.path);
      addTearDown(() async {
        await Hive.close();
        await root.delete(recursive: true);
      });
      final box = HiveBox.kumaanime.boxName;
      await Hive.openBox(box);
      final first = VideoPositions('alice');
      const length = Duration(minutes: 1);
      const mid = Duration(seconds: 23);
      await first.save('movie', mid, length);
      await Hive.close();
      await Hive.openBox(box);
      final reopened = VideoPositions('alice');
      expect(reopened.read('movie', length), mid);
      expect(VideoPositions('bob').read('movie', length), Duration.zero);
      expect(reopened.read('movie', mid), Duration.zero);
      await reopened.save('movie', length, length);
      expect(reopened.read('movie', length), Duration.zero);
      for (var i = 0; i <= VideoPositions.capacity; i++) {
        await reopened.save('movie-$i', mid, length);
      }
      expect(reopened.read('movie-0', length), Duration.zero);
      expect(reopened.read('movie-${VideoPositions.capacity}', length), mid);
    },
  );

  test('encrypted forwarding needs explicit permission and never includes a one-time copy', () {
    ChatMessage media(Map<String, dynamic> extras) => ChatMessage(
      id: 'clip',
      senderId: 'alice',
      type: MessageType.video,
      mediaUrl: mediaReference('0123456789abcdef0123456789abcdef'),
      extras: extras,
    );
    expect(canForwardMessage(media({}), 'bob'), isFalse);
    expect(canForwardMessage(media({'noForward': true}), 'bob'), isFalse);
    expect(
      canForwardMessage(media({'noForward': true, 'canReshare': true}), 'bob'),
      isTrue,
    );
    expect(
      canForwardMessage(media({'viewOnce': true, 'canReshare': true}), 'bob'),
      isFalse,
    );
  });
}
