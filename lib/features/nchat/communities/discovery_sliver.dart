import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/controllers/discovery_controller.dart';
import 'package:kumaanime/features/nchat/repositories/discovery_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

class DiscoverySliver extends StatefulWidget {
  const DiscoverySliver({
    super.key,
    required this.uid,
    required this.kind,
    required this.query,
    required this.visible,
    required this.joined,
  });
  final String uid;
  final String kind;
  final String query;
  final bool visible;
  final Set<String> joined;

  @override
  State<DiscoverySliver> createState() => _DiscoverySliverState();
}

class _DiscoverySliverState extends State<DiscoverySliver> {
  late final _controller = DiscoveryController(
    DiscoveryRepository(widget.uid, widget.kind),
  );

  @override
  void initState() {
    super.initState();
    _controller.update(widget.query, active: widget.visible);
  }

  @override
  void didUpdateWidget(DiscoverySliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.update(widget.query, active: widget.visible);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _edit() async {
    final loc = AppLocalizations.of(context);
    final result = await AppBottomSheet.show<List<String>>(
      context,
      title: _interests(loc),
      child: _InterestEditor(initial: _controller.topics),
    );
    if (!mounted || result == null || widget.uid != ChatService.instance.uid)
      return;
    try {
      await _controller.save(result);
    } on Exception catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.ncActionFailed));
    }
  }

  Widget _controls(AppLocalizations loc) {
    final palette = context.appColors;
    final personalized = _controller.recommended;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: NChatSectionLabel(loc.navDiscover)),
            AppIconButton(
              icon: AppIcons.filterHorizontal,
              tooltip: _interests(loc),
              onPressed: _edit,
            ),
            AppIconButton(
              icon: AppIcons.refresh,
              tooltip: MaterialLocalizations.of(context)
                  .refreshIndicatorSemanticLabel,
              onPressed: _controller.busy
                  ? null
                  : () => _controller.load(refresh: true),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
        ),
        SingleChildScrollView(
          primary: false,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Row(
            children: [
              for (final personal in [false, true])
                Semantics(
                  selected: personal == personalized,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: personal == personalized
                          ? palette.accent
                          : palette.textSub,
                    ),
                    onPressed: () {
                      if (personal && _controller.topics.isEmpty) {
                        _edit();
                      } else if (personal != personalized) {
                        _controller.select(personal);
                      }
                    },
                    child: Text(
                      personal ? loc.wssRecommendedForYou : loc.homeTrending,
                      style: TextStyle(
                        fontWeight: personal == personalized
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (personalized)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(
              _controller.topics.join(' · '),
              style: palette.typography.bodySub,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final rows = _controller.rooms
            .where((room) => !widget.joined.contains(room.id))
            .toList(growable: false);
        final searching = widget.query.isNotEmpty;
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: searching
                  ? NChatSectionLabel(loc.ncDiscoverSection)
                  : _controls(loc),
            ),
            if (_controller.cached && !_controller.failed)
              SliverToBoxAdapter(
                child: FluentTile(
                  icon: AppIcons.refresh,
                  title: loc.stateOfflineCacheAlert,
                  onTap: _controller.busy
                      ? null
                      : () => _controller.load(refresh: true),
                ),
              ),
            SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (_, index) {
                final room = rows[index];
                final count = room.subscriberCount;
                final tags = room.interests.isEmpty
                    ? room.description
                    : room.interests.join(' · ');
                return NChatContactTile(
                  key: ValueKey(room.id),
                  name: room.name,
                  avatar: room.avatar,
                  verified: room.verified,
                  subtitle: [
                    loc.ncMemberCount('$count'),
                    if (tags.isNotEmpty) tags,
                  ].join(' · '),
                  onTap: () {
                    if (ChatService.instance.uid == widget.uid)
                      openChatInvite(context, room);
                  },
                );
              },
            ),
            if (_controller.busy)
              const SliverToBoxAdapter(child: NChatInboxSkeleton(rows: 2))
            else if (_controller.failed)
              SliverToBoxAdapter(
                child: AndroidStateView.error(
                  compact: true,
                  onAction: _controller.load,
                ),
              )
            else if (_controller.hasMore)
              SliverToBoxAdapter(
                child: AppButton.subtle(
                  label: loc.loadMore,
                  onPressed: _controller.load,
                ),
              )
            else if (rows.isEmpty && !_controller.cached)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                    loc.ncNoResults,
                    textAlign: TextAlign.center,
                    style: context.appColors.typography.bodySub,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

String _interests(AppLocalizations loc) =>
    loc.localeName == 'id' ? 'Minat saya' : 'My interests';

class _InterestEditor extends StatefulWidget {
  const _InterestEditor({required this.initial});
  final List<String> initial;

  @override
  State<_InterestEditor> createState() => _InterestEditorState();
}

class _InterestEditorState extends State<_InterestEditor> {
  late final _field = TextEditingController(text: widget.initial.join(', '));
  late List<String> _topics = widget.initial;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName == 'id';
    const limit = DiscoveryRepository.interestLimit;
    const length = DiscoveryRepository.interestLength;
    final valid =
        _topics.length <= limit &&
        _topics.every((topic) => topic.runes.length <= length);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppTextField(
          controller: _field,
          autofocus: true,
          maxLines: 3,
          hint: id
              ? 'Pisahkan minat dengan koma'
              : 'Separate interests with commas',
          label: id
              ? 'Pilih hingga $limit minat untuk rekomendasi grup dan komunitas.'
              : 'Choose up to $limit interests for group and community recommendations.',
          errorText: valid
              ? null
              : id
              ? 'Maksimal $limit minat, masing-masing $length karakter.'
              : 'Use up to $limit interests of $length characters each.',
          onChanged: (text) => setState(
            () => _topics = DiscoveryRepository.parseInterests(text),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton.primary(
          label: loc.ncSave,
          expand: true,
          onPressed: valid ? () => Navigator.of(context).pop(_topics) : null,
        ),
      ],
    );
  }
}
