import 'dart:io';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/cards/animeCardExtended.dart';
import 'package:kumaanime/ui/models/widgets/cards/animeCard.dart';
import 'package:material_ui/material_ui.dart';

class Cards {
  static Widget characterCard(String name, String role, String imageUrl) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
          child:
              FluentPoster(url: imageUrl, width: 132, radius: AppRadius.md)),
      const SizedBox(height: AppSpacing.sm),
      Text(name,
          style: AppTypography.bodyStrong,
          maxLines: 2,
          overflow: TextOverflow.ellipsis),
      Text(role,
          style: AppTypography.caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis),
    ]);
  }

  static AnimeCard animeCard(
    int id,
    String title,
    String imageUrl, {
    bool ongoing = false,
    bool shouldNavigate = true,
    bool isAnime = true,
    String? subText = null,
    String? badge,
    IconData? subIcon = null,
    double? rating = null,
    bool? isMobile,
    void Function()? afterNavigation,
  }) {
    return AnimeCard(
      // context: context,
      id: id,
      title: title,
      imageUrl: imageUrl,
      afterNavigation: afterNavigation,
      ongoing: ongoing,
      shouldNavigate: shouldNavigate,
      isAnime: isAnime,
      subText: subText,
      badge: badge,
      subIcon: subIcon,
      rating: rating,
      isMobile: isMobile ?? Platform.isAndroid,
    );
  }

  static AnimeCardExtended animeCardExtended(
    int id,
    String title,
    String imageUrl,
    double rating, {
    bool ongoing = false,
    bool shouldNavigate = true,
    bool isAnime = true,
    void Function()? afterNavigation,
    int? watchedEpisodeCount,
    int? totalEpisodes,
    String? bannerImageUrl,
  }) =>
      AnimeCardExtended(
        id: id,
        title: title,
        imageUrl: imageUrl,
        rating: rating,
        afterNavigation: afterNavigation,
        bannerImageUrl: bannerImageUrl,
        isAnime: isAnime,
        shouldNavigate: shouldNavigate,
        totalEpisodes: totalEpisodes,
        watchedEpisodeCount: watchedEpisodeCount,
      );
}
