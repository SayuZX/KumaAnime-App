import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/ui.dart';

class AnimeCardSkeleton extends StatelessWidget {
  final bool isMobile;

  const AnimeCardSkeleton({super.key, this.isMobile = true});

  @override
  Widget build(BuildContext context) {
    final scale =
        (currentUserSettings?.cardScale ?? 1.0).clamp(0.85, 1.15).toDouble();
    final width =
        (Platform.isWindows || Platform.isLinux ? 140.0 : 110.0) * scale;
    final height =
        (Platform.isWindows || Platform.isLinux ? 175.0 : 155.0) * scale;
    return Container(
      width: isMobile ? width : width + 5,
      margin: const EdgeInsets.only(left: 5, right: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            fit: FlexFit.loose,
            child: ShimmerBox(
              width: width,
              height: height,
              radius: isMobile ? 20 : 10,
              margin: EdgeInsets.only(bottom: 10, top: isMobile ? 0 : 5),
            ),
          ),
          const ShimmerBox(width: 90, height: 12, radius: 4, alpha: 0.35),
          const SizedBox(height: 6),
          const ShimmerBox(width: 60, height: 10, radius: 4, alpha: 0.25),
        ],
      ),
    );
  }
}

class AnimeCardExtendedSkeleton extends StatelessWidget {
  final double? customWidth;

  const AnimeCardExtendedSkeleton({super.key, this.customWidth});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: customWidth ?? 305,
      height: 150,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: context.appColors.layer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ShimmerBox(width: 100, height: 130, radius: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 15, top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ShimmerBox(height: 14, radius: 4, alpha: 0.4),
                  const SizedBox(height: 8),
                  const ShimmerBox(
                      width: 110, height: 14, radius: 4, alpha: 0.3),
                  const Spacer(),
                  Row(
                    children: const [
                      ShimmerBox(width: 52, height: 26, radius: 10, alpha: 0.4),
                      SizedBox(width: 13),
                      ShimmerBox(width: 60, height: 14, radius: 4, alpha: 0.25),
                    ],
                  ),
                  const SizedBox(height: 15),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AnimeCardRowSkeleton extends StatelessWidget {
  final double height;
  final bool extended;
  final int itemCount;

  const AnimeCardRowSkeleton({
    super.key,
    this.height = 160,
    this.extended = true,
    this.itemCount = 6,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: KumaShimmer(
        child: ListView.builder(
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          scrollDirection: Axis.horizontal,
          itemCount: itemCount,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.all(8.0),
            child: extended
                ? const AnimeCardExtendedSkeleton()
                : AnimeCardSkeleton(
                    isMobile: !(Platform.isWindows || Platform.isLinux)),
          ),
        ),
      ),
    );
  }
}

class AnimeGridSkeleton extends StatelessWidget {
  final int itemCount;
  final bool scrollable;
  final bool withShimmer;
  final EdgeInsetsGeometry padding;

  const AnimeGridSkeleton({
    super.key,
    this.itemCount = 12,
    this.scrollable = true,
    this.withShimmer = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
  });

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      enabled: withShimmer,
      child: GridView.builder(
        shrinkWrap: !scrollable,
        physics: scrollable
            ? const AlwaysScrollableScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        padding: padding,
        gridDelegate: CatalogGrid(context),
        itemCount: itemCount,
        itemBuilder: (context, index) => const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: ShimmerBox(radius: 12)),
              SizedBox(height: 8),
              FractionallySizedBox(
                  widthFactor: .85, child: ShimmerBox(height: 14, radius: 4)),
              SizedBox(height: 6),
              FractionallySizedBox(
                  widthFactor: .55, child: ShimmerBox(height: 12, radius: 4)),
              SizedBox(height: 18),
            ]),
      ),
    );
  }
}

class HeroBannerSkeleton extends StatelessWidget {
  const HeroBannerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return KumaShimmer(
      child: Container(
        height: 300,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: palette.layer,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 24,
              right: 24,
              bottom: 36,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ShimmerBox(
                      width: 88, height: 22, radius: 8, alpha: 0.4),
                  const SizedBox(height: 12),
                  const ShimmerBox(
                      width: 260, height: 32, radius: 8, alpha: 0.45),
                  const SizedBox(height: 8),
                  const ShimmerBox(
                      width: 160, height: 13, radius: 4, alpha: 0.3),
                  const SizedBox(height: 16),
                  Row(
                    children: const [
                      ShimmerBox(
                          width: 150, height: 44, radius: 12, alpha: 0.45),
                      SizedBox(width: 12),
                      ShimmerCircle(size: 44, alpha: 0.4),
                    ],
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: 16,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  5,
                  (index) => Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: index == 0 ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: palette.layer,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EpisodeGridSkeleton extends StatelessWidget {
  final int itemCount;

  const EpisodeGridSkeleton({super.key, this.itemCount = 8});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: GridView.builder(
        padding: const EdgeInsets.all(16),
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 330,
          mainAxisExtent: 130,
          mainAxisSpacing: 12,
          crossAxisSpacing: 8,
        ),
        itemCount: itemCount,
        itemBuilder: (context, index) => Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.appColors.layer,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            children: [
              const ShimmerBox(width: 150, height: 110, radius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    ShimmerBox(height: 14, radius: 4, alpha: 0.4),
                    SizedBox(height: 8),
                    ShimmerBox(width: 70, height: 12, radius: 4, alpha: 0.3),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EpisodeChipsSkeleton extends StatelessWidget {
  final int itemCount;

  const EpisodeChipsSkeleton({super.key, this.itemCount = 12});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: List.generate(
            itemCount,
            (index) => const ShimmerBox(
                width: 52, height: 42, radius: 10, alpha: 0.45),
          ),
        ),
      ),
    );
  }
}

class ConversationListSkeleton extends StatelessWidget {
  final int itemCount;

  const ConversationListSkeleton({super.key, this.itemCount = 7});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: itemCount,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            children: [
              const ShimmerCircle(size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    ShimmerBox(width: 130, height: 14, radius: 4, alpha: 0.4),
                    SizedBox(height: 6),
                    ShimmerBox(height: 12, radius: 4, alpha: 0.25),
                  ],
                ),
              ),
              const SizedBox(width: 24),
              const ShimmerBox(width: 34, height: 10, radius: 4, alpha: 0.2),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatMessagesSkeleton extends StatelessWidget {
  final int itemCount;

  const ChatMessagesSkeleton({super.key, this.itemCount = 8});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: ListView.builder(
        reverse: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          final isMine = index % 3 == 0;
          final width = 120.0 + (index % 4) * 40;
          return Align(
            alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
            child: ShimmerBox(
              width: width,
              height: 40,
              radius: 16,
              alpha: 0.4,
              margin: const EdgeInsets.symmetric(vertical: 5),
            ),
          );
        },
      ),
    );
  }
}

class ProfileCardSkeleton extends StatelessWidget {
  const ProfileCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final isDark = palette.isDark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.layer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        children: [
          const ShimmerCircle(size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                ShimmerBox(width: 140, height: 16, radius: 4, alpha: 0.4),
                SizedBox(height: 8),
                ShimmerBox(height: 12, radius: 4, alpha: 0.25),
              ],
            ),
          ),
          const SizedBox(width: 20),
          const ShimmerCircle(size: 32, alpha: 0.3),
        ],
      ),
    );
  }
}

class RankTileSkeleton extends StatelessWidget {
  const RankTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final isDark = palette.isDark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.layer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ShimmerCircle(size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    ShimmerBox(width: 120, height: 16, radius: 4, alpha: 0.4),
                    SizedBox(height: 6),
                    ShimmerBox(width: 90, height: 11, radius: 4, alpha: 0.25),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const ShimmerBox(height: 8, radius: 6, alpha: 0.35),
          const SizedBox(height: 8),
          const ShimmerBox(width: 150, height: 11, radius: 4, alpha: 0.25),
        ],
      ),
    );
  }
}

class AccountPageSkeleton extends StatelessWidget {
  const AccountPageSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            ShimmerBox(
                width: 130,
                height: 11,
                radius: 4,
                alpha: 0.3,
                margin: EdgeInsets.only(left: 6, bottom: 8)),
            ProfileCardSkeleton(),
            SizedBox(height: 24),
            ShimmerBox(
                width: 90,
                height: 11,
                radius: 4,
                alpha: 0.3,
                margin: EdgeInsets.only(left: 6, bottom: 8)),
            RankTileSkeleton(),
            SizedBox(height: 14),
            RankTileSkeleton(),
          ],
        ),
      ),
    );
  }
}

class InfoPageMobileSkeleton extends StatelessWidget {
  const InfoPageMobileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return KumaShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShimmerBox(width: width, height: 300, radius: 0, alpha: 0.4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  const ShimmerBox(
                      width: 240, height: 24, radius: 6, alpha: 0.45),
                  const SizedBox(height: 8),
                  const ShimmerBox(
                      width: 150, height: 14, radius: 4, alpha: 0.3),
                  const SizedBox(height: 20),
                  Row(
                    children: const [
                      ShimmerBox(
                          width: 110, height: 40, radius: 12, alpha: 0.4),
                      SizedBox(width: 12),
                      ShimmerBox(
                          width: 110, height: 40, radius: 12, alpha: 0.4),
                      SizedBox(width: 12),
                      ShimmerCircle(size: 40, alpha: 0.4),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const ShimmerBox(height: 12, radius: 4, alpha: 0.3),
                  const SizedBox(height: 8),
                  const ShimmerBox(height: 12, radius: 4, alpha: 0.25),
                  const SizedBox(height: 8),
                  const ShimmerBox(
                      width: 200, height: 12, radius: 4, alpha: 0.2),
                  const SizedBox(height: 30),
                  const ShimmerBox(
                      width: 120, height: 18, radius: 4, alpha: 0.35),
                  const SizedBox(height: 16),
                  const EpisodeChipsSkeleton(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InfoPageDesktopSkeleton extends StatelessWidget {
  const InfoPageDesktopSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          children: [
            Container(
              height: 270,
              margin: EdgeInsets.all(15)
                  .copyWith(top: 15 + MediaQuery.paddingOf(context).top),
              decoration: BoxDecoration(
                color: context.appColors.layer,
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ShimmerBox(width: 200, height: 280, radius: 16),
                  const SizedBox(width: 30),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        SizedBox(height: 10),
                        ShimmerBox(
                            width: 320, height: 28, radius: 6, alpha: 0.45),
                        SizedBox(height: 12),
                        ShimmerBox(
                            width: 180, height: 14, radius: 4, alpha: 0.3),
                        SizedBox(height: 24),
                        ShimmerBox(height: 12, radius: 4, alpha: 0.3),
                        SizedBox(height: 8),
                        ShimmerBox(height: 12, radius: 4, alpha: 0.25),
                        SizedBox(height: 8),
                        ShimmerBox(
                            width: 260, height: 12, radius: 4, alpha: 0.2),
                      ],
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
}

class StatsPageSkeleton extends StatelessWidget {
  const StatsPageSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 30),
        child: Column(
          children: [
            Row(
              children: [
                const ShimmerCircle(size: 80),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      ShimmerBox(
                          width: 160, height: 20, radius: 6, alpha: 0.45),
                      SizedBox(height: 10),
                      ShimmerBox(width: 110, height: 13, radius: 4, alpha: 0.3),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 35),
            ...List.generate(
              6,
              (index) => const ShimmerBox(
                height: 48,
                radius: 12,
                alpha: 0.35,
                margin: EdgeInsets.only(bottom: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SearchResultsSkeleton extends StatelessWidget {
  final bool verticalCards;

  const SearchResultsSkeleton({super.key, this.verticalCards = false});

  @override
  Widget build(BuildContext context) {
    if (!verticalCards) {
      return AnimeGridSkeleton(scrollable: false);
    }
    return KumaShimmer(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          children: List.generate(
            5,
            (index) => const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: AnimeCardExtendedSkeleton(customWidth: double.infinity),
            ),
          ),
        ),
      ),
    );
  }
}
