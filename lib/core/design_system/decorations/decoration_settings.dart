import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_draft.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../cards/nova_card.dart';
import 'event_decoration.dart';
import 'event_ornament.dart';

class NovaDecorationSettings extends StatelessWidget {
  const NovaDecorationSettings({super.key, required this.draft});
  final AppearanceDraft draft;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final store = NChatSettings.instance;
    final events = context.eventSchedule;
    final choices = {
      'auto': loc.nsAuto,
      'combined': loc.nsFestiveCombined,
      'christmas': loc.nsChristmas,
      'new_year': loc.nsNewYear,
      'off': loc.nciOff,
    };
    return ListenableBuilder(
      listenable: Listenable.merge([draft, store]),
      builder: (context, _) {
        final blocked =
            store.flag('disableDecorations') || store.flag('dataSaver');
        final saved = draft.get<String>('seasonalMode');
        final mode = draft.get<bool>('disableSeasonal')
            ? 'off'
            : choices.containsKey(saved)
            ? saved
            : 'auto';
        final now = context.eventTime;
        final previews = mode == 'auto'
            ? events.where((event) => event.endsAt.isAfter(now)).take(3)
            : [if (NovaEventDecoration.festive[mode] case final event?) event];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NChatSettingsRow(
              label: loc.nsSeasonal,
              value: blocked ? loc.nsDataLimit : choices[mode],
              onTap: blocked
                  ? null
                  : () async {
                      final selection = await AppBottomSheet.choose<String>(
                        context,
                        title: loc.nsSeasonal,
                        choices: choices,
                        selected: mode,
                      );
                      if (!context.mounted ||
                          selection == null ||
                          selection == mode ||
                          !draft.ownerMatches)
                        return;
                      draft.edit({
                        'disableSeasonal': selection == 'off',
                        if (selection != 'off') 'seasonalMode': selection,
                      });
                    },
            ),
            if (!blocked)
              for (final event in previews)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  child: NovaCard(
                    variant: NovaCardVariant.event,
                    seasonal: false,
                    padding: AppSpacing.cardInsets,
                    child: Row(
                      children: [
                        NovaEventOrnament(event: event, banner: true),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(
                            mode == 'auto'
                                ? loc.nsEventPreview(
                                    choices[event.id] ??
                                        switch (event.id) {
                                          'ramadan' => loc.nsRamadan,
                                          'eid_mubarak' => loc.nsEid,
                                          'halloween' => loc.nsHalloween,
                                          'valentine' => loc.nsValentine,
                                          'anniversary' => loc.nsAnniversary,
                                          _ => event.id.replaceAll('_', ' '),
                                        },
                                    event.startsAt.toLocal(),
                                    event.endsAt
                                        .subtract(
                                          const Duration(microseconds: 1),
                                        )
                                        .toLocal(),
                                  )
                                : loc.epPreview,
                            style: context.appColors.typography.body,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}
