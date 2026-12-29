import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/spacing/nova_spacing.dart';

class AppFieldLabel extends StatelessWidget {
  const AppFieldLabel({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: context.appColors.typography.bodyStrong),
      const SizedBox(height: AppSpacing.sm),
      child,
    ],
  );
}

class AppDropdown<T extends Object> extends StatelessWidget {
  const AppDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return AppFieldLabel(
      label: label,
      child: DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        dropdownColor: palette.sheet,
        style: Theme.of(context).textTheme.bodyLarge,
        decoration: const InputDecoration(filled: true),
        items: [
          for (final option in options)
            DropdownMenuItem(
              value: option,
              child: Text(
                labelOf(option),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (next) {
          if (next != null) onChanged(next);
        },
      ),
    );
  }
}
