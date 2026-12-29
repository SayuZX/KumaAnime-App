import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:material_ui/material_ui.dart';

class NChatReplyPreview extends StatelessWidget {
  const NChatReplyPreview({
    super.key,
    required this.author,
    required this.preview,
    required this.mine,
    this.onTap,
  });
  final String author;
  final String preview;
  final bool mine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = NChatLook.of(context);
    final bubble = look.bubble(mine);
    final style = AppTypography.bodySub.copyWith(
      color: bubble.text,
      height: 1.25,
      fontFamily: look.fontFamily ?? NChatFontScope.fontFamily,
      fontFamilyFallback: AppTokens.emojiFallback,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Material(
        color: bubble.reply.withValues(alpha: .075),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: onTap == null
                ? null
                : const BoxConstraints(minHeight: AppSpacing.touchTarget),
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: bubble.reply, width: 3),
              ),
            ),
            padding: const EdgeInsetsDirectional.fromSTEB(7, 5, 8, 5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (author.isNotEmpty)
                  Text(
                    author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.copyWith(
                      fontWeight: FontWeight.w600,
                      color: bubble.reply,
                    ),
                  ),
                if (preview.isNotEmpty)
                  Text(
                    preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
