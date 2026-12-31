import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/nchatStandingService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

typedef ModRow = Map<String, dynamic>;

class ModerationRepository {
  const ModerationRepository({
    required this.owner,
    required Future<ModRow> Function(ModRow) call,
    required this.changes,
    required this.current,
  }) : _call = call;

  factory ModerationRepository.member(String owner) {
    final service = NChatStandingService.instance;
    return ModerationRepository(
      owner: owner,
      current: () => service.memberUid == owner,
      call: service.call,
      changes: () => NovaStore.instance
          .collection('nchat_meta')
          .doc('moderation')
          .snapshots(serverOnly: true)
          .map((snapshot) => snapshot.data()?['revision'])
          .distinct()
          .map<void>((_) {}),
    );
  }

  final String owner;
  final Stream<void> Function() changes;
  final bool Function() current;
  final Future<ModRow> Function(ModRow) _call;

  void _check() {
    if (!current()) {
      throw const NovaMemberException('unauthenticated', 'account_changed');
    }
  }

  Future<ModRow> request(String action, [ModRow fields = const {}]) async {
    _check();
    final result = await _call({...fields, 'owner': owner, 'action': action});
    _check();
    return result;
  }
}
