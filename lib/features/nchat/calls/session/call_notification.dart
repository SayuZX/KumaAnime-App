import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

/// The next output is null when there is no alternative to the current route.
typedef CallMediaControls = ({bool muted, bool canMute, String? nextOutput});

extension CallPhaseLabel on CallSessionLease {
  String statusLabel(AppLocalizations loc, [CallEndReason? reason]) {
    return switch (phase) {
      CallPhase.preparing => loc.directPreparing,
      CallPhase.ringing when delivered =>
        loc.localeName == 'id' ? 'Berdering…' : 'Ringing…',
      CallPhase.ringing => loc.ncCallCalling,
      CallPhase.connecting => loc.ncCallConnecting,
      CallPhase.ongoing => loc.audioStatusConnected,
      CallPhase.reconnecting => loc.directReconnect,
      CallPhase.ending => loc.directEnding,
      _ => switch (reason) {
        CallEndReason.declined => loc.ncCallDeclined,
        CallEndReason.missed => loc.ncCallNoAnswer,
        CallEndReason.busy => loc.ncCallBusy,
        CallEndReason.failed => loc.directFailed,
        CallEndReason.cancelled => loc.ncCallCancelled,
        _ => loc.ncCallEnded,
      },
    };
  }
}

/// Value equality keeps WebRTC statistics, talk detection and clock ticks off
/// the platform channel. The OS chronometer runs from the first connection.
typedef NChatCallNotification = ({
  String id,
  String title,
  bool group,
  bool showAvatar,
  bool video,
  bool incoming,
  bool projection,
  CallPhase phase,
  String status,
  int? connectedAt,
  CallMediaControls controls,
  AppLocalizations loc,
});

extension CallNotificationPayload on NChatCallNotification {
  Map<String, Object> payload() {
    final muted = controls.muted;
    final nextOutput = controls.nextOutput;
    final mic = muted ? loc.directPeerMuted : loc.ntNativeMicOn;
    final medium = video ? loc.ncCallVideo : loc.ncCallVoice;
    return {
      'id': id,
      'title': title,
      'publicTitle': group ? loc.ntNativeRoom : loc.ncCall,
      'group': group,
      'video': video,
      'incoming': incoming,
      'phase': phase.name,
      'projection': projection,
      'showAvatar': showAvatar,
      'body': [medium, if (projection) loc.directSharing, status].join(' · '),
      'mic': mic,
      'channel': loc.directOngoing,
      'end': group ? loc.grLeave : loc.ncCallEnd,
      if (connectedAt != null) 'connectedAt': connectedAt!,
      'muted': muted,
      'canMute': controls.canMute,
      if (controls.canMute) 'muteLabel': muted ? loc.ncUnmute : loc.ncCallMute,
      if (nextOutput != null) ...{
        'output': nextOutput,
        'outputLabel': switch (nextOutput) {
          'speaker' => loc.ncCallSpeaker,
          'bluetooth' => loc.directBluetooth,
          'wired-headset' => loc.directHeadset,
          _ => loc.directPhone,
        },
      },
    };
  }
}
