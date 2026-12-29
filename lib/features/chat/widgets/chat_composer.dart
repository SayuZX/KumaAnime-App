import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/models/mention.dart';
import 'package:kumaanime/features/nchat/widgets/room_mentions.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/voice_notes.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

const int kChatTextLimit = 4096;
const int kChatCaptionLimit = 1024;
const int kChatCounterThreshold = 200;

class NChatInputBar extends StatefulWidget {
  const NChatInputBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSend,
    this.onCamera,
    this.onAttach,
    this.onSticker,
    this.pickerOpen = false,
    this.onVoice,
    this.onChanged,
    this.replyName = '',
    this.replyHandle = '',
    this.onTapReply,
    this.onPasteImage,
    this.sendOnEnter = false,
    this.replyText = '',
    this.onCancelReply,
    this.editing = false,
    this.onCancelEdit,
    this.enabled = true,
    this.blockedNotice = '',
    this.onVoiceNote,
    this.onVoiceFailed,
    this.onRecording,
    this.maxLength = kChatTextLimit,
    this.focusNode,
    this.forceSend = false,
    this.clearOnSend = true,
    this.sending = false,
    this.mentions,
    this.myUid = '',
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onSend;
  final VoidCallback? onCamera;
  final VoidCallback? onAttach;
  final VoidCallback? onSticker;
  final bool pickerOpen;
  final VoidCallback? onVoice;
  final ValueChanged<String>? onChanged;
  final String replyName;
  final String replyHandle;
  final VoidCallback? onTapReply;
  final ValueChanged<Uint8List?>? onPasteImage;
  final bool sendOnEnter;
  final String replyText;
  final VoidCallback? onCancelReply;
  final bool editing;
  final VoidCallback? onCancelEdit;
  final bool enabled;
  final String blockedNotice;
  final void Function(VoiceNoteTake take)? onVoiceNote;
  final void Function(String reason)? onVoiceFailed;
  final ValueChanged<bool>? onRecording;
  final int maxLength;
  final FocusNode? focusNode;

  final bool forceSend;
  final bool clearOnSend;
  final bool sending;
  final ValueListenable<MentionDirectory>? mentions;
  final String myUid;

  @override
  State<NChatInputBar> createState() => _NChatInputBarState();
}

class _NChatInputBarState extends State<NChatInputBar> {
  final _fieldKey = GlobalKey();
  FocusNode? _fallbackFocus;
  FocusNode get _focus => widget.focusNode ?? (_fallbackFocus ??= FocusNode());
  bool get _enabled => widget.enabled && widget.blockedNotice.isEmpty;
  bool _hasText = false;
  int? _remaining;
  String? _lastText;

  late final _voice = NChatRecordingController(
    onSend: (take) {
      if (!mounted ||
          !_enabled ||
          widget.editing ||
          widget.onVoiceNote == null) {
        unawaited(take.discard());
        return;
      }
      widget.onVoiceNote!(take);
    },
    onRecording: (value) => widget.onRecording?.call(value),
    onProblem: (problem) {
      if (!mounted || !_enabled) return;
      final loc = AppLocalizations.of(context);
      final reason = switch (problem) {
        VoiceProblem.denied => loc.msgVoiceNoPermission,
        VoiceProblem.unsupported => loc.ncVoiceUnsupported,
        VoiceProblem.short => loc.msgVoiceTooShort,
        VoiceProblem.cancelled => loc.msgVoiceCancelled,
        VoiceProblem.busy => loc.ncvBusy,
        VoiceProblem.failed => loc.ncvRecordError,
      };
      if (widget.onVoiceFailed == null) {
        AppNotification.warning(reason);
      } else {
        widget.onVoiceFailed!(reason);
      }
    },
  );
  bool get _recording => _voice.active;

  @override
  void initState() {
    super.initState();
    _updateTextState();
    widget.controller.addListener(_syncText);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && _voice.recorder != null) {
      if (_voice.recorder!.active) {
        unawaited(_voice.finish());
      } else {
        unawaited(_voice.discard());
      }
    }
  }

  @override
  void didUpdateWidget(covariant NChatInputBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switched = oldWidget.controller != widget.controller;
    if (switched) {
      oldWidget.controller.removeListener(_syncText);
      widget.controller.addListener(_syncText);
    }
    if (switched || oldWidget.maxLength != widget.maxLength) _updateTextState();
    if (_recording &&
        (!_enabled ||
            switched ||
            widget.editing ||
            widget.onVoiceNote == null ||
            oldWidget.myUid != widget.myUid)) {
      if (switched) oldWidget.onRecording?.call(false);
      unawaited(_voice.discard());
    }
    if (!_enabled) {
      if (_focus.hasFocus) _focus.unfocus();
    } else if (_bannerVisible(widget) &&
        (!_bannerVisible(oldWidget) || oldWidget.editing != widget.editing)) {
      _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncText);
    _voice.dispose();
    _fallbackFocus?.dispose();
    super.dispose();
  }

  bool _bannerVisible(NChatInputBar w) =>
      w.editing || w.replyName.isNotEmpty || w.replyText.isNotEmpty;

  void _updateTextState() {
    final text = widget.controller.text;
    _lastText = text;
    _hasText = text.trim().isNotEmpty;
    _remaining = widget.maxLength - text.length > kChatCounterThreshold
        ? null
        : widget.maxLength - text.characters.length;
    if ((_remaining ?? 0) > kChatCounterThreshold) _remaining = null;
  }

  void _syncText() {
    if (_lastText == widget.controller.text) return;
    final hadText = _hasText;
    final previous = _remaining;
    _updateTextState();
    if (hadText != _hasText || previous != _remaining) setState(() {});
  }

  void _submit() {
    if (!_enabled || widget.sending || _recording || (_remaining ?? 0) < 0)
      return;
    final text = widget.controller.text.trim();
    if (text.isEmpty && !widget.forceSend) return;
    widget.onSend(text);
    if (widget.clearOnSend) {
      widget.controller.clear();
      widget.onChanged?.call('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.itemTight,
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: widget.blockedNotice.isNotEmpty
                ? AppSurface(
                    color: NChatTokens.floatSolid,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(
                      widget.blockedNotice,
                      textAlign: TextAlign.center,
                      style: context.appColors.typography.bodySub,
                    ),
                  )
                : ListenableBuilder(
                    listenable: _voice,
                    builder: (_, _) => _composer(loc),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _composer(AppLocalizations loc) {
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: NChatLook.of(context).surface,
        borderRadius: BorderRadius.circular(NChatTokens.pillRadius),
        boxShadow: AppTokens.shadow(1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppAnimatedSize(
            alignment: Alignment.bottomCenter,
            duration: reduced ? Duration.zero : NChatTokens.normal,
            child: _bannerVisible(widget)
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                    child: GestureDetector(
                      onTap: widget.editing ? null : widget.onTapReply,
                      child: _buildBanner(loc),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (_remaining != null && !_recording)
            _buildCounter(loc, _remaining!),
          if (widget.mentions != null)
            RoomMentions(
              directory: widget.mentions!,
              controller: widget.controller,
              focus: _focus,
              myUid: widget.myUid,
              maxLength: widget.maxLength,
              onChanged: widget.onChanged,
              child: _buildRow(loc, reduced),
            )
          else
            _buildRow(loc, reduced),
        ],
      ),
    );
  }

  Widget _formatMenu(BuildContext context, EditableTextState editable) {
    final loc = AppLocalizations.of(context);
    final entries = <NChatFormat, String>{
      NChatFormat.bold: loc.msgFormatBold,
      NChatFormat.italic: loc.msgFormatItalic,
      NChatFormat.underline: loc.msgFormatUnderline,
      NChatFormat.strikethrough: loc.msgFormatStrikethrough,
      NChatFormat.monospace: loc.msgFormatMonospace,
      NChatFormat.link: loc.msgFormatLink,
    };
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: editable.contextMenuAnchors,
      buttonItems: [
        ...editable.contextMenuButtonItems,
        if (!widget.editing && widget.onPasteImage != null)
          ContextMenuButtonItem(
            label: loc.roomPasteImage,
            onPressed: () {
              editable.hideToolbar();
              widget.onPasteImage!(null);
            },
          ),
        if (!widget.controller.selection.isCollapsed &&
            (_remaining ?? widget.maxLength) >= 4)
          ContextMenuButtonItem(
            label: loc.roomSpoiler,
            onPressed: () {
              final current = widget.controller.value;
              final selection = current.selection;
              if (!selection.isValid) return;
              editable.hideToolbar();
              final next = current.text.replaceRange(
                selection.start,
                selection.end,
                '||${selection.textInside(current.text)}||',
              );
              widget.controller.value = TextEditingValue(
                text: next,
                selection: TextSelection.collapsed(offset: selection.end + 4),
              );
              widget.onChanged?.call(next);
            },
          ),
        if (!widget.controller.selection.isCollapsed)
          for (final entry in entries.entries)
            if ((_remaining ?? widget.maxLength) >=
                entry.key.open.length + entry.key.close.length)
              ContextMenuButtonItem(
                label: entry.value,
                onPressed: () {
                  final next = nchatApplyFormat(
                    widget.controller.value,
                    entry.key,
                  );
                  editable.hideToolbar();
                  widget.controller.value = next;
                  widget.onChanged?.call(next.text);
                },
              ),
      ],
    );
  }

  Widget _buildCounter(AppLocalizations loc, int remaining) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppSpacing.md, top: 2),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Text(
          loc.msgCharsLeft(remaining),
          style: AppTypography.caption.copyWith(
            color: remaining <= 0 ? AppTokens.danger : AppTokens.textSub,
            fontWeight: remaining <= 0 ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  Widget _buildBanner(AppLocalizations loc) {
    final editing = widget.editing;
    final title = editing
        ? loc.msgEditingMessage
        : widget.replyName.isNotEmpty
        ? loc.ncReplyTo(widget.replyName)
        : loc.ncReply;
    final body = widget.replyText;
    final onClose = editing ? widget.onCancelEdit : widget.onCancelReply;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
        decoration: BoxDecoration(
          color: NChatTokens.chipSelectedSurface,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 32,
              decoration: BoxDecoration(
                color: NChatTokens.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppTokens.text,
                    ),
                  ),
                  if (body.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          if (!editing && widget.replyHandle.isNotEmpty)
                            TextSpan(
                              text: '@${widget.replyHandle} ',
                              style: AppTypography.caption.copyWith(
                                color: AppTokens.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          TextSpan(text: body),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (onClose != null)
              AppIconButton(
                icon: AppIcons.cancel01,
                tooltip: loc.ncCancel,
                size: kMinInteractiveDimension,
                iconSize: AppIconSize.inline,
                onPressed: _enabled ? onClose : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(AppLocalizations loc, bool reduced) {
    final colors = context.appColors;
    final send =
        _hasText ||
        widget.forceSend ||
        widget.editing ||
        widget.onAttach == null;
    final canSend =
        _enabled &&
        !widget.sending &&
        (_hasText || widget.forceSend) &&
        (_remaining ?? 0) >= 0;
    final showMic = widget.onVoice != null || widget.onVoiceNote != null;
    final sticker = widget.onSticker;
    final emoji = sticker == null
        ? null
        : AppIconButton(
            tooltip: widget.pickerOpen ? loc.msgShowKeyboard : loc.msgTabEmoji,
            icon: widget.pickerOpen ? Icons.keyboard_outlined : AppIcons.smile,
            color: colors.textSub,
            onPressed: _enabled
                ? () {
                    _focus.unfocus();
                    sticker();
                  }
                : null,
          );
    final attach = widget.onAttach == null || widget.editing
        ? null
        : AppIconButton(
            icon: NovaIcons.add,
            iconSize: AppIconSize.lg,
            tooltip: loc.ncAttach,
            onPressed: _enabled ? widget.onAttach : null,
          );
    final camera = widget.onCamera == null
        ? null
        : AppIconButton(
            tooltip: loc.ncCamera,
            icon: AppIcons.camera01,
            onPressed: _enabled ? widget.onCamera : null,
          );
    final submit = AppIconButton(
      key: ValueKey(widget.editing),
      tooltip: widget.editing ? loc.ncSave : loc.ncSend,
      icon: widget.editing ? AppIcons.tick02 : NovaIcons.send,
      filled: true,
      size: 36,
      iconSize: 18,
      onPressed: canSend ? _submit : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 272 ||
            (constraints.maxWidth < 390 &&
                MediaQuery.textScalerOf(context).scale(16) >= 24);
        final field = ListenableBuilder(
          listenable: _focus,
          builder: (context, child) => AnimatedContainer(
            duration: reduced ? Duration.zero : NChatTokens.fast,
            curve: AppAnimations.curve,
            decoration: BoxDecoration(
              color: colors.layerAlt,
              border: Border.all(
                color: _focus.hasFocus ? colors.accentBorder : colors.stroke,
              ),
              borderRadius: BorderRadius.circular(AppRadius.xl),
            ),
            child: child,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: _field()),
              if (emoji != null && !compact)
                SizedBox.square(
                  dimension: AppSpacing.touchTarget,
                  child: emoji,
                ),
            ],
          ),
        );
        final controls = Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (_recording)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSpacing.xs,
                  ),
                  child: NChatRecordingStrip(controller: _voice),
                ),
              )
            else ...[
              if (attach != null) attach,
              if (compact && emoji != null) emoji,
              if (compact)
                const Spacer()
              else
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      attach == null ? 6 : 0,
                      4,
                      0,
                      4,
                    ),
                    child: field,
                  ),
                ),
              if (camera != null && !widget.editing) camera,
            ],
            if (_recording || (!send && showMic))
              KeyedSubtree(
                key: const ValueKey('voice-hold'),
                child: _voiceButton(loc),
              )
            else if (send)
              SizedBox.square(
                dimension: AppSpacing.touchTarget,
                child: reduced
                    ? Center(child: submit)
                    : TweenAnimationBuilder<double>(
                        tween: Tween(begin: .72, end: 1),
                        curve: NovaMotion.spring,
                        duration: NovaMotion.settle,
                        builder: (_, scale, child) =>
                            Transform.scale(scale: scale, child: child),
                        child: Center(child: submit),
                      ),
              ),
          ],
        );
        if (!compact) return controls;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_recording)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: field,
              ),
            controls,
          ],
        );
      },
    );
  }

  Widget _field() {
    void send() {
      if (widget.controller.value.isComposingRangeValid) return;
      _submit();
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
          includeRepeats: false,
        ): send,
        const SingleActivator(
          LogicalKeyboardKey.enter,
          meta: true,
          includeRepeats: false,
        ): send,
        if (widget.sendOnEnter)
          const SingleActivator(
            LogicalKeyboardKey.enter,
            includeRepeats: false,
          ): send,
        if (widget.mentions == null)
          const SingleActivator(LogicalKeyboardKey.escape): _focus.unfocus,
      },
      child: _ComposerTextField(
        fieldKey: _fieldKey,
        controller: widget.controller,
        focusNode: _focus,
        enabled: _enabled,
        onChanged: widget.onChanged,
        maxLength: widget.maxLength,
        hint: widget.hint,
        contextMenuBuilder: _formatMenu,
        submit: widget.sendOnEnter ? send : null,
        onPasteImage: widget.editing ? null : widget.onPasteImage,
      ),
    );
  }

  Widget _voiceButton(AppLocalizations loc) {
    if (widget.onVoiceNote == null) {
      return AppIconButton(
        tooltip: loc.ncVoiceNote,
        icon: AppIcons.mic01,
        size: kMinInteractiveDimension,
        color: context.appColors.text,
        onPressed: _enabled ? widget.onVoice : null,
      );
    }
    return NChatVoiceButton(
      controller: _voice,
      enabled: _enabled && !widget.sending,
      unfocus: _focus.unfocus,
    );
  }
}

/// Isolates [MediaQuery.viewInsetsOf] so keyboard animation frames only
/// recompute [TextField.maxLines] without rebuilding the entire input bar.
class _ComposerTextField extends StatelessWidget {
  const _ComposerTextField({
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onChanged,
    required this.maxLength,
    required this.hint,
    required this.contextMenuBuilder,
    required this.submit,
    required this.onPasteImage,
  });

  final GlobalKey fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final int maxLength;
  final String hint;
  final EditableTextContextMenuBuilder contextMenuBuilder;
  final VoidCallback? submit;
  final ValueChanged<Uint8List?>? onPasteImage;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final height =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final look = NChatLook.of(context);
    final textSize = look.fontSize > 0 ? look.fontSize : 16.0;
    final lineHeight = MediaQuery.textScalerOf(context).scale(textSize) * 1.3;
    return TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      onChanged: onChanged,
      minLines: 1,
      maxLines: (height * 0.26 / lineHeight).floor().clamp(1, 5),
      maxLength: maxLength,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      buildCounter: (
        _, {
        required currentLength,
        required isFocused,
        maxLength,
      }) => null,
      contextMenuBuilder: contextMenuBuilder,
      keyboardType: TextInputType.multiline,
      textInputAction: submit == null
          ? TextInputAction.newline
          : TextInputAction.send,
      onEditingComplete: submit,
      contentInsertionConfiguration: onPasteImage == null
          ? null
          : ContentInsertionConfiguration(
              allowedMimeTypes: const [
                'image/png',
                'image/jpeg',
                'image/webp',
                'image/gif',
              ],
              onContentInserted: (content) {
                if (content.data != null) onPasteImage!(content.data);
              },
            ),
      textCapitalization: TextCapitalization.sentences,
      cursorColor: NChatTokens.accent,
      style: palette.typography.body.copyWith(
        fontSize: textSize,
        fontFamily: look.fontFamily,
        height: 1.25,
      ),
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: hint,
        hintMaxLines: 1,
        hintStyle: palette.typography.bodySub.copyWith(
          fontSize: 15,
          height: 1.25,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 9, 4, 9),
      ),
    );
  }
}
