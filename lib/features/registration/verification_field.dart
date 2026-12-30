import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';

class NChatVerificationField extends StatefulWidget {
  const NChatVerificationField({
    super.key,
    required this.resendAt,
    required this.busy,
    required this.onVerify,
    required this.onResend,
    this.onChangeAddress,
    this.error,
  });
  final int resendAt;
  final bool busy;
  final String? error;
  final ValueChanged<String> onVerify;
  final VoidCallback onResend;
  final VoidCallback? onChangeAddress;

  @override
  State<NChatVerificationField> createState() => _NChatVerificationFieldState();
}

class _NChatVerificationFieldState extends State<NChatVerificationField> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  int _attempt = 0;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _error = widget.error;
  }

  @override
  void didUpdateWidget(NChatVerificationField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.error != widget.error || (oldWidget.busy && !widget.busy)) {
      _error = widget.error;
      _submitted = false;
      if (_error != null) {
        _attempt++;
        if (!AppAnimations.reduce) HapticFeedback.lightImpact();
        _code.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _code.text.length,
        );
      }
      if (!widget.busy) _focus.requestFocus();
    }
    if (widget.resendAt != oldWidget.resendAt && widget.error == null)
      _code.clear();
  }

  @override
  void dispose() {
    _focus.dispose();
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (_submitted || widget.busy || _code.text.length != 6) return;
    _submitted = true;
    widget.onVerify(_code.text);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final reduced = AppAnimations.disabled(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppFieldLabel(
          label: loc.nrCode,
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_attempt),
            tween: Tween(begin: _error == null || reduced ? 0 : 5, end: 0),
            curve: AppAnimations.curve,
            duration: reduced ? Duration.zero : AppAnimations.fast,
            builder: (_, dx, child) =>
                Transform.translate(offset: Offset(dx, 0), child: child),
            child: TextField(
              autofocus: true,
              focusNode: _focus,
              controller: _code,
              readOnly: widget.busy,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: colors.typography.title.copyWith(letterSpacing: 7),
              autofillHints: const [AutofillHints.oneTimeCode],
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: InputDecoration(
                filled: true,
                fillColor: colors.layer,
                hintText: '••• •••',
              ),
              onChanged: (text) {
                _submitted = false;
                if (_error != null) setState(() => _error = null);
                if (text.length == 6) _submit();
              },
              onSubmitted: (_) => _submit(),
            ),
          ),
        ),
        NChatRegistrationError(_error),
        const SizedBox(height: AppSpacing.xxxl),
        ValueListenableBuilder(
          valueListenable: _code,
          builder: (_, value, _) => NChatRegistrationButton(
            label: _error == null ? loc.cbContinue : loc.retry,
            loading: widget.busy,
            onPressed: widget.busy || value.text.length != 6 ? null : _submit,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ResendCountdown(
          deadline: widget.resendAt,
          onPressed: widget.busy ? null : widget.onResend,
        ),
        if (widget.onChangeAddress != null)
          TextButton(
            onPressed: widget.busy ? null : widget.onChangeAddress,
            child: Text(loc.nrChangeEmail),
          ),
      ],
    );
  }
}

/// Use an absolute deadline. The time spent in the mail app counts too.
class ResendCountdown extends StatefulWidget {
  const ResendCountdown({
    super.key,
    required this.deadline,
    required this.onPressed,
    this.label,
  });
  final int deadline;
  final VoidCallback? onPressed;
  final String? label;

  @override
  State<ResendCountdown> createState() => _ResendCountdownState();
}

class _ResendCountdownState extends State<ResendCountdown>
    with WidgetsBindingObserver {
  Timer? _timer;
  int get _remaining =>
      ((widget.deadline - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  @override
  void didUpdateWidget(ResendCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deadline != widget.deadline) _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(_schedule);
    } else {
      _timer?.cancel();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_remaining > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_remaining <= 0) timer.cancel();
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final left = _remaining;
    return TextButton(
      onPressed: left > 0 ? null : widget.onPressed,
      child: Text(left > 0 ? loc.nrCountdown(left) : widget.label ?? loc.nrResend),
    );
  }
}
