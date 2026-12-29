import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatGallery.dart';

@immutable
class NChatViewerMetadata {
  const NChatViewerMetadata({
    this.messageId = '',
    this.senderId = '',
    this.senderName = '',
    this.senderAvatar = '',
    this.sentAt,
    this.caption = '',
    this.originLabel = '',
  });

  final String messageId;
  final String senderId;
  final String senderName;
  final String senderAvatar;
  final DateTime? sentAt;
  final String caption;
  final String originLabel;

  bool get isEmpty =>
      senderId.isEmpty &&
      senderName.isEmpty &&
      senderAvatar.isEmpty &&
      sentAt == null &&
      caption.isEmpty &&
      originLabel.isEmpty;

  NChatGalleryItem _item(String url, {bool video = false}) => NChatGalleryItem(
    id: messageId.isEmpty ? url : messageId,
    url: url,
    senderId: senderId,
    senderName: senderName,
    senderAvatar: senderAvatar,
    createdAt: sentAt,
    caption: caption,
    originLabel: originLabel,
    video: video,
  );
}

class NChatImageViewer extends StatelessWidget {
  const NChatImageViewer({
    super.key,
    required this.url,
    this.metadata = const NChatViewerMetadata(),
    this.onSenderTap,
  });
  final String url;
  final NChatViewerMetadata metadata;
  final VoidCallback? onSenderTap;

  static Future<void> open(
    BuildContext context,
    String url, {
    NChatViewerMetadata metadata = const NChatViewerMetadata(),
    VoidCallback? onSenderTap,
  }) => NChatGalleryViewer.open(
    context,
    items: [metadata._item(url)],
    initialIndex: 0,
    onSenderInfo: onSenderTap == null ? null : (_) => onSenderTap(),
  );

  @override
  Widget build(BuildContext context) => NChatGalleryViewer(
    items: [metadata._item(url)],
    initialIndex: 0,
    onSenderInfo: onSenderTap == null ? null : (_) => onSenderTap!(),
  );
}

class NChatVideoViewer extends StatefulWidget {
  const NChatVideoViewer({
    super.key,
    required this.url,
    this.metadata = const NChatViewerMetadata(),
    this.onSenderTap,
  });
  final String url;
  final NChatViewerMetadata metadata;
  final VoidCallback? onSenderTap;

  static Future<void> open(
    BuildContext context,
    String url, {
    NChatViewerMetadata metadata = const NChatViewerMetadata(),
    VoidCallback? onSenderTap,
  }) => NChatGalleryViewer.open(
    context,
    items: [metadata._item(url, video: true)],
    initialIndex: 0,
    onSenderInfo: onSenderTap == null ? null : (_) => onSenderTap(),
  );

  @override
  State<NChatVideoViewer> createState() => _NChatVideoViewerState();
}

class _NChatVideoViewerState extends State<NChatVideoViewer> {
  @override
  Widget build(BuildContext context) => NChatGalleryViewer(
    items: [widget.metadata._item(widget.url, video: true)],
    initialIndex: 0,
    onSenderInfo: widget.onSenderTap == null
        ? null
        : (_) => widget.onSenderTap!(),
  );
}
