import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

enum UsernameFieldState { idle, checking, available, unavailable }

class UsernameAvailabilityField extends StatefulWidget {
  final TextEditingController controller;
  final bool enabled;
  final String? exceptUid;
  final ValueChanged<bool> onValidityChanged;

  const UsernameAvailabilityField({
    super.key,
    required this.controller,
    required this.onValidityChanged,
    this.enabled = true,
    this.exceptUid,
  });

  @override
  State<UsernameAvailabilityField> createState() =>
      _UsernameAvailabilityFieldState();
}

class _UsernameAvailabilityFieldState extends State<UsernameAvailabilityField> {
  late final UserRepository _users = UserRepository();

  Timer? _debounce;
  UsernameFieldState _state = UsernameFieldState.idle;
  UsernameIssue? _issue;
  int _requestId = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _setValidity(bool valid) => widget.onValidityChanged(valid);

  void _onChanged(String raw) {
    _debounce?.cancel();
    _requestId++;
    final handle = UsernamePolicy.normalize(raw);

    if (handle.isEmpty) {
      setState(() {
        _state = UsernameFieldState.idle;
        _issue = null;
      });
      _setValidity(false);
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
      final taken = await _users.isUsernameTaken(
        handle,
        exceptUid: widget.exceptUid,
      );
      if (!mounted || id != _requestId) return;
      setState(() {
        _state = taken
            ? UsernameFieldState.unavailable
            : UsernameFieldState.available;
        _issue = taken ? UsernameIssue.taken : null;
      });
      _setValidity(!taken);
    } catch (_) {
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
          textInputAction: TextInputAction.next,
          onChanged: _onChanged,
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
                ],
              ),
            ),
          ),
      ],
    );
  }
}
