import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaChatCard;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

enum NChatForwardPreviewAction { send, changeRecipient, cancel }

class NChatForwardPreviewResult {
  const NChatForwardPreviewResult({
    required this.action,
    required this.hideSender,
    required this.hideCaption,
    required this.caption,
  });

  final NChatForwardPreviewAction action;
  final bool hideSender;
  final bool hideCaption;
  final String caption;
}

class NChatForwardPreviewPage extends StatefulWidget {
  const NChatForwardPreviewPage({
    super.key,
    required this.messages,
    required this.recipients,
    required this.previewOf,
    required this.senderNameOf,
    required this.wallpaperId,
    required this.initialHideSender,
    required this.initialHideCaption,
    required this.initialCaption,
  });

  final List<ChatMessage> messages;
  final List<NChatForwardTarget> recipients;
  final String Function(ChatMessage message) previewOf;
  final String Function(ChatMessage message) senderNameOf;
  final String wallpaperId;
  final bool initialHideSender;
  final bool initialHideCaption;
  final String initialCaption;

  @override
  State<NChatForwardPreviewPage> createState() =>
      _NChatForwardPreviewPageState();
}

class _NChatForwardPreviewPageState extends State<NChatForwardPreviewPage> {
  late bool _hideSender = widget.initialHideSender;
  late bool _hideCaption = widget.initialHideCaption;
  late final _caption = TextEditingController(text: widget.initialCaption);
  late final _canHideCaption = widget.messages.any(hasForwardCaption);
  late final _canHideSender = widget.messages.any(
    (message) => !message.hidesForwardedSender,
  );
  bool _applied = false;
  bool _closing = false;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _finish(NChatForwardPreviewAction action) {
    if (_closing || (action == NChatForwardPreviewAction.send && !_applied))
      return;
    _closing = true;
    Navigator.of(context).pop(
      NChatForwardPreviewResult(
        action: action,
        hideSender: _hideSender,
        hideCaption: _hideCaption,
        caption: _caption.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: loc.msgForwardTitle,
        subtitle: loc.msgForwardSubtitle,
        onBack: () => _finish(NChatForwardPreviewAction.changeRecipient),
      ),
      body: NChatWallpaper.build(
        widget.wallpaperId,
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: NChatTokens.maxComposerWidth,
              ),
              child: ListView.builder(
                reverse: true,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                itemCount: widget.messages.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) return _controls(loc);
                  final original =
                      widget.messages[widget.messages.length - index];
                  final message = forwardPreview(
                    original,
                    hideCaption: _hideCaption,
                  );
                  return Semantics(
                    label: widget.previewOf(message),
                    child: IgnorePointer(
                      child: NChatBubble(
                        key: ValueKey('forward-preview-${message.id}'),
                        message: message,
                        mine: true,
                        delivery: NChatDelivery.sent,
                        canPlayVoice: false,
                        showTail: index == 1,
                        forwarded: true,
                        forwardedFrom:
                            _hideSender || original.hidesForwardedSender
                            ? ''
                            : widget.senderNameOf(original),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls(AppLocalizations loc) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: AppSpacing.sm,
    ),
    child: NovaChatCard(
      padding: AppSpacing.cardInsets,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  loc.nfwdRecipients,
                  style: AppTypography.bodyStrong,
                ),
              ),
              IconButton(
                key: const ValueKey('nchat-forward-change-recipient'),
                tooltip: loc.msgForwardChangeRecipient,
                icon: AppIcon(AppIcons.userSwitch, color: AppTokens.text),
                onPressed: () =>
                    _finish(NChatForwardPreviewAction.changeRecipient),
              ),
              IconButton(
                key: const ValueKey('nchat-forward-cancel'),
                tooltip: loc.msgForwardCancel,
                icon: AppIcon(AppIcons.cancel01, color: AppTokens.danger),
                onPressed: () => _finish(NChatForwardPreviewAction.cancel),
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final target in widget.recipients)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: AppSpacing.lg,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FluentAvatar(
                          name: target.name,
                          avatar: target.avatar,
                          size: AppSpacing.xxxl,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(target.name, style: AppTypography.body),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('nchat-forward-caption'),
            controller: _caption,
            maxLength: 1000,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            style: AppTypography.body,
            decoration: InputDecoration(
              labelText: loc.nfwdNote,
              labelStyle: AppTypography.bodySub,
              isDense: true,
              counterText: '',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
            ),
            onChanged: (_) {
              if (_applied) setState(() => _applied = false);
            },
          ),
          if (_canHideSender)
            _toggle(
              'nchat-forward-hide-sender',
              loc.msgForwardHideSender,
              _hideSender,
              (value) => _hideSender = value,
            ),
          if (_canHideCaption)
            _toggle(
              'nchat-forward-hide-caption',
              loc.msgForwardHideCaption,
              _hideCaption,
              (value) => _hideCaption = value,
            ),
          const SizedBox(height: AppSpacing.sm),
          if (_applied)
            AppButton.primary(
              key: const ValueKey('nchat-forward-send'),
              label: loc.ncSend,
              icon: AppIcons.sent,
              expand: true,
              onPressed: () => _finish(NChatForwardPreviewAction.send),
            )
          else
            AppButton.secondary(
              key: const ValueKey('nchat-forward-apply'),
              label: loc.msgForwardApply,
              icon: AppIcons.checkmarkCircle02,
              expand: true,
              onPressed: () {
                FocusScope.of(context).unfocus();
                setState(() => _applied = true);
              },
            ),
        ],
      ),
    ),
  );

  Widget _toggle(
    String key,
    String label,
    bool selected,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile.adaptive(
    key: ValueKey(key),
    contentPadding: EdgeInsets.zero,
    title: Text(label, style: AppTypography.body),
    value: selected,
    onChanged: (value) => setState(() {
      _applied = false;
      onChanged(value);
    }),
  );
}
