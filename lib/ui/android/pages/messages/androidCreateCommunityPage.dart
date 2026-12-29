import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/groups/space_editor.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

enum CommunityKind { group, channel, community }

extension CommunityKindInfo on CommunityKind {
  String get value {
    switch (this) {
      case CommunityKind.group:
        return 'group';
      case CommunityKind.channel:
        return 'channel';
      case CommunityKind.community:
        return 'community';
    }
  }

  String label(AppLocalizations loc) {
    switch (this) {
      case CommunityKind.group:
        return loc.ncKindGroup;
      case CommunityKind.channel:
        return loc.ncKindChannel;
      case CommunityKind.community:
        return loc.ncKindCommunity;
    }
  }

  String blurb(AppLocalizations loc) {
    switch (this) {
      case CommunityKind.group:
        return loc.ncKindGroupBlurb;
      case CommunityKind.channel:
        return loc.ncKindChannelBlurb;
      case CommunityKind.community:
        return loc.ncKindCommunityBlurb;
    }
  }
}

class AndroidCreateCommunityPage extends StatelessWidget {
  const AndroidCreateCommunityPage({super.key, this.initialKind});

  final CommunityKind? initialKind;

  static Future<Conversation?> open(
    BuildContext context, {
    CommunityKind? kind,
  }) {
    return NChatRoutes.push(
      context,
      AndroidCreateCommunityPage(initialKind: kind),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SpaceEditor.create(
      initialKind: (initialKind ?? CommunityKind.group).value,
      kinds: {
        for (final kind in CommunityKind.values)
          kind.value: (label: kind.label(loc), description: kind.blurb(loc)),
      },
    );
  }
}
