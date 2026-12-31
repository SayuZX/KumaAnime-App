import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatForwardPreviewPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';

export 'package:kumaanime/features/nchat/forward/forward_models.dart'
    show NChatForwardTarget, NChatForwardResult;

class NChatForwardSheet extends StatefulWidget {
  const NChatForwardSheet({
    super.key,
    required this.messages,
    required this.targets,
    required this.previewOf,
    required this.senderNameOf,
    this.wallpaperId = 'dots',
    this.privateSource = false,
    this.onSave,
  });

  final List<ChatMessage> messages;
  final List<NChatForwardTarget> targets;
  final String Function(ChatMessage message) previewOf;
  final String Function(ChatMessage message) senderNameOf;
  final String wallpaperId;
  final bool privateSource;
  final Future<void> Function()? onSave;

  static Future<NChatForwardResult?> open(
    BuildContext context, {
    required List<ChatMessage> messages,
    required List<NChatForwardTarget> targets,
    required String Function(ChatMessage message) previewOf,
    required String Function(ChatMessage message) senderNameOf,
    String wallpaperId = 'dots',
  }) => Navigator.of(context, rootNavigator: true).push<NChatForwardResult>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => NChatForwardSheet(
        messages: messages,
        targets: targets,
        previewOf: previewOf,
        senderNameOf: senderNameOf,
        wallpaperId: wallpaperId,
      ),
    ),
  );

  @override
  State<NChatForwardSheet> createState() => _NChatForwardSheetState();
}

class _NChatForwardSheetState extends State<NChatForwardSheet> {
  final _selected = <String, NChatForwardTarget>{};
  final _search = TextEditingController();
  String _query = '';
  late ForwardSection _section =
      widget.targets.isNotEmpty &&
          widget.targets.every((target) => target.newDirect)
      ? ForwardSection.friends
      : ForwardSection.recent;
  bool _openingPreview = false;
  bool _saving = false;
  late bool _hideSender = widget.messages.every(
    (message) => message.hidesForwardedSender,
  );
  bool _hideCaption = false;
  String _caption = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_openingPreview || _saving || _selected.isNotEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.onSave!();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggle(NChatForwardTarget target) {
    if (_openingPreview || _saving) return;
    setState(() {
      if (_selected.remove(target.conversationId) == null) {
        _selected[target.conversationId] = target;
      }
    });
  }

  Future<void> _review() async {
    if (_selected.isEmpty || _openingPreview || widget.messages.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _openingPreview = true);
    final result = await Navigator.of(context).push<NChatForwardPreviewResult>(
      MaterialPageRoute(
        builder: (_) => NChatForwardPreviewPage(
          messages: widget.messages,
          recipients: _selected.values.toList(growable: false),
          previewOf: widget.previewOf,
          senderNameOf: widget.senderNameOf,
          wallpaperId: widget.wallpaperId,
          initialHideSender: _hideSender,
          initialHideCaption: _hideCaption,
          initialCaption: _caption,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _openingPreview = false);
    if (result == null) return;
    _hideSender = result.hideSender;
    _hideCaption = result.hideCaption;
    _caption = result.caption;
    switch (result.action) {
      case NChatForwardPreviewAction.changeRecipient:
        return;
      case NChatForwardPreviewAction.cancel:
        Navigator.of(context).pop();
      case NChatForwardPreviewAction.send:
        Navigator.of(context).pop(
          NChatForwardResult(
            conversationIds: _selected.keys.toList(growable: false),
            hideSender: _hideSender,
            hideCaption: _hideCaption,
            caption: _caption.trim(),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final visible = widget.targets
        .where((target) => target.matches(_section, _query))
        .toList(growable: false);
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxHeight < AppSpacing.touchTarget * 3;
                final review = _reviewBar(loc);
                return Column(
                  children: [
                    Expanded(
                      child: CustomScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          SliverToBoxAdapter(child: _header(loc)),
                          SliverToBoxAdapter(
                            child: AppSearchField(
                              controller: _search,
                              debounce: Duration.zero,
                              hint: loc.ncSearchChats,
                              margin: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                              ),
                              onChanged: (value) => setState(
                                () => _query = value.trim().toLowerCase(),
                              ),
                            ),
                          ),
                          if (widget.privateSource)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: AppSpacing.cardInsets,
                                child: Text(
                                  loc.nfwdPrivate,
                                  style: AppTypography.bodySub,
                                ),
                              ),
                            )
                          else
                            SliverToBoxAdapter(child: _filters(loc)),
                          if (_selected.isNotEmpty)
                            SliverToBoxAdapter(child: _selectedRecipients(loc)),
                          if (visible.isEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.xxxl),
                                child: Text(
                                  widget.targets.isEmpty
                                      ? loc.nfwdNoRecipients
                                      : loc.ncNoResults,
                                  textAlign: TextAlign.center,
                                  style: AppTypography.bodySub,
                                ),
                              ),
                            )
                          else
                            SliverList.builder(
                              itemCount: visible.length,
                              itemBuilder: (context, index) =>
                                  _contactRow(visible[index], loc),
                            ),
                          if (compact) SliverToBoxAdapter(child: review),
                        ],
                      ),
                    ),
                    if (!compact) review,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(AppLocalizations loc) => Padding(
    padding: const EdgeInsetsDirectional.only(
      start: AppSpacing.sm,
      end: AppSpacing.md,
    ),
    child: Row(
      children: [
        IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: _openingPreview
              ? null
              : () => Navigator.of(context).maybePop(),
          icon: AppIcon(
            Directionality.of(context) == TextDirection.rtl
                ? AppIcons.arrowRight01
                : AppIcons.arrowLeft01,
            color: AppTokens.text,
          ),
        ),
        Expanded(child: Text(loc.msgForwardTo, style: AppTypography.title)),
        if (widget.onSave != null && _selected.isEmpty)
          IconButton(
            tooltip: loc.homeSaved,
            onPressed: _saving || _openingPreview ? null : _save,
            icon: _saving
                ? const SizedBox.square(
                    dimension: AppIconSize.md,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : AppIcon(AppIcons.bookmarkAdd01, color: AppTokens.text),
          ),
      ],
    ),
  );

  Widget _filters(AppLocalizations loc) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: AppSpacing.xs,
    ),
    child: Row(
      children: [
        for (final section in ForwardSection.values)
          if (section != ForwardSection.favorites ||
              widget.targets.any((target) => target.favorite))
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
              child: FluentChip(
                selected: section == _section,
                label: switch (section) {
                  ForwardSection.recent => loc.listsSortRecent,
                  ForwardSection.favorites => loc.novaInboxFavorites,
                  ForwardSection.friends => loc.ncFriends,
                  ForwardSection.groups => loc.nfwdGroups,
                  ForwardSection.communities => loc.nfwdCommunities,
                  ForwardSection.clan => loc.ncClan,
                },
                onTap: () => setState(() => _section = section),
              ),
            ),
      ],
    ),
  );

  Widget _selectedRecipients(AppLocalizations loc) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    child: Row(
      children: [
        for (final target in _selected.values)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
            child: InputChip(
              key: ValueKey('recipient-${target.conversationId}'),
              avatar: FluentAvatar(
                name: target.name,
                avatar: target.avatar,
                userId: target.peerUid.isEmpty ? null : target.peerUid,
                inChat: true,
                size: AppSpacing.xxxl,
              ),
              label: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width / 2,
                ),
                child: Text(
                  target.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              deleteIcon: AppIcon(
                AppIcons.cancel01,
                key: ValueKey('remove-${target.conversationId}'),
                size: AppIconSize.inline,
              ),
              onPressed: () => _toggle(target),
              deleteButtonTooltipMessage: loc.nfwdRemove(target.name),
              onDeleted: () => _toggle(target),
            ),
          ),
      ],
    ),
  );

  Widget _contactRow(NChatForwardTarget target, AppLocalizations loc) {
    final picked = _selected.containsKey(target.conversationId);
    final uid = target.peerUid.isEmpty ? null : target.peerUid;
    final time = conversationTimeLabel(loc, target.lastMessageAt);
    return Semantics(
      key: ValueKey(target.conversationId),
      selected: picked,
      child: NChatInboxRow(
        selected: picked,
        onTap: _openingPreview ? null : () => _toggle(target),
        avatar: FluentAvatar(
          avatar: target.avatar,
          name: target.name,
          userId: uid,
          inChat: true,
          size: AppSpacing.touchTarget,
          decorationId: target.decorationId,
          frameId: target.frameId,
        ),
        avatarSize: AppSpacing.touchTarget,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NChatInboxName(
                    uid: uid,
                    child: Text(
                      target.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong,
                    ),
                  ),
                  if (target.caption.isNotEmpty)
                    Text(
                      target.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySub,
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (picked)
              AppIcon(
                AppIcons.checkmarkCircle02,
                key: ValueKey('selected-${target.conversationId}'),
                size: AppIconSize.nav,
                color: NChatTokens.accent,
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width / 4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (time.isNotEmpty)
                      Text(
                        time,
                        style: AppTypography.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (target.unreadCount > 0)
                      Semantics(
                        label: loc.ncUnreadCount(target.unreadCount),
                        excludeSemantics: true,
                        child: FluentBadge(
                          label: target.unreadCount > 99
                              ? '99+'
                              : '${target.unreadCount}',
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _reviewBar(AppLocalizations loc) => Container(
    padding: AppSpacing.cardInsets,
    decoration: BoxDecoration(
      color: AppTokens.layer,
      border: Border(top: BorderSide(color: AppTokens.stroke)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_selected.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    loc.msgForwardSelected(_selected.length),
                    style: AppTypography.bodyStrong,
                  ),
                ),
              Text(
                widget.messages.isEmpty
                    ? loc.msgForwardSubtitle
                    : widget.previewOf(widget.messages.first),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption,
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: AppButton.primary(
            key: const ValueKey('nchat-forward-review'),
            label: loc.nfwdReview,
            icon: Directionality.of(context) == TextDirection.rtl
                ? AppIcons.arrowLeft01
                : AppIcons.arrowRight01,
            loading: _openingPreview,
            expand: true,
            onPressed:
                _selected.isEmpty || _openingPreview || widget.messages.isEmpty
                ? null
                : _review,
          ),
        ),
      ],
    ),
  );
}
