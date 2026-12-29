import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:http/http.dart' show ClientException;
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_feedback.dart';

String novaErrorText(AppLocalizations loc, Object error, {String? fallback}) {
  final (code, reason) = switch (error) {
    NovaMemberException(:final code, :final message) => (code, message),
    FirebaseException(:final code, :final message) => (code, message),
    SocketException() || ClientException() => ('network-request-failed', null),
    TimeoutException() => ('deadline-exceeded', null),
    FormatException(:final message) => ('data-loss', message),
    _ => ('', null),
  };
  return switch (reason) {
    'unknown_endpoint' || 'invalid_nova_endpoint' => loc.novaMissingEndpoint,
    'network_unavailable' || 'media_offline' => loc.loginErrorNetwork,
    'invalid_response' => loc.novaInvalidResponse,
    'reauth_required' ||
    'account_changed' ||
    'session_revoked' => loc.ahSignInAgain,
    'device_missing' => loc.ahDeviceMissing,
    _ => switch (code) {
      'network-request-failed' => loc.loginErrorNetwork,
      'deadline-exceeded' => loc.novaRequestTimeout,
      'unauthenticated' ||
      'user-token-expired' ||
      'requires-recent-login' => loc.ahSignInAgain,
      'permission-denied' => loc.novaAccessDenied,
      'invalid-argument' || 'out-of-range' => loc.novaValidationFailed,
      'not-found' => loc.novaResourceMissing,
      'unimplemented' => loc.novaMissingEndpoint,
      'internal' || 'unavailable' => loc.novaServiceUnavailable,
      'data-loss' => loc.novaInvalidResponse,
      'aborted' || 'already-exists' => loc.caConflict,
      'resource-exhausted' || 'too-many-requests' => loc.loginErrorTooMany,
      _ => fallback ?? loc.novaRefreshFailed,
    },
  };
}

class NovaErrorState extends StatelessWidget {
  const NovaErrorState({
    super.key,
    required this.error,
    this.onRetry,
    this.fallback,
    this.compact = false,
  });
  final Object error;
  final String? fallback;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return NovaFeedback(
      error: true,
      compact: compact,
      message: novaErrorText(loc, error, fallback: fallback),
      actionLabel: onRetry == null ? null : loc.retry,
      actionIcon: AppIcons.refresh,
      onAction: onRetry,
    );
  }
}

class NovaSyncIndicator extends StatelessWidget {
  const NovaSyncIndicator({
    super.key,
    required this.syncing,
    this.error,
    this.onRetry,
    this.fallback,
  });
  final bool syncing;
  final Object? error;
  final VoidCallback? onRetry;
  final String? fallback;

  @override
  Widget build(BuildContext context) {
    if (error case final failure?) {
      return NovaErrorState(
        error: failure,
        onRetry: onRetry,
        fallback: fallback,
        compact: true,
      );
    }
    if (!syncing) return const SizedBox.shrink();
    final label = AppLocalizations.of(context).ahSyncing;
    if (MediaQuery.disableAnimationsOf(context)) return Text(label);
    return LinearProgressIndicator(semanticsLabel: label);
  }
}
