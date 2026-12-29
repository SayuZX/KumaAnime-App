import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class NChatCaptionSheet extends StatefulWidget {
  const NChatCaptionSheet({
    super.key,
    required this.localPath,
    required this.isVideo,
  });

  final String localPath;
  final bool isVideo;

  static Future<String?> show(
    BuildContext context, {
    required String localPath,
    bool isVideo = false,
  }) {
    return AppBottomSheet.show<String>(
      context,
      scrollable: false,
      heightFactor: 0.62,
      child: NChatCaptionSheet(localPath: localPath, isVideo: isVideo),
    );
  }

  @override
  State<NChatCaptionSheet> createState() => _NChatCaptionSheetState();
}

class _NChatCaptionSheetState extends State<NChatCaptionSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(NChatTokens.mediaRadius),
            child: Container(
              constraints: const BoxConstraints(minHeight: 160),
              color: palette.layerAlt,
              alignment: Alignment.center,
              child: widget.isVideo
                  ? Padding(
                      padding: const EdgeInsets.all(AppSpacing.xxl),
                      child: AppIcon(
                        AppIcons.playCircle,
                        size: AppIconSize.illustration,
                        color: palette.text,
                      ),
                    )
                  : Image.file(
                      File(widget.localPath),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Padding(
                        padding: const EdgeInsets.all(AppSpacing.xxl),
                        child: AppIcon(
                          AppIcons.imageNotFound01,
                          size: AppIconSize.illustration,
                          color: palette.textSub,
                        ),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) {
            final remaining = kChatCaptionLimit - value.text.characters.length;
            if (remaining > kChatCounterThreshold) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs, bottom: AppSpacing.xs),
              child: Text(
                loc.msgCharsLeft(remaining),
                textAlign: TextAlign.end,
                style: palette.typography.caption.copyWith(
                  color: remaining <= 0 ? palette.danger : palette.textSub,
                ),
              ),
            );
          },
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Container(
                constraints: const BoxConstraints(maxHeight: 110),
                decoration: BoxDecoration(
                  color: palette.layer,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: palette.stroke),
                ),
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: kChatCaptionLimit,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  buildCounter: (_,
                          {required currentLength,
                          required isFocused,
                          maxLength}) =>
                      null,
                  cursorColor: NChatTokens.accent,
                  style: palette.typography.body,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: loc.msgCaptionHint,
                    hintStyle: palette.typography.bodySub,
                    filled: false,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 11,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppIconButton(
              icon: AppIcons.sent,
              filled: true,
              tooltip: loc.ncSend,
              onPressed: _send,
            ),
          ],
        ),
      ],
    );
  }
}
