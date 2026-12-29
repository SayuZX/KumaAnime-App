import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;

Never _invalid() =>
    throw const NovaMemberException('internal', 'invalid_response');

DateTime _timestamp(Object? value) =>
    value is int && value > 0 && value <= 8640000000000000
    ? DateTime.fromMillisecondsSinceEpoch(value)
    : _invalid();

final class NChatDeviceSession {
  const NChatDeviceSession._(
    this.handle,
    this.name,
    this.model,
    this.os,
    this.platform,
    this.version,
    this.signedIn,
    this.lastActive,
    this.current,
    this.trusted,
  );
  final String handle, name, model, os, platform, version;
  final DateTime signedIn, lastActive;
  final bool current, trusted;

  factory NChatDeviceSession.parse(Object? value) {
    if (value
        case {
          'handle': String handle,
          'name': String name,
          'model': String model,
          'os': String os,
          'platform': String platform,
          'version': String version,
          'lastActive': final last,
          'signedIn': final start,
          'current': bool current,
          'trusted': bool trusted,
        }
        when handle.isNotEmpty &&
            model.isNotEmpty &&
            os.isNotEmpty &&
            version.isNotEmpty &&
            platform.isNotEmpty) {
      return NChatDeviceSession._(
        handle,
        name.isEmpty ? model : name,
        model,
        os,
        platform,
        version,
        _timestamp(start),
        _timestamp(last),
        current,
        trusted,
      );
    }
    _invalid();
  }
}

typedef SessionActivity = ({String event, String device, DateTime at});

final class NChatSessionRegistry {
  const NChatSessionRegistry._(
    this.current,
    this.others,
    this.alerts,
    this.activity,
  );
  final NChatDeviceSession current;
  final List<NChatDeviceSession> others;
  final bool alerts;
  final List<SessionActivity> activity;

  factory NChatSessionRegistry.parse(Object? data) {
    if (data case {
      'rows': List rows,
      'alerts': bool alerts,
      'activity': List activity,
    }) {
      NChatDeviceSession? current;
      final others = <NChatDeviceSession>[];
      final handles = <String>{};
      for (final raw in rows) {
        final device = NChatDeviceSession.parse(raw);
        if (!handles.add(device.handle)) _invalid();
        if (device.current) {
          if (current != null) _invalid();
          current = device;
        } else {
          others.add(device);
        }
      }
      if (current == null) _invalid();
      others.sort((a, b) => b.lastActive.compareTo(a.lastActive));
      final events = <SessionActivity>[];
      for (final row in activity) {
        if (row case {
          'event': String event,
          'device': String device,
          'at': final at,
        }) {
          events.add((event: event, device: device, at: _timestamp(at)));
        } else {
          _invalid();
        }
      }
      return NChatSessionRegistry._(current, others, alerts, events);
    }
    _invalid();
  }
}
