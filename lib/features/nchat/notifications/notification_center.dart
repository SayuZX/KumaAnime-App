import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/features/startup/controllers/notification_router.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'activity.dart';
import 'moderation_notice.dart';

class NChatNotificationCenter extends StatelessWidget {
  const NChatNotificationCenter({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseBootstrap.initialized
        ? FirebaseAuth.instance.currentUser?.uid
        : null;
    return NChatLockGate(
      child: _Center(key: ValueKey(uid), owner: uid),
    );
  }
}

class _Center extends StatefulWidget {
  const _Center({super.key, required this.owner});
  final String? owner;

  @override
  State<_Center> createState() => _CenterState();
}

class _CenterState extends State<_Center> {
  static const _pageSize = 40;
  late final _standing = StandingRepository.member(widget.owner!);
  StreamSubscription<User?>? _auth;
  StreamSubscription<NovaPage>? _subscription;
  List<NotificationActivity> _rows = const [];
  final _marking = <String>{};
  NovaRow? _before;
  bool _readingAll = false;
  bool _unread = false,
      _loading = true,
      _failed = false,
      _opening = false,
      _more = false;
  int _generation = 0;

  bool get _sameAccount =>
      mounted &&
      widget.owner != null &&
      FirebaseAuth.instance.currentUser?.uid == widget.owner;

  @override
  void initState() {
    super.initState();
    if (widget.owner == null) return;
    _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == widget.owner) return;
      _generation++;
      _subscription?.cancel();
      setState(() {
        _rows = const [];
        _loading = false;
        _failed = true;
      });
    });
    _listen();
  }

  void _listen({NovaRow? before}) {
    if (!_sameAccount) return;
    final generation = ++_generation;
    _subscription?.cancel();
    _before = before;
    _rows = const [];
    _loading = true;
    _failed = false;
    _more = false;
    var query = _notifications;
    if (_unread) query = query.where('read', isEqualTo: false);
    if (before != null) query = query.startAfterDocument(before);
    _subscription = query
        .limit(_pageSize + 1)
        .snapshots()
        .listen(
          (snapshot) {
            if (generation != _generation || !_sameAccount) return;
            setState(() {
              _loading = false;
              _failed = false;
              _more = snapshot.docs.length > _pageSize;
              _rows = snapshot.docs
                  .take(_pageSize)
                  .map(NotificationActivity.new)
                  .toList(growable: false);
            });
          },
          onError: (Object error) {
            if (generation == _generation && mounted)
              setState(() {
                _loading = false;
                _failed = true;
              });
          },
        );
  }

  @override
  void dispose() {
    _generation++;
    _auth?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  NovaQuery get _notifications => NovaStore.instance
      .collection('users')
      .doc(widget.owner!)
      .collection('notifications')
      .orderBy('createdAt', descending: true)
      .orderBy(NovaField.documentId, descending: true);

  Future<void> _readAll() async {
    if (!_sameAccount || _readingAll) return;
    setState(() => _readingAll = true);
    try {
      final query = _notifications
          .where('read', isEqualTo: false)
          .limit(_pageSize);
      NovaRow? cursor;
      while (_sameAccount) {
        final page =
            await (cursor == null ? query : query.startAfterDocument(cursor))
                .get(serverOnly: true);
        if (!_sameAccount || page.docs.isEmpty) break;
        final batch = NovaStore.instance.batch();
        for (final row in page.docs) {
          batch.update(row.reference, {'read': true});
        }
        await batch.commit();
        if (page.docs.length < _pageSize) break;
        cursor = page.docs.last;
      }
    } on FirebaseException {
      if (mounted && _sameAccount) {
        AppNotification.error(
          AppLocalizations.of(context).ncNoticeActionFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _readingAll = false);
    }
  }

  Future<void> _read(Iterable<NotificationActivity> entries) async {
    if (!_sameAccount) return;
    final pending = entries
        .where((item) => !item.read && !_marking.contains(item.row.id))
        .toList(growable: false);
    if (pending.isEmpty) return;
    final ids = pending.map((item) => item.row.id);
    setState(() => _marking.addAll(ids));
    try {
      final batch = NovaStore.instance.batch();
      for (final item in pending) {
        batch.update(item.row.reference, {'read': true});
      }
      await batch.commit();
    } on FirebaseException {
      if (mounted && _sameAccount)
        AppNotification.error(
          AppLocalizations.of(context).ncNoticeActionFailed,
        );
    } finally {
      if (mounted) setState(() => _marking.removeAll(ids));
    }
  }

  Future<void> _open(NotificationActivity item) async {
    if (!_sameAccount || _opening) return;
    _opening = true;
    try {
      final key = Navigator.of(context, rootNavigator: true).widget.key;
      if (key is! GlobalKey<NavigatorState>) {
        AppNotification.error(
          AppLocalizations.of(context).ncNoticeActionFailed,
        );
        return;
      }
      final opened = await NotificationRouter(key).open({
        ...item.payload,
        'kind': item.kind,
        'recipientUid': widget.owner!,
      });
      if (!_sameAccount) return;
      if (opened) {
        await _read([item]);
      } else if (mounted) {
        AppNotification.error(
          AppLocalizations.of(context).ncNoticeActionFailed,
        );
      }
    } on Exception {
      if (mounted)
        AppNotification.error(
          AppLocalizations.of(context).ncNoticeActionFailed,
        );
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final hasUnread =
        _more ||
        _before != null ||
        _rows.any((item) => !item.read && !_marking.contains(item.row.id));
    return Scaffold(
      backgroundColor: AppTokens.background,
      appBar: AppBar(
        title: Text(loc.ncNoticeCenter, style: AppTypography.title),
        actions: [
          IconButton(
            tooltip: loc.ncNoticeReadAll,
            icon: const AppIcon(AppIcons.checkmarkCircle01),
            onPressed: hasUnread && !_readingAll && _sameAccount
                ? _readAll
                : null,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: CustomScrollView(
              key: ValueKey((_unread, _before?.id)),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: AppSpacing.cardInsets,
                    child: Wrap(
                      spacing: AppSpacing.itemGap,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final unread in const [false, true])
                          ChoiceChip(
                            label: Text(
                              unread ? loc.ncNoticeUnread : loc.ncNoticeAll,
                            ),
                            selected: unread == _unread,
                            onSelected: (_) => setState(() {
                              _unread = unread;
                              _listen();
                            }),
                          ),
                        if (_before != null)
                          TextButton.icon(
                            icon: const AppIcon(AppIcons.arrowUp01),
                            label: Text(loc.ncNoticeCenter),
                            onPressed: () => setState(() => _listen()),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_failed || _loading || _rows.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: AppSpacing.cardInsetsRoomy,
                      child: Center(
                        child: _loading && widget.owner != null
                            ? const CircularProgressIndicator.adaptive()
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppIcon(
                                    _failed
                                        ? AppIcons.alertCircle
                                        : AppIcons.inbox,
                                    size: AppIconSize.illustration,
                                    color: AppTokens.textSub,
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  Text(
                                    !_sameAccount
                                        ? loc.msgGuestTitle
                                        : _failed
                                        ? loc.ncNoticeOffline
                                        : loc.ncNoticeEmpty,
                                    style: AppTypography.bodyStrong,
                                    textAlign: TextAlign.center,
                                  ),
                                  if (_failed && _sameAccount)
                                    TextButton(
                                      onPressed: () => setState(
                                        () => _listen(before: _before),
                                      ),
                                      child: Text(loc.retry),
                                    )
                                  else if (_sameAccount)
                                    Text(
                                      loc.ncNoticeEmptyDetail,
                                      style: AppTypography.bodySub,
                                      textAlign: TextAlign.center,
                                    ),
                                ],
                              ),
                      ),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: _rows.length,
                    itemBuilder: (context, index) {
                      final item = _rows[index];
                      final read = item.read || _marking.contains(item.row.id);
                      if (item.kind == 'standing') {
                        return ModerationNotice(
                          key: ValueKey(item.row.id),
                          repository: _standing,
                          payload: item.payload,
                          createdAt: item.createdAt,
                          onRead: read ? null : () => _read([item]),
                        );
                      }
                      final detail = item.detail(loc);
                      final material = MaterialLocalizations.of(context);
                      final date = item.createdAt.toLocal();
                      final time = material.formatTimeOfDay(
                        TimeOfDay.fromDateTime(date),
                        alwaysUse24HourFormat:
                            MediaQuery.alwaysUse24HourFormatOf(context),
                      );
                      return ListTile(
                        key: ValueKey(item.row.id),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: AppSpacing.gutter(
                            MediaQuery.sizeOf(context).width,
                          ),
                        ),
                        leading: AppIcon(
                          item.icon,
                          color: read ? AppTokens.textSub : NChatTokens.accent,
                        ),
                        title: Text(
                          item.label(loc),
                          style: read
                              ? AppTypography.body
                              : AppTypography.bodyStrong,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (detail.isNotEmpty)
                              Text(
                                detail,
                                style: AppTypography.bodySub,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            Text(
                              '${material.formatShortDate(date)} · $time',
                              style: AppTypography.caption.copyWith(
                                color: AppTokens.textSub,
                              ),
                            ),
                          ],
                        ),
                        trailing: read
                            ? null
                            : IconButton(
                                tooltip: loc.ncNoticeRead,
                                onPressed: () => _read([item]),
                                icon: AppIcon(
                                  AppIcons.mailOpen01,
                                  color: NChatTokens.accent,
                                ),
                              ),
                        onTap: () => _open(item),
                      );
                    },
                  ),
                if (_more && _rows.isNotEmpty)
                  SliverToBoxAdapter(
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _listen(before: _rows.last.row)),
                      child: Text(loc.ncNoticeOlder),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
