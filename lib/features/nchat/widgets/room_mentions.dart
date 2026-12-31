import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/models/mention.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A mobile keyboard action doesn't dispatch a hardware Enter key event.
class CompleteRoomMentionIntent extends Intent {
  const CompleteRoomMentionIntent();
}

class RoomMentions extends StatefulWidget {
  const RoomMentions({
    super.key,
    required this.directory,
    required this.controller,
    required this.focus,
    required this.myUid,
    required this.maxLength,
    required this.onChanged,
    required this.child,
  });

  final ValueListenable<MentionDirectory> directory;
  final TextEditingController controller;
  final FocusNode focus;
  final String myUid;
  final int maxLength;
  final ValueChanged<String>? onChanged;
  final Widget child;

  @override
  State<RoomMentions> createState() => _RoomMentionsState();
}

class _RoomMentionsState extends State<RoomMentions> {
  final _scroll = ScrollController(keepScrollOffset: false);
  int _selected = 0;
  TextEditingValue? _dismissed;
  String? _query;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pick(MentionCandidate candidate) {
    final controller = widget.controller;
    final token = MentionToken.at(controller.value);
    if (token == null ||
        widget.directory.value.byHandle[candidate.handle] != candidate.uid)
      return;
    final updated = token.complete(controller.text, candidate.handle);
    if (updated.text.characters.length > widget.maxLength) {
      AppNotification.warning(AppLocalizations.of(context).epTextTooLong);
      return;
    }
    _dismissed = updated;
    controller.value = updated;
    widget.onChanged?.call(updated.text);
    widget.focus.requestFocus();
  }

  KeyEventResult _key(
    KeyEvent event,
    List<MentionCandidate> matches,
    double row,
  ) {
    final keyboard = HardwareKeyboard.instance;
    if (!widget.focus.hasFocus ||
        event is KeyUpEvent ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed ||
        (widget.controller.value.isComposingRangeValid &&
            !widget.controller.value.composing.isCollapsed)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _dismissed = widget.controller.value);
    } else if (key == LogicalKeyboardKey.tab ||
        key == LogicalKeyboardKey.enter) {
      _pick(matches[_selected]);
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      setState(
        () => _selected =
            (_selected + (key == LogicalKeyboardKey.arrowUp ? -1 : 1)) %
            matches.length,
      );
      if (_scroll.hasClients) {
        final position = _scroll.position;
        final top = row * _selected;
        final last = top + row - position.viewportDimension;
        if (top < position.pixels) {
          _scroll.jumpTo(top);
        } else if (last > position.pixels) {
          _scroll.jumpTo(last);
        }
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.controller,
      widget.focus,
      widget.directory,
    ]),
    child: widget.child,
    builder: (context, child) {
      final value = widget.controller.value;
      if (value != _dismissed) _dismissed = null;
      final token = widget.focus.hasFocus && _dismissed == null
          ? MentionToken.at(value)
          : null;
      final matches = token == null
          ? const <MentionCandidate>[]
          : widget.directory.value
                .matches(token.query, widget.myUid)
                .toList(growable: false);
      if (token?.query != _query || _selected >= matches.length) _selected = 0;
      _query = token?.query;
      final colors = context.appColors;
      final height =
          MediaQuery.sizeOf(context).height -
          MediaQuery.viewInsetsOf(context).bottom;
      final extent =
          MediaQuery.textScalerOf(context).scale(16) * 1.4 + AppSpacing.lg;
      final row = extent < kMinInteractiveDimension
          ? kMinInteractiveDimension
          : extent;
      return Actions(
        actions: {
          CompleteRoomMentionIntent: CallbackAction<CompleteRoomMentionIntent>(
            onInvoke: (_) {
              if (matches.isEmpty || !widget.focus.hasFocus) return false;
              _pick(matches[_selected]);
              return true;
            },
          ),
        },
        child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (matches.isNotEmpty) return _key(event, matches, row);
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape &&
              widget.focus.hasFocus) {
            widget.focus.unfocus();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (matches.isNotEmpty)
              TextFieldTapRegion(
                child: Material(
                  color: Colors.transparent,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: (height * .26).clamp(row, row * 4),
                    ),
                    child: ListView.builder(
                      key: ValueKey(_query),
                      controller: _scroll,
                      primary: false,
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemExtent: row,
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final member = matches[i];
                        return Semantics(
                          key: ValueKey(member.uid),
                          selected: i == _selected,
                          button: true,
                          child: InkWell(
                            canRequestFocus: false,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            onTap: () => _pick(member),
                            child: Ink(
                              color: i == _selected ? colors.layerAlt : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                              ),
                              child: Row(
                                children: [
                                  ExcludeSemantics(
                                    child: FluentAvatar(
                                      avatar: member.avatar,
                                      name: member.name,
                                      userId: member.uid,
                                      inChat: true,
                                      size: 28,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Flexible(
                                    child: NovaNameplate(
                                      uid: member.uid,
                                      child: Text(
                                        member.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: colors.typography.body,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Flexible(
                                    child: Text(
                                      '@${member.handle}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: colors.typography.bodySub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            KeyedSubtree(key: const ValueKey('input'), child: child!),
          ],
        ),
        ),
      );
    },
  );
}
