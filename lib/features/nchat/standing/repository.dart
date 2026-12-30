import 'dart:math';

import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatStandingService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import 'models.dart';

class StandingRepository {
  const StandingRepository({
    required this.owner,
    required Future<Map<String, dynamic>> Function(Map<String, dynamic>) call,
    required this.changes,
    required this.current,
  }) : _call = call;

  factory StandingRepository.member(String owner) {
    final service = NChatStandingService.instance;
    return StandingRepository(
      owner: owner,
      call: service.call,
      changes: () => service.changes(owner),
      current: () => owner == service.memberUid,
    );
  }

  final String owner;
  final Stream<void> Function() changes;
  final bool Function() current;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) _call;

  void _check() {
    if (!current())
      throw const NovaMemberException('unauthenticated', 'account_changed');
  }

  Future<Map<String, dynamic>> _request(
    String action, [
    Map<String, dynamic> fields = const {},
  ]) async {
    _check();
    final response = await _call({'owner': owner, 'action': action, ...fields});
    _check();
    return response;
  }

  Future<StandingSnapshot> fetch({String? targetUid}) async {
    final response = targetUid == null
        ? await _request('get')
        : await _request('inspect', {'targetUid': targetUid});
    return StandingSnapshot.parse(response, targetUid ?? owner);
  }

  Future<List<StandingViolation>> queue() async {
    final response = await _request('queue');
    final items = StandingViolation.parseList(response['violations']);
    if (items.any((item) => item.appeal?.status != AppealStatus.pending)) {
      throw const FormatException('Invalid appeal queue');
    }
    return items;
  }

  Future<void> _submit(String action, Map<String, dynamic> fields) async {
    final result = await _request(action, fields);
    final id = result['id'];
    if (id is! String ||
        id.isEmpty ||
        (fields.containsKey('id') && fields['id'] != id)) {
      throw const FormatException('Invalid moderation response');
    }
  }

  Future<void> appeal(String id, String text) =>
      _submit('appeal', {'id': id, 'text': text});

  Future<void> issue({
    required String targetUid,
    required NChatStanding level,
    required int durationMinutes,
    required String reason,
    required String requestId,
  }) => _submit('issue', {
    'targetUid': targetUid,
    'level': level.wire,
    'durationMinutes': durationMinutes,
    'reason': reason,
    'requestId': requestId,
  });

  static String requestId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> revoke(String id, String reason) =>
      _submit('revoke', {'id': id, 'reason': reason});

  Future<void> review(
    String id, {
    required bool approve,
    required String reason,
  }) => _submit('review', {
    'id': id,
    'decision': approve ? 'approved' : 'rejected',
    'reason': reason,
  });
}
