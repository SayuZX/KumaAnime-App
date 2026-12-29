import 'package:collection/collection.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class BoardBallot extends StatelessWidget {
  const BoardBallot({
    super.key,
    required this.options,
    required this.votes,
    required this.selected,
    required this.closed,
    required this.onVote,
  });
  final List<String> options;
  final List<int> votes;
  final int? selected;
  final bool closed;
  final ValueChanged<int>? onVote;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final total = votes.sum;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, label) in options.indexed)
          Semantics(
            selected: selected == index,
            child: TextButton(
              onPressed: onVote != null && !closed && selected != index ? () => onVote!(index) : null,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
              ),
              child: Row(
                children: [
                  AppIcon(
                    selected == index ? AppIcons.checkmarkCircle01 : AppIcons.circle,
                    color: selected == index ? colors.accent : colors.textSub,
                    size: AppIconSize.sm,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(label, style: colors.typography.body)),
                  const SizedBox(width: AppSpacing.sm),
                  Text('${votes[index]}', style: colors.typography.bodyStrong),
                ],
              ),
            ),
          ),
        Text(
          '${closed ? loc.ncPollClosedNote : loc.ncPollPublicNote} · ${loc.ncPollVotesCount('$total')}',
          style: colors.typography.caption,
        ),
      ],
    );
  }
}
