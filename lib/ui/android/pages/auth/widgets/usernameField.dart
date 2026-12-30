import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

enum UsernameFieldState { idle, checking, available, unavailable }

class NChatUsernameField extends StatefulWidget {
  final TextEditingController controller;
  final bool enabled;
  final String exceptUid;
  final String original, rejected;
  final Future<bool> Function(String handle, String owner)? isTaken;
  final ValueChanged<bool> onValidityChanged;

  const NChatUsernameField({
    super.key,
    required this.controller,
    required this.onValidityChanged,
    this.enabled = true,
    required this.exceptUid,
    this.isTaken,
    this.original = '',
    this.rejected = '',
  });

  @override
  State<NChatUsernameField> createState() => _NChatUsernameFieldState();
}

class _NChatUsernameFieldState extends State<NChatUsernameField> {
  late final UserRepository _users = UserRepository();

  Timer? _debounce;
  UsernameFieldState _state = UsernameFieldState.idle;
  UsernameIssue? _issue;
  int _requestId = 0;
  String? _last;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_read);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _read();
    });
  }

  @override
  void didUpdateWidget(NChatUsernameField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_read);
      widget.controller.addListener(_read);
    }
    if (oldWidget.exceptUid != widget.exceptUid ||
        oldWidget.controller != widget.controller ||
        oldWidget.rejected != widget.rejected ||
        oldWidget.original != widget.original) {
      _requestId++;
      _last = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _read();
      });
    }
  }

  void _read() {
    final handle = UsernamePolicy.normalize(widget.controller.text);
    if (_last == handle) return;
    _last = handle;
    _onChanged(handle);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_read);
    _debounce?.cancel();
    super.dispose();
  }

  void _setValidity(bool valid) => widget.onValidityChanged(valid);

  void _onChanged(String handle) {
    _debounce?.cancel();
    _requestId++;

    if (handle.isEmpty) {
      setState(() {
        _state = UsernameFieldState.idle;
        _issue = null;
      });
      _setValidity(false);
      return;
    }

    if (handle == widget.rejected) {
      setState(() {
        _state = UsernameFieldState.unavailable;
        _issue = UsernameIssue.taken;
      });
      _setValidity(false);
      return;
    }
    if (handle == UsernamePolicy.normalize(widget.original)) {
      setState(() {
        _state = UsernameFieldState.available;
        _issue = null;
      });
      _setValidity(true);
      return;
    }
    final check = UsernamePolicy.validateFormat(handle);
    if (!check.ok) {
      setState(() {
        _state = UsernameFieldState.unavailable;
        _issue = check.issue;
      });
      _setValidity(false);
      return;
    }

    setState(() {
      _state = UsernameFieldState.checking;
      _issue = null;
    });
    _setValidity(false);

    _debounce = Timer(const Duration(milliseconds: 450), () {
      _check(handle);
    });
  }

  Future<void> _check(String handle) async {
    final id = _requestId;
    try {
      final taken =
          await (widget.isTaken?.call(handle, widget.exceptUid) ??
              _users.isUsernameTaken(handle, exceptUid: widget.exceptUid));
      if (!mounted || id != _requestId) return;
      setState(() {
        _state = taken
            ? UsernameFieldState.unavailable
            : UsernameFieldState.available;
        _issue = taken ? UsernameIssue.taken : null;
      });
      _setValidity(!taken);
    } on Exception {
      if (!mounted || id != _requestId) return;
      setState(() {
        _state = UsernameFieldState.unavailable;
        _issue = UsernameIssue.unknown;
      });
      _setValidity(false);
    }
  }

  String _message(AppLocalizations loc) {
    switch (_issue) {
      case UsernameIssue.tooShort:
        return loc.usernameTooShort;
      case UsernameIssue.tooLong:
        return loc.usernameTooLong;
      case UsernameIssue.invalidChars:
        return loc.usernameInvalidChars;
      case UsernameIssue.reserved:
        return loc.usernameReserved;
      case UsernameIssue.inappropriate:
        return loc.usernameInappropriate;
      case UsernameIssue.taken:
        return loc.usernameTaken;
      case UsernameIssue.unknown:
        return loc.usernameCheckFailed;
      default:
        break;
    }
    if (_state == UsernameFieldState.checking) return loc.usernameChecking;
    if (_state == UsernameFieldState.available) return loc.usernameAvailable;
    return '';
  }

  Color _messageColor() {
    switch (_state) {
      case UsernameFieldState.available:
        return AppTokens.success;
      case UsernameFieldState.unavailable:
        return AppTokens.danger;
      default:
        return AppTokens.textSub;
    }
  }

  Widget? _suffix() {
    switch (_state) {
      case UsernameFieldState.checking:
        return SizedBox(
          width: 16,
          height: 16,
          child: AppLoading(color: AppTokens.textSub),
        );
      case UsernameFieldState.available:
        return AppIcon(
          AppIcons.checkmarkCircle02,
          size: AppIconSize.inline,
          color: AppTokens.success,
        );
      case UsernameFieldState.unavailable:
        return AppIcon(
          AppIcons.alert02,
          size: AppIconSize.inline,
          color: AppTokens.danger,
        );
      case UsernameFieldState.idle:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final message = _message(loc);
    final suffix = _suffix();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTextField(
          key: const ValueKey('login_username'),
          controller: widget.controller,
          label: loc.nchatUsername,
          hint: loc.nchatUsernameHint,
          prefixIcon: AppIcons.at,
          enabled: widget.enabled,
          maxLength: UsernamePolicy.maxLength,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
        ),
        if (message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  if (suffix != null) ...[
                    suffix,
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Flexible(
                    child: Text(
                      message,
                      style: context.appColors.typography.caption.copyWith(
                        color: _messageColor(),
                      ),
                    ),
                  ),
                  if (_issue == UsernameIssue.unknown)
                    TextButton(
                      onPressed: widget.enabled
                          ? () => _onChanged(_last!)
                          : null,
                      child: Text(loc.retry),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
