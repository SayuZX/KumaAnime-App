import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:permission_handler/permission_handler.dart';

const _channel = MethodChannel('nova/nchat/location');

enum LocationIssue implements Exception {
  denied,
  settings,
  disabled,
  failed,
  notifications,
  busy,
  audience,
}

class NChatLocations {
  const NChatLocations();

  bool get supported => Platform.isAndroid || Platform.isIOS;
  String? get owner => NovaStore.instance.currentUid;
  Stream<String?> get accounts =>
      FirebaseAuth.instance.authStateChanges().map((user) => user?.uid);
  String newId() => NovaStore.instance.collection('nchat_locations').doc().id;

  Future<void> check({bool request = false}) async {
    if (!await Geolocator.isLocationServiceEnabled())
      throw LocationIssue.disabled;
    var permission = await Geolocator.checkPermission();
    if (request && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever)
      throw LocationIssue.settings;
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      throw LocationIssue.denied;
    }
  }

  Future<Position> locate({bool request = false, bool moving = true}) async {
    await check(request: request);
    final accuracy = moving ? LocationAccuracy.high : LocationAccuracy.medium;
    const timeout = Duration(seconds: 15);
    final position = await Geolocator.getCurrentPosition(
      locationSettings: Platform.isIOS
          ? AppleSettings(
              accuracy: accuracy,
              timeLimit: timeout,
              allowBackgroundLocationUpdates: false,
            )
          : LocationSettings(accuracy: accuracy, timeLimit: timeout),
    );
    if (!position.point.isValid ||
        DateTime.now().difference(position.timestamp).abs() >
            const Duration(minutes: 1)) {
      throw LocationIssue.failed;
    }
    return position;
  }

  Future<List<NChatLocationData>> places(
    String query,
    String locale, {
    NChatLocationData? near,
  }) async {
    if (near == null) {
      final parts = query.split(',');
      if (parts.length == 2 &&
          parts.every((value) => double.tryParse(value) != null)) {
        final point = NChatLocationData.fromRaw({
          'lat': parts.first,
          'lng': parts.last,
        });
        return [if (point != null) point];
      }
    }
    final result = await _channel
        .invokeListMethod<Object?>('search', {
          'query': query,
          'locale': locale,
          if (near != null) ...{'lat': near.latitude, 'lng': near.longitude},
        })
        .timeout(const Duration(seconds: 12));
    final places = <String, NChatLocationData>{};
    for (final row in result ?? const []) {
      final place = NChatLocationData.fromRaw(row);
      if (place == null ||
          !place.isValid ||
          place.name.isEmpty && place.address.isEmpty)
        continue;
      places.putIfAbsent(
        place.coordinateLabel,
        () => NChatLocationData(
          latitude: place.latitude,
          longitude: place.longitude,
          name: String.fromCharCodes(place.name.runes.take(200)),
          address: String.fromCharCodes(place.address.runes.take(500)),
        ),
      );
    }
    return places.values.toList(growable: false);
  }

  Future<void> enableNotice() async {
    if (Platform.isAndroid &&
        !await Permission.notification.request().isGranted)
      throw LocationIssue.notifications;
  }

  Future<void> showNotice(
    String id,
    DateTime until,
    String title,
    String body,
    String stop,
    void Function(String) stopped,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopped' && call.arguments == id) stopped(id);
    });
    final shown = await _channel
        .invokeMethod<bool>('start', {
          'id': id,
          'until': until.millisecondsSinceEpoch,
          'title': title,
          'body': body,
          'stop': stop,
        })
        .timeout(const Duration(seconds: 10));
    if (shown != true) throw LocationIssue.notifications;
  }

  Future<void> dismissNotice(String id) async {
    _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('stop', {'id': id});
  }

  Future<Map<String, dynamic>> command(
    String owner,
    String id,
    String action, [
    Map<String, dynamic> body = const {},
  ]) => novaMemberCall('nchatLocation', const Duration(seconds: 12), {
    'owner': owner,
    'id': id,
    'action': action,
    ...body,
  });

  Stream<LiveFix?> watch(String id) =>
      NovaStore.instance.doc('nchat_locations/$id').snapshots().map((snapshot) {
        final row = snapshot.data();
        return row == null
            ? null
            : LiveFix.fromMap(row, offline: snapshot.fromCache);
      });
}

extension PositionPoint on Position {
  NChatLocationData get point => NChatLocationData(
    latitude: latitude,
    longitude: longitude,
    accuracy: accuracy,
  );
}

class LiveFix {
  const LiveFix({
    required this.point,
    required this.room,
    required this.message,
    required this.sender,
    required this.updatedAt,
    required this.expiresAt,
    required this.dueAt,
    required this.offline,
    required this.recipients,
  });

  final NChatLocationData point;
  final String room, message, sender;
  final DateTime updatedAt, expiresAt, dueAt;
  final bool offline;
  final List<String> recipients;

  factory LiveFix.fromMap(Map<String, dynamic> row, {required bool offline}) {
    final point = NChatLocationData.fromRaw(row['point']);
    if (point == null) throw const FormatException('invalid_location');
    DateTime time(String key) =>
        DateTime.fromMillisecondsSinceEpoch(row[key] as int);
    return LiveFix(
      point: point,
      room: row['room'] as String,
      message: row['messageId'] as String,
      sender: row['sender'] as String,
      updatedAt: time('updatedAt'),
      expiresAt: time('expiresAt'),
      dueAt: time('dueAt'),
      offline: offline,
      recipients: List<String>.from(row['recipients'] as List? ?? const []),
    );
  }

  bool active(DateTime now) => now.isBefore(expiresAt) && now.isBefore(dueAt);
  bool stale(DateTime now) =>
      offline || now.difference(updatedAt) > const Duration(seconds: 75);
}
