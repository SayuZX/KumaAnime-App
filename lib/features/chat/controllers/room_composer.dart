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
  bool _restoring = false;
  int _changes = 0;
  Timer? _draftTimer;
  Timer? _typingTimer;
  DateTime? _lastTyping;

  ChatMessage? get reply => _reply;
  bool get editing => _editing != null;
  bool get sending => _sending;
  bool get _current => !_closed && isCurrent();

  Future<void> restore(Future<String> draft) async {
    final revision = _changes;
    _restoring = true;
    try {
      final text = await draft;
      if (_current &&
          !editing &&
          !_sending &&
          revision == _changes &&
          input.text.isEmpty &&
          text.isNotEmpty &&
          (canDraft?.call() ?? true)) {
        replaceText(text);
      }
    } finally {
      _restoring = false;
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
    if (_sending) return;
    _draftTimer?.cancel();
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
    if (saved != null) input.value = saved;
    changed(input.text);
  }

  void cancelEdit() {
    _restoreDraft();
    notifyListeners();
  }

  Future<void> submitEdit(String text) async {
    final message = _editing!;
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

  void changed(String value) {
    if (!_current) return;
    _changes++;
    _draftTimer?.cancel();
    // While editing, the draft belongs to the pre-edit selection.
    if (_beforeEdit == null && (canDraft?.call() ?? true)) {
      _draftTimer = Timer(const Duration(milliseconds: 450), () {
        if (_current && (canDraft?.call() ?? true)) unawaited(saveDraft(value));
      });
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
    if (!_current ||
        (_restoring && _changes == 0) ||
        !(canDraft?.call() ?? true))
      return;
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
