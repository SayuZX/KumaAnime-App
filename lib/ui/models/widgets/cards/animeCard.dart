import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/database/handler/syncHandler.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/ContextMenu.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';

class AnimeCard extends StatelessWidget {
  final int id;
  final String title;
  final String imageUrl;
  final bool ongoing;
  final bool shouldNavigate;
  final bool isAnime;
  final bool isMobile;
  final String? subText;
  final String? badge;
  final IconData? subIcon;
  final double? rating;
  final void Function()? afterNavigation;

  const AnimeCard({
    super.key,
    required this.id,
    required this.title,
    required this.afterNavigation,
    required this.imageUrl,
    this.isAnime = true,
    this.ongoing = false,
    this.rating = null,
    this.shouldNavigate = true,
    this.subText,
    this.badge,
    this.subIcon = null,
    this.isMobile = true,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    void open() {
      if (!isAnime) return AppNotification.warning(loc.animeCardMangaNotSupported);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => Info(id: id)))
          .then((_) => afterNavigation?.call());
    }

    return SizedBox(
      width: (isMobile ? 132 : 164) * catalogScale,
      child: ContextMenu(
        menuItems: [
          FluentMenuEntry(
            icon: Icons.movie_outlined,
            label: loc.animeCardAddToWatching,
            onTap: () {
              SyncHandler()
                  .mutateAnimeList(id: id, status: MediaStatus.CURRENT)
                  .then((_) => AppNotification.success(loc.animeCardAddedToWatching));
            },
          ),
          FluentMenuEntry(
            icon: Icons.calendar_today_outlined,
            label: loc.animeCardAddToPlanned,
            onTap: () {
              SyncHandler()
                  .mutateAnimeList(id: id, status: MediaStatus.PLANNING)
                  .then((_) => AppNotification.success(loc.animeCardAddedToPlanned));
            },
          ),
          FluentMenuEntry(
            icon: Icons.done,
            label: loc.animeCardAddToCompleted,
            onTap: () {
              SyncHandler()
                  .mutateAnimeList(id: id, status: MediaStatus.COMPLETED)
                  .then((_) => AppNotification.success(loc.animeCardAddedToCompleted));
            },
          ),
        ],
        child: AppContentCard(
          title: title,
          artwork: LayoutBuilder(builder: (context, box) => FluentPoster(
            url: imageUrl, width: box.maxWidth, radius: 0,
          )),
          rating: rating != null && rating! > 0 ? rating!.toStringAsFixed(1) : null,
          badge: badge ?? (ongoing ? loc.subIndoOngoing : null),
          metadata: subText,
          metaIcon: subIcon,
          reserveMetadata: false,
          onTap: shouldNavigate || !isAnime ? open : null,
        ),
      ),
    );
  }
}
