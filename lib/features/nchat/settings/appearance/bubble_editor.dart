import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import 'appearance_draft.dart';
import 'appearance_look.dart';
import 'editor_controls.dart';

class BubbleEditor extends StatelessWidget {
  const BubbleEditor({super.key, required this.draft, required this.onReset});
  final AppearanceDraft draft;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final controls = EditorControls(context, draft);
    final loc = controls.loc;
    final look = NChatLook.of(context);
    final incoming = look.bubble(false);
    final outgoing = look.bubble(true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        controls.group(loc.naBubbles, [
          controls.choice<String>('style', loc.naStyle, {
            'nova': loc.naNova,
            'classic': loc.naClassic,
            'rounded': loc.naRounded,
            'compact': loc.naCompact,
            'minimal': loc.naMinimal,
            'gradient': loc.naSoft,
            'glass': loc.naGlass,
            'custom': loc.naCustom,
          }, onChosen: draft.preset),
          controls.color('incomingColor', loc.naIncoming, incoming.fill),
          controls.color('outgoingColor', loc.naOutgoing, outgoing.fill),
          controls.color(
            'incomingEnd',
            loc.naIncomingEnd,
            incoming.end ?? incoming.fill,
          ),
          controls.color(
            'outgoingEnd',
            loc.naOutgoingEnd,
            outgoing.end ?? outgoing.fill,
          ),
          controls.color('text', loc.naText, incoming.text),
          if (incoming.adjusted || outgoing.adjusted)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: AppSpacing.cardInsets,
                child: Text(
                  loc.naContrast,
                  style: context.appColors.typography.bodySub,
                ),
              ),
            ),
        ]),
        controls.group(loc.naShape, [
          controls.slider(
            'bubbleRadius',
            loc.naRadius,
            inherited: NChatTokens.bubbleRadius.toInt(),
          ),
          controls.slider('padding', loc.naPadding),
          controls.slider('spacing', loc.naSpacing),
          controls.toggle('tail', loc.naTail),
          if (!look.opaque && !look.highContrast)
            controls.slider('opacity', loc.naOpacity, percent: true),
          controls.color('border', loc.naBorder, look.colors.strokeStrong),
          controls.slider('borderWidth', loc.naBorderWidth),
          controls.slider('shadow', loc.naShadow, percent: true),
        ]),
        controls.group(loc.naDetails, [
          controls.color('timestamp', loc.naTime, incoming.timestamp),
          controls.color('receipt', loc.naRead, outgoing.receipt),
          controls.color('reply', loc.naReply, incoming.reply),
          controls.color('reaction', loc.naReaction, look.reactionBackground),
          controls.toggle('compactLinks', loc.naLinks),
          controls.toggle('group', loc.naGroup),
          NChatSettingsRow(
            icon: AppIcons.refresh,
            destructive: true,
            label: loc.naResetBubbles,
            onTap: onReset,
          ),
        ]),
      ],
    );
  }
}
