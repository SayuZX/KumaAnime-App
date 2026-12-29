import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';

class AppHelperText extends StatelessWidget {
  const AppHelperText(this.text, {super.key, this.linkLabel, this.onLink});

  final String text;
  final String? linkLabel;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final link = linkLabel;
    final spans = <InlineSpan>[TextSpan(text: text)];
    if (link != null && link.isNotEmpty) {
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onLink,
              child: Text(
                link,
                style: palette.typography.caption.copyWith(
                  color: palette.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.xs,
        0,
      ),
      child: Text.rich(
        TextSpan(children: spans),
        style: palette.typography.caption,
      ),
    );
  }
}
