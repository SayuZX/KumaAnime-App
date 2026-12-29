import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

class SettingsDetail extends StatelessWidget {
  const SettingsDetail({
    super.key,
    required this.title,
    required this.children,
    this.embedded = false,
  });

  final String title;
  final List<Widget> children;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final list = SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 752),
          child: ListView.builder(
            primary: !embedded,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
            itemCount: children.length,
            itemBuilder: (_, index) => children[index],
          ),
        ),
      ),
    );
    if (embedded) return list;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: title),
      body: list,
    );
  }
}
