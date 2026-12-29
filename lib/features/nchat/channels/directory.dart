part of '../communities/space_board.dart';

class _ChannelInfo {
  const _ChannelInfo(this.id, this.name, this.categoryId);
  final String id, name, categoryId;

  static List<_ChannelInfo> list(_Data? data, String key) => [
    for (final item in (data?[key] as List? ?? const []))
      _ChannelInfo(item['id'] as String, item['name'] as String, item['categoryId'] as String),
  ];
}

class _Directory extends StatefulWidget {
  const _Directory(this.board, {required this.active});
  final _Board board;
  final bool active;

  @override
  State<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends State<_Directory> {
  late Stream<NovaSnapshot> _stream = _watch();
  _Board get board => widget.board;
  Stream<NovaSnapshot> _watch() => board.posts.doc('directory').snapshots();

  Future<void> _edit({required bool category, _ChannelInfo? item, String parent = ''}) async {
    final loc = AppLocalizations.of(context);
    final name = await AppDialog.input(
      context,
      title: category
          ? context.spaceText('Category name', 'Nama kategori')
          : context.spaceText('Channel name', 'Nama kanal'),
      initial: item?.name,
      confirmLabel: loc.ncSave,
    );
    if (!mounted || name == null) return;
    if (name.trim().isEmpty || name.trim().length > 48) {
      AppNotification.error(context.spaceText('Use 1–48 characters.', 'Gunakan 1–48 karakter.'));
      return;
    }
    await board.submit(context, 'section', {
      'kind': category ? 'category' : 'channel',
      'name': name.trim(),
      'categoryId': item?.categoryId ?? parent,
      if (item != null) 'sectionId': item.id,
    });
  }

  Future<void> _delete(_ChannelInfo item, bool category) async {
    final loc = AppLocalizations.of(context);
    if (!await AppDialog.confirm(
          context,
          title: '${loc.ncDelete} ${item.name}?',
          confirmLabel: loc.ncDelete,
          cancelLabel: loc.ncCancel,
          danger: true,
        ) ||
        !mounted)
      return;
    await board.submit(context, 'section', {
      'kind': category ? 'category' : 'channel',
      'sectionId': item.id,
      'remove': true,
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final manage = board.can('channels');
    final colors = context.appColors;
    return StreamBuilder<NovaSnapshot>(
      stream: widget.active ? _stream : null,
      builder: (context, snap) {
        if (snap.hasError) return NovaErrorState(error: snap.error!, onRetry: () => setState(() => _stream = _watch()));
        if (!snap.hasData) return const Center(child: AppLoading(size: 24));
        final data = snap.data!.data();
        final categories = _ChannelInfo.list(data, 'categories');
        final channels = _ChannelInfo.list(data, 'channels');
        final byParent = groupBy(channels, (item) => item.categoryId);
        final rows = <(_ChannelInfo, bool)>[
          for (final item in byParent[''] ?? const <_ChannelInfo>[]) (item, false),
          for (final category in categories) ...[
            (category, true),
            for (final item in byParent[category.id] ?? const <_ChannelInfo>[]) (item, false),
          ],
        ];
        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          itemCount: rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                children: [
                  if (manage)
                    Wrap(
                      spacing: AppSpacing.sm,
                      children: [
                        AppButton.text(
                          label: context.spaceText('New category', 'Kategori baru'),
                          icon: AppIcons.folderAdd,
                          onPressed: () => _edit(category: true),
                        ),
                        AppButton.text(
                          label: loc.ncCreateNewChannel,
                          icon: AppIcons.add01,
                          onPressed: () => _edit(category: false),
                        ),
                      ],
                    ),
                  if (channels.isEmpty)
                    Padding(
                      padding: AppSpacing.cardInsets,
                      child: Text(
                        context.spaceText('No channels yet.', 'Belum ada kanal.'),
                        style: colors.typography.bodySub,
                      ),
                    ),
                ],
              );
            }
            final (item, category) = rows[index - 1];
            return Material(
              key: ValueKey(item.id),
              color: category ? colors.background : colors.layer,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: category ? null : () => NChatRoutes.push<void>(context, _ChannelPage(board, item)),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Row(
                    children: [
                      const SizedBox(width: AppSpacing.md),
                      AppIcon(
                        category ? AppIcons.folder01 : AppIcons.messageMultiple01,
                        size: AppIconSize.sm,
                        color: colors.textSub,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          item.name,
                          style: category ? colors.typography.bodyStrong : colors.typography.body,
                        ),
                      ),
                      if (manage && category)
                        AppIconButton(
                          icon: AppIcons.add01,
                          tooltip: loc.ncCreateNewChannel,
                          onPressed: () => _edit(category: false, parent: item.id),
                        ),
                      if (manage)
                        NChatOverflowMenuButton(
                          size: 48,
                          entriesBuilder: () => [
                            NChatMenuEntry(
                              icon: AppIcons.edit02,
                              label: loc.msgEdit,
                              onTap: () => _edit(item: item, category: category),
                            ),
                            if (!category && categories.isNotEmpty)
                              NChatMenuEntry(
                                icon: AppIcons.folder01,
                                label: context.spaceText('Move to category', 'Pindah ke kategori'),
                                onTap: () => _move(item, categories),
                              ),
                            NChatMenuEntry(
                              icon: AppIcons.delete02,
                              label: loc.ncDelete,
                              destructive: true,
                              onTap: () => _delete(item, category),
                            ),
                          ],
                        )
                      else if (!category)
                        const Padding(padding: AppSpacing.cardInsets, child: AppIcon(AppIcons.arrowRight01)),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _move(_ChannelInfo item, List<_ChannelInfo> categories) async {
    final options = [
      _ChannelInfo('', context.spaceText('Uncategorized', 'Tanpa kategori'), ''),
      ...categories,
    ];
    final selected = await NChatRoutes.push<String>(
      context,
      Scaffold(
        body: Column(
          children: [
            NChatFloatingHeader(title: item.name, showAvatar: false),
            Expanded(
              child: SpaceBody(
                child: ListView.builder(
                  itemCount: options.length,
                  itemBuilder: (context, index) {
                    final option = options[index];
                    return ListTile(
                      title: Text(option.name),
                      selected: option.id == item.categoryId,
                      leading: AppIcon(
                        option.id == item.categoryId ? AppIcons.checkmarkCircle01 : AppIcons.circle,
                      ),
                      onTap: () => Navigator.pop(context, option.id),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || selected == item.categoryId) return;
    await board.submit(context, 'section', {
      'kind': 'channel',
      'sectionId': item.id,
      'name': item.name,
      'categoryId': selected,
    });
  }
}

class _ChannelPage extends StatelessWidget {
  const _ChannelPage(this.board, this.channel);
  final _Board board;
  final _ChannelInfo channel;

  @override
  Widget build(BuildContext context) => LiveSpace(
    initial: board.room,
    builder: (context, room) {
      final current = _Board(room);
      return Scaffold(
        body: Column(
          children: [
            NChatFloatingHeader(
              title: channel.name,
              subtitle: room.name,
              showAvatar: false,
              actions: [if (current.writable) _PublishMenu(current, channelId: channel.id)],
            ),
            Expanded(
              child: SpaceBody(
                child: _Feed(
                  board: current,
                  channel: channel.id,
                  active: TickerMode.valuesOf(context).enabled,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
