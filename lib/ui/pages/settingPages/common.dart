import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/backButton.dart';
import 'package:material_ui/material_ui.dart';

Widget topRow(BuildContext context, String title) {
  return Row(
    children: [
      const KumaBackButton(),
      const SizedBox(width: AppSpacing.md),
      Expanded(child: Text(title, style: AppTypography.title)),
    ],
  );
}

Widget settingPagesTitleHeader(BuildContext context, String title) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    child: Semantics(header: true, child: topRow(context, title)),
  );
}

TextStyle textStyle() => AppTypography.title;

EdgeInsets pagePadding(BuildContext context, {bool bottom = false}) {
  final paddingQuery = MediaQuery.of(context).padding;
  return EdgeInsets.only(
    top: paddingQuery.top + 10,
    left: paddingQuery.left,
    right: paddingQuery.right,
    bottom: bottom ? paddingQuery.bottom : 0,
  );
}

Widget resetCategoryButton(
  BuildContext context,
  String label,
  VoidCallback onReset,
) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    child: AppButton.secondary(
      label: label,
      icon: AppIcons.refresh,
      expand: true,
      onPressed: onReset,
    ),
  );
}

Widget buildFluentSettingsBody({required Widget child}) {
  return Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: child,
    ),
  );
}
