import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/buttons/app_icon_button.dart';

class AppSearchField extends StatefulWidget {
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool compact;
  final Duration debounce;
  final FocusNode? focusNode;
  final EdgeInsetsGeometry margin;

  const AppSearchField({
    super.key,
    this.controller,
    required this.hint,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.compact = false,
    this.debounce = const Duration(milliseconds: 300),
    this.focusNode,
    this.margin = const EdgeInsets.symmetric(horizontal: 20),
  });

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  TextEditingController? _fallback;
  TextEditingController get _controller =>
      widget.controller ?? (_fallback ??= TextEditingController());
  Timer? _timer;

  @override
  void didUpdateWidget(covariant AppSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) _timer?.cancel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _fallback?.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _timer?.cancel();
    if (widget.onChanged == null) return;
    if (widget.debounce == Duration.zero) {
      widget.onChanged?.call(value);
    } else {
      _timer = Timer(widget.debounce, () {
        if (value == _controller.text) widget.onChanged?.call(value);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final compact = widget.compact;
    final style = compact
        ? colors.typography.body.copyWith(fontSize: 15, height: 1.25)
        : colors.typography.body;
    const slot = BoxConstraints.tightFor(width: 44, height: 44);
    return Padding(
      padding: widget.margin,
      child: Material(
        color: compact && colors.isDark ? colors.sheet : colors.layerAlt,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: TextField(
          controller: _controller,
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          onChanged: _changed,
          onSubmitted: widget.onSubmitted == null
              ? null
              : (query) {
                  _timer?.cancel();
                  widget.onSubmitted!(query);
                },
          textInputAction: TextInputAction.search,
          textAlignVertical: TextAlignVertical.center,
          style: style,
          decoration: InputDecoration(
            isDense: compact ? true : null,
            prefixIconConstraints: compact ? slot : null,
            suffixIconConstraints: compact ? slot : null,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            hintText: widget.hint,
            hintMaxLines: 1,
            hintStyle: style.copyWith(color: colors.textSub),
            prefixIcon: AppIcon(
              AppIcons.search01,
              size: compact ? 18 : AppIconSize.md,
              color: colors.textSub,
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: compact ? 0 : AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              child: AppIconButton(
                tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
                onPressed: () {
                  _timer?.cancel();
                  _controller.clear();
                  widget.onChanged?.call('');
                },
                icon: compact ? AppIcons.cancelCircle : AppIcons.cancel01,
                iconSize: compact ? 18 : AppIconSize.md,
                color: colors.textSub,
              ),
              builder: (context, value, clear) => value.text.isEmpty
                  ? SizedBox.square(
                      dimension: compact ? 44 : AppSpacing.touchTarget,
                    )
                  : clear!,
            ),
          ),
        ),
      ),
    );
  }
}
