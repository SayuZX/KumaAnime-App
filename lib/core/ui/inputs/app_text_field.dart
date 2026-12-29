import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/inputs/app_form_field.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/buttons/app_icon_button.dart';

class AppTextField extends StatefulWidget {
  final TextEditingController? controller;
  final String? label;
  final String hint;
  final Object? prefixIcon;
  final bool obscure;
  final Iterable<String>? autofillHints;
  final bool enabled;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final String? errorText;
  final int maxLines;
  final int? maxLength;
  final EdgeInsetsGeometry margin;

  const AppTextField({
    super.key,
    this.controller,
    this.label,
    required this.hint,
    this.prefixIcon,
    this.obscure = false,
    this.autofillHints,
    this.enabled = true,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.errorText,
    this.maxLines = 1,
    this.maxLength,
    this.margin = EdgeInsets.zero,
  });

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final field = TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      obscureText: widget.obscure && _hidden,
      autofillHints: widget.autofillHints,
      enableSuggestions: !widget.obscure,
      autocorrect:
          !widget.obscure && widget.keyboardType != TextInputType.emailAddress,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      maxLines: widget.obscure ? 1 : widget.maxLines,
      maxLength: widget.maxLength,
      cursorColor: colors.accent,
      style: colors.typography.body,
      decoration: InputDecoration(
        filled: true,
        fillColor: widget.enabled ? colors.layer : colors.layerAlt,
        counterText: '',
        errorText: widget.errorText?.isNotEmpty == true
            ? widget.errorText
            : null,
        errorMaxLines: 4,
        hintText: widget.hint,
        prefixIcon: widget.prefixIcon == null
            ? null
            : AppIcon(widget.prefixIcon!),
        suffixIcon: !widget.obscure
            ? null
            : AppIconButton(
                tooltip: widget.label ?? widget.hint,
                isSelected: !_hidden,
                onPressed: widget.enabled
                    ? () => setState(() => _hidden = !_hidden)
                    : null,
                icon: _hidden ? AppIcons.view : AppIcons.viewOff,
                color: colors.textSub,
              ),
      ),
    );
    final label = widget.label;
    final body = label == null || label.isEmpty
        ? field
        : AppFieldLabel(label: label, child: field);
    return widget.margin == EdgeInsets.zero
        ? body
        : Padding(padding: widget.margin, child: body);
  }
}
