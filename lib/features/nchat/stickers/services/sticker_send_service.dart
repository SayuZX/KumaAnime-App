import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';

import '../models/sticker_model.dart';
import 'sticker_registry.dart';

abstract final class StickerSendService {
  static PendingText message(String sender, StickerModel sticker) {
    if (StickerRegistry.lookup(sticker.stickerId) != sticker) {
      throw ArgumentError.value(sticker.stickerId, 'stickerId');
    }
    return PendingText(
      sender: sender,
      type: MessageType.sticker,
      url: sticker.stickerId,
      extras: StickerRegistry.metadata(sticker.stickerId),
      text: '',
      reply: null,
      replyName: '',
    );
  }

  /// Stage synchronously, including across two views of the same conversation.
  /// A failed disk write never counts as a queued greeting.
  static Future<bool> enqueue(
    String room,
    String sender,
    StickerModel sticker,
  ) async {
    final delivery = RoomDelivery.instance;
    final box = delivery.box(sender, room);
    if (box.length != 0) return false;
    final item = message(sender, sticker);
    final saved = await delivery.enqueue(room, item);
    if (!saved) box.discard(item);
    return saved;
  }
}
