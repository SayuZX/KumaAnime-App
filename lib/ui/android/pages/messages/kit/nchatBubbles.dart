import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/bubbles.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/bubbles/rich_preview.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/media/media_bubble.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/files/file_tile.dart'
    show NChatFileKind;
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart' show mediaExtension;
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/reply/reply_preview.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/voice_notes.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/links/link_preview.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart'
    show mediaName, messageLinks;
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/widgets/anonymous_poll.dart';
import 'package:kumaanime/features/nchat/widgets/room_members.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/emojiTextClassifier.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatMiniMap.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRemoteSticker.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/replyContentLayout.dart';

export 'package:kumaanime/features/chat/bubbles.dart';

String _nchatClock(BuildContext context, DateTime? value) {
  if (value == null) return '';
  return DateFormat.Hm(AppLocalizations.of(context).localeName)
      .format(value.toLocal());
}

String _nchatDurationLabel(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final minutes = safe ~/ 60;
  final rest = safe % 60;
  return '$minutes:${rest.toString().padLeft(2, '0')}';
}

class NChatDateChip extends StatelessWidget {
  const NChatDateChip(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.itemLoose,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: palette.isDark ? palette.sheet : palette.layer,
          borderRadius: BorderRadius.circular(NChatTokens.metaChipRadius),
        ),
        child: Semantics(
          header: true,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: palette.typography.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: palette.text,
            ),
          ),
        ),
      ),
    );
  }
}

class NChatEventChip extends StatelessWidget {
  const NChatEventChip({
    super.key,
    required this.icon,
    required this.label,
    this.time = '',
    this.danger = false,
  });

  final Object icon;
  final String label;
  final String time;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final tone = danger ? palette.danger : palette.textSub;
    final text = time.isEmpty ? label : '$label · $time';
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xxl,
          vertical: AppSpacing.sm,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: danger
              ? Color.alphaBlend(palette.dangerSoft, NChatTokens.floatSolid)
              : NChatTokens.floatSolid,
          borderRadius: BorderRadius.circular(NChatTokens.metaChipRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: AppIconSize.xs, color: tone),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: palette.typography.caption.copyWith(
                  color: tone,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NChatUnreadDivider extends StatelessWidget {
  const NChatUnreadDivider(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final rule = Expanded(
      child: Divider(
        color: NChatTokens.accentBorder,
        thickness: NChatTokens.unreadRule,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          rule,
          Flexible(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Semantics(
                header: true,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: context.appColors.typography.caption.copyWith(
                    color: NChatTokens.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          rule,
        ],
      ),
    );
  }
}

class NChatBubble extends StatelessWidget {
  const NChatBubble({
    super.key,
    required this.message,
    required this.mine,
    required this.delivery,
    this.showTail = true,
    this.joinedAbove = false,
    this.replyName = '',
    this.replyText = '',
    this.forwardedFrom = '',
    this.forwarded = false,
    this.onTapImage,
    this.onTapReply,
    this.onLongPress,
    this.onTap,
    this.onDoubleTap,
    this.selected = false,
    this.reactions = const {},
    this.myUid = '',
    this.onReactionTap,
    this.senderName = '',
    this.showSender = false,
    this.canPlayVoice = true,
    this.album = const [],
    this.openAlbumItem,
    this.albumActions,
    this.onViewReactions,
    this.trailing,
    this.senderRole = '',
    this.roomSender,
    this.mentions = const {},
    this.conversationId = '',
    this.onProfile,
    this.onLinkTap,
    this.onVotePoll,
    this.onToggleTask,
    this.onOpenAttachment,
    this.nameOf,
  });

  final ChatMessage message;
  final bool mine;
  final NChatDelivery delivery;
  final bool showTail;
  final bool joinedAbove;
  final String replyName;
  final String replyText;
  final String forwardedFrom;
  final bool forwarded;
  final VoidCallback? onTapImage;
  final VoidCallback? onTapReply;
  final VoidCallback? onLongPress;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final bool selected;
  final Map<String, List<String>> reactions;
  final String myUid;
  final void Function(String emoji)? onReactionTap;
  final String senderName;
  final bool showSender;
  final bool canPlayVoice;
  final List<ChatMessage> album;
  final ValueChanged<ChatMessage>? openAlbumItem;
  final ValueChanged<ChatMessage>? albumActions;
  final VoidCallback? onViewReactions;

  final Widget? trailing;
  final String senderRole;
  final RoomSender? roomSender;
  final String conversationId;
  final Map<String, String> mentions;
  final ValueChanged<String>? onProfile;
  final void Function(String url)? onLinkTap;

  final void Function(int index)? onVotePoll;

  final void Function(String taskId)? onToggleTask;

  final VoidCallback? onOpenAttachment;

  final String Function(String uid)? nameOf;

  @override
  Widget build(BuildContext context) {
    NChatFontScope.watchDisplay(context);
    return LayoutBuilder(builder: _layout);
  }

  Widget _layout(BuildContext context, BoxConstraints constraints) {
    final loc = AppLocalizations.of(context);
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : MediaQuery.sizeOf(context).width;
    final gutter = width < 300 ? AppSpacing.sm : AppSpacing.gutter(width);
    final grouped = showSender && !mine && senderName.isNotEmpty;
    final avatar = grouped && width >= 300;
    final look = NChatLook.of(context);
    final avatarSize = look.avatarSize;
    final avatarGutter = avatar ? avatarSize + AppSpacing.sm : 0.0;
    final available = width - gutter * 2 - avatarGutter;
    final bubbleMax = math
        .min(available, width * (width < 360 ? 0.84 : 0.79))
        .clamp(0.0, NChatTokens.maxBubbleWidth);
    final isSticker = message.type == MessageType.sticker && !message.deleted;
    final isMedia =
        !message.deleted &&
        (message.type == MessageType.image ||
            message.type == MessageType.gif ||
            message.type == MessageType.video) &&
        message.mediaUrl.isNotEmpty;
    final body = isSticker
        ? _stickerBody(context, loc, width)
        : _bubbleBody(context, loc, nchatSubtypeOf(message), isMedia, width);
    final hasReactions =
        !message.deleted && reactions.values.any((e) => e.isNotEmpty);
    final bounds = BoxConstraints(maxWidth: bubbleMax);
    final row = Row(
      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (avatar) ...[
          if (showTail)
            _senderTarget(
              ExcludeSemantics(
                child: TickerMode(
                  enabled:
                      !NChatTokens.reduceMotion &&
                      !MediaQuery.disableAnimationsOf(context),
                  child: FluentAvatar(
                    avatar:
                        roomSender?.card['avatar'] ??
                        message.extras['senderAvatar']?.toString() ??
                        '',
                    name: senderName,
                    userId: message.senderId.isEmpty ? null : message.senderId,
                    inChat: true,
                    size: avatarSize,
                    decorationId: roomSender?.card['decoration'] ?? '',
                    frameId: roomSender?.card['frame'] ?? '',
                  ),
                ),
              ),
              label: senderName,
            )
          else
            SizedBox(width: avatarSize),
          const SizedBox(width: AppSpacing.sm),
        ],
        Flexible(
          child: ConstrainedBox(constraints: bounds, child: body),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        AppSpacing.xs / 2,
        gutter,
        hasReactions
            ? 0
            : showTail
            ? look.spacing
            : AppSpacing.xs / 2,
      ),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          AppAnimatedSize(
            duration: look.duration,
            alignment: mine ? Alignment.topRight : Alignment.topLeft,
            child: !hasReactions
                ? const SizedBox.shrink()
                : Padding(
                    padding: EdgeInsetsDirectional.only(start: avatarGutter),
                    child: ConstrainedBox(
                      constraints: bounds,
                      child: NChatReactionChips(
                        reactions: reactions,
                        myUid: myUid,
                        onTap: onReactionTap,
                        onView: onViewReactions,
                        alignment: mine
                            ? WrapAlignment.end
                            : WrapAlignment.start,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  NChatDisplayPrefs get _prefs => NChatPrefsService.instance.prefs;

  Color get _foreground =>
      mine ? NChatTokens.onBubbleOut : NChatTokens.onBubbleIn;

  bool get _showSender =>
      showSender && !mine && senderName.isNotEmpty && !joinedAbove;

  Widget _senderTarget(Widget child, {String? label}) {
    final open = onProfile;
    if (open == null || message.senderId.isEmpty) return child;
    return Semantics(
      label: label,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => open(message.senderId),
        child: child,
      ),
    );
  }

  Color _nameColor(Color roleColor, String role) {
    if (!_prefs.displayNameStyles) return AppTokens.text;
    if (_prefs.roleColors != NChatRoleColorMode.inName || role.isEmpty)
      return NChatTokens.accent;
    final background = NChatTokens.bubbleIn.computeLuminance() + .05;
    final foreground = roleColor.computeLuminance() + .05;
    if (math.max(background, foreground) / math.min(background, foreground) >=
        4.5)
      return roleColor;
    return Color.alphaBlend(AppTokens.text.withValues(alpha: .8), roleColor);
  }

  Color get _dim => mine
      ? Color.alphaBlend(
          AppTokens.text.withValues(alpha: 0.28),
          AppTokens.textSub,
        )
      : AppTokens.textSub;

  Widget get _meta =>
      NChatMessageStatus(message: message, mine: mine, delivery: delivery);

  Widget? get _comment {
    final comment = message.extras['forwardCaption'];
    if (comment is! String || comment.trim().isEmpty || message.deleted)
      return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Builder(
        builder: (context) => Text(
          comment,
          style: context.appColors.typography.body.copyWith(
            color: NChatLook.of(context).bubble(mine).text,
          ),
        ),
      ),
    );
  }

  Widget _bubbleBody(
    BuildContext context,
    AppLocalizations loc,
    NChatSubtype subtype,
    bool isMedia,
    double screenWidth,
  ) {
    final isVoice =
        !message.deleted &&
        (subtype == NChatSubtype.voice || message.type == MessageType.audio);
    final isFile = message.type == MessageType.file && !message.deleted;
    final hasReply =
        !message.deleted && (replyName.isNotEmpty || replyText.isNotEmpty);
    final children = <Widget>[];

    final headerInset = isMedia || hasReply || isVoice || isFile;
    if (_showSender) children.add(_senderLabel(inset: headerInset));
    if (_comment case final caption?) children.add(caption);
    if (_forwarded && !message.deleted)
      children.add(_forwardedLabel(loc, inset: headerInset));
    if (hasReply) children.add(_replyBlock());

    final attach = message.deleted ? '' : nchatAttachSubtypeOf(message);
    final attachBody = _attachmentBody(loc, attach, screenWidth);
    final alignHeader =
        children.isNotEmpty &&
        !isMedia &&
        !isVoice &&
        !isFile &&
        attachBody == null &&
        trailing == null;

    if (message.deleted) {
      children.add(_textContent(loc.msgPreviewDeleted, true));
    } else if (attachBody != null) {
      children.add(attachBody);
    } else if (isMedia) {
      children.add(_mediaContent(context, screenWidth));
    } else if (isVoice) {
      children.add(
        NChatVoiceNoteBubble(
          message: message,
          conversationId: conversationId,
          mine: mine,
          enabled: canPlayVoice && message.mediaUrl.isNotEmpty,
          metadata: _meta,
        ),
      );
    } else if (isFile) {
      children.add(_fileContent(loc));
    } else {
      if (conversationId.isNotEmpty &&
          !message.text.contains('||') &&
          NChatSettings.instance.flag('linkPreview', room: conversationId)) {
        final uri = messageLinks(message).firstOrNull;
        if (uri != null && onLinkTap != null) {
          children.add(
            SizedBox(
              width: NChatPhotoSizing.maxWidth(screenWidth),
              child: NChatLinkPreview(
                message: message,
                url: uri.toString(),
                roomId: conversationId,
                onTap: () => onLinkTap!(uri.toString()),
                compact: NChatLook.of(context).compactLinks,
              ),
            ),
          );
        }
      }
      final text = _textContent(message.text, false);
      children.add(
        hasReply
            ? Padding(
                padding: const EdgeInsetsDirectional.only(start: 10, end: 4),
                child: text,
              )
            : text,
      );
    }

    if (trailing != null && !message.deleted) {
      children.add(
        Padding(padding: const EdgeInsets.only(top: 8), child: trailing!),
      );
    }

    final EdgeInsets padding;
    if (isMedia) {
      padding = const EdgeInsets.all(NChatTokens.mediaFrame);
    } else if (hasReply || attach == NChatAttachSubtype.location) {
      padding = const EdgeInsets.fromLTRB(5, 5, 5, 6);
    } else if (isVoice || isFile) {
      padding = const EdgeInsets.fromLTRB(6, 5, 10, 5);
    } else {
      final inset = NChatLook.of(context).padding;
      padding = EdgeInsets.symmetric(horizontal: inset, vertical: inset * .5);
    }
    final content = Column(
      crossAxisAlignment: alignHeader
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );

    return _tappable(
      MessageBubbleSurface(
        mine: mine,
        joinedAbove: joinedAbove,
        showTail: showTail,
        selected: selected,
        padding: padding,
        child: alignHeader ? IntrinsicWidth(child: content) : content,
      ),
    );
  }

  bool get _forwarded =>
      forwarded || message.isForwarded || forwardedFrom.isNotEmpty;

  Widget _senderLabel({bool inset = false}) {
    final identity = roomSender;
    final role = identity?.label ?? senderRole;
    final badge = identity?.badge ?? '';
    final roleColor = identity?.color == null
        ? nchatRoleColor(role)
        : Color(identity!.color!);
    final styles = _prefs.displayNameStyles;
    final chip =
        styles &&
        _prefs.roleColors != NChatRoleColorMode.hidden &&
        (badge.isNotEmpty ||
            (role.isNotEmpty &&
                _prefs.roleColors == NChatRoleColorMode.besideName));
    final verified = identity?.card['verified'] == 'true';
    final accountRole = styles ? identity?.card['role'] ?? '' : '';
    final clanTag = identity?.card['clanTag'] ?? '';
    final level = int.tryParse(identity?.card['level'] ?? '') ?? 0;
    final name = Text(
      senderName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTypography.caption.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: _nameColor(roleColor, role),
      ),
    );
    return _senderTarget(
      Padding(
        padding: EdgeInsets.fromLTRB(
          inset ? 6 : 0,
          inset ? 2 : 0,
          inset ? 6 : 0,
          AppSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              flex: 3,
              child: styles && identity != null
                  ? NovaNameplate(uid: message.senderId, child: name)
                  : name,
            ),
            if (NChatIdentityBadges.hasAny(
              verified: verified,
              role: accountRole,
              clanTag: clanTag,
              level: level,
            )) ...[
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: NChatIdentityBadges(
                    verified: verified,
                    role: accountRole,
                    clanTag: clanTag,
                    level: level,
                  ),
                ),
              ),
            ],
            if (chip) ...[
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: NChatRoleChip(
                    label: badge.isNotEmpty
                        ? badge
                        : identity != null
                        ? role
                        : nchatRoleLabel(role),
                    color: roleColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stickerBody(
    BuildContext context,
    AppLocalizations loc,
    double screenWidth,
  ) {
    final palette = context.appColors;
    final animate =
        !NChatTokens.reduceMotion && !MediaQuery.disableAnimationsOf(context);
    final extent = (screenWidth * 0.42).clamp(112.0, 168.0).toDouble();
    final catalogFormat = StickerCatalogService.formatOfUrl(message.mediaUrl);
    final isTelegram =
        message.mediaUrl.startsWith(TelegramStickerService.urlPrefix) ||
        catalogFormat != null;
    final private = mediaIdOf(message.mediaUrl) != null;
    final provider = isTelegram || private ? null : fluentImageProvider(message.mediaUrl);
    final glyph = message.text.isNotEmpty
        ? message.text
        : loc.msgPreviewSticker;
    final Widget art = private && conversationId.isNotEmpty
        ? NChatMediaBubble(room: conversationId, message: message, size: Size.square(extent), hero: false)
        : isTelegram
        ? NChatRemoteSticker(
            key: ValueKey(animate),
            reference: message.mediaUrl,
            animate: animate,
            formatHint: catalogFormat,
            size: extent,
          )
        : provider != null
        ? SizedBox.square(
            dimension: extent,
            child: Image(
              image: provider,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => AppIcon(
                AppIcons.stickyNote01,
                size: extent * 0.42,
                color: palette.textSub,
              ),
            ),
          )
        : SizedBox.square(
            dimension: extent,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  glyph,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: extent * 0.52,
                    height: 1,
                    color: palette.text,
                    fontFamilyFallback: AppTokens.emojiFallback,
                  ),
                ),
              ),
            ),
          );

    final content = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_showSender) _senderLabel(),
        if (_comment case final caption?) caption,
        if (_forwarded) _forwardedLabel(loc),
        if (replyName.isNotEmpty || replyText.isNotEmpty) _replyBlock(),
        Padding(
          padding: const EdgeInsets.all(2),
          child: Semantics(
            label: loc.msgPreviewSticker,
            image: true,
            child: art,
          ),
        ),
        const SizedBox(height: 2),
        _metaChip(),
      ],
    );

    return _tappable(content);
  }

  Widget _tappable(Widget child) {
    if (onTap == null && onLongPress == null && onDoubleTap == null) {
      return child;
    }
    return Semantics(
      selected: selected ? true : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: child,
      ),
    );
  }

  Widget _forwardedLabel(AppLocalizations loc, {bool inset = false}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        inset ? 6 : 0,
        0,
        inset ? 6 : 0,
        AppSpacing.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIcons.share01, size: AppIconSize.tiny, color: _dim),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              forwardedFrom.isEmpty || message.hidesForwardedSender
                  ? loc.msgForwarded
                  : loc.msgForwardedFrom(forwardedFrom),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption.copyWith(
                fontStyle: FontStyle.italic,
                color: _dim,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _replyBlock() => NChatReplyPreview(
    author: replyName,
    preview: replyText,
    mine: mine,
    onTap: onTapReply,
  );

  Widget _textContent(String value, bool deletedLook) => Builder(
    builder: (context) {
      final look = NChatLook.of(context);
      final bubble = look.bubble(mine);
      final presentation = deletedLook
          ? EmojiTextPresentation.normal
          : emojiTextPresentation(value);
      final style = AppTypography.body.copyWith(
        fontSize: switch (presentation) {
          EmojiTextPresentation.single => 48,
          EmojiTextPresentation.shortRun => 38,
          EmojiTextPresentation.normal =>
            look.fontSize > 0 ? look.fontSize : 16,
        },
        height: presentation == EmojiTextPresentation.normal ? 1.3 : 1.12,
        color: deletedLook ? bubble.timestamp : bubble.text,
        fontStyle: deletedLook ? FontStyle.italic : FontStyle.normal,
        fontFamily: look.fontFamily ?? NChatFontScope.fontFamily,
        fontFamilyFallback: AppTokens.emojiFallback,
      );

      Widget frame(List<InlineSpan> body) {
        return ReplyContentLayout(
          body: Text.rich(
            TextSpan(children: body),
            style: style,
            textWidthBasis: TextWidthBasis.longestLine,
          ),
          metadata: _meta,
        );
      }

      if (deletedLook) {
        return frame([TextSpan(text: value.isEmpty ? ' ' : value)]);
      }

      return _NChatFormattedBody(
        text: value.isEmpty ? ' ' : value,
        style: style,
        linkColor: bubble.reply,
        onLinkTap: onLinkTap,
        onMention: onProfile,
        mentions: mentions,
        builder: (context, body) => frame(body),
      );
    },
  );

  Widget _videoTile(BuildContext context, double width) {
    final duration = nchatDurationOf(message);
    return ClipRRect(
      borderRadius: BorderRadius.circular(NChatTokens.mediaRadius),
      child: Semantics(
        button: onTapImage != null,
        label: AppLocalizations.of(context).msgPreviewVideo,
        child: GestureDetector(
          onTap: onTapImage,
          child: Container(
            width: width,
            height: width * 0.62,
            color: Colors.black.withValues(alpha: 0.82),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: kMinInteractiveDimension,
                  height: kMinInteractiveDimension,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                  alignment: Alignment.center,
                  child: const AppIcon(
                    AppIcons.play,
                    size: AppIconSize.nav,
                    color: Colors.white,
                  ),
                ),
                if (duration > 0)
                  PositionedDirectional(
                    start: AppSpacing.sm,
                    end: AppSpacing.sm,
                    top: AppSpacing.sm,
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _nchatDurationLabel(duration),
                          style: context.appColors.typography.caption.copyWith(
                            color: AppTokens.overlayIcon,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metaChip() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: mine ? NChatTokens.bubbleOut : NChatTokens.bubbleIn,
        borderRadius: BorderRadius.circular(NChatTokens.metaChipRadius),
      ),
      child: _meta,
    );
  }

  Widget _mediaContent(BuildContext context, double screenWidth) {
    final caption = message.text.trim();

    Widget layout(BuildContext context, Size display, Widget media) {
      final stampHeight = MediaQuery.textScalerOf(context).scale(12) * 1.15 + 6;
      if (caption.isEmpty &&
          !message.edited &&
          display.height >= 80 + stampHeight * 2 &&
          display.width >= stampHeight * 5 &&
          (message.createdAt != null || mine)) {
        return Stack(
          alignment: AlignmentDirectional.bottomEnd,
          children: [
            media,
            PositionedDirectional(
              start: AppSpacing.xs,
              end: AppSpacing.xs,
              bottom: AppSpacing.xs,
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: _metaChip(),
                ),
              ),
            ),
          ],
        );
      }
      return SizedBox(
        width: display.width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            media,
            if (caption.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(7, 5, 7, 2),
                child: _textContent(caption, false),
              )
            else
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(4, 3, 6, 1),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _meta,
                ),
              ),
          ],
        ),
      );
    }

    if (conversationId.isNotEmpty) {
      final widthHint = message.extras['width'];
      final heightHint = message.extras['height'];
      final width = NChatPhotoSizing.maxWidth(screenWidth);
      if (album.isNotEmpty) {
        final columns = album.length <= 4 ? 2 : 3;
        return layout(
          context,
          Size(width, width / columns * (album.length / columns).ceil()),
          NChatAlbum(
            items: album,
            width: width,
            room: conversationId,
            open: openAlbumItem,
            actions: albumActions,
          ),
        );
      }
      final hinted = widthHint is num && heightHint is num && widthHint > 0 && heightHint > 0;
      final fitted = !hinted && message.type == MessageType.video
          ? Size(width, width * .62)
          : NChatPhotoSizing.fit(
              widthHint is num ? widthHint.toDouble() : 0,
              heightHint is num ? heightHint.toDouble() : 0,
              screenWidth,
            );
      final display = Size(fitted.width, math.max(fitted.height, AppSpacing.touchTarget * 2));
      return layout(
        context,
        display,
        NChatMediaBubble(
          room: conversationId,
          message: message,
          size: display,
          onTap: onTapImage,
        ),
      );
    }
    if (message.type == MessageType.video) {
      final width = NChatPhotoSizing.maxWidth(screenWidth);
      return layout(
        context,
        Size(width, width * 0.62),
        _videoTile(context, width),
      );
    }

    if (mediaIdOf(message.mediaUrl) != null) {
      final display = NChatPhotoSizing.fit(0, 0, screenWidth);
      return layout(context, display, SizedBox.fromSize(size: display, child: const Center(child: AppIcon(AppIcons.image01))));
    }
    final width = message.extras['width'];
    final height = message.extras['height'];
    return _NChatPhoto(
      url: message.mediaUrl,
      hint: width is num && height is num
          ? Size(width.toDouble(), height.toDouble())
          : null,
      label: message.type == MessageType.gif
          ? AppLocalizations.of(context).msgPreviewGif
          : AppLocalizations.of(context).msgPreviewPhoto,
      screenWidth: screenWidth,
      radius: NChatTokens.mediaRadius,
      onTap: onTapImage,
      builder: layout,
    );
  }

  Widget _fileContent(AppLocalizations loc) {
    final name = mediaName(message);
    final kind = NChatFileKind.of(message);
    final extension = mediaExtension(message);
    final label = name.isNotEmpty
        ? name
        : (message.text.isNotEmpty ? message.text : loc.ncFile);
    final size = nchatFileSizeOf(message);
    final open = message.mediaUrl.isNotEmpty ? onOpenAttachment : null;
    final task = conversationId.isNotEmpty && open != null
        ? NChatDownloads.instance.task(conversationId, message)
        : null;
    final description = [
      if (extension != 'bin') extension.toUpperCase() else kind.label(loc),
      if (size > 0) nchatFileSizeLabel(size),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: NChatTokens.accentSoft,
          borderRadius: BorderRadius.circular(AppRadius.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (task != null)
                    NChatTransferControl(task: task, readyIcon: kind.icon, onReady: open)
                  else
                    AppIcon(
                      kind.icon,
                      size: AppIconSize.lg,
                      color: _foreground,
                    ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyStrong.copyWith(
                            color: _foreground,
                          ),
                        ),
                        Text(description, style: AppTypography.caption.copyWith(color: _dim)),
                        if (task != null)
                          ListenableBuilder(
                            listenable: task,
                            builder: (context, _) => task.expired
                                ? Text(loc.ncmExpired, style: AppTypography.caption.copyWith(color: _foreground))
                                : const SizedBox.shrink(),
                          ),
                      ],
                    ),
                  ),
                  if (task != null)
                    ListenableBuilder(
                      listenable: task,
                      builder: (context, _) => task.running || task.paused
                          ? AppIconButton(icon: AppIcons.cancel01, color: _foreground, tooltip: loc.ncCancel, onPressed: task.cancel)
                          : AppIcon(task.file == null ? kind.icon : AppIcons.arrowRight01, size: AppIconSize.inline, color: _dim),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _meta,
      ],
    );
  }

  Widget? _attachmentBody(
    AppLocalizations loc,
    String attach,
    double screenWidth,
  ) {
    switch (attach) {
      case NChatAttachSubtype.location:
        final data = nchatLocationOf(message);
        return data == null ? null : _locationContent(loc, data, screenWidth);
      case NChatAttachSubtype.poll:
        final poll = nchatPollOf(message);
        if (poll == null) return null;
        if (poll.hasTallies && conversationId.isNotEmpty && myUid.isNotEmpty) {
          return AnonymousPollView(
            conversationId: conversationId,
            message: message,
            myUid: myUid,
            poll: poll,
            builder: (mine) => _pollContent(loc, mine, screenWidth),
          );
        }
        return _pollContent(loc, poll, screenWidth);
      case NChatAttachSubtype.checklist:
        final list = nchatChecklistOf(message);
        return list == null ? null : _checklistContent(loc, list, screenWidth);
      case NChatAttachSubtype.share:
        final share = nchatShareOf(message);
        return share == null ? null : _shareContent(loc, share, screenWidth);
      default:
        return null;
    }
  }

  Widget _locationContent(
    AppLocalizations loc,
    NChatLocationData data,
    double screenWidth,
  ) {
    final width = NChatPhotoSizing.maxWidth(screenWidth);
    final title = data.name.trim().isNotEmpty
        ? data.name.trim()
        : (message.text.trim().isNotEmpty
              ? message.text.trim()
              : loc.ncPreviewLocation);
    final subtitle = data.address.trim().isNotEmpty
        ? data.address.trim()
        : data.coordinateLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onOpenAttachment,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(NChatTokens.mediaRadius),
            child: SizedBox(
              width: width,
              height: width * 0.6,
              child: NChatMiniMap(
                latitude: data.latitude,
                longitude: data.longitude,
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          width: width,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(
                AppIcons.location01,
                size: AppIconSize.sm,
                color: mine ? NChatTokens.onBubbleOut : NChatTokens.accent,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: _foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        color: _dim,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        SizedBox(
          width: width,
          child: Align(alignment: AlignmentDirectional.centerEnd, child: _meta),
        ),
      ],
    );
  }

  Widget _pollContent(
    AppLocalizations loc,
    NChatPollData poll,
    double screenWidth,
  ) {
    final width = math.min(screenWidth * 0.72, 300.0);
    final reveal = poll.revealsResultsTo(myUid);
    final notes = <String>[
      if (poll.quiz)
        loc.ncPollQuizNote
      else if (poll.anonymous)
        loc.ncPollAnonymousNote
      else
        loc.ncPollPublicNote,
      if (poll.multiple && !reveal) loc.ncPollMultipleNote,
      if (poll.closed) loc.ncPollClosedNote,
    ];

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            poll.question.isEmpty ? message.text : poll.question,
            style: TextStyle(
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: _foreground,
              fontFamilyFallback: AppTokens.emojiFallback,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            notes.join(' · '),
            style: TextStyle(fontSize: 11.5, height: 1.2, color: _dim),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < poll.options.length; i++)
            _pollOption(poll, i, reveal),
          const SizedBox(height: 2),
          _progressFooter(
            poll.voterCount == 0
                ? (poll.closed || onVotePoll == null
                      ? loc.ncPollNoVotes
                      : loc.ncPollTapToVote)
                : loc.ncPollVotesCount('${poll.voterCount}'),
          ),
        ],
      ),
    );
  }

  Widget _progressFooter(String label) {
    return SizedBox(
      width: double.infinity,
      child: ReplyContentLayout(
        body: Text(
          label,
          style: AppTypography.caption.copyWith(color: _dim, height: 1.4),
          textWidthBasis: TextWidthBasis.longestLine,
        ),
        metadata: _meta,
      ),
    );
  }

  Widget _pollOption(NChatPollData poll, int index, bool reveal) {
    final picked = poll.isPicked(myUid, index);
    final share = poll.shareFor(index);
    final ink = mine ? NChatTokens.onBubbleOut : NChatTokens.accent;
    final correct = poll.quiz && poll.correct == index;
    final markColor = !reveal || !poll.quiz
        ? ink
        : correct
        ? AppTokens.success
        : (picked ? AppTokens.danger : ink);

    return _CheckableRow(
      checked: picked,
      onTap: poll.closed || onVotePoll == null
          ? null
          : () => onVotePoll!(index),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 1),
            width: AppIconSize.md,
            height: AppIconSize.md,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: poll.multiple ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: poll.multiple ? BorderRadius.circular(5) : null,
              color: picked ? markColor : Colors.transparent,
              border: Border.all(
                color: picked ? markColor : _dim.withValues(alpha: 0.6),
                width: 1.8,
              ),
            ),
            child: picked
                ? AppIcon(
                    AppIcons.tick02,
                    size: AppIconSize.xs,
                    color: mine ? NChatTokens.bubbleOut : NChatTokens.onAccent,
                  )
                : null,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(
                        poll.options[index],
                        style: AppTypography.body.copyWith(
                          fontSize: 14.5,
                          height: 1.3,
                          color: _foreground,
                          fontFamilyFallback: AppTokens.emojiFallback,
                        ),
                      ),
                      if (reveal)
                        Text(
                          '${(share * 100).round()}%',
                          style: AppTypography.caption.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _dim,
                          ),
                        ),
                    ],
                  ),
                ),
                if (reveal) ...[
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: share,
                      minHeight: 4,
                      backgroundColor: _dim.withValues(alpha: 0.22),
                      valueColor: AlwaysStoppedAnimation<Color>(markColor),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _checklistContent(
    AppLocalizations loc,
    NChatChecklistData list,
    double screenWidth,
  ) {
    final width = math.min(screenWidth * 0.72, 300.0);
    final canMark = onToggleTask != null && (list.othersCanMark || mine);
    final title = list.title.trim().isEmpty
        ? loc.ncPreviewChecklist
        : list.title.trim();

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              AppIcon(
                AppIcons.checkList,
                size: AppIconSize.sm,
                color: mine ? NChatTokens.onBubbleOut : NChatTokens.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: _foreground,
                    fontFamilyFallback: AppTokens.emojiFallback,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final task in list.tasks)
            _checklistTask(loc, list, task, canMark),
          const SizedBox(height: 2),
          _progressFooter(
            loc.ncChecklistProgress(
              '${list.doneCount}',
              '${list.tasks.length}',
            ),
          ),
        ],
      ),
    );
  }

  Widget _checklistTask(
    AppLocalizations loc,
    NChatChecklistData list,
    NChatChecklistTask task,
    bool canMark,
  ) {
    final done = list.isDone(task.id);
    final owner = done ? list.doneBy(task.id) : '';
    final ownerName = owner.isEmpty ? '' : (nameOf?.call(owner) ?? '');
    final ink = mine ? NChatTokens.onBubbleOut : NChatTokens.accent;

    return _CheckableRow(
      checked: done,
      onTap: canMark ? () => onToggleTask!(task.id) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 1),
            width: AppIconSize.md,
            height: AppIconSize.md,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              color: done ? ink : Colors.transparent,
              border: Border.all(
                color: done ? ink : _dim.withValues(alpha: 0.6),
                width: 1.8,
              ),
            ),
            child: done
                ? AppIcon(
                    AppIcons.tick02,
                    size: AppIconSize.xs,
                    color: mine ? NChatTokens.bubbleOut : NChatTokens.onAccent,
                  )
                : null,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  task.text,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.3,
                    color: done ? _dim : _foreground,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: _dim,
                    fontFamilyFallback: AppTokens.emojiFallback,
                  ),
                ),
                if (ownerName.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      loc.ncChecklistDoneBy(ownerName),
                      style: TextStyle(fontSize: 11, height: 1.2, color: _dim),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _shareContent(
    AppLocalizations loc,
    NChatShareData share,
    double screenWidth,
  ) {
    final width = math.min(screenWidth * 0.68, 288.0);
    final caption = message.text.trim();
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NChatRichPreviewCard(
            share: share,
            room: conversationId,
            onTap: onOpenAttachment,
          ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.itemTight),
            _textContent(caption, false),
          ] else ...[
            const SizedBox(height: 3),
            Align(alignment: AlignmentDirectional.centerEnd, child: _meta),
          ],
        ],
      ),
    );
  }
}

class _CheckableRow extends StatelessWidget {
  const _CheckableRow({
    required this.checked,
    required this.onTap,
    required this.child,
  });

  final bool checked;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: checked,
      enabled: onTap != null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: onTap,
          child: Container(
            alignment: AlignmentDirectional.centerStart,
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: child,
          ),
        ),
      ),
    );
  }
}

class NChatPhotoSizing {
  const NChatPhotoSizing._();

  static double maxWidth(double screenWidth) =>
      math.min(screenWidth * 0.72, 336.0);

  static const double maxHeight = 360.0;
  static const double minWidth = 130.0;

  static Size fit(double w, double h, double screenWidth) {
    final maxW = maxWidth(screenWidth);
    if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
      return Size(maxW, maxW * 0.72);
    }
    final scale = math.min(maxW / w, maxHeight / h);
    final outW = (w * scale).clamp(math.min(minWidth, maxW), maxW).toDouble();
    final outH = h * (outW / w);
    return Size(outW, math.min(outH, maxHeight));
  }
}

class _NChatPhoto extends StatefulWidget {
  const _NChatPhoto({
    required this.url,
    required this.hint,
    required this.label,
    required this.screenWidth,
    required this.radius,
    required this.builder,
    this.onTap,
  });

  final String url;
  final Size? hint;
  final String label;
  final double screenWidth;
  final double radius;
  final VoidCallback? onTap;

  final Widget Function(BuildContext context, Size display, Widget image)
  builder;

  @override
  State<_NChatPhoto> createState() => _NChatPhotoState();
}

class _NChatPhotoState extends State<_NChatPhoto> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageProvider? _provider;
  Size? _intrinsic;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _NChatPhoto old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.screenWidth != widget.screenWidth) {
      if (old.url != widget.url) _intrinsic = null;
      _resolve();
    }
  }

  void _resolve() {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final provider = ResizeImage(
      CachedNetworkImageProvider(widget.url),
      width: math.max(
        1,
        (NChatPhotoSizing.maxWidth(widget.screenWidth) * dpr).ceil(),
      ),
      height: (NChatPhotoSizing.maxHeight * dpr).ceil(),
      policy: ResizeImagePolicy.fit,
    );
    if (_provider == provider) return;
    _detach();
    _provider = provider;
    final stream = provider.resolve(createLocalImageConfiguration(context));
    _listener = ImageStreamListener((info, synchronous) {
      final size = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      info.dispose();
      _detach();
      if (!mounted || _intrinsic == size) return;
      if (synchronous) {
        _intrinsic = size;
      } else {
        setState(() => _intrinsic = size);
      }
    }, onError: (_, __) => _detach());
    _stream = stream;
    stream.addListener(_listener!);
  }

  void _detach() {
    if (_stream != null) _stream!.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final intrinsic = _intrinsic ?? widget.hint ?? Size.zero;
    final display = NChatPhotoSizing.fit(
      intrinsic.width,
      intrinsic.height,
      widget.screenWidth,
    );
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final image = Semantics(
      image: true,
      button: widget.onTap != null,
      label: widget.label,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: GestureDetector(
          onTap: widget.onTap,
          child: SizedBox.fromSize(
            size: display,
            child: Image(
              image: _provider!,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              frameBuilder: (_, child, frame, synchronous) {
                if (synchronous || frame != null) return child;
                if (reduced) return ColoredBox(color: palette.layerAlt);
                return ShimmerBox(
                  width: display.width,
                  height: display.height,
                  radius: 0,
                );
              },
              errorBuilder: (_, __, ___) => ColoredBox(
                color: palette.layerAlt,
                child: Center(
                  child: AppIcon(
                    AppIcons.image01,
                    size: AppIconSize.lg,
                    color: palette.textSub,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return widget.builder(context, display, image);
  }
}

class _NChatFormattedBody extends StatefulWidget {
  const _NChatFormattedBody({
    required this.text,
    required this.style,
    required this.linkColor,
    required this.builder,
    required this.mentions,
    this.onMention,
    this.onLinkTap,
  });

  final String text;
  final TextStyle style;
  final Color linkColor;
  final void Function(String url)? onLinkTap;
  final Map<String, String> mentions;
  final ValueChanged<String>? onMention;
  final Widget Function(BuildContext context, List<InlineSpan> body) builder;

  @override
  State<_NChatFormattedBody> createState() => _NChatFormattedBodyState();
}

class _NChatFormattedBodyState extends State<_NChatFormattedBody> {
  List<TapGestureRecognizer> _recognizers = const [];
  List<InlineSpan> _body = const [];
  final _revealed = <int>{};
  static final _spoiler = RegExp(r'\|\|([\s\S]+?)\|\|');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rebuild();
  }

  @override
  void didUpdateWidget(covariant _NChatFormattedBody old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _revealed.clear();
    if (old.text != widget.text ||
        old.style != widget.style ||
        old.onLinkTap != widget.onLinkTap ||
        old.onMention != widget.onMention ||
        (old.mentions != widget.mentions && widget.text.contains('@')) ||
        old.linkColor != widget.linkColor) {
      _rebuild();
    }
  }

  void _rebuild() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    final next = <TapGestureRecognizer>[];
    final parts = <InlineSpan>[];
    void formatted(String text) => parts.addAll(
      nchatFormatSpans(
        text,
        widget.style,
        linkColor: widget.linkColor,
        onLink: widget.onLinkTap,
        onMention: widget.onMention,
        mentions: widget.mentions,
        recognizers: next,
      ),
    );
    var offset = 0;
    for (final match in _spoiler.allMatches(widget.text)) {
      formatted(widget.text.substring(offset, match.start));
      if (_revealed.contains(match.start)) {
        formatted(match[1]!);
      } else {
        final tap = TapGestureRecognizer()
          ..onTap = () {
            setState(() {
              _revealed.add(match.start);
              _rebuild();
            });
          };
        next.add(tap);
        parts.add(
          TextSpan(
            text: '▰▰▰▰',
            style: widget.style.copyWith(color: widget.linkColor),
            semanticsLabel: AppLocalizations.of(context).roomReveal,
            recognizer: tap,
          ),
        );
      }
      offset = match.end;
    }
    formatted(widget.text.substring(offset));
    _body = parts;
    _recognizers = next;
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _body);
}

class NChatMessageStatus extends StatelessWidget {
  const NChatMessageStatus({
    super.key,
    required this.message,
    required this.mine,
    required this.delivery,
  });

  final ChatMessage message;
  final bool mine;
  final NChatDelivery delivery;

  @override
  Widget build(BuildContext context) {
    final time = _nchatClock(context, message.createdAt);
    final bubble = NChatLook.of(context).bubble(mine);
    final textColor = bubble.timestamp;
    final style = context.appColors.typography.caption.copyWith(
      fontSize: 12,
      height: 1.15,
      fontWeight: FontWeight.w400,
      color: textColor,
      fontFamily: NChatFontScope.fontFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // Wrap's intrinsic width omits spacing. Include it in the children so
    // short replies reserve the same width during measurement and layout.
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (message.edited && !message.deleted)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
            child: Text(
              AppLocalizations.of(context).msgEdited,
              style: style.copyWith(fontStyle: FontStyle.italic),
            ),
          ),
        if (time.isNotEmpty || (mine && !message.deleted))
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (time.isNotEmpty) Text(time, style: style),
                if (mine && !message.deleted) ...[
                  if (time.isNotEmpty) const SizedBox(width: 3),
                  NChatReceiptIcon(
                    delivery: delivery,
                    color: textColor,
                    readColor: bubble.receipt,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
