import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/pages/nova_cosmetic_picker.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class AvatarDecorationTile extends StatelessWidget {
  const AvatarDecorationTile({super.key});

  @override
  Widget build(BuildContext context) {
    return FluentNavTile(
      icon: AppIcons.sparkles,
      title: AppLocalizations.of(context).decorationStore,
      description: AppLocalizations.of(context).epAvatarDecoration,
      onTap: () {
        FocusScope.of(context).unfocus();
        Navigator.of(context).push<void>(customizationRoute(const NovaCosmeticPicker()));
      },
    );
  }
}
