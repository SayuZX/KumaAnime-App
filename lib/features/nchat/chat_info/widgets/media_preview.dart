import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaMediaCard;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'media/media_grid.dart';
import 'media/media_index.dart';

/// A small live window for the overview. Do not hydrate a gallery or fetch
/// sender profiles until the user actually switches to Media.
class NChatMediaPreview extends StatefulWidget {
  const NChatMediaPreview({super.key, required this.room, required this.open});
  final Conversation room;
  final VoidCallback open;

  @override
  State<NChatMediaPreview> createState() => _NChatMediaPreviewState();
}

class _NChatMediaPreviewState extends State<NChatMediaPreview> {
  final _uid = ChatService.instance.uid;
  Stream<List<ChatMessage>>? _stream;
  Timer? _expiry;
  DateTime? _expiresAt;
  static const _count = 4;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = _uid;
    if (uid == null ||
        !NChatPerformance.active(context) ||
        !widget.room.participants.contains(uid)) {
      _stream = null;
      _expiresAt = null;
      _expiry?.cancel();
      return;
    }
    _stream ??= NovaStore.instance
        .collection('chats')
        .doc(widget.room.id)
        .collection('messages')
        .where('type', whereIn: SpaceMediaTab.visuals.messageTypes!)
        .orderBy('createdAt', descending: true)
        .limit(_count * 2)
        .snapshots()
        .map((page) => [
          for (final row in page.docs) ChatMessage.fromMap(row.data(), row.id),
        ]);
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uid = _uid;
    if (_stream == null || uid == null || uid != ChatService.instance.uid)
      return const SizedBox.shrink();
    return StreamBuilder<List<ChatMessage>>(
      stream: _stream,
      builder: (context, snapshot) {
        final docs = snapshot.data;
        if (docs == null) return const SizedBox.shrink();
        final room = widget.room;
        final items = sharedAttachments(
          docs,
          SpaceMediaTab.visuals,
          uid,
          room.clearedAt[uid],
        ).take(_count).toList(growable: false);
        DateTime? earliest;
        for (final item in items) {
          final at = item.message.expiresAt;
          if (at != null && (earliest == null || at.isBefore(earliest)))
            earliest = at;
        }
        if (earliest != _expiresAt) {
          _expiry?.cancel();
          _expiresAt = earliest;
          if (earliest != null) {
            _expiry = Timer(
              earliest.difference(DateTime.now()),
              () => setState(() => _expiresAt = null),
            );
          }
        }
        if (items.isEmpty) return const SizedBox.shrink();
        final label = AppLocalizations.of(context).nciMedia;
        final style = context.appColors.typography.bodyStrong;
        final em = MediaQuery.textScalerOf(context).scale(style.fontSize!);
        const thumbnail = AppSpacing.touchTarget;
        const slot = thumbnail + AppSpacing.xs;
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            0,
          ),
          child: NovaMediaCard(
            onTap: widget.open,
            padding: AppSpacing.cardInsetsCompact,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final available = constraints.maxWidth - em * 8 - AppSpacing.sm;
                final count = NChatSettings.instance.flag('dataSaver')
                    ? 1
                    : (available / slot).floor().clamp(1, items.length);
                return Row(
                  children: [
                    Expanded(child: Text(label, style: style)),
                    const SizedBox(width: AppSpacing.sm),
                    for (final item in items.take(count))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: AppSpacing.xs,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          child: SizedBox.square(
                            dimension: thumbnail,
                            child: NChatMediaThumbnail(
                              room: room.id,
                              message: item.message,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
