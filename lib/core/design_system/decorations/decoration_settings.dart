import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_draft.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../cards/nova_card.dart';
import 'event_decoration.dart';

class NovaDecorationSettings extends StatelessWidget {
  const NovaDecorationSettings({super.key, required this.draft});
  final AppearanceDraft draft;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final store = NChatSettings.instance;
    final events = context.eventSchedule;
    final choices = {false: loc.nsAuto, true: loc.nciOff};
    return ListenableBuilder(
      listenable: Listenable.merge([draft, store]),
      builder: (context, _) {
        final blocked =
            store.flag('disableDecorations') || store.flag('dataSaver');
        final disabled = draft.get<bool>('disableSeasonal');
        final now = context.eventTime;
        final previews = events
            .where((event) => event.endsAt.isAfter(now))
            .take(3);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NChatSettingsRow(
              label: loc.nsSeasonal,
              value: blocked ? loc.nsDataLimit : choices[disabled],
              onTap: blocked
                  ? null
                  : () async {
                      final selection = await AppBottomSheet.choose<bool>(
                        context,
                        title: loc.nsSeasonal,
                        choices: choices,
                        selected: disabled,
                      );
                      if (!context.mounted ||
                          selection == null ||
                          selection == disabled ||
                          !draft.ownerMatches)
                        return;
                      draft.change('disableSeasonal', selection);
                    },
            ),
            if (!blocked && !disabled)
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
                        AppIcon(AppIcons.calendar03, color: context.appColors.accent),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(
                            loc.nsEventPreview(
                              switch (event.id) {
                                NovaEventDecoration.nova2027 => loc.nsNova2027,
                                'ramadan' => loc.nsRamadan,
                                'eid_mubarak' => loc.nsEid,
                                'halloween' => loc.nsHalloween,
                                'valentine' => loc.nsValentine,
                                'anniversary' => loc.nsAnniversary,
                                _ => event.id.replaceAll('_', ' '),
                              },
                              event.startsAt.toLocal(),
                              event.endsAt
                                  .subtract(const Duration(microseconds: 1))
                                  .toLocal(),
                            ),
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
