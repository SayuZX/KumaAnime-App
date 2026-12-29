import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:collection/collection.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/repositories/board_reads.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'board/ballot.dart';
import 'board/party.dart';

part '../channels/directory.dart';
part 'board/composer.dart';
part 'board/feed.dart';
part 'board/post.dart';
part 'board/thread.dart';

typedef _Data = Map<String, dynamic>;

enum _Section { feed, announcements, events, pinned, channels }

class SpaceBoardPage extends StatelessWidget {
  const SpaceBoardPage({
    super.key,
    required this.room,
    this.showPinned = false,
  });
  final Conversation room;
  final bool showPinned;

  @override
  Widget build(BuildContext context) => LiveSpace(
    initial: room,
    builder: (context, current) => _BoardPanel(_Board(current), showPinned),
  );
}

class _Board {
  _Board(this.room) : uid = SocialService.instance.memberUid ?? '';
  final Conversation room;
  final String uid;

  bool get community => room.kind == 'community';
  bool get writable =>
      uid.isNotEmpty &&
      room.participants.contains(uid) &&
      !room.isRestricted(uid);
  bool can(String permission) => writable && room.permits(uid, permission);
  NovaCollection get posts =>
      NovaStore.instance.collection('chats').doc(room.id).collection('board');

  Future<bool> submit(BuildContext context, String action, _Data values) async {
    try {
      await SocialService.instance.callAsMember(uid, 'nchatBoard', {
        'id': room.id,
        'action': action,
        ...values,
      });
      return context.mounted && uid == SocialService.instance.memberUid;
    } on Exception catch (error) {
      if (!context.mounted || uid != SocialService.instance.memberUid)
        return false;
      final loc = AppLocalizations.of(context);
      final message = error is NovaMemberException ? error.message : null;
      AppNotification.error(switch (message) {
        'board_filtered' => context.spaceText(
          'Remove repeated text, mass mentions or spam links.',
          'Hapus teks berulang, sebutan massal, atau tautan spam.',
        ),
        'board_duplicate' => context.spaceText(
          'You just posted that. Wait a minute.',
          'Kamu baru saja mengirimnya. Tunggu sebentar.',
        ),
        'invalid_options' => context.spaceText(
          'Use distinct poll choices.',
          'Gunakan pilihan yang berbeda.',
        ),
        'invalid_schedule' => context.spaceText(
          'Choose a future date within one year.',
          'Pilih waktu mendatang dalam satu tahun.',
        ),
        'invalid_media' => context.spaceText(
          'Enter a name, not a link.',
          'Masukkan nama, bukan tautan.',
        ),
        'section_not_empty' => context.spaceText(
          'Only empty categories and channels can be deleted.',
          'Hanya kategori dan kanal kosong yang bisa dihapus.',
        ),
        'section_limit' => context.spaceText(
          'The channel or category limit has been reached.',
          'Batas kanal atau kategori sudah tercapai.',
        ),
        'poll_closed' => loc.ncPollClosedNote,
        'thread_locked' => context.spaceText(
          'This thread is locked.',
          'Diskusi ini dikunci.',
        ),
        'event_ended' => context.spaceText(
          'This event has ended.',
          'Acara sudah berakhir.',
        ),
        'post_missing' ||
        'section_missing' ||
        'comment_missing' => context.spaceText(
          'This item is no longer available.',
          'Konten ini tidak tersedia lagi.',
        ),
        _ => spaceFailure(context, error),
      });
      return false;
    }
  }
}

class _BoardPanel extends StatefulWidget {
  const _BoardPanel(this.board, this.showPinned);
  final _Board board;
  final bool showPinned;

  @override
  State<_BoardPanel> createState() => _BoardPanelState();
}

class _BoardPanelState extends State<_BoardPanel> with WidgetsBindingObserver {
  late _Section _section = widget.showPinned
      ? _Section.pinned
      : widget.board.community
      ? _Section.feed
      : _Section.announcements;
  bool _foreground = true;
  bool _loaded = false;
  DateTime? _latest;
  DateTime? _marked;
  StreamSubscription<DateTime?>? _updates;
  _Board get board => widget.board;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updates = board.posts.parent!
        .snapshots()
        .map((doc) => (doc.data()?['lastBoardAt'] as Timestamp?)?.toDate())
        .distinct()
        .listen(
          (at) {
            _latest = at;
            _markVisible();
          },
          onError: (Object error) {
            // LiveSpace handles membership loss and retry.
            _latest = null;
          },
        );
  }

  void _markVisible() {
    final at = _latest;
    if (!mounted ||
        !_loaded ||
        !_foreground ||
        at == null ||
        _marked == at ||
        board.uid != SocialService.instance.memberUid ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    _marked = at;
    unawaited(BoardReads.mark(board.uid, board.room.id, at));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active != _foreground) setState(() => _foreground = active);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updates?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _foreground && TickerMode.valuesOf(context).enabled;
    if (active)
      WidgetsBinding.instance.addPostFrameCallback((_) => _markVisible());
    final loc = AppLocalizations.of(context);
    final tabs = <_Section, (String, Object)>{
      if (board.community)
        _Section.feed: (context.spaceText('Feed', 'Beranda'), AppIcons.news01),
      if (board.community)
        _Section.channels: (loc.ncKindChannel, AppIcons.layers01),
      _Section.announcements: (
        context.spaceText('Announcements', 'Pengumuman'),
        AppIcons.megaphone01,
      ),
      _Section.events: (
        context.spaceText('Events', 'Acara'),
        AppIcons.calendar03,
      ),
      _Section.pinned: (
        context.spaceText('Pinned', 'Disematkan'),
        AppIcons.pin,
      ),
    };
    final channels = _section == _Section.channels;
    final compose =
        board.can('announce') || (board.community && board.writable);
    final accent = board.room.theme.isEmpty
        ? null
        : spaceColor(board.room.theme, context.appColors.accent);
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: Column(
        children: [
          NChatFloatingHeader(
            title: board.room.name,
            avatar: board.room.avatar,
            verified: board.room.verified,
            subtitle: context.spaceText('Board', 'Papan'),
            actions: [
              if (!channels && compose)
                _PublishMenu(
                  board,
                  onPublished: (kind) {
                    if (!mounted) return;
                    setState(
                      () => _section = switch (kind) {
                        'post' || 'poll' => _Section.feed,
                        'announcement' => _Section.announcements,
                        _ => _Section.events,
                      },
                    );
                  },
                ),
            ],
          ),
          Expanded(
            child: SpaceBody(
              child: Column(
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: Row(
                      spacing: AppSpacing.sm,
                      children: [
                        for (final tab in tabs.entries)
                          FluentChip(
                            label: tab.value.$1,
                            icon: tab.value.$2,
                            selectedColor: accent,
                            selected: tab.key == _section,
                            onTap: () => setState(() => _section = tab.key),
                          ),
                      ],
                    ),
                  ),
                  if (!board.writable)
                    Padding(
                      padding: AppSpacing.cardInsetsCompact,
                      child: Text(
                        context.spaceText(
                          'Read only · You’re muted',
                          'Hanya baca · Kamu dibisukan',
                        ),
                        style: context.appColors.typography.bodySub,
                      ),
                    ),
                  Expanded(
                    child: channels
                        ? _Directory(board, active: active)
                        : _Feed(
                            key: ValueKey(_section),
                            board: board,
                            section: _section,
                            active: active,
                            onVisible: () {
                              _loaded = true;
                              _markVisible();
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry(this.retry);
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              loc.ncActionFailed,
              style: context.appColors.typography.bodySub,
            ),
            AppButton.text(
              label: loc.retry,
              icon: AppIcons.refresh,
              onPressed: retry,
            ),
          ],
        ),
      ),
    );
  }
}

String _stamp(BuildContext context, DateTime date) {
  final loc = MaterialLocalizations.of(context);
  return '${loc.formatShortDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}';
}
