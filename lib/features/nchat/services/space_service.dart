import 'dart:async';

import 'package:kumaanime/core/monetization/novaFunctions.dart' show NovaMemberException;
import 'package:kumaanime/core/social/socialService.dart';

abstract final class SpaceService {
  static Future<Map<String, dynamic>> call(
    String action, {
    String id = '',
    Map<String, dynamic> data = const {},
  }) => _request('nchatSpace', action, id, data);

  static Future<Map<String, dynamic>> message(
    String action,
    String id,
    Map<String, dynamic> data,
  ) => _request('nchatMessage', action, id, data);

  static Future<Map<String, dynamic>> _request(
    String function,
    String action,
    String id,
    Map<String, dynamic> data,
  ) async {
    final social = SocialService.instance;
    final uid = social.memberUid;
    if (uid == null) throw const FormatException('sign_in_required');
    final payload = {...data, 'action': action, if (id.isNotEmpty) 'id': id};
    try {
      return await social.callAsMember(uid, function, payload);
    } on NovaMemberException catch (error) {
      // Only sends carry a server-deduplicated operation ID. Never replay a vote,
      // role change or transfer when the acknowledgement was lost.
      if (action != 'send' ||
          !const {
            'aborted',
            'unavailable',
            'deadline-exceeded',
          }.contains(error.code))
        rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 450));
      return social.callAsMember(uid, function, payload);
    }
  }
}
