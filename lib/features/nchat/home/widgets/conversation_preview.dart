import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';

class ConversationPreview extends StatefulWidget {
  const ConversationPreview({
    super.key,
    required this.typing,
    required this.recordingUntil,
    required this.draft,
    required this.preview,
    required this.strong,
  });
  final bool typing, strong;
  final DateTime? recordingUntil;
  final String draft, preview;
  @override
  State<ConversationPreview> createState() => _ConversationPreviewState();
}

class _ConversationPreviewState extends State<ConversationPreview> {
  Timer? _expiry;
  Timer? _dots;
  ValueNotifier<int>? _count;
  bool _motion = false;
  bool _enabled = false;
  bool get recording => widget.recordingUntil?.isAfter(DateTime.now()) == true;
  static final _ellipsis = RegExp(r'[.…]+$');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = TickerMode.valuesOf(context).enabled;
    _motion = _enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        !NChatTokens.reduceMotion;
    _sync();
  }

  @override
  void didUpdateWidget(ConversationPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recordingUntil != widget.recordingUntil ||
        oldWidget.typing != widget.typing)
      _sync();
  }

  void _sync() {
    _expiry?.cancel();
    if (_enabled && recording) {
      _expiry = Timer(
        widget.recordingUntil!.difference(DateTime.now()),
        () => setState(_sync),
      );
    }
    if (_motion && (widget.typing || recording)) {
      final count = _count ??= ValueNotifier<int>(1);
      _dots ??= Timer.periodic(const Duration(milliseconds: 350), (_) {
        count.value = count.value % 3 + 1;
      });
    } else {
      _dots?.cancel();
      _dots = null;
    }
  }

  @override
  void dispose() {
    _dots?.cancel();
    _count?.dispose();
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final active = recording || widget.typing;
    final draft = widget.draft.isNotEmpty && !active;
    final value = recording
        ? loc.msgVoiceRecording
        : widget.typing
        ? loc.ncTyping
        : draft
        ? loc.homeDraft(nchatStripFormatting(widget.draft))
        : widget.preview;
    final label = active ? value.replaceFirst(_ellipsis, '') : value;
    final style = palette.typography.body.copyWith(
      color: active
          ? palette.accent
          : draft
          ? palette.danger
          : widget.strong
          ? palette.text
          : palette.textSub,
      height: 1.32,
      fontWeight: active || widget.strong ? FontWeight.w500 : FontWeight.w400,
    );
    Widget line(String text) =>
        Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    final content = Align(
      key: ValueKey((active, draft)),
      alignment: AlignmentDirectional.centerStart,
      child: !active || !_motion || _dots == null
          ? line(value)
          : Semantics(
              label: value,
              excludeSemantics: true,
              child: ValueListenableBuilder<int>(
                valueListenable: _count!,
                builder: (_, count, _) {
                  return Text.rich(
                    TextSpan(
                      text: '$label${'.' * count}',
                      children: [
                        TextSpan(
                          text: '.' * (3 - count),
                          style: const TextStyle(color: Colors.transparent),
                        ),
                      ],
                    ),
                    style: style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  );
                },
              ),
            ),
    );
    return _motion ? AppSwap(child: content) : content;
  }
}
