import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:material_ui/material_ui.dart';

bool requiresTogetherPremium(Object error) =>
    error is NovaMemberException &&
    error.code == 'permission-denied' &&
    error.message == 'premium_required';

Future<void> showTogetherOffer(BuildContext context) =>
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        backgroundColor: context.appColors.background,
        appBar: FluentAppBar(title: AppLocalizations.of(context).ntEntryTitle),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: TogetherOffer(
                refresh: () => Navigator.pop(context),
                closeOnReturn: true,
              ),
            ),
          ),
        ),
      ),
    ));

class TogetherOffer extends StatelessWidget {
  const TogetherOffer({super.key, required this.refresh, this.closeOnReturn = false});

  final bool closeOnReturn;

  final VoidCallback refresh;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return ListView(
      padding: EdgeInsets.all(AppSpacing.gutter(MediaQuery.sizeOf(context).width)),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppIcon(AppIcons.lock, color: colors.accent, size: AppIconSize.lg),
        ),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          header: true,
          child: Text(loc.ntEntryLock, style: colors.typography.title),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(loc.ntEntryPolicy, style: colors.typography.bodySub),
        const SizedBox(height: AppSpacing.lg),
        const TogetherPreviews(),
        const SizedBox(height: AppSpacing.lg),
        AppButton.primary(
          icon: AppIcons.crown,
          label: loc.ntEntryManage,
          expand: true,
          onPressed: () async {
            await MonetizationRoutes.open<void>(context, MonetizationRoutes.subscription);
            if (context.mounted && closeOnReturn) refresh();
          },
        ),
        AppButton.text(
          icon: AppIcons.refresh,
          label: loc.ntEntryRefresh,
          expand: true,
          onPressed: refresh,
        ),
      ],
    );
  }
}

class TogetherPreviews extends StatefulWidget {
  const TogetherPreviews({super.key});

  @override
  State<TogetherPreviews> createState() => _TogetherPreviewsState();
}

class _TogetherPreviewsState extends State<TogetherPreviews> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final items = [
      (AppIcons.playCircle, loc.ntEntryWatch, loc.ntEntryWatchPreview),
      (AppIcons.userGroup, loc.grTitle, loc.ntEntryCallsPreview),
      (AppIcons.tv01, loc.grPresent, loc.ntEntrySharePreview),
    ];
    Widget tile(Object icon, {bool active = false}) => Expanded(
      child: Container(
        margin: const EdgeInsets.all(AppSpacing.xs),
        decoration: BoxDecoration(
          color: active ? colors.accentSoft : colors.layer,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: active ? Border.all(color: colors.accent, width: 2) : null,
        ),
        alignment: Alignment.center,
        child: AppIcon(icon, color: active ? colors.accent : colors.text),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.layerAlt,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: SizedBox(
              height: 164,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Column(
                  children: [
                    if (_index == 1)
                      Expanded(child: Row(children: [
                        tile(AppIcons.userCircle, active: true),
                        tile(AppIcons.userCircle),
                      ]))
                    else
                      tile(items[_index].$1, active: true),
                    if (_index == 0)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.xs),
                        child: LinearProgressIndicator(value: .38, color: colors.accent),
                      ),
                    Expanded(
                      child: Row(children: [
                        tile(AppIcons.userCircle),
                        tile(AppIcons.userCircle, active: _index != 1),
                        if (_index != 1) tile(AppIcons.mic01),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final (i, item) in items.indexed)
              ChoiceChip(
                label: Text(item.$2),
                selected: _index == i,
                onSelected: (_) => setState(() => _index = i),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          liveRegion: true,
          child: Text(items[_index].$3, style: colors.typography.body),
        ),
      ],
    );
  }
}
