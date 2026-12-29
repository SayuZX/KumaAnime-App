import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/avatar_decoration.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class AvatarDecorationTile extends StatelessWidget {
  const AvatarDecorationTile({
    super.key,
    this.imageUrl,
    this.nameController,
    this.enabled = true,
    this.initialSlot = DecorationSlot.avatar,
  });

  final String? imageUrl;
  final TextEditingController? nameController;
  final bool enabled;
  final DecorationSlot initialSlot;

  @override
  Widget build(BuildContext context) {
    return FluentNavTile(
      icon: AppIcons.sparkles,
      title: AppLocalizations.of(context).epAvatarDecoration,
      onTap: enabled ? () => _open(context) : null,
    );
  }

  void _open(BuildContext context) {
    FocusScope.of(context).unfocus();
    final name = nameController?.text.trim();
    final picker = NovaCosmeticPicker(
      initialSlot: initialSlot,
      imageUrl: imageUrl,
      name: name == null || name.isEmpty ? null : name,
    );
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => picker));
  }
}
