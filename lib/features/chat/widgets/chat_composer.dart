import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/models/mention.dart';
import 'package:kumaanime/features/nchat/widgets/room_mentions.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart'
    show roomMotion;
import 'package:kumaanime/features/nchat/chat_room/widgets/composer/composer_action.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/voice_notes.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

const int kChatTextLimit = 4096;
const int kChatCaptionLimit = 1024;
const int kChatCounterThreshold = 200;

class NChatMessageComposer extends StatefulWidget {
  const NChatMessageComposer({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSend,
    this.onCamera,
    this.onAttach,
    this.onSticker,
    this.pickerOpen = false,
    this.onVoiceStart,
    this.createRecorder = VoiceNoteRecorder.new,
    this.haptics,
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
    this.confirmLabel,
    this.attachmentCount = 0,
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
  final VoidCallback? onVoiceStart;
  final VoiceRecorderFactory createRecorder;
  final bool? haptics;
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
  final String? confirmLabel;
  final int attachmentCount;
  final bool clearOnSend;
  final bool sending;
  final ValueListenable<MentionDirectory>? mentions;
  final String myUid;

  @override
  State<NChatMessageComposer> createState() => _NChatMessageComposerState();
}

class _NChatMessageComposerState extends State<NChatMessageComposer> {
  final _fieldKey = GlobalKey();
  FocusNode? _fallbackFocus;
  FocusNode get _focus => widget.focusNode ?? (_fallbackFocus ??= FocusNode());
  bool get _enabled => widget.enabled && widget.blockedNotice.isEmpty;
  bool _hasText = false;
  int? _remaining;
  String? _lastText;

  late final _voice = NChatRecordingController(
    createRecorder: widget.createRecorder,
    haptics: () => widget.haptics ?? NChatSettings.instance.flag('haptics'),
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
      if (problem == VoiceProblem.cancelled) {
        AppNotification.info(reason);
      } else if (widget.onVoiceFailed != null) {
        widget.onVoiceFailed!(reason);
      } else {
        AppNotification.warning(reason);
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
    if (!TickerMode.valuesOf(context).enabled) _voice.suspend();
  }

  @override
  void didUpdateWidget(covariant NChatMessageComposer oldWidget) {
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

  bool _bannerVisible(NChatMessageComposer w) =>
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
    if (text.isEmpty && !widget.forceSend && widget.attachmentCount == 0)
      return;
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
    final look = NChatLook.of(context);
    final colors = look.colors;
    final motion = roomMotion(context);
    final surface = look.highContrast || look.opaque
        ? look.surface
        : switch (look.paperId) {
            'none' => colors.layerAlt,
            'gallery' || 'anime' || 'seasonal' => colors.sheet,
            'solid' || 'gradient' || 'dynamic' => colors.tint(
              look.color(look.paperKey('start'), look.background),
            ),
            _ => look.surface,
          };
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_bannerVisible(widget)) _buildBanner(loc),
        if (_remaining != null && !_recording) _buildCounter(loc, _remaining!),
        if (_recording)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: NChatRecordingStrip(controller: _voice),
          )
        else
          _buildRow(loc),
      ],
    );
    if (widget.mentions != null && !_recording) {
      content = RoomMentions(
        directory: widget.mentions!,
        controller: widget.controller,
        focus: _focus,
        myUid: widget.myUid,
        maxLength: widget.maxLength,
        onChanged: widget.onChanged,
        child: content,
      );
    }
    return TextFieldTapRegion(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: _focus,
              builder: (context, child) => Material(
                animationDuration: motion,
                animateColor: motion != Duration.zero,
                color: _focus.hasFocus ? colors.accentSoft : surface,
                borderRadius: BorderRadius.circular(NChatTokens.pillRadius),
                clipBehavior: Clip.antiAlias,
                elevation: look.simple ? 0 : NChatTokens.composerElevation,
                child: _shortcuts(child!),
              ),
              child: AppAnimatedSize(
                duration: motion,
                alignment: Alignment.bottomCenter,
                child: content,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          _action(loc),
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
      padding: const EdgeInsetsDirectional.only(
        end: AppSpacing.lg,
        top: AppSpacing.xs,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Text(
          loc.msgCharsLeft(remaining),
          style: context.appColors.typography.caption.copyWith(
            color: remaining <= 0
                ? context.appColors.danger
                : context.appColors.textSub,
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

    final colors = context.appColors;
    final tap = editing ? null : widget.onTapReply;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: AppSpacing.lg,
          end: AppSpacing.xs,
          top: AppSpacing.xs,
        ),
        child: Row(
          children: [
            AppIcon(
              editing ? AppIcons.edit02 : AppIcons.arrowTurnBackward,
              color: colors.accent,
              size: AppIconSize.inline,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: InkWell(
                onTap: tap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.touchTarget,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: colors.typography.bodyStrong.copyWith(
                          color: colors.accent,
                        ),
                      ),
                      if (body.isNotEmpty)
                        Text.rich(
                          TextSpan(
                            children: [
                              if (!editing && widget.replyHandle.isNotEmpty)
                                TextSpan(
                                  text: '@${widget.replyHandle} ',
                                  style: colors.typography.bodyStrong,
                                ),
                              TextSpan(text: body),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.typography.bodySub,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (onClose != null)
              AppIconButton(
                icon: AppIcons.cancel01,
                tooltip: loc.ncCancel,
                iconSize: AppIconSize.inline,
                onPressed: _enabled ? onClose : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(AppLocalizations loc) {
    final colors = context.appColors;
    final sticker = widget.onSticker;
    final emoji = sticker == null
        ? null
        : AppIconButton(
            tooltip: widget.pickerOpen ? loc.msgShowKeyboard : loc.msgTabEmoji,
            icon: widget.pickerOpen ? Icons.keyboard_outlined : AppIcons.smile,
            color: widget.pickerOpen ? colors.accent : colors.textSub,
            onPressed: _enabled
                ? () {
                    _focus.unfocus();
                    sticker();
                  }
                : null,
          );
    final enabled = _enabled && !widget.sending;
    final tools = [
      if (!widget.editing && widget.onAttach != null)
        AppIconButton(
          icon: NovaIcons.add,
          iconSize: AppIconSize.lg,
          tooltip: loc.ncAttach,
          color: colors.textSub,
          onPressed: enabled ? widget.onAttach : null,
        ),
      if (!widget.editing && widget.onCamera != null)
        AppIconButton(
          tooltip: loc.ncCamera,
          icon: AppIcons.camera01,
          color: colors.textSub,
          onPressed: enabled ? widget.onCamera : null,
        ),
    ];
    return LayoutBuilder(
      builder: (context, bounds) {
        final controls = tools.length + (emoji == null ? 0 : 1);
        final compact =
            controls != 0 &&
            bounds.maxWidth <
                AppSpacing.touchTarget * controls +
                    MediaQuery.textScalerOf(context)
                        .scale(AppSpacing.touchTarget * 2);
        final field = Padding(
          padding: EdgeInsetsDirectional.only(
            start: compact || emoji == null ? AppSpacing.lg : 0,
            end: compact || tools.isEmpty ? AppSpacing.lg : 0,
          ),
          child: _field(),
        );
        if (compact) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field,
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [if (emoji != null) emoji, ...tools],
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (emoji != null) emoji,
            Expanded(child: field),
            ...tools,
          ],
        );
      },
    );
  }

  void _imeSend() {
    widget.controller.clearComposing();
    final field = _fieldKey.currentContext;
    if (widget.mentions != null &&
        field != null &&
        Actions.maybeInvoke(field, const CompleteRoomMentionIntent()) == true)
      return;
    _submit();
  }

  void _keyboardSend() {
    final value = widget.controller.value;
    if (value.isComposingRangeValid && !value.composing.isCollapsed) return;
    _submit();
  }

  // Mention selection must consume Enter/Escape before the submit shortcuts.
  Widget _shortcuts(Widget child) => CallbackShortcuts(
    bindings: {
      if (_focus.hasFocus) ...{
        const SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
          includeRepeats: false,
        ): _keyboardSend,
        const SingleActivator(
          LogicalKeyboardKey.enter,
          meta: true,
          includeRepeats: false,
        ): _keyboardSend,
        if (widget.sendOnEnter)
          const SingleActivator(
            LogicalKeyboardKey.enter,
            includeRepeats: false,
          ): _keyboardSend,
        if (widget.mentions == null)
          const SingleActivator(LogicalKeyboardKey.escape): _focus.unfocus,
      },
    },
    child: child,
  );

  Widget _field() => _ComposerTextField(
    fieldKey: _fieldKey,
    controller: widget.controller,
    focusNode: _focus,
    enabled: _enabled,
    onChanged: widget.onChanged,
    maxLength: widget.maxLength,
    hint: widget.hint,
    contextMenuBuilder: _formatMenu,
    submit: widget.sendOnEnter ? _imeSend : null,
    onPasteImage: widget.editing ? null : widget.onPasteImage,
  );

  Widget _action(AppLocalizations loc) {
    final media = widget.attachmentCount > 0;
    final send = _hasText || media || widget.forceSend;
    final voice =
        _recording || (!send && !widget.editing && widget.onVoiceNote != null);
    final confirm = widget.editing || widget.confirmLabel != null;
    final label =
        widget.confirmLabel ??
        (widget.sending
            ? loc.ncSending
            : widget.editing
            ? loc.ncSave
            : media
            ? loc.ncAttachSendCount(widget.attachmentCount.toString())
            : loc.ncSend);
    return NChatComposerAction(
      count: widget.attachmentCount,
      child: voice && !widget.sending
          ? NChatVoiceRecorder(
              key: ValueKey((
                _voice.take != null,
                _recording && !_voice.holding,
              )),
              controller: _voice,
              enabled: _enabled,
              unfocus: () {
                _focus.unfocus();
                widget.onVoiceStart?.call();
              },
            )
          : AppIconButton(
              key: ValueKey((confirm, media, widget.sending)),
              tooltip: label,
              icon: widget.sending
                  ? AppIcons.hourglass
                  : confirm
                  ? AppIcons.tick02
                  : NovaIcons.send,
              filled: true,
              onPressed:
                  _enabled && !widget.sending && send && (_remaining ?? 0) >= 0
                  ? _submit
                  : null,
            ),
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
    final textSize = look.fontSize > 0
        ? look.fontSize
        : NChatTokens.messageFontSize.toDouble();
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(textSize) *
        AppTypography.bodyBase.height!;
    return TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      onChanged: onChanged,
      minLines: 1,
      maxLines: (height / 4 / lineHeight).floor().clamp(
        1,
        NChatTokens.composerLines,
      ),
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
      cursorColor: look.accent,
      style: palette.typography.body.copyWith(
        fontSize: textSize,
        fontFamily: look.fontFamily,
        fontFamilyFallback: AppTokens.emojiFallback,
      ),
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: hint,
        hintMaxLines: 1,
        hintStyle: palette.typography.bodySub.copyWith(
          fontSize: textSize,
          fontFamily: look.fontFamily,
          height: AppTypography.bodyBase.height,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
        contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      ),
    );
  }
}
