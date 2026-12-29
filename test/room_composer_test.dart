import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/chat/controllers/room_composer.dart';

void main() {
  final message = ChatMessage(id: 'original', senderId: 'me', text: 'Original');
  const draft = TextEditingValue(
    text: 'Unfinished message',
    selection: TextSelection(baseOffset: 0, extentOffset: 10),
  );
  late RoomComposer composer;
  late List<String> drafts;
  late List<bool> typing;
  late Completer<void> edit;

  setUp(() {
    drafts = [];
    typing = [];
    composer = RoomComposer(
      input: TextEditingController.fromValue(draft),
      isCurrent: () => true,
      canType: () => true,
      saveDraft: (text) async => drafts.add(text),
      setTyping: (active) async => typing.add(active),
      saveEdit: (_, _) => edit.future,
    );
  });

  testWidgets('picker backspace and replacements respect graphemes and persist changes', (
    tester,
  ) async {
    composer.input.value = const TextEditingValue(
      text: 'abcd',
      selection: TextSelection(baseOffset: 2, extentOffset: 1),
    );
    expect(composer.applyPickerInput('e\u0301', maxLength: 4), isTrue);
    expect(composer.input.text, 'ae\u0301cd');
    expect(composer.input.selection.extentOffset, 3);
    expect(composer.input.value.isComposingRangeValid, isFalse);
    expect(composer.applyPickerInput('x', maxLength: 4), isFalse);
    expect(composer.input.text, 'ae\u0301cd');
    expect(composer.applyPickerInput('', maxLength: 4), isTrue);
    expect(composer.input.text, 'acd');
    expect(composer.input.selection.extentOffset, 1);
    await tester.pump(const Duration(milliseconds: 450));
    expect(drafts, ['acd']);
    composer.dispose();
  });

  testWidgets('leaving during restore cannot erase an existing draft', (
    tester,
  ) async {
    composer.input.clear();
    final stored = Completer<String>();
    final restoring = composer.restore(stored.future);
    composer.dispose();
    stored.complete('from yesterday');
    await restoring;
    expect(drafts, isEmpty);
  });

  testWidgets('an edit opened before storage returns preserves the old draft', (
    tester,
  ) async {
    composer.input.clear();
    final stored = Completer<String>();
    final restoring = composer.restore(stored.future);
    composer.startEdit(message);
    composer.input.text = 'Correction';
    composer.changed('Correction');
    composer.flushDraft();
    expect(drafts, isEmpty);
    stored.complete('Yesterday');
    await restoring;
    expect(composer.input.text, 'Correction');
    expect(composer.originalText, 'Original');
    composer.cancelEdit();
    expect(composer.input.text, 'Yesterday');
    expect(composer.input.selection.extentOffset, 'Yesterday'.length);
    composer.dispose();
    expect(drafts, ['Yesterday']);
  });

  testWidgets('opening and closing after a failed read never erases storage', (
    tester,
  ) async {
    composer.input.clear();
    await expectLater(
      composer.restore(Future<String>.error(StateError('read failed'))),
      throwsStateError,
    );
    composer.startEdit(message);
    composer.cancelEdit();
    await tester.pump(const Duration(seconds: 1));
    composer.dispose();
    expect(drafts, isEmpty);
    expect(typing, isEmpty);
  });

  testWidgets('typing then editing immediately flushes the conversation draft', (
    tester,
  ) async {
    composer.changed(draft.text);
    composer.startEdit(message);
    await tester.pump(const Duration(milliseconds: 450));
    expect(drafts, [draft.text]);
    expect(typing, [true, false]);
    composer.cancelEdit();
    expect(composer.input.value, draft);
    expect(typing, [true, false]);
    composer.dispose();
  });

  testWidgets('typing and deleting during restore wins over a stale read', (
    tester,
  ) async {
    composer.input.clear();
    final stored = Completer<String>();
    final restoring = composer.restore(stored.future);
    composer.replaceText('fresh');
    composer.changed('fresh');
    composer.input.clear();
    composer.changed('');
    stored.complete('from yesterday');
    await restoring;
    expect(composer.input.text, isEmpty);
    composer.flushDraft();
    await tester.pump(const Duration(seconds: 1));
    expect(drafts, ['']);
    composer.dispose();
  });

  testWidgets(
    'failed persistence retains the quote and text; retry clears them exactly once',
    (tester) async {
      composer.startReply(message);
      final persisted = Completer<bool>();
      final first = composer.submitText(() => persisted.future);
      await composer.submitText(() => fail('duplicate enqueue'));
      expect(composer.sending, isTrue);
      expect(composer.input.value, draft);
      persisted.complete(false);
      await first;
      expect(composer.reply, message);
      expect(composer.input.value, draft);
      expect(drafts, isEmpty);
      await composer.submitText(() async => true);
      expect(composer.reply, isNull);
      expect(composer.input.text, isEmpty);
      expect(drafts, ['']);
      composer.dispose();
    },
  );

  testWidgets(
    'late enqueue preserves new text and the pause flush cancels debounce',
    (tester) async {
      final persisted = Completer<bool>();
      composer.startReply(message);
      final submitted = composer.submitText(() => persisted.future);
      composer.replaceText('  second draft');
      composer.changed('  second draft');
      composer.flushDraft();
      persisted.complete(true);
      await submitted;
      await tester.pump(const Duration(milliseconds: 500));
      expect(drafts, ['  second draft']);
      expect(composer.input.text, '  second draft');
      expect(composer.reply, isNull);
      composer.dispose();
    },
  );

  testWidgets(
    'an interrupted send that never persisted keeps its draft on exit',
    (tester) async {
      final persisted = Completer<bool>();
      final submitted = composer.submitText(() => persisted.future);
      composer.dispose();
      persisted.complete(false);
      await submitted;
      expect(drafts, [draft.text]);
    },
  );

  Future<void> submit() {
    edit = Completer<void>();
    composer.startEdit(message);
    final result = composer.submitEdit('Correction');
    composer.input.clear();
    composer.changed('');
    return result;
  }

  testWidgets('an edit never overwrites the draft while awaiting receipt', (
    tester,
  ) async {
    final result = submit();
    await tester.pump(const Duration(seconds: 1));
    expect(drafts, isEmpty);
    edit.complete();
    await result;
    expect(composer.input.value, draft);
    await tester.pump(const Duration(milliseconds: 450));
    expect(drafts, [draft.text]);
    composer.dispose();
  });

  testWidgets(
    'disabling drafts during debounce prevents persistence on close',
    (tester) async {
      var enabled = true;
      final controlled = RoomComposer(
        input: TextEditingController.fromValue(draft),
        isCurrent: () => true,
        canType: () => false,
        canDraft: () => enabled,
        saveDraft: (text) async => drafts.add(text),
        setTyping: (active) async => typing.add(active),
        saveEdit: (_, _) => edit.future,
      );
      controlled.changed(draft.text);
      enabled = false;
      await tester.pump(const Duration(seconds: 1));
      controlled.dispose();
      expect(drafts, isEmpty);
      expect(typing, isEmpty);
      composer.revoke();
      composer.dispose();
    },
  );

  testWidgets('a delayed edit receipt never clears newly typed text', (
    tester,
  ) async {
    final result = submit();
    composer.replaceText('New sentence');
    composer.changed('New sentence');
    edit.complete();
    await result;
    expect(composer.input.text, 'New sentence');
    await tester.pump(const Duration(milliseconds: 450));
    expect(drafts, ['New sentence']);
    composer.dispose();
  });

  testWidgets('a failed edit is retryable; replying restores the selection', (
    tester,
  ) async {
    final failed = expectLater(submit(), throwsStateError);
    edit.completeError(StateError('offline'));
    await failed;
    expect(composer.editing, isTrue);
    expect(composer.sending, isFalse);
    expect(composer.input.text, 'Correction');
    composer.startReply(message);
    expect(composer.input.value, draft);
    expect(composer.editing, isFalse);
    expect(composer.reply, message);
    composer.dispose();
    expect(drafts, [draft.text]);
  });

  testWidgets('revocation cancels pending drafts and typing writes', (
    tester,
  ) async {
    composer.changed(draft.text);
    composer.revoke();
    await tester.pump(const Duration(seconds: 5));
    expect(composer.input.text, isEmpty);
    composer.dispose();
    expect(drafts, isEmpty);
    expect(typing, [true]);
  });

  testWidgets('closing during an edit saves only the original draft', (
    tester,
  ) async {
    final result = submit();
    composer.dispose();
    edit.complete();
    await result;
    await tester.pump(const Duration(seconds: 5));
    expect(drafts, [draft.text]);
    expect(typing, isEmpty);
  });
}
