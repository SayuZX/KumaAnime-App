import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/database/anilist/home_feed.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import '../controllers/settings.dart';
import 'appearance_config.dart';

class AnimeWallpaperPicker extends StatefulWidget {
  const AnimeWallpaperPicker({super.key});
  @override
  State<AnimeWallpaperPicker> createState() => _AnimePickerState();
}

class _AnimePickerState extends State<AnimeWallpaperPicker> {
  late Future<List<TrendingResult>> _data = HomeFeedRepository().trending();
  @override
  Widget build(BuildContext context) => FutureBuilder<List<TrendingResult>>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done)
        return const Center(child: AppLoading());
      final loc = AppLocalizations.of(context);
      final items = snapshot.data
          ?.where((item) => AppearanceConfig.validArt(item.cover))
          .toList();
      if (items == null || items.isEmpty) {
        return Center(
          child: TextButton.icon(
            icon: const AppIcon(AppIcons.refresh),
            label: Text(loc.naRetry),
            onPressed: () =>
                setState(() => _data = HomeFeedRepository().trending()),
          ),
        );
      }
      return GridView.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: NChatTokens.wallpaperThumbnail * 2,
          mainAxisSpacing: AppSpacing.sm,
          crossAxisSpacing: AppSpacing.sm,
          childAspectRatio: .7,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          final title =
              item.title['romaji'] ??
              item.title['english'] ??
              item.title['native'] ??
              loc.naAnime;
          return Semantics(
            button: true,
            label: title,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CachedNetworkImage(
                    imageUrl: item.cover,
                    fit: BoxFit.cover,
                    memCacheHeight: NChatTokens.wallpaperThumbnailPixels,
                    maxHeightDiskCache: NChatTokens.wallpaperThumbnailPixels,
                    fadeInDuration: NChatTokens.fast,
                    errorWidget: (_, _, _) =>
                        const Center(child: AppIcon(AppIcons.imageNotFound01)),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => Navigator.pop(context, item.cover),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class WallpaperRecipients extends StatefulWidget {
  const WallpaperRecipients({super.key});
  @override
  State<WallpaperRecipients> createState() => _RecipientsState();
}

class _RecipientsState extends State<WallpaperRecipients> {
  final _selected = <String>{};
  final _service = ChatService.instance;
  late final _owner = _service.uid;
  late Stream<List<Conversation>> _stream = _labels();
  final _names = <String, String>{};

  Stream<List<Conversation>> _labels() {
    final owner = _owner;
    if (owner == null) return Stream.value(const []);
    return _service.watchConversations().asyncMap((rooms) async {
      if (!mounted || owner != _service.uid) return const <Conversation>[];
      final missing = {
        for (final room in rooms)
          if (room.name.isEmpty && room.kind == 'direct')
            room.otherParticipant(owner),
      }.difference(_names.keys.toSet());
      if (missing.isNotEmpty) {
        final cards = await _service.peerCards(missing);
        if (!mounted || owner != _service.uid) return const <Conversation>[];
        for (final id in missing) {
          final name = cards[id]?['nickname'] ?? '';
          _names[id] = name.isEmpty ? id : name;
        }
      }
      return rooms;
    });
  }

  String _query = '';

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return StreamBuilder<List<Conversation>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.error case final error?) {
          return NovaErrorState(
            error: error,
            fallback: loc.naLoadError,
            onRetry: () => setState(() => _stream = _labels()),
          );
        }
        if (!snapshot.hasData) return const Center(child: AppLoading());
        final rooms = snapshot.data!;
        if (_owner == null || _owner != _service.uid || rooms.isEmpty)
          return Center(child: Text(loc.naEmpty));
        final entries = <(String, String)>[];
        for (final room in rooms) {
          final nickname = NChatSettings.instance.text(
            'nickname',
            room: room.id,
          );
          final name = nickname.isNotEmpty ? nickname : room.name;
          final title = name.isEmpty
              ? _names[room.otherParticipant(_owner)] ?? room.id
              : name;
          if (title.toLowerCase().contains(_query))
            entries.add((room.id, title));
        }
        final valid = rooms.map((e) => e.id).where(_selected.contains).toSet();
        return Column(
          children: [
            TextField(
              decoration: InputDecoration(labelText: loc.naSearch),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
            Expanded(
              child: entries.isEmpty
                  ? Center(child: Text(loc.naEmpty))
                  : ListView.builder(
                      itemCount: entries.length,
                      itemBuilder: (_, index) {
                        final (id, name) = entries[index];
                        return CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(name),
                          value: _selected.contains(id),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _selected.add(id);
                            } else {
                              _selected.remove(id);
                            }
                          }),
                        );
                      },
                    ),
            ),
            FilledButton(
              onPressed: valid.isEmpty
                  ? null
                  : () => Navigator.pop(context, valid),
              child: Text(loc.naApplyCount(valid.length)),
            ),
          ],
        );
      },
    );
  }
}
