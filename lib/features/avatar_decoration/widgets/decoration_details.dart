import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/features/profile_customization/models/preview_motion.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/features/profile_customization/widgets/member_identity.dart';
import 'package:kumaanime/features/profile_customization/widgets/preview_controls.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/controllers/decoration_controller.dart';
import '../models/decoration_model.dart';
import '../models/decoration_product.dart';
import '../../cosmetics/widgets/nova_cosmetic_preview.dart';

class DecorationDetails extends StatefulWidget {
  const DecorationDetails({
    super.key,
    required this.item,
    required this.selection,
    this.imageUrl,
    this.name,
    this.profile,
    this.draftId,
  });
  final String? draftId, imageUrl, name;
  final DecorationProduct item;
  final UserProfile? profile;
  final String Function(DecorationSlot) selection;

  @override
  State<DecorationDetails> createState() => _DecorationDetailsState();
}

class _DecorationDetailsState extends State<DecorationDetails> {
  final _controller = DecorationController.instance;
  final _scroll = ScrollController();
  final _social = SocialService.instance;
  late final _changes = Listenable.merge([
    _controller,
    _social.profileNotifier,
    ProfileDecorationFlags.avatar,
    ProfileDecorationFlags.effects,
    ProfileDecorationFlags.nameplates,
    SubscriptionAccess.instance.state,
  ]);
  int _replay = 0;
  bool _failed = false, _before = false, _fullscreen = false;
  bool? _dark;
  MemberPlacement _placement = MemberPlacement.groupChat;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _play({bool? before, bool? fullscreen, bool? dark}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _before = before ?? _before;
      _fullscreen = fullscreen ?? _fullscreen;
      _dark = dark ?? _dark;
      _replay++;
    });
  }

  UserProfile get _profile {
    final profile = widget.profile;
    if (profile != null) return profile;
    final account = _social.profile;
    final name = widget.name?.trim() ?? '';
    if (name.isEmpty && widget.imageUrl == null && account.resolvedName.isNotEmpty) {
      return account;
    }
    return account.copy()
      ..avatar = widget.imageUrl ?? account.avatar
      ..displayName = name.isEmpty ? _social.nickname : name;
  }
  bool get _id => Localizations.localeOf(context).languageCode == 'id';

  Future<void> _save(bool remove) async {
    final target = remove ? 'none' : widget.item.id;
    if (_controller.saving || !_controller.canApply(target) ||
        (!remove && _controller.productFor(widget.item.slot, target) == null)) {
      return;
    }
    if (widget.draftId != null) {
      Navigator.of(context).pop(target);
      return;
    }
    setState(() => _failed = false);
    try {
      await _controller.apply(target, slot: widget.item.slot);
    } on Exception {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) return;
    AppNotification.success(
      remove
          ? (_id ? 'Dekorasi dilepas.' : 'Decoration removed.')
          : (_id ? 'Dekorasi diterapkan.' : 'Decoration applied.'),
    );
    Navigator.of(context).pop();
  }

  Future<void> _favorite() async {
    try {
      await _controller.toggleFavorite(widget.item.id);
    } on Exception {
      if (mounted)
        AppNotification.error(
          _id ? 'Favorit gagal disimpan.' : 'Could not save your favorites.',
        );
    }
  }

  Future<void> _subscribe() async {
    await MonetizationRoutes.open<void>(
      context,
      MonetizationRoutes.subscription,
    );
    if (mounted) await _controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final item = widget.item;
    final id = _id;
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final profile = _profile;
        final state = _controller.status(item, draftId: widget.draftId);
        final prefs = _controller.preferences;
        final flags = NChatSettings.instance;
        final hidden = flags.flag('disableDecorations') || !prefs.enabled ||
            (item.slot == DecorationSlot.effect && flags.flag('disableProfileEffects'));
        final saving = _controller.saving;
        final plate = item.slot == DecorationSlot.nameplate;
        final selected = widget.draftId ?? _controller.selected(item.slot);
        final remove = state.equipped;
        final showing = _before ? (remove ? 'none' : selected) : item.id;
        final available = _controller.productFor(item.slot, item.id) != null;
        final supported = remove
            ? _controller.canApply('none')
            : available && _controller.canApply(item.id);
        final dark = _dark ?? colors.isDark;
        String selection(DecorationSlot slot) => slot == item.slot ? showing : widget.selection(slot);
        final chat = _placement == MemberPlacement.groupChat || _placement == MemberPlacement.clanChat;
        final chatHidden = plate && chat && !flags.flag('showNameplatesInChat');
        final replay = !chatHidden && canReplayPreview(context, profile.profileEffect, selection, slot: item.slot);
        final subscription =
            available &&
            state.locked &&
            state.premium &&
            SubscriptionAccess.instance.state.value.visible &&
            !_controller.loading &&
            _controller.error == null;
        final message = switch (_controller.error) {
          'sign_in_required' =>
            id
                ? 'Masuk untuk menerapkan dekorasi.'
                : 'Sign in to apply decorations.',
          'unavailable' =>
            id ? 'Akses belum bisa diperiksa.' : 'Could not check access.',
          _ when _failed =>
            id ? 'Gagal menyimpan. Coba lagi.' : 'Could not save. Try again.',
          _ when _controller.loading =>
            id ? 'Memeriksa akses…' : 'Checking access…',
          _ when !available => loc.plUnavailable,
          _ when state.locked => switch (state.kind) {
            'premium' =>
              id ? 'Khusus pelanggan Premium' : 'Premium subscribers only',
            'event' => id ? 'Eksklusif acara' : 'Event exclusive',
            'achievement' => id ? 'Perlu pencapaian' : 'Achievement required',
            _ => id ? 'Belum tersedia' : 'Not available',
          },
          _ => state.label.label(id),
        };
        final preview = plate
            ? NameplatePreview(
                profile: profile,
                avatarId: selection(DecorationSlot.avatar),
                plateId: hidden || chatHidden ? 'none' : showing,
                placement: _placement,
                onPlacement: (value) => setState(() => _placement = value),
                animate: replay,
                replay: _replay,
                dark: dark,
              )
            : DraftProfileHeader(
                profile: profile,
                selection: selection,
                replay: _replay,
              );
        final controls = PreviewControls(
          before: _before,
          onCompare: (value) => _play(before: value),
          dark: dark,
          onBrightness: () => _play(dark: !dark),
          onReplay: replay ? _play : null,
          fullscreen: _fullscreen,
          onFullscreen: () => _play(fullscreen: !_fullscreen),
        );
        final content = SingleChildScrollView(
          controller: _scroll,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PreviewPalette(
                dark: dark,
                child: Padding(
                  padding: plate ? AppSpacing.cardInsetsCompact : EdgeInsets.zero,
                  child: preview,
                ),
              ),
              if (!_fullscreen)
                Padding(
                  padding: AppSpacing.cardInsets,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(item.copy(id), style: colors.typography.body),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          AppIcon(
                            state.locked ? AppIcons.squareLock02 : state.free
                                ? AppIcons.gift : AppIcons.checkmarkCircle02,
                            size: AppIconSize.sm,
                            color: colors.textSub,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(message, style: colors.typography.bodySub.copyWith(
                                color: _failed ? colors.danger : colors.textSub,
                              )),
                            ),
                          ),
                          if (_controller.error == 'unavailable')
                            AppButton.text(label: loc.retry, onPressed: _controller.refresh),
                        ],
                      ),
                      if (hidden || chatHidden || widget.draftId != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: Text(
                            hidden ? loc.decorationsHidden : chatHidden
                                ? loc.chatNameplatesHidden : loc.decorationDraftHint,
                            style: colors.typography.bodySub,
                          ),
                        ),
                      if (!remove && selected != 'none')
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: AppButton.subtleDanger(
                            icon: AppIcons.delete02,
                            label: item.slot == DecorationSlot.effect
                                ? loc.removeProfileEffect : loc.removeDecoration,
                            onPressed: !saving && _controller.canApply('none') ? () => _save(true) : null,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
        final viewport = plate ? content : DraftEffectViewport(
          effectId: selection(DecorationSlot.effect),
          settings: profile.profileEffect,
          replay: _replay,
          child: content,
        );
        return PopScope<String>(
          canPop: !saving && !_fullscreen,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && _fullscreen) _play(fullscreen: false);
          },
          child: Scaffold(
            backgroundColor: _fullscreen
                ? (dark ? AppColors.dark : AppColors.light).background
                : colors.background,
            appBar: _fullscreen ? null : FluentAppBar(
              title: item.title,
              actions: [
                AppIconButton(
                  icon: NovaIcons.favorite,
                  isSelected: state.favorite,
                  color: state.favorite ? colors.peach : colors.text,
                  tooltip: state.favorite
                      ? (id ? 'Hapus dari favorit' : 'Remove from favorites')
                      : (id ? 'Tambah ke favorit' : 'Add to favorites'),
                  onPressed: saving ? null : _favorite,
                ),
              ],
            ),
            body: SafeArea(
              top: _fullscreen && plate,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: _fullscreen ? double.infinity : 600),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_fullscreen) controls,
                      Expanded(key: const ValueKey('preview'), child: viewport),
                      if (_fullscreen)
                        PreviewPalette(dark: dark, child: controls)
                      else Padding(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                        child: Row(
                          children: [
                            Flexible(
                              child: AppButton.text(
                                label: loc.ncCancel,
                                onPressed: saving ? null : () => Navigator.of(context).pop(),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 2,
                              child: subscription && !remove
                                  ? AppButton.primary(
                                      expand: true,
                                      label: id ? 'Lihat Premium' : 'View Premium',
                                      icon: AppIcons.diamond01,
                                      onPressed: saving ? null : _subscribe,
                                    )
                                  : AppButton(
                                      expand: true,
                                      variant: remove ? AppButtonVariant.danger : AppButtonVariant.primary,
                                      label: remove
                                          ? (item.slot == DecorationSlot.effect
                                              ? loc.removeProfileEffect : loc.removeDecoration)
                                          : loc.genresApply,
                                      loading: saving,
                                      onPressed: !saving && supported && (remove || !_before)
                                          ? () => _save(remove) : null,
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
