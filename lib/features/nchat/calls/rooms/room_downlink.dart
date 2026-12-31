import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/features/nova_together/services/audio_session_service.dart';

import 'room_repository.dart';

typedef RoomMember = ({
  int feed,
  String uid,
  String name,
  bool mic,
  bool camera,
  bool sharing,
  bool sharePaused,
  int shareQuality,
  bool deafened,
  bool speaking,
  RoomPresence presence,
});

RoomMember roomMember(Map<String, dynamic> data) => (
  feed: data['feed'] as int,
  uid: data['uid'] as String,
  name: data['name'] as String,
  mic: data['mic'] == true,
  camera: data['camera'] == true,
  sharing: data['sharing'] == true,
  sharePaused: data['paused'] == true,
  shareQuality: (data['quality'] as int? ?? 1).clamp(0, 4),
  deafened: data['deafened'] == true,
  speaking: data['speaking'] == true,
  presence: roomPresence(data),
);

Future<void> releaseMedia(Future<void> Function() work) async {
  try {
    await work();
  } catch (error) {
    Logs.messages.log('Group media release: ${error.runtimeType}');
  }
}

final class RoomDownlink {
  RoomDownlink(this.signal, this.audio, this.changed, this.failed);
  final RoomAudioSession audio;
  final _audioTracks = <String, MediaStreamTrack>{};
  Map<String, int> _audioBindings = const {};
  final RoomSignal signal;
  final VoidCallback changed, failed;
  final _videos = <String, RTCVideoRenderer>{};
  final _tracks = <String, String?>{};
  Map<String, int> _bindings = const {};
  List<RoomMember> participants = const [];
  CallStats stats = CallStats();
  RTCPeerConnection? _pc;
  Timer? _disconnect, _sample;
  bool _measuring = false;
  bool _disposed = false;

  String? _uid(int? feed) {
    for (final member in participants) {
      if (member.feed == feed) return member.uid;
    }
    return null;
  }

  double volume(int feed) {
    final uid = _uid(feed);
    return uid == null ? 1 : audio.volume(uid);
  }

  Future<void> setVolume(int feed, double gain) async {
    final uid = _uid(feed);
    if (uid == null) return;
    audio.setVolume(uid, gain);
    await refreshAudio(feed);
  }

  Future<void> refreshAudio([int? feed]) => Future.wait([
    for (final entry in _audioTracks.entries)
      if (feed == null || _audioBindings[entry.key] == feed)
        releaseMedia(
          () => audio.apply(entry.value, _uid(_audioBindings[entry.key])),
        ),
  ]);

  RTCVideoRenderer? renderer(int feed) {
    for (final binding in _bindings.entries) {
      if (binding.value == feed) return _videos[binding.key];
    }
    return null;
  }

  Future<void> apply(Map<String, dynamic> update) async {
    if (_disposed) return;
    final roster = (update['participants'] as List)
        .cast<Map<String, dynamic>>()
        .map(roomMember)
        .toList(growable: false);
    final rosterChanged = !listEquals(participants, roster);
    final feedsChanged =
        rosterChanged &&
        _audioTracks.isNotEmpty &&
        (roster.length != participants.length ||
            roster.any((member) => member.uid != _uid(member.feed)));
    if (rosterChanged) {
      participants = roster;
      if (_bindings.isNotEmpty) {
        final current = roster.map((member) => member.feed).toSet();
        for (final binding in _bindings.entries) {
          if (current.contains(binding.value)) continue;
          _tracks.remove(binding.key);
          final video = _videos.remove(binding.key);
          if (video != null) unawaited(releaseMedia(video.dispose));
        }
      }
      changed();
    }
    if (update['clear'] == true && _pc != null) await _close();
    final offer = update['offer'];
    if (_disposed) return;
    if (offer is! String) {
      final bindings = (update['audioBindings'] as Map?)?.cast<String, int>();
      if (bindings != null && !mapEquals(_audioBindings, bindings)) {
        _audioBindings = bindings;
        await refreshAudio();
      } else if (feedsChanged) {
        await refreshAudio();
      }
      return;
    }
    if (update['fresh'] == true) {
      await _close();
      final servers = await signal.ice();
      if (_disposed) return;
      final connection = await createPeerConnection({
        'iceServers': servers,
        'sdpSemantics': 'unified-plan',
      });
      if (_disposed) {
        await releaseMedia(connection.close);
        await releaseMedia(connection.dispose);
        return;
      }
      _pc = connection;
      connection.onTrack = (event) {
        if (_pc != connection) return;
        if (event.track.kind == 'audio') {
          final mid = event.transceiver?.mid;
          if (mid == null) {
            event.track.enabled = false;
            return;
          }
          _audioTracks[mid] = event.track;
          unawaited(
            releaseMedia(
              () => audio.apply(event.track, _uid(_audioBindings[mid])),
            ),
          );
        } else if (event.track.kind == 'video' && event.streams.isNotEmpty) {
          unawaited(_video(connection, event));
        }
      };
      _disconnect = Timer(const Duration(seconds: 22), failed);
      connection.onConnectionState = (state) {
        if (_pc != connection) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _disconnect?.cancel();
        } else if (state ==
                RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state ==
                RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          _disconnect?.cancel();
          _disconnect = Timer(const Duration(seconds: 6), failed);
        }
      };
      _sample = Timer.periodic(
        const Duration(seconds: 3),
        (_) => _measure(connection),
      );
    }
    final pc = _pc;
    if (_disposed || pc == null) return;
    _bindings = (update['bindings'] as Map).cast<String, int>();
    _audioBindings =
        (update['audioBindings'] as Map?)?.cast<String, int>() ?? const {};
    if (_audioTracks.isNotEmpty) await refreshAudio();
    if (pc != _pc) return;
    changed();
    final ready = Completer<void>();
    pc.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !ready.isCompleted)
        ready.complete();
    };
    await pc.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    await pc.setLocalDescription(await pc.createAnswer());
    try {
      if (await pc.getIceGatheringState() !=
          RTCIceGatheringState.RTCIceGatheringStateComplete) {
        await ready.future.timeout(const Duration(seconds: 10));
      }
    } finally {
      pc.onIceGatheringState = null;
    }
    if (pc != _pc) return;
    final answer = await pc.getLocalDescription();
    if (pc != _pc) return;
    await signal.listen(update['revision'] as String, answer!.sdp!);
  }

  Future<void> _video(RTCPeerConnection pc, RTCTrackEvent event) async {
    final mid = event.transceiver?.mid;
    if (mid == null) return;
    final track = event.track.id;
    _tracks[mid] = track;
    final video = RTCVideoRenderer();
    try {
      await video.initialize();
      if (_pc != pc || _tracks[mid] != track) return;
      await video.setSrcObject(stream: event.streams.first, trackId: track);
      if (_pc != pc || _tracks[mid] != track) return;
      final previous = _videos[mid];
      _videos[mid] = video;
      changed();
      if (previous != null) await releaseMedia(previous.dispose);
    } catch (error) {
      if (_pc == pc) failed();
    } finally {
      if (_videos[mid] != video) await releaseMedia(video.dispose);
    }
  }

  Future<void> _measure(RTCPeerConnection pc) async {
    if (_measuring) return;
    _measuring = true;
    try {
      final reports = await pc.getStats();
      if (_pc != pc) return;
      final previous = stats.quality;
      stats.sample(reports);
      if (stats.down > 0) {
        NChatUsage.instance.transfer(
          signal.repository.owner,
          up: 0,
          down: stats.down,
          kind: _bindings.isNotEmpty ? TrafficKind.video : TrafficKind.voice,
        );
      }
      if (previous != stats.quality) changed();
    } catch (error) {
      Logs.messages.log('Group receive stats: ${error.runtimeType}');
    } finally {
      _measuring = false;
    }
  }

  Future<void> _close() async {
    final pc = _pc;
    if (pc == null) return;
    _pc = null;
    _disconnect?.cancel();
    _sample?.cancel();
    _bindings = const {};
    _audioBindings = const {};
    _audioTracks.clear();
    _tracks.clear();
    stats = CallStats();
    final videos = _videos.values
        .map((video) => releaseMedia(video.dispose))
        .toList();
    _videos.clear();
    await Future.wait(videos);
    await releaseMedia(pc.close);
    await releaseMedia(pc.dispose);
  }

  Future<void> dispose() async {
    _disposed = true;
    participants = const [];
    await _close();
  }
}
