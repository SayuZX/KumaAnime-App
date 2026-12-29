import 'dart:math' as math;

import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/widgets/nova_avatar_decoration.dart';

class DecorationPreview extends StatelessWidget {
  const DecorationPreview({
    super.key,
    required this.decorationId,
    this.imageUrl,
    this.name,
    this.animated = true,
    this.preview = true,
    this.maxWidth = 400,
  });

  final String decorationId;
  final String? imageUrl;
  final String? name;
  final bool animated;
  final bool preview;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final id = Localizations.localeOf(context).languageCode == 'id';
    final panel = BoxDecoration(
      color: colors.layer,
      borderRadius: BorderRadius.circular(AppRadius.sm),
    );
    return Semantics(
      image: true,
      label: id
          ? 'Pratinjau avatar dalam beberapa ukuran dan dengan status online'
          : 'Avatar preview at different sizes and with online status',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final width = math.min(maxWidth, bounds.maxWidth);
          final side = width * .76;
          final avatar = imageUrl ?? SocialService.instance.avatar;
          final nickname = name ?? SocialService.instance.nickname;
          Widget sample(double size, {bool online = false, bool chat = false}) {
            return NovaAvatarDecoration(
              imageUrl: avatar,
              name: nickname,
              decorationId: decorationId,
              size: size,
              animated: animated,
              preview: preview,
              onProfile: !chat,
              inChat: chat,
              showPresence: online,
              isOnline: online,
            );
          }

          return Center(
            child: SizedBox(
              width: width,
              height: side,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: side,
                    height: side,
                    decoration: panel,
                    alignment: Alignment.center,
                    child: sample(side * .68),
                  ),
                  Container(
                    width: width * .20,
                    decoration: panel,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        sample(side * .22),
                        sample(side * .178, chat: true),
                        sample(side * .22, online: true),
                        sample(side * .178, online: true, chat: true),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
