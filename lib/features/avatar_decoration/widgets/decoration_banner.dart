import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/models/cosmetic_item.dart';
import '../../cosmetics/animation/cosmetic_art.dart';
import '../models/decoration_product.dart';

class DecorationBanner extends StatelessWidget {
  const DecorationBanner({
    super.key,
    required this.collection,
    required this.expanded,
    required this.onTap,
    this.title,
    this.artwork,
  });
  final DecorationCollection collection;
  final String? title;
  final CosmeticItem? artwork;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = title ?? collection.title;
    final anime = collection == DecorationCollection.anime;
    final galaxy = collection == DecorationCollection.galaxy;
    final serif = collection == DecorationCollection.fantasy;
    final style = TextStyle(
      fontFamily: anime
          ? 'Poppins'
          : serif
          ? 'PlayfairDisplay'
          : 'Inter',
      fontSize: anime ? 35 : 30,
      height: 1.2,
      fontWeight: galaxy ? FontWeight.w400 : FontWeight.w800,
      letterSpacing: anime
          ? -.8
          : galaxy
          ? 9
          : 3,
      color: anime ? const Color(0xffff9cc4) : const Color(0xfffaf7ff),
      shadows: [
        if (galaxy || collection == DecorationCollection.neon)
          const Shadow(color: Color(0xffba99ff), blurRadius: 9),
        Shadow(
          color: const Color(0xff140e2e),
          offset: const Offset(0, 2),
          blurRadius: anime ? 0 : 5,
        ),
      ],
    );
    final text = label.toUpperCase();
    final id = Localizations.localeOf(context).languageCode == 'id';
    return LayoutBuilder(
      builder: (context, bounds) {
        final height = (bounds.maxWidth / 4.8).clamp(64.0, 132.0);
        return AppPressable(
          semanticsLabel:
              '$label, ${expanded ? (id ? 'Ringkas' : 'Collapse') : (id ? 'Lihat semua' : 'See all')}',
          onTap: onTap,
          pressedScale: .99,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: ExcludeSemantics(
            child: SizedBox(
              height: height,
              width: bounds.maxWidth,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (artwork == null)
                    Image.asset(
                      collection.artwork,
                      fit: BoxFit.cover,
                      alignment: const Alignment(.3, 0),
                    )
                  else
                    ColoredBox(
                      color: AppColors.dark.layerAlt,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: SizedBox(
                          width: bounds.maxWidth,
                          height: height,
                          child: CosmeticArt(item: artwork!, thumbnail: true),
                        ),
                      ),
                    ),
                  if (artwork != null)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xee100d20),
                            Color(0x9c100d20),
                            Color(0x00100d20),
                          ],
                        ),
                      ),
                    )
                  else if (!anime)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0x4d080518), Color(0x00080518)],
                          stops: [0, .76],
                        ),
                      ),
                    ),
                  Positioned(
                    left: bounds.maxWidth * .057,
                    width: bounds.maxWidth * .59,
                    top: 0,
                    bottom: 0,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.skewX(anime ? -.22 : 0),
                          child: Stack(
                            children: [
                              if (anime)
                                Text(
                                  text,
                                  textScaler: TextScaler.noScaling,
                                  style: style.copyWith(
                                    foreground: Paint()
                                      ..style = PaintingStyle.stroke
                                      ..strokeWidth = 3
                                      ..color = const Color(0xff241c42),
                                  ),
                                ),
                              Text(
                                text,
                                textScaler: TextScaler.noScaling,
                                style: style,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 16,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0x99060914),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: AnimatedRotation(
                            turns: expanded ? .25 : 0,
                            duration: AppAnimations.disabled(context)
                                ? Duration.zero
                                : AppAnimations.fast,
                            child: const AppIcon(
                              NovaIcons.chevronRight,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
