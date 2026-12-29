import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/request_input.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

export '../request_input.dart' show RequestInput;

class RequestField extends StatelessWidget {
  const RequestField({
    super.key,
    required this.field,
    required this.controller,
    required this.category,
    this.onChanged,
    this.onSearch,
    this.focusNode,
  });

  final RequestInput field;
  final TextEditingController controller;
  final RequestCategory category;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSearch;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final label = field.label(category, loc);
    final search = field == RequestInput.title;
    final url = field == RequestInput.poster;
    final long = field.multiline;
    return AppFieldLabel(
      label: label,
      child: Semantics(
        label: label,
        child: TextFormField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: field.numeric
              ? TextInputType.number
              : long
              ? TextInputType.multiline
              : url
              ? TextInputType.url
              : TextInputType.text,
          textInputAction: search
              ? TextInputAction.search
              : long
              ? TextInputAction.newline
              : TextInputAction.next,
          autocorrect: !url && !search,
          minLines: long ? 2 : 1,
          maxLines: long ? (field == RequestInput.synopsis ? 6 : 4) : 1,
          maxLength: field.numeric ? null : field.limit,
          onChanged: onChanged,
          onFieldSubmitted: onSearch == null ? null : (_) => onSearch!(),
          validator: (value) => field.validate(value ?? '', category, loc),
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          style: colors.typography.body,
          cursorColor: colors.accent,
          decoration: InputDecoration(
            filled: true,
            fillColor: colors.layer,
            hintText: field.hint(category, loc),
            hintMaxLines: long ? 3 : 1,
            errorMaxLines: 4,
            helperText: field == RequestInput.reason ? loc.reqErrReason : null,
            helperMaxLines: 3,
            helperStyle: colors.typography.caption,
            counterText: long ? null : '',
            counterStyle: colors.typography.caption,
            prefixIcon: search
                ? AppIcon(AppIcons.search01, color: colors.textSub)
                : null,
            suffixIcon: !search
                ? null
                : ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (_, value, _) => value.text.isEmpty
                        ? const SizedBox.shrink()
                        : AppIconButton(
                            icon: AppIcons.cancelCircle,
                            tooltip: MaterialLocalizations.of(context)
                                .clearButtonTooltip,
                            color: colors.textSub,
                            onPressed: () {
                              controller.clear();
                              onChanged?.call('');
                              focusNode?.requestFocus();
                            },
                          ),
                  ),
          ),
        ),
      ),
    );
  }
}

class RequestOptions<T> extends StatelessWidget {
  const RequestOptions({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.onChanged,
  });

  final String label;
  final Iterable<T> options;
  final T value;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => AppFieldLabel(
    label: label,
    child: RequestOptionChips<T>(
      options: options,
      value: value,
      labelOf: labelOf,
      onChanged: onChanged,
    ),
  );
}

class RequestOptionChips<T> extends StatelessWidget {
  const RequestOptionChips({
    super.key,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.onChanged,
    this.enabled = true,
    this.selectedColorOf,
  });

  final Iterable<T> options;
  final T value;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final Color? Function(T)? selectedColorOf;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      for (final option in options)
        FluentChip(
          label: labelOf(option),
          selected: option == value,
          selectedColor: selectedColorOf?.call(option),
          enabled: enabled,
          onTap: () => onChanged(option),
        ),
    ],
  );
}

class RequestFieldPair extends StatelessWidget {
  const RequestFieldPair({
    super.key,
    required this.first,
    required this.second,
  });
  final Widget first, second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < MediaQuery.textScalerOf(context).scale(330)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            const SizedBox(height: AppSpacing.md),
            second,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: first),
          const SizedBox(width: AppSpacing.md),
          Expanded(flex: 2, child: second),
        ],
      );
    },
  );
}
