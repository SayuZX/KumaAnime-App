import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart' show pickTitle;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';

class ScrollingList {
  static SizedBox character(BuildContext context, int splitWidth,
      ScrollController controller, List<Map<String, dynamic>> list) {
    return _rail(context, AppLocalizations.of(context).slCharacters, controller, list.length,
        (context, index) {
      final item = list[index];
      return SizedBox(width: 132, child: Cards.characterCard(
          item['name'] ?? '', item['role'] ?? '', item['image'] ?? ''));
    });
  }

  static SizedBox animeCards(BuildContext context, int splitWidth,
      ScrollController controller, String title, List<DatabaseRelatedRecommendation> list) {
    return _rail(context, title, controller, list.length, (context, index) {
      final item = list[index];
      return Cards.animeCard(item.id, pickTitle(item.title), item.cover,
          isAnime: item.type.toLowerCase() == 'anime', isMobile: !Platform.isWindows,
          rating: item.rating, subText: item.relationType);
    });
  }

  static SizedBox _rail(BuildContext context, String title, ScrollController controller,
      int count, IndexedWidgetBuilder builder) {
    return SizedBox(
      width: double.infinity,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text(title, style: AppTypography.subtitle)),
          scrollButtons(controller),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 210 + MediaQuery.textScalerOf(context).scale(64),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            controller: controller,
            itemCount: count,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: builder,
          ),
        ),
      ]),
    );
  }

  static Row scrollButtons(ScrollController controller) {
    return Row(children: [
      for (final direction in const [-1, 1])
        Builder(builder: (context) {
          final loc = AppLocalizations.of(context);
          return IconButton(
            tooltip: direction < 0 ? loc.wsPreviousPage : loc.wsNextPage,
            icon: Icon(direction < 0 ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                color: AppTokens.text),
            onPressed: () {
              final position = controller.position;
              final target = (position.pixels + direction * position.viewportDimension * .8)
                  .clamp(position.minScrollExtent, position.maxScrollExtent);
              if (AppAnimations.normal == Duration.zero || MediaQuery.disableAnimationsOf(context)) {
                controller.jumpTo(target);
              } else {
                controller.animateTo(target, duration: AppAnimations.normal, curve: AppAnimations.curve);
              }
            },
          );
        }),
    ]);
  }
}
