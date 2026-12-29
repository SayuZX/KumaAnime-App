import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

/// Owns the room's input and timers. Text changes go to [input] listeners;
/// only changes to the reply, edit or submission state rebuild the footer.
class RoomComposer extends ChangeNotifier {
  RoomComposer({
    required this.input,
    required this.isCurrent,
    required this.canType,
    required this.saveDraft,
    required this.setTyping,
    required this.saveEdit,
    this.canDraft,
  });

  final TextEditingController input;
  final bool Function() isCurrent;
  final bool Function() canType;
  final Future<void> Function(String text) saveDraft;
  final bool Function()? canDraft;
  final Future<void> Function(bool typing) setTyping;
  final Future<void> Function(String messageId, String text) saveEdit;

  ChatMessage? _reply;
  ChatMessage? _editing;
  TextEditingValue? _beforeEdit;
  bool _sending = false;
  bool _closed = false;
  bool _draftKnown = true;
  int _changes = 0;
  Timer? _draftTimer;
  Timer? _typingTimer;
  DateTime? _lastTyping;

  ChatMessage? get reply => _reply;
  bool get editing => _editing != null;
  String get originalText => _editing?.text ?? '';
  bool get sending => _sending;
  bool get _current => !_closed && isCurrent();

  Future<void> restore(Future<String> draft) async {
    _draftKnown = input.text.isNotEmpty;
    final text = await draft;
    if (!_current || _draftKnown || !(canDraft?.call() ?? true)) return;
    _draftKnown = true;
    if (text.isEmpty) return;
    // Opening an edit while Hive loads must not discard the underlying draft.
    if (_beforeEdit != null) {
      _beforeEdit = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    } else if (input.text.isEmpty) {
      replaceText(text);
    }
  }

  // Keep the text and quote until the outbox is durable, not until server ACK.
  Future<void> submitText(Future<bool> Function() enqueue) async {
    if (!_current || _sending || editing || input.text.trim().isEmpty) return;
    final revision = _changes;
    final quote = _reply;
    _sending = true;
    stopTyping();
    notifyListeners();
    try {
      if (!await enqueue() || !_current) return;
      if (identical(_reply, quote)) _reply = null;
      if (revision == _changes) {
        _draftTimer?.cancel();
        input.clear();
        _changes++;
        if (canDraft?.call() ?? true) await saveDraft('');
      }
    } finally {
      if (_current) {
        _sending = false;
        notifyListeners();
      }
    }
  }

  void replaceText(String text) {
    _changes++;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// The picker edits outside EditableText, so it must apply the same grapheme
  /// limit and draft/typing rules. An empty replacement is a backspace.
  bool applyPickerInput(String replacement, {required int maxLength}) {
    if (!_current) return false;
    final value = input.value;
    final range = value.selection;
    final end = range.isValid ? range.end : value.text.length;
    var start = range.isValid ? range.start : end;
    if (replacement.isEmpty && start == end) {
      if (start == 0) return true;
      start -= value.text.substring(0, start).characters.last.length;
    }
    final text = value.text.replaceRange(start, end, replacement);
    if (replacement.isNotEmpty && text.length > maxLength &&
        text.characters.length > maxLength) return false;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + replacement.length),
    );
    changed(text);
    return true;
  }

  void startReply(ChatMessage message) {
    if (_sending) return;
    if (editing) _restoreDraft();
    _reply = message;
    notifyListeners();
  }

  void cancelReply() {
    if (_reply == null) return;
    _reply = null;
    notifyListeners();
  }

  void startEdit(ChatMessage message) {
    if (!_current || _sending) return;
    stopTyping();
    if (_draftTimer?.isActive == true) flushDraft();
    _beforeEdit ??= input.value;
    _editing = message;
    _reply = null;
    replaceText(message.text);
    notifyListeners();
  }

  void _restoreDraft() {
    final saved = _beforeEdit;
    _beforeEdit = null;
    _editing = null;
    stopTyping();
    if (saved != null) input.value = saved;
    if (_draftKnown) _scheduleDraft(input.text);
  }

  void cancelEdit() {
    if (!editing || _sending) return;
    _restoreDraft();
    notifyListeners();
  }

  Future<void> submitEdit(String text) async {
    final message = _editing;
    if (!_current || message == null || _sending || text.trim().isEmpty) return;
    stopTyping();
    _sending = true;
    _editing = null;
    input.clear();
    notifyListeners();
    try {
      await saveEdit(message.id, text);
      if (_current) {
        if (input.text.isEmpty) {
          _restoreDraft();
        } else {
          _beforeEdit = null;
          changed(input.text);
        }
      }
    } catch (_) {
      if (_current) {
        if (input.text.isEmpty) {
          replaceText(text);
          _editing = message;
          _reply = null;
        } else {
          _beforeEdit = null;
          changed(input.text);
        }
      }
      rethrow;
    } finally {
      if (_current) {
        _sending = false;
        notifyListeners();
      }
    }
  }

  void _scheduleDraft(String value) {
    _draftTimer?.cancel();
    if (!(canDraft?.call() ?? true)) return;
    _draftTimer = Timer(const Duration(milliseconds: 450), () {
      if (_current && (canDraft?.call() ?? true)) unawaited(saveDraft(value));
    });
  }

  void changed(String value) {
    if (!_current) return;
    _changes++;
    if (_beforeEdit == null) {
      _draftKnown = true;
      _scheduleDraft(value);
    }
    if (value.trim().isEmpty || !canType()) {
      stopTyping();
      return;
    }
    final now = DateTime.now();
    if (_lastTyping == null ||
        now.difference(_lastTyping!) >= const Duration(seconds: 3)) {
      _lastTyping = now;
      unawaited(setTyping(true));
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 4), stopTyping);
  }

  void stopTyping() {
    _typingTimer?.cancel();
    if (_lastTyping == null) return;
    _lastTyping = null;
    if (_current) unawaited(setTyping(false));
  }

  void flushDraft() {
    _draftTimer?.cancel();
    if (!_current || !_draftKnown || !(canDraft?.call() ?? true)) return;
    unawaited(saveDraft(_beforeEdit?.text ?? input.text));
  }

  void revoke() {
    _closed = true;
    _draftTimer?.cancel();
    stopTyping();
    input.clear();
  }

  @override
  void dispose() {
    stopTyping();
    flushDraft();
    _closed = true;
    input.dispose();
    super.dispose();
  }
}
