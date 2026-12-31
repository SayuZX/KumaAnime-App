import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_grid.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_player.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart'
    show canForwardMessage;
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/viewers/photo_viewer_page.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

part 'package:kumaanime/features/nchat/media/viewers/media_gallery_page.dart';
part 'package:kumaanime/features/nchat/media/widgets/media_action_bar.dart';

@immutable
class NChatGalleryItem {
  const NChatGalleryItem({
    required this.id,
    required this.url,
    this.senderId = '',
    this.senderName = '',
    this.senderAvatar = '',
    this.createdAt,
    this.caption = '',
    this.originLabel = '',
    this.canDelete = false,
    this.video = false,
    this.heroTag,
    this.resolveDownload,
    this.viewOnceFile,
  });

  final String id;
  final String url;
  final String senderId;
  final String senderName;
  final String senderAvatar;
  final DateTime? createdAt;
  final String caption;
  final String originLabel;
  final bool canDelete;
  final bool video;
  final Object? heroTag;
  final NChatDownload Function()? resolveDownload;

  /// Private, already consumed media. Its owner removes the file after [NChatGalleryViewer.open].
  final File? viewOnceFile;
  NChatDownload? get download =>
      viewOnceFile == null ? resolveDownload?.call() : null;
}

typedef NChatGalleryAction = void Function(NChatGalleryItem item);

class NChatGalleryViewer extends StatefulWidget {
  const NChatGalleryViewer({
    super.key,
    required this.items,
    required this.initialIndex,
    this.accessRevoked,
    this.onForward,
    this.onSave,
    this.onSenderInfo,
    this.onDelete,
    this.onShare,
    this.onJump,
    this.onInfo,
    this.onDownload,
    this.onReply,
    this.onFavorite,
    this.isFavorite,
    this.onViewAll,
  });

  final List<NChatGalleryItem> items;
  final int initialIndex;
  final Stream<void>? accessRevoked;
  final NChatGalleryAction? onForward;
  final NChatGalleryAction? onSave;
  final NChatGalleryAction? onSenderInfo;
  final NChatGalleryAction? onDelete;
  final NChatGalleryAction? onShare;
  final NChatGalleryAction? onJump;
  final NChatGalleryAction? onInfo;
  final NChatGalleryAction? onDownload;
  final NChatGalleryAction? onReply;
  final Future<void> Function(NChatGalleryItem)? onFavorite;
  final bool Function(NChatGalleryItem)? isFavorite;
  final NChatGalleryAction? onViewAll;

  static Future<void> open(
    BuildContext context, {
    required List<NChatGalleryItem> items,
    required int initialIndex,
    Stream<void>? accessRevoked,
    NChatGalleryAction? onForward,
    NChatGalleryAction? onSave,
    NChatGalleryAction? onSenderInfo,
    NChatGalleryAction? onDelete,
    NChatGalleryAction? onShare,
    NChatGalleryAction? onJump,
    NChatGalleryAction? onInfo,
    NChatGalleryAction? onDownload,
    NChatGalleryAction? onReply,
    Future<void> Function(NChatGalleryItem)? onFavorite,
    bool Function(NChatGalleryItem)? isFavorite,
    NChatGalleryAction? onViewAll,
  }) async {
    if (items.isEmpty) return;
    final index = initialIndex.clamp(0, items.length - 1);
    final once = items[index].viewOnceFile != null;
    final reduced =
        once ||
        NChatTokens.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final route = PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: reduced ? Duration.zero : NChatTokens.normal,
      reverseTransitionDuration: reduced ? Duration.zero : NChatTokens.fast,
      pageBuilder: (_, _, _) => NChatGalleryViewer(
        items: once ? [items[index]] : items,
        initialIndex: once ? 0 : index,
        accessRevoked: accessRevoked,
        onForward: onForward,
        onSave: onSave,
        onSenderInfo: onSenderInfo,
        onDelete: onDelete,
        onShare: onShare,
        onJump: onJump,
        onInfo: onInfo,
        onDownload: onDownload,
        onReply: onReply,
        onFavorite: onFavorite,
        isFavorite: isFavorite,
        onViewAll: onViewAll,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    await Navigator.of(context, rootNavigator: true).push(route);
    if (once) await route.completed;
  }

  @override
  State<NChatGalleryViewer> createState() => _NChatGalleryViewerState();
}
