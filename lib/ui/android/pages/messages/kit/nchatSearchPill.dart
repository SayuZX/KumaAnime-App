import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

class NChatSearchPill extends StatelessWidget {
  const NChatSearchPill({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
    this.compact = false,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool compact;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 0 : AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: AppSearchField(
              controller: controller,
              focusNode: focusNode,
              hint: hint,
              onChanged: onChanged,
              debounce: Duration.zero,
              compact: true,
              margin: EdgeInsets.zero,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.xs),
            trailing!,
          ],
        ],
      ),
    );
  }
}
