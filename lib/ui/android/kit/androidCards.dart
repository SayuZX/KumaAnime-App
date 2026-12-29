import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/database/handler/syncHandler.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/pages/info.dart';

String pickTitle(Map<String, String?> titles) {
  final normal = titles['english'] ?? titles['romaji'] ?? titles['title'] ?? titles['native'] ?? '';
  if (currentUserSettings?.nativeTitle ?? false) return titles['native'] ?? normal;
  return normal;
}

double get androidCardScale => catalogScale;

class AndroidPosterCard extends StatelessWidget {
  final int id;
  final String title;
  final String cover;
  final double? rating;
  final String? badgeText;
  final String? subText;
  final int? watched;
  final int? total;
  final bool isAnime;
  final double width;
  final VoidCallback? onTap;
  final VoidCallback? afterNavigation;

  const AndroidPosterCard({
    super.key,
    required this.id,
    required this.title,
    required this.cover,
    this.rating,
    this.badgeText,
    this.subText,
    this.watched,
    this.total,
    this.isAnime = true,
    this.width = 118,
    this.onTap,
    this.afterNavigation,
  });

  void _open(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (onTap != null) return onTap!();
    if (!isAnime) {
      AppNotification.warning(loc.animeCardMangaNotSupported);
      return;
    }
    AndroidRoutes.push(context, Info(id: id)).then((_) => afterNavigation?.call());
  }

  void _longPress(BuildContext context) {
    if (!isAnime) return;
    final loc = AppLocalizations.of(context);
    AppBottomSheet.show(
      context,
      title: title,
      child: Column(
        children: [
          AppSheetOption(
            icon: AppIcons.playCircle,
            label: loc.animeCardAddToWatching,
            selected: false,
            onTap: () {
              Navigator.pop(context);
              SyncHandler()
                  .mutateAnimeList(id: id, status: MediaStatus.CURRENT)
                  .then(
                    (_) => AppNotification.success(loc.animeCardAddedToWatching),
                  );
            },
          ),
          AppSheetOption(
            icon: AppIcons.calendar03,
            label: loc.animeCardAddToPlanned,
            selected: false,
            onTap: () {
              Navigator.pop(context);
              SyncHandler()
                  .mutateAnimeList(id: id, status: MediaStatus.PLANNING)
                  .then(
                    (_) => AppNotification.success(loc.animeCardAddedToPlanned),
                  );
            },
          ),
          AppSheetOption(
            icon: AppIcons.checkmarkCircle02,
            label: loc.animeCardAddToCompleted,
            selected: false,
            onTap: () {
              Navigator.pop(context);
              SyncHandler()
                  .mutateAnimeList(id: id, status: MediaStatus.COMPLETED)
                  .then(
                    (_) => AppNotification.success(loc.animeCardAddedToCompleted),
                  );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = watched != null && total != null && total! > 0
        ? (watched! / total!).clamp(0.0, 1.0)
        : null;
    return SizedBox(
      width: width * androidCardScale,
      child: AppContentCard(
        title: title,
        artwork: LayoutBuilder(builder: (context, box) => FluentPoster(
          url: cover, width: box.maxWidth, radius: 0,
        )),
        rating: rating != null && rating! > 0 ? rating!.toStringAsFixed(1) : null,
        badge: badgeText,
        metadata: subText,
        reserveMetadata: false,
        progress: progress,
        onTap: () => _open(context),
        onLongPress: isAnime ? () => _longPress(context) : null,
      ),
    );
  }
}

class AndroidCharacterCard extends StatelessWidget {
  final String name;
  final String role;
  final String image;
  final VoidCallback? onTap;

  const AndroidCharacterCard({super.key, required this.name, required this.role, required this.image, this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 110,
      child: AppContentCard(
        title: name,
        artwork: FluentPoster(url: image, width: 110, radius: 0),
        metadata: role,
        onTap: onTap,
      ),
    );
  }
}

class AndroidHorizontalList extends StatelessWidget {
  final int itemCount;
  final Widget Function(BuildContext, int) itemBuilder;
  final double height;
  final EdgeInsetsGeometry padding;

  const AndroidHorizontalList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.height,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        physics: const BouncingScrollPhysics(),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: itemBuilder,
      ),
    );
  }
}
