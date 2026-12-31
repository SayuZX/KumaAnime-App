import 'package:flutter/services.dart' show HapticFeedback;
import 'package:kumaanime/core/app/runtimeDatas.dart' show currentUserSettings;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart' show ChatDecorationStrings;
import 'package:kumaanime/features/nchat/settings/widgets/preference.dart' show applySettings;
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/controllers/decoration_controller.dart';
import '../models/decoration_model.dart';
import '../widgets/decoration_preview.dart';

class DecorationSettings extends StatelessWidget {
  const DecorationSettings({
    super.key,
    this.imageUrl,
    this.name,
    this.previewId,
  });

  final String? imageUrl;
  final String? name;
  final String? previewId;

  Future<void> _update(DecorationPreferences next, bool id) async {
    if (currentUserSettings?.hapticFeedback != false) {
      HapticFeedback.selectionClick();
    }
    try {
      await DecorationController.instance.updatePreferences(next);
    } on Exception {
      AppNotification.error(
        id ? 'Pengaturan gagal disimpan.' : 'Could not save your settings.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName == 'id';
    final colors = context.appColors;
    final controller = DecorationController.instance;
    final settings = NChatSettings.instance;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: FluentAppBar(
        title: id ? 'Pengaturan dekorasi' : 'Decoration settings',
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final prefs = controller.preferences;
                final chosen = previewId ?? controller.selectedId;
                final example = chosen != 'none'
                    ? chosen
                    : controller.items.firstOrNull?.id ?? 'none';
                final preview = ColoredBox(
                  color: colors.background,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.md,
                    ),
                    child: Column(
                      children: [
                        DecorationPreview(
                          imageUrl: imageUrl,
                          name: name,
                          decorationId: example,
                          preview: false,
                          maxWidth: 228,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          id ? 'Pratinjau dekorasi' : 'Decoration preview',
                          style: colors.typography.bodySub,
                        ),
                      ],
                    ),
                  ),
                );
                final pinPreview =
                    MediaQuery.sizeOf(context).height >= 640 &&
                    MediaQuery.textScalerOf(context).scale(14) < 22;
                return CustomScrollView(
                  slivers: [
                    if (pinPreview)
                      PinnedHeaderSliver(child: preview)
                    else
                      SliverToBoxAdapter(child: preview),
                    SliverToBoxAdapter(
                      child: FluentTileGroup(
                        children: [
                          FluentSwitchTile(
                            icon: AppIcons.sparkles,
                            title: id
                                ? 'Aktifkan dekorasi avatar dan profil'
                                : 'Enable avatar and profile decorations',
                            description: id
                                ? 'Atur tampilan dekorasi yang kamu lihat.'
                                : 'Choose whether you see profile decorations.',
                            value: prefs.enabled,
                            onChanged: (v) =>
                                _update(prefs.copyWith(enabled: v), id),
                          ),
                          FluentSwitchTile(
                            icon: NovaIcons.chat,
                            title: loc.chatAvatarDecorations,
                            value: prefs.showInChat,
                            onChanged: prefs.enabled
                                ? (v) =>
                                      _update(prefs.copyWith(showInChat: v), id)
                                : null,
                          ),
                          ListenableBuilder(
                            listenable: settings.changes('showNameplatesInChat'),
                            builder: (context, _) => FluentSwitchTile(
                              icon: AppIcons.user,
                              title: loc.chatNameplates,
                              value: settings.flag('showNameplatesInChat'),
                              onChanged: prefs.enabled && settings.loaded
                                  ? (v) => applySettings(context, {
                                      'showNameplatesInChat': v,
                                    })
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: FluentSectionHeader(
                        title: id ? 'Putar animasi' : 'Animation playback',
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: FluentTileGroup(
                        dividerIndent: AppSpacing.lg,
                        children: [
                          for (final mode in DecorationMotion.values)
                            AppRadioTile(
                              selected: mode == prefs.motion,
                              label: switch (mode) {
                                DecorationMotion.always =>
                                  id ? 'Selalu putar' : 'Always animate',
                                DecorationMotion.interaction =>
                                  id
                                      ? 'Saat berinteraksi'
                                      : 'Animate on interaction',
                                DecorationMotion.profileOnly =>
                                  id
                                      ? 'Hanya di profil'
                                      : 'Animate on profile only',
                              },
                              onTap: () {
                                if (mode != prefs.motion) {
                                  _update(prefs.copyWith(motion: mode), id);
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: FluentSectionHeader(
                        title: id ? 'Gerakan dan daya' : 'Motion and power',
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: FluentTileGroup(
                        children: [
                          FluentSwitchTile(
                            icon: NovaIcons.pause,
                            title: id ? 'Kurangi gerakan' : 'Reduce motion',
                            description: id
                                ? 'Tampilkan dekorasi tanpa animasi, termasuk di pratinjau.'
                                : 'Show still decorations, including in previews.',
                            value: prefs.reduceMotion,
                            onChanged: (v) =>
                                _update(prefs.copyWith(reduceMotion: v), id),
                          ),
                          FluentSwitchTile(
                            title: loc.ahDataSaver,
                            description: loc.decorationDataSaver,
                            value: prefs.dataSaver,
                            onChanged: (v) => _update(prefs.copyWith(dataSaver: v), id),
                          ),
                          FluentSwitchTile(
                            icon: AppIcons.zap,
                            title: id
                                ? 'Mode hemat baterai'
                                : 'Battery saver mode',
                            description: id
                                ? 'Jeda animasi dekorasi untuk menghemat daya.'
                                : 'Pause decoration animations to save power.',
                            value: prefs.batterySaver,
                            onChanged: (v) =>
                                _update(prefs.copyWith(batterySaver: v), id),
                          ),
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(child: FluentSectionHeader(title: loc.decorationQuality)),
                    SliverToBoxAdapter(
                      child: FluentTileGroup(
                        children: [
                          for (final quality in AnimationQuality.values)
                            AppRadioTile(
                              selected: quality == prefs.quality,
                              label: switch (quality) {
                                AnimationQuality.automatic => loc.automaticQuality,
                                AnimationQuality.balanced => loc.balancedQuality,
                                AnimationQuality.high => loc.highQuality,
                              },
                              onTap: () {
                                if (prefs.quality != quality) _update(prefs.copyWith(quality: quality), id);
                              },
                            ),
                        ],
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: AppSpacing.xxxl),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
