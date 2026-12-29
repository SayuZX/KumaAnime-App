import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

ChatMessage _message(Map<String, dynamic> extras) => ChatMessage(
      id: 'm1',
      senderId: 'u1',
      extras: extras,
    );

void main() {
  group('poll payload', () {
    final raw = {
      'question': 'Anime terbaik musim ini?',
      'options': ['Frieren', 'Dandadan', 'Apothecary'],
      'multiple': false,
      'anonymous': true,
    };

    test('needs at least two options', () {
      expect(
        NChatPollData.fromRaw({'question': 'x', 'options': ['solo']}, null),
        isNull,
      );
      expect(NChatPollData.fromRaw(raw, null), isNotNull);
    });

    test('counts one voter per uid and shares out of voters', () {
      final poll = NChatPollData.fromRaw(raw, {
        'a': ['0'],
        'b': ['0'],
        'c': ['2'],
      })!;
      expect(poll.voterCount, 3);
      expect(poll.countFor(0), 2);
      expect(poll.countFor(1), 0);
      expect(poll.shareFor(0), closeTo(2 / 3, 0.0001));
      expect(poll.shareFor(1), 0);
    });

    test('hides results until the viewer votes, unless closed', () {
      final open = NChatPollData.fromRaw(raw, {
        'a': ['0']
      })!;
      expect(open.revealsResultsTo('a'), isTrue);
      expect(open.revealsResultsTo('b'), isFalse);

      final closed = NChatPollData.fromRaw({...raw, 'closed': true}, null)!;
      expect(closed.revealsResultsTo('b'), isTrue);
    });

    test('quiz keeps the correct index, plain polls drop it', () {
      final quiz = NChatPollData.fromRaw(
        {...raw, 'quiz': true, 'correct': 1},
        null,
      )!;
      expect(quiz.quiz, isTrue);
      expect(quiz.correct, 1);
      expect(NChatPollData.fromRaw(raw, null)!.correct, -1);
    });
  });

  group('checklist payload', () {
    final raw = {
      'title': 'Persiapan nobar',
      'tasks': [
        {'id': 't1', 'text': 'Booking room'},
        {'id': 't2', 'text': 'Beli snack'},
      ],
    };

    test('drops entries without an id or text', () {
      final list = NChatChecklistData.fromRaw({
        'title': 'x',
        'tasks': [
          {'id': 't1', 'text': 'ok'},
          {'id': '', 'text': 'no id'},
          {'id': 't3', 'text': ''},
        ],
      }, null)!;
      expect(list.tasks.length, 1);
      expect(list.tasks.single.id, 't1');
    });

    test('a task is done when any member ticked it, and names the owner', () {
      final list = NChatChecklistData.fromRaw(raw, {
        'u9': ['t2']
      })!;
      expect(list.isDone('t1'), isFalse);
      expect(list.isDone('t2'), isTrue);
      expect(list.doneBy('t2'), 'u9');
      expect(list.doneCount, 1);
    });

    test('othersCanMark defaults to true', () {
      expect(NChatChecklistData.fromRaw(raw, null)!.othersCanMark, isTrue);
      expect(
        NChatChecklistData.fromRaw({...raw, 'othersCanMark': false}, null)!
            .othersCanMark,
        isFalse,
      );
    });
  });

  group('location payload', () {
    test('rejects out-of-range or missing coordinates', () {
      expect(NChatLocationData.fromRaw({'lat': -6.2}), isNull);
      expect(NChatLocationData.fromRaw({'lat': 120.0, 'lng': 10.0}), isNull);
      expect(
        NChatLocationData.fromRaw({'lat': -6.2, 'lng': 106.8}),
        isNotNull,
      );
    });

    test('builds a geo uri that carries the label', () {
      final data = NChatLocationData.fromRaw(
        {'lat': -6.2, 'lng': 106.8, 'name': 'Kuma HQ'},
      )!;
      expect(data.geoUri, contains('geo:-6.2,106.8'));
      expect(data.geoUri, contains('Kuma%20HQ'));
      expect(data.webUri, contains('query=-6.2,106.8'));
    });
  });

  group('catalog share payload', () {
    test('defaults to anime and needs an id plus a title', () {
      expect(NChatShareData.fromRaw({'refId': '1', 'title': ''}), isNull);
      expect(NChatShareData.fromRaw({'refId': '', 'title': 'x'}), isNull);
      final share = NChatShareData.fromRaw({'refId': '21', 'title': 'One Piece'})!;
      expect(share.isAnime, isTrue);
      expect(share.animeId, 21);
    });

    test('reads the film kind and its provider', () {
      final share = NChatShareData.fromRaw({
        'kind': 'film',
        'refId': 'the-movie',
        'title': 'The Movie',
        'source': 'pencuri',
        'series': true,
      })!;
      expect(share.isAnime, isFalse);
      expect(share.source, 'pencuri');
      expect(share.series, isTrue);
    });
  });

  group('subtype routing', () {
    test('only reads a payload when the message is not deleted', () {
      final message = _message({
        'subtype': NChatAttachSubtype.location,
        'location': {'lat': -6.2, 'lng': 106.8},
      });
      expect(nchatAttachSubtypeOf(message), NChatAttachSubtype.location);
      expect(nchatLocationOf(message), isNotNull);

      final removed = ChatMessage(
        id: 'm2',
        senderId: 'u1',
        deleted: true,
        extras: message.extras,
      );
      expect(nchatLocationOf(removed), isNull);
    });

    test('a plain text message carries no attachment', () {
      final message = _message(const {});
      expect(nchatAttachSubtypeOf(message), '');
      expect(nchatPollOf(message), isNull);
      expect(nchatChecklistOf(message), isNull);
      expect(nchatShareOf(message), isNull);
    });
  });
}
